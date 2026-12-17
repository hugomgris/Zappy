#!/usr/bin/env python3
"""Own-server regression: full-team fork, paused/changed clock, and egg claim.
Run from any directory after building server/zappy and its test certificates.
"""
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import tempfile
import time

ROOT=Path(__file__).resolve().parents[2]
BINARY=Path(os.environ.get("ZAPPY_SERVER_BIN",str(ROOT/"server/zappy")))
class Lines:
    def __init__(self,sock): self.sock=sock;self.buf=b""
    def send(self,text): self.sock.sendall((text+"\n").encode())
    def read(self,timeout=5):
        deadline=time.monotonic()+timeout
        while b"\n" not in self.buf:
            self.sock.settimeout(max(0.01,deadline-time.monotonic()))
            data=self.sock.recv(8192)
            if not data: raise AssertionError("Unexpected server EOF")
            self.buf+=data
        line,self.buf=self.buf.split(b"\n",1);return line.decode()
    def until(self,prefix):
        deadline=time.monotonic()+5
        while time.monotonic()<deadline:
            line=self.read(deadline-time.monotonic())
            if line.startswith(prefix): return line
        raise AssertionError("Missing "+prefix)

def main():
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1",0));port=reservation.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix="zappy-hatch-") as temp:
        config=(ROOT/"server/config").read_text()
        for key,value in {"LOG_FILE_PATH":str(Path(temp)/"server.log"),
                          "CERT_CERT":str(ROOT/"server/certs/cert.pem"),
                          "CERT_KEY":str(ROOT/"server/certs/key.pem")}.items():
            config=re.sub(r"^"+key+r"=.*$",key+"="+value,config,flags=re.MULTILINE)
        (Path(temp)/"config").write_text(config)
        env=dict(os.environ);env.pop("ZAPPY_EASY_ASCENSION",None);env["ZAPPY_SEED"]="42"
        with (Path(temp)/"stdout.log").open("w+") as log:
            proc=subprocess.Popen([str(BINARY),"-p",str(port),"-x","10","-y","10","-n","T","-c","1","-t","100"],
                                  cwd=temp,stdout=log,stderr=log,env=env)
            sockets=[]
            try:
                deadline=time.monotonic()+5
                while True:
                    try:
                        parent=Lines(socket.create_connection(("127.0.0.1",port),timeout=0.2));break
                    except OSError:
                        if proc.poll() is not None or time.monotonic()>deadline: raise
                        time.sleep(0.03)
                sockets.append(parent.sock)
                assert parent.read()=="BIENVENUE";parent.send("T")
                assert parent.read()=="0";assert parent.read()=="10 10"
                gfx=Lines(socket.create_connection(("127.0.0.1",port),timeout=2));sockets.append(gfx.sock)
                assert gfx.read()=="BIENVENUE";gfx.send("GRAPHIC");gfx.until("pnw ")
                os.kill(proc.pid,signal.SIGUSR1)
                parent.send("fork");assert parent.read()=="ok"
                # Slow the 600-unit hatch, then pause it. No slot exists yet.
                gfx.send("sst 1");assert gfx.until("sst ")=="sst 1"
                time.sleep(0.15)
                os.kill(proc.pid,signal.SIGUSR1);time.sleep(0.10)
                parent.send("connect_nbr");assert parent.read()=="0"
                time.sleep(0.30)
                parent.send("connect_nbr");assert parent.read()=="0"
                # Speed change while paused must not hatch anything by itself.
                gfx.send("sst 1000");assert gfx.until("sst ")=="sst 1000"
                parent.send("connect_nbr");assert parent.read()=="0"
                os.kill(proc.pid,signal.SIGUSR1)
                deadline=time.monotonic()+3
                while True:
                    parent.send("connect_nbr");count=parent.read()
                    assert count in {"0","1"},count
                    if count=="1":break
                    assert time.monotonic()<deadline,"Hatched egg never became available"
                    time.sleep(0.02)
                child=Lines(socket.create_connection(("127.0.0.1",port),timeout=2));sockets.append(child.sock)
                assert child.read()=="BIENVENUE";child.send("T")
                assert child.read()=="0";assert child.read()=="10 10"
                parent.send("connect_nbr");assert parent.read()=="0"
                gfx.until("ebo ")
                print("PASS full starting team gains exactly one claimable slot after hatch")
                print("PASS slow, paused and accelerated clocks preserve hatch ordering")
                print("PASS claiming the egg grows the team and consumes that available slot")
            except BaseException:
                log.flush();log.seek(0);print(log.read());raise
            finally:
                for s in sockets:s.close()
                if proc.poll() is None:proc.terminate()
                try:proc.wait(timeout=3)
                except subprocess.TimeoutExpired:proc.kill();proc.wait(timeout=3)

if __name__=="__main__":main()
