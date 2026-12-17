#!/usr/bin/env python3
"""Actual-client TCP batch tests. Real level-up callbacks reach level 7 first.
Easy ascension is used only to keep setup deterministic and short.
"""
import contextlib
import os
from pathlib import Path
import socket
import subprocess
import tempfile
BINARY=Path(os.environ.get("ZAPPY_CLIENT_BIN",str(Path(__file__).resolve().parents[2]/"client")))
PLAN=[b"droite\n"]+[b"avance\n"]*7+[b"gauche\n"]+[b"avance\n"]*7

def inventory(food):
    return f"{{nourriture {food}, linemate 99, deraumere 0, sibur 0, mendiane 0, phiras 0, thystame 0}}\n".encode()
def vision(level,far=False):
    tiles=[""]*((level+1)**2);tiles[0]="player" if far else "player linemate"
    if far:tiles[-1]="nourriture"
    return ("{"+", ".join(tiles)+"}\n").encode()
def quiet(peer):
    peer.settimeout(.2)
    try:
        data=peer.recv(1,socket.MSG_PEEK)
        raise AssertionError(f"unexpected extra command/close: {data!r}")
    except TimeoutError:pass
    finally:peer.settimeout(5)
def expect(stream,line):
    actual=stream.readline();assert actual==line,(line,actual)
@contextlib.contextmanager
def session():
    with socket.socket() as listener,tempfile.TemporaryFile(mode="w+") as log:
        listener.bind(("127.0.0.1",0));listener.listen(1);listener.settimeout(5)
        env=dict(os.environ);env["ZAPPY_EASY_ASCENSION"]="1"
        process=subprocess.Popen([str(BINARY),"-n","T","-p",str(listener.getsockname()[1]),"-h","127.0.0.1","--no-fork","--debug"],stdout=log,stderr=log,env=env)
        peer=None;stream=None
        try:
            peer,_=listener.accept();peer.settimeout(5);stream=peer.makefile("rb")
            peer.sendall(b"BIENVENUE\n");expect(stream,b"T\n");peer.sendall(b"4\n10 10\n")
            level=1
            for _ in range(150):
                cmd=stream.readline();assert cmd,"client closed during setup"
                if cmd==b"voir\n":peer.sendall(vision(level,far=level==7))
                elif cmd==b"inventaire\n":peer.sendall(inventory(4 if level==7 else 30))
                elif cmd==b"incantation\n":
                    level+=1
                    peer.sendall(f"elevation en cours\nniveau actuel : {level}\n".encode())
                    if level==7:peer.sendall(b"deplacement 1\n")
                elif cmd==PLAN[0] and level==7:break
                else:raise AssertionError(f"unexpected setup command at level {level}: {cmd!r}")
            else:raise AssertionError("setup did not reach navigation batch")
            for expected in PLAN[1:10]:expect(stream,expected)
            quiet(peer)
            yield peer,stream,process,log
            if process.poll() is None:
                peer.sendall(b"mort\n");process.wait(timeout=5)
            log.seek(0);output=log.read()
            assert "reply does not match FIFO head" not in output,output
        except BaseException:
            log.seek(0);print(log.read());raise
        finally:
            if stream:stream.close()
            if peer:peer.close()
            if process.poll() is None:process.kill();process.wait(timeout=5)
def normal():
    with session() as (peer,stream,_,log):
        for i in range(16):
            peer.sendall(b"ok\n")
            if i+10<16:expect(stream,PLAN[i+10])
        expect(stream,b"voir\n");peer.sendall(vision(7))
        assert stream.readline(),"client stopped after refreshed vision"
        log.seek(0);output=log.read()
        assert "at x=7, y=4" in output,output
    print("PASS ten commands precede replies, refill is one-for-one, vision waits for all sixteen")
def failed_first_turn():
    with session() as (peer,stream,_,_):
        peer.sendall(b"ko\n");quiet(peer)
        peer.sendall(b"ok\n"*9);expect(stream,b"voir\n")
    print("PASS ko drops six unsent primitives, drains nine sent replies, then refreshes")
def displaced():
    with session() as (peer,stream,_,_):
        peer.sendall(b"deplacement 3\n");quiet(peer)
        peer.sendall(b"ok\n"*10);expect(stream,b"voir\n")
    print("PASS displacement drops six unsent primitives and drains the sent window")
def disconnected():
    with session() as (peer,stream,process,_):
        peer.shutdown(socket.SHUT_RDWR);process.wait(timeout=5)
    print("PASS disconnect stops the agent with a partially queued movement batch")
if __name__=="__main__":
    normal();failed_first_turn();displaced();disconnected()
    print("4 pipelining real-socket scenarios passed")
