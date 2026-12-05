#!/usr/bin/env python3
"""Send N 'avance' back to back; measure how long until all N answers arrive.
Subject: a command takes 7/t s and the server executes requests in order, so N commands take ~N*7/t."""
from pathlib import Path
import sys, time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv

T = float(sys.argv[1])
N = int(sys.argv[2])
expected = N * 7.0 / T

s = connect()
recv(s)
send(s, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": "team1"})
s.settimeout(5)
while True:
    m = recv(s)
    if isinstance(m, dict) and m.get("type") == "welcome":
        break

t0 = time.time()
for _ in range(N):
    send(s, {"type": "cmd", "cmd": "avance"})
got = 0
while got < N:
    m = recv(s)
    if m.get("type") == "response" and m.get("cmd") == "avance":
        got += 1
        print("  answer %d at %.2f s" % (got, time.time() - t0))
elapsed = time.time() - t0
s.close()

print("t=%g N=%d  expected sequential ~%.2f s, measured %.2f s" % (T, N, expected, elapsed))
if elapsed < expected * 0.85:
    print("FAIL: commands completed too fast (delays not chained)")
    sys.exit(1)
print("PASS")
