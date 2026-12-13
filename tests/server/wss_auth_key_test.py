#!/usr/bin/env python3
"""S9 integration test: configurable WSS SERVER_KEY via --server-key."""
import json
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import obs_test

WSS_PORT = int(os.environ.get("ZAPPY_WSS_PORT", "18674"))
obs_test.PORT = WSS_PORT
EXPECTED_KEY = os.environ.get("ZAPPY_SERVER_KEY", "S9_CUSTOM_KEY")


def main():
    # 1. Default SOME_KEY must be rejected when overridden
    s1 = obs_test.connect()
    obs_test.recv(s1)  # bienvenue
    obs_test.send(s1, {"type": "login", "key": "SOME_KEY", "role": "observer"})
    reply1 = obs_test.recv(s1)
    assert reply1 and reply1.get("type") == "error", f"Expected error for wrong key, got {reply1!r}"
    s1.close()

    # 2. Configured custom key must succeed
    s2 = obs_test.connect()
    obs_test.recv(s2)  # bienvenue
    obs_test.send(s2, {"type": "login", "key": EXPECTED_KEY, "role": "observer"})
    reply2 = obs_test.recv(s2)
    assert reply2 is not None and reply2.get("type") != "error", f"Expected login ok for custom key, got {reply2!r}"
    s2.close()

    print("wss_auth_key_test.py: OK")


if __name__ == "__main__":
    main()
