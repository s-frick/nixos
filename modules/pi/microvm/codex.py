"""One HTTP request per QEMU guestfwd connection. Never listen on a host port."""
import base64
from compression import zstd
import http.client
import json
import re
import signal
import subprocess
import sys
from http.server import BaseHTTPRequestHandler


def credentials(pi):
    # Resolve in a trusted working directory, never in the shared project.
    token = subprocess.run(
        [pi, "auth", "print-bearer-token", "--provider", "openai-codex", "--min-expiry", "2m"],
        stdin=subprocess.DEVNULL, capture_output=True, check=True, timeout=30, cwd="/",
    ).stdout.decode().strip()
    payload = json.loads(base64.urlsafe_b64decode(token.split(".")[1] + "==="))
    account = payload["https://api.openai.com/auth"]["chatgpt_account_id"]
    return token, account


class Request(BaseHTTPRequestHandler):
    def setup(self):
        self.rfile = sys.stdin.buffer
        self.wfile = sys.stdout.buffer

    def finish(self):
        self.wfile.flush()

    def log_message(self, *args):
        pass

    def do_POST(self):
        if self.path != "/codex/responses":
            return self.send_error(404)
        sizes = self.headers.get_all("Content-Length", [])
        if len(sizes) != 1 or not re.fullmatch("[0-9]{1,8}", sizes[0]) or "Transfer-Encoding" in self.headers:
            return self.send_error(400)
        size = int(sizes[0])
        if size > 32 * 1024 * 1024:
            return self.send_error(413)
        body = self.rfile.read(size)
        try:
            encoding = self.headers.get("Content-Encoding", "identity")
            if encoding == "zstd":
                decoder = zstd.ZstdDecompressor(options={zstd.DecompressionParameter.window_log_max: 25})
                body = decoder.decompress(body, 32 * 1024 * 1024 + 1)
                if not decoder.eof or decoder.unused_data or len(body) > 32 * 1024 * 1024:
                    return self.send_error(413)
            elif encoding != "identity":
                return self.send_error(415)
            data = json.loads(body)
        except (ValueError, RecursionError, zstd.ZstdError):
            return self.send_error(400)
        if (not isinstance(data, dict) or data.get("stream") is not True
                or data.get("store") is not False or not isinstance(data.get("model"), str)):
            return self.send_error(400)
        if self.server == "--fixture":
            return self.fixture(data)
        signal.alarm(900)
        try:
            token, account = credentials(self.server)
            headers = {
                "Authorization": "Bearer " + token, "chatgpt-account-id": account,
                "Content-Type": "application/json", "Accept": "text/event-stream",
                "originator": "pi", "OpenAI-Beta": "responses=experimental",
            }
            session = self.headers.get("session-id", "")
            if re.fullmatch("[a-zA-Z0-9_-]{1,128}", session):
                headers.update({"session-id": session, "x-client-request-id": session})
            upstream = http.client.HTTPSConnection("chatgpt.com", timeout=180)
            upstream.request("POST", "/backend-api/codex/responses", body, headers)
            response = upstream.getresponse()
        except Exception:
            return self.send_error(502, "Host Codex login or connection unavailable")
        # No redirects, cookies, upstream diagnostics or arbitrary response headers.
        if response.status != 200 or response.headers.get_content_type() != "text/event-stream":
            return self.send_error(response.status if 400 <= response.status <= 599 else 502)
        self.stream_headers()
        while chunk := response.read1(65536):
            self.wfile.write(chunk)
            self.wfile.flush()

    def stream_headers(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()

    def fixture(self, data):
        self.stream_headers()
        item = dict(type="message", role="assistant", id="msg_test", content=[])
        part = dict(type="output_text", text="", annotations=[])
        def emit(kind, **fields):
            event = json.dumps(dict(type="response." + kind, **fields))
            self.wfile.write(("data: " + event + "\n\n").encode())
        emit("created", response={"id": "resp_test"})
        tools = data.get("tools", [])
        hosted = any(t.get("type") == "web_search" for t in tools)
        content = json.dumps(data.get("input", []))
        text = "PI_PROXY_OK"
        if hosted:
            text = "PI_SEARCH_RESULT"
            emit("web_search_call.completed", output_index=0)
        elif "PI_TEST_SEARCH" in content:
            if "function_call_output" in content:
                text = "PI_SEARCH_OK" if "PI_SEARCH_RESULT" in content else "PI_SEARCH_FAILED"
            else:
                call = dict(type="function_call", id="fc_fixture", call_id="call_fixture",
                            name="web_search", arguments="")
                emit("output_item.added", item=call, output_index=0)
                call["arguments"] = json.dumps({"query": "example fixture", "provider": "openai"})
                emit("function_call_arguments.done", arguments=call["arguments"], output_index=0)
                emit("output_item.done", item=call, output_index=0)
                emit("completed", response=dict(id="resp_test", status="completed", output=[call]))
                return
        emit("output_item.added", item=item, output_index=0)
        emit("content_part.added", part=part, output_index=0, content_index=0)
        emit("output_text.delta", delta=text, output_index=0, content_index=0)
        item["content"] = [dict(part, text=text)]
        emit("output_item.done", item=item, output_index=0)
        emit("completed", response=dict(id="resp_test", status="completed", output=[item]))


if __name__ == "__main__":
    signal.alarm(60)
    Request(None, ("guest", 0), sys.argv[1])
