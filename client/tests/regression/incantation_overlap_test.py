#!/usr/bin/env python3
"""Actual AI against a deterministic peer, not a real-server claim.
A typed inventory witness distinguishes own success from participant level-up
followed by the outstanding terminal ko of our overlapping ritual.
"""
import os
from pathlib import Path
import socket
import subprocess
import tempfile

BINARY=Path(os.environ.get('ZAPPY_CLIENT_BIN',str(Path(__file__).resolve().parents[2]/'client')))
INVENTORY=b'{nourriture 30, linemate 0, deraumere 0, sibur 0, mendiane 0, phiras 0, thystame 0}\n'
def vision(level):return ('{player linemate'+', '*((level+1)**2-1)+'}\n').encode()
def scenario(overlap,delayed=False):
    with socket.socket() as listener,tempfile.TemporaryFile(mode='w+') as log:
        listener.bind(('127.0.0.1',0));listener.listen();listener.settimeout(5)
        env=dict(os.environ);env.pop('ZAPPY_EASY_ASCENSION',None)
        proc=subprocess.Popen([str(BINARY),'-n','T','-p',str(listener.getsockname()[1]),'-h','127.0.0.1','--no-fork','--debug'],stdout=log,stderr=log,env=env)
        try:
            peer,_=listener.accept()
            with peer,peer.makefile('rb') as stream:
                peer.settimeout(5);peer.sendall(b'BIENVENUE\n');assert stream.readline()==b'T\n';peer.sendall(b'1\n10 10\n')
                for _ in range(30):
                    cmd=stream.readline();assert cmd
                    if cmd==b'voir\n':peer.sendall(vision(1))
                    elif cmd==b'inventaire\n':peer.sendall(INVENTORY)
                    elif cmd==b'incantation\n':break
                    else:raise AssertionError(f'unexpected setup: {cmd!r}')
                else:raise AssertionError('no incantation')
                peer.sendall(b'elevation en cours\nniveau actuel : 2\n')
                cmd=stream.readline();assert cmd==b'inventaire\n',f'missing isolated witness: {cmd!r}'
                if overlap:peer.sendall(b'ko\n')
                if delayed:
                    peer.settimeout(3.4)
                    try:raise AssertionError(f'premature work or close: {peer.recv(1)!r}')
                    except TimeoutError:pass
                    peer.settimeout(5)
                peer.sendall(INVENTORY)
                observed=0
                for _ in range(20):
                    cmd=stream.readline();assert cmd,'agent stopped after the witness'
                    if cmd==b'voir\n':peer.sendall(vision(2));observed+=1
                    elif cmd==b'inventaire\n':peer.sendall(INVENTORY);observed+=1
                    elif cmd.startswith((b'prend ',b'pose ',b'broadcast ')) or cmd in (b'avance\n',b'droite\n',b'gauche\n'):peer.sendall(b'ko\n')
                    else:raise AssertionError(f'unexpected post-witness command: {cmd!r}')
                    if observed>=2:break
                assert observed>=2,'no typed work resumed'
                peer.sendall(b'mort\n');proc.wait(timeout=5)
            log.seek(0);text=log.read()
            assert 'reply does not match FIFO head' not in text,text
            assert 'Level up! Now level 2' in text,text
            assert text.count('Level up! Now level 2')==1,text
            print('PASS '+('overlap ko' if overlap else 'own success')+(' with >3s paused witness' if delayed else ''))
        except BaseException:
            log.seek(0);print(log.read());raise
        finally:
            if proc.poll() is None:proc.kill();proc.wait(timeout=5)
if __name__=='__main__':
    scenario(False);scenario(True);scenario(True,True)
    print('3 actual-client incantation socket scenarios passed')
