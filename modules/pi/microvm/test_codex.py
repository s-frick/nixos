"""Offline proxy checks. No real user config or backend is used."""
import base64
import io
import json
import sys
import unittest
from unittest.mock import patch, Mock

import codex
from compression import zstd

BODY = b'{"model":"test","stream":true,"store":false}'


def request(body=BODY, path="/codex/responses", encoding="identity"):
    headers = (
        f"POST {path} HTTP/1.1\r\nHost: guest.invalid\r\n"
        f"Content-Length: {len(body)}\r\nContent-Encoding: {encoding}\r\n"
        "Authorization: Bearer guest\r\nchatgpt-account-id: guest\r\n"
        "Cookie: guest\r\nsession-id: abc-123\r\n\r\n"
    )
    output = io.BytesIO()
    with patch.object(sys, "stdin", Mock(buffer=io.BytesIO(headers.encode() + body))), \
         patch.object(sys, "stdout", Mock(buffer=output)):
        codex.Request(None, ("guest", 0), "/fake/pi")
    return output.getvalue()


class ProxyTests(unittest.TestCase):
    @patch("codex.credentials")
    def test_denied_before_auth(self, auth):
        for args in [(BODY, "/other"), (BODY, "/codex/responses?url=other"),
                     (b"{}",), (b"invalid",), (BODY.replace(b"false", b"true"),),
                     (BODY, "/codex/responses", "zstd")]:
            self.assertIn(b"HTTP/1.0 4", request(*args))
        auth.assert_not_called()

    @patch("codex.http.client.HTTPSConnection")
    @patch("codex.subprocess.run")
    def test_fixed_upstream_and_stream(self, run, connect):
        payload = {"https://api.openai.com/auth": {"chatgpt_account_id": "host-id"}}
        token = b"test." + base64.urlsafe_b64encode(json.dumps(payload).encode()) + b".test"
        run.return_value.stdout = token
        upstream = connect.return_value
        response = upstream.getresponse.return_value
        response.status = 200
        response.headers.get_content_type.return_value = "text/event-stream"
        response.read1.side_effect = [b"data: ", b"ok\n\n", b""]
        result = request(zstd.compress(BODY), encoding="zstd")
        connect.assert_called_once_with("chatgpt.com", timeout=180)
        method, path, body, headers = upstream.request.call_args.args
        self.assertEqual((method, path, body), ("POST", "/backend-api/codex/responses", BODY))
        self.assertEqual(headers["Authorization"], "Bearer " + token.decode())
        self.assertEqual(headers["chatgpt-account-id"], "host-id")
        self.assertEqual(headers["session-id"], "abc-123")
        self.assertNotIn("Cookie", headers)
        self.assertTrue(result.endswith(b"data: ok\n\n"))
        self.assertNotIn(token, result)

    @patch("codex.http.client.HTTPSConnection")
    @patch("codex.credentials", return_value=("private", "host"))
    def test_redirect_is_not_followed(self, auth, connect):
        response = connect.return_value.getresponse.return_value
        response.status = 302
        self.assertIn(b"502", request())
        response.read1.assert_not_called()
        self.assertEqual(connect.call_count, 1)


if __name__ == "__main__":
    unittest.main()
