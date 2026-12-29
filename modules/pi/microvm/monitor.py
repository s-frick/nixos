"""Aggregate guest activity. No guest-controlled arguments reach host commands."""
import os
import re
import subprocess
import sys
import time

active = set()
last_stop = 0.0
hook = sys.argv[1]
for line in iter(lambda: sys.stdin.buffer.readline(64), b""):
    match = re.fullmatch(rb"([1-9][0-9]{0,6}) (prompt|stop|end)\n", line)
    if not match:
        continue
    pid, event = match.groups()
    if event == b"prompt":
        if pid in active or len(active) >= 128:
            continue
        active.add(pid)
        if len(active) != 1:
            continue
        action = "prompt"
    else:
        if pid not in active:
            continue
        active.remove(pid)
        if active:
            continue
        action = "stop" if event == b"stop" else "end"
        if action == "stop":
            if time.monotonic() - last_stop < 1:
                action = "end"
            else:
                last_stop = time.monotonic()
    try:
        subprocess.run([hook, action], input=b"{}", timeout=3, cwd="/",
                       env={**os.environ, "AGENT_APP": "Pi VM"})
    except (OSError, subprocess.TimeoutExpired):
        pass
    # Bound host process creation even if the guest floods the channel.
    time.sleep(0.1)
