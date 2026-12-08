#!/usr/bin/env python3
"""A client that stalls during the handshake must not freeze the server (S3).

Since S3 the TLS handshake and the HTTP upgrade run on the one game thread, so a client that
connects and then says nothing (or stops half way) can block it. Each stalling client below is
followed by a normal observer login, which must still complete quickly. A frozen server shows up
as a timeout on that login."""
import socket, ssl, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import HOST, PORT, login as login_observer

LIMIT = 4.0          # seconds a normal login may take while a stalled client is parked


def silent_tcp():
    """Connects and sends nothing: the server is stuck in SSL_accept."""
    return socket.create_connection((HOST, PORT), timeout=5)


def tls_then_silent():
    """Finishes TLS but never sends the HTTP upgrade: the server is stuck in the upgrade SSL_read."""
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    return ctx.wrap_socket(socket.create_connection((HOST, PORT), timeout=5), server_hostname=HOST)


def half_hello():
    """Sends the first bytes of a TLS record and stops."""
    s = socket.create_connection((HOST, PORT), timeout=5)
    s.sendall(b"\x16\x03\x01\x02\x00\x01\x00")
    return s


def check(name, make_staller):
    staller = make_staller()
    t0 = time.time()
    try:
        obs, _ = login_observer()
    except Exception as e:
        raise AssertionError("%s: a normal observer could not log in while a client stalled "
                             "the handshake (%s: %s)" % (name, type(e).__name__, e))
    took = time.time() - t0
    obs.close()
    staller.close()
    print("%-22s normal login took %.2fs" % (name, took))
    assert took < LIMIT, "%s: normal login took %.1fs (limit %.1fs)" % (name, took, LIMIT)


for name, fn in (("silent TCP", silent_tcp), ("TLS then silent", tls_then_silent),
                 ("half a TLS record", half_hello)):
    check(name, fn)
print("RESULT: PASS")
