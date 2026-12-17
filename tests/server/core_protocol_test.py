#!/usr/bin/env python3
"""Own-server check: canonical plain displacement and shipped 300/t incantation.
Runs a private 10x10 five-player game, not a user's running server.
"""
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import tempfile
import time
from hatch_capacity_test import Lines, ROOT, BINARY

def main():
    with socket.socket() as reserve:
        reserve.bind(("127.0.0.1",0));port=reserve.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix="zappy-protocol-") as temp:
        config=(ROOT/"server/config").read_text()
        settings={"LOG_FILE_PATH":str(Path(temp)/"server.log"),
                  "CERT_CERT":str(ROOT/"server/certs/cert.pem"),"CERT_KEY":str(ROOT/"server/certs/key.pem"),
                  "INITIAL_LIFE_UNITS":"100","SPAWN_MORE_RESOURCES":"0","DENSITY_NOURRITURE":"0","DENSITY_LINEMATE":"1.0",
                  "DENSITY_DERAUMERE":"0","DENSITY_SIBUR":"0","DENSITY_MENDIANE":"0",
                  "DENSITY_PHIRAS":"0","DENSITY_THYSTAME":"0"}
        # DELAY_INCANTATION is deliberately NOT overridden: exercise the shipped config.
        for key,value in settings.items():
            config=re.sub(r"^"+key+r"=.*$",key+"="+value,config,flags=re.MULTILINE)
        (Path(temp)/"config").write_text(config)
        env=dict(os.environ);env.pop("ZAPPY_EASY_ASCENSION",None);env.pop("ZAPPY_TIME_UNIT",None);env["ZAPPY_SEED"]="42"
        with (Path(temp)/"stdout.log").open("w+") as log:
            proc=subprocess.Popen([str(BINARY),"-p",str(port),"-x","10","-y","10","-n","T","-c","5","-t","100"],cwd=temp,stdout=log,stderr=log,env=env)
            sockets=[]
            try:
                deadline=time.monotonic()+5
                while True:
                    try:gfx=Lines(socket.create_connection(("127.0.0.1",port),timeout=.2));break
                    except OSError:
                        if proc.poll() is not None or time.monotonic()>deadline:raise
                        time.sleep(.03)
                sockets.append(gfx.sock);assert gfx.read()=="BIENVENUE";gfx.send("GRAPHIC")
                players=[];positions=[]
                for i in range(5):
                    p=Lines(socket.create_connection(("127.0.0.1",port),timeout=2));sockets.append(p.sock)
                    assert p.read()=="BIENVENUE";p.send("T");assert p.read()==str(4-i);assert p.read()=="10 10"
                    spawn=gfx.until("pnw ").split();positions.append([int(spawn[2]),int(spawn[3]),int(spawn[4])-1]);players.append(p)
                gfx.send("mct");target=None
                for _ in range(100):
                    tile=gfx.until("bct ").split()
                    if int(tile[4])>0 and target is None:target=(int(tile[1]),int(tile[2]))
                assert target is not None,"deterministic map has no linemate"
                os.kill(proc.pid,signal.SIGUSR1)
                def face(index,desired):
                    p=players[index]
                    for _ in range((desired-positions[index][2])%4):
                        p.send("droite");assert p.read()=="ok"
                    positions[index][2]=desired
                def forward(index,steps):
                    for _ in range(steps):
                        players[index].send("avance");assert players[index].read()=="ok"
                for i,p in enumerate(players):
                    face(i,1);forward(i,(target[0]-positions[i][0])%10)
                    face(i,2);forward(i,(target[1]-positions[i][1])%10)
                    face(i,0 if i==0 else i-1)
                players[0].send("expulse");assert players[0].read()=="ok"
                for victim,k in zip(players[1:],[5,7,1,3]):
                    actual=victim.read();assert actual==f"deplacement {k}",actual
                print("PASS actual plain expulsion emits exact subject spelling for all four victim orientations",flush=True)
                # Bring displaced victims back from the northern adjacent tile.
                for i in range(1,5):face(i,2);forward(i,1)
                players[0].send("incantation");assert players[0].read()=="elevation en cours"
                started=time.monotonic()
                for p in players[1:]:assert p.read()=="elevation en cours"
                players[0].send("avance")
                assert players[0].read(timeout=7)=="niveau actuel : 2"
                elapsed=time.monotonic()-started
                assert 2.5<=elapsed<=6.5,f"expected approximately 300/100 seconds, got {elapsed:.3f}"
                assert players[0].read()=="ok"
                for p in players[1:]:assert p.read()=="niveau actuel : 2"
                assert gfx.until("pie ")==f"pie {target[0]} {target[1]} 1"
                assert proc.poll() is None,"server exited during protocol test"
                print(f"PASS shipped config completes incantation in {elapsed:.3f}s at t=100, then releases queued movement",flush=True)
                print("PASS initiator and participants retain existing progress and level-up framing",flush=True)
            except BaseException:
                log.flush();log.seek(0);print(log.read());raise
            finally:
                for s in sockets:s.close()
                if proc.poll() is None:proc.terminate()
                try:proc.wait(timeout=3)
                except subprocess.TimeoutExpired:proc.kill();proc.wait(timeout=3)
if __name__=="__main__":main()
