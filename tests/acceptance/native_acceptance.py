#!/usr/bin/env python3
"""Bounded Linux/WSL acceptance using unmodified server and AI executables.
No binary downloads, scripted replacement AI, or forced success on timeout.
"""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import selectors
import signal
import socket
import subprocess
import sys
import time

ROOT=Path(__file__).resolve().parents[2]
FATAL=("reply does not match FIFO head","Command window exhausted","execl failed", "terminate called", "AddressSanitizer", "runtime error:")

def require(condition,message):
    if not condition:raise AssertionError(message)

def members(groups):
    result=[]
    for entry in Path('/proc').iterdir():
        if not entry.name.isdigit():continue
        try:
            fields=(entry/'stat').read_text().rsplit(')',1)[1].split()
            if int(fields[2]) in groups and fields[0]!='Z':
                result.append({'pid':int(entry.name),'group':int(fields[2]),'state':fields[0]})
        except (OSError,ValueError,IndexError):pass
    return result

class Game:
    def __init__(self,args,name,teams,capacity,diagnostic=None,easy=False):
        self.args=args;self.name=name;self.teams=teams;self.capacity=capacity;self.directory=args.output/name
        self.directory.mkdir();self.processes=[];self.groups=set();self.logs=[];self.events=[];self.players={};self.levels={};self.moves=Counter();self.closed=False;self.buffer=b''
        self.selector=selectors.DefaultSelector();self.socket=None;self.server=None;self.observer=(self.directory/'observer.jsonl').open('w')
        runtime=self.directory/'runtime';(runtime/'client').mkdir(parents=True);(runtime/'logs').mkdir()
        (runtime/'client/client').symlink_to(args.client)
        self.env=dict(os.environ)
        for key in ('ZAPPY_EASY_ASCENSION','ZAPPY_TIME_UNIT','ZAPPY_DEEP_TRACE'):self.env.pop(key,None)
        self.env['ZAPPY_SEED']=str(args.seed);self.env['ZAPPY_ROOT_DIR']=str(runtime)
        if easy:self.env['ZAPPY_EASY_ASCENSION']='1'
        config=(ROOT/'server/config').read_text()
        settings={'LOG_FILE_PATH':str(self.directory/'server-game.log'),'LOG_ERASE':'y','LOG_LEVEL':'3',
                  'CERT_CERT':str(ROOT/'server/certs/cert.pem'),'CERT_KEY':str(ROOT/'server/certs/key.pem')}
        settings.update(diagnostic or {})
        for key,value in settings.items():
            pattern=r'^'+re.escape(key)+r'\s*=.*$'
            if re.search(pattern,config,re.M):config=re.sub(pattern,lambda m:f'{key}={value}',config,flags=re.M)
            else:config+=f'\n{key}={value}\n'
        self.config=self.directory/'config';self.config.write_text(config)
        (self.directory/'fixture.json').write_text(json.dumps({'teams':teams,'capacity_per_team':capacity,'server_cli_total_capacity':capacity*len(teams),'seed':args.seed,'easy_ascension':easy,'diagnostic_overrides':diagnostic or {},'time_unit':100},indent=2))
    def launch(self,command,name):
        log=(self.directory/(name+'.log')).open('wb');self.logs.append(log)
        proc=subprocess.Popen(command,cwd=self.directory,env=self.env,stdout=log,stderr=log,start_new_session=True)
        self.processes.append((name,proc));self.groups.add(proc.pid);return proc
    def start(self):
        with socket.socket() as reserve:
            reserve.bind(('127.0.0.1',0));port=reserve.getsockname()[1]
        self.port=port
        self.server=self.launch([str(self.args.server),'-p',str(port),'-x','10','-y','10','-n',*self.teams,'-c',str(self.capacity*len(self.teams)),'-t','100','-f',str(self.config)],'server')
        deadline=time.monotonic()+5
        while True:
            try:self.socket=socket.create_connection(('127.0.0.1',port),timeout=.2);break
            except OSError:
                require(self.server.poll() is None,'server exited during startup')
                require(time.monotonic()<deadline,'server startup timed out');time.sleep(.03)
        self.socket.settimeout(2);welcome=b''
        while not welcome.endswith(b'\n'):
            data=self.socket.recv(1);require(bool(data),'server closed before welcome');welcome+=data
        require(welcome==b'BIENVENUE\n','bad graphic welcome')
        self.socket.sendall(b'GRAPHIC\n');self.socket.setblocking(False);self.selector.register(self.socket,selectors.EVENT_READ)
        self.pump(.2)
    def actor(self,team,fork=False):
        count=sum(name.startswith('ai-') for name,p in self.processes)
        command=[str(self.args.client),'-n',team,'-p',str(self.port),'-h','127.0.0.1']
        if not fork:command.append('--no-fork')
        return self.launch(command,f'ai-{team}-{count}')
    def line(self,text):
        event={'at':time.monotonic(),'line':text};self.events.append(event)
        self.observer.write(json.dumps(event)+'\n');self.observer.flush()
        fields=text.split()
        if not fields:return
        if fields[0]=='pnw':
            pid=fields[1];self.players[pid]=fields[6];self.levels[pid]=int(fields[5])
        elif fields[0]=='plv':self.levels[fields[1]]=int(fields[2])
        elif fields[0]=='ppo':self.moves[self.players.get(fields[1],'unknown')]+=1
    def pump(self,duration):
        end=time.monotonic()+duration
        while time.monotonic()<end:
            for key,_ in self.selector.select(min(.05,max(0,end-time.monotonic()))):
                try:data=key.fileobj.recv(65536)
                except BlockingIOError:continue
                if not data:
                    self.closed=True;self.selector.unregister(key.fileobj);continue
                self.buffer+=data
                while b'\n' in self.buffer:
                    raw,self.buffer=self.buffer.split(b'\n',1);self.line(raw.decode(errors='replace'))
    def wait(self,predicate,timeout,label,server_alive=True):
        end=time.monotonic()+timeout
        while not predicate():
            if server_alive:require(self.server.poll() is None,f'server exited while waiting for {label}')
            require(time.monotonic()<end,f'timed out: {label}')
            self.pump(.05)
    def count(self,prefix):return sum(e['line'].startswith(prefix) for e in self.events)
    def gameplay(self):return sum(e['line'].split()[0] in {'ppo','plv','bct','pfk','enw','eht','ebo','pdi'} for e in self.events if e['line'].split())
    def text(self):
        p=self.directory/'server.log';return p.read_text(errors='replace') if p.exists() else ''
    def toggle(self,paused):
        marker='[TIME][PAUSED]' if paused else '[TIME][RESUMED]';before=self.text().count(marker)
        os.kill(self.server.pid,signal.SIGUSR1)
        self.wait(lambda:self.text().count(marker)>before,2,'pause acknowledgement' if paused else 'resume acknowledgement')
    def speed(self,value):
        before=self.count(f'sst {value}');self.socket.sendall(f'sst {value}\n'.encode())
        self.wait(lambda:self.count(f'sst {value}')>before,2,'speed acknowledgement')
    def live_actors(self):return [(name,p) for name,p in self.processes if name.startswith('ai-') and p.poll() is None]
    def check_logs(self,allow_eof=False):
        for p in self.directory.rglob('*.log'):
            text=p.read_text(errors='replace')
            for marker in FATAL:require(marker not in text,f'{p.name}: {marker}')
            if not allow_eof:require('Connection lost or reply stream invalid' not in text,f'{p.name}: premature connection/ledger failure')
        for name,p in self.processes:
            code=p.poll();require(code is None or code>=0,f'{name} unexpected termination: {code}')
    def shutdown(self):
        # Server termination must let clients, including inherited children, exit unaided.
        if self.server.poll() is None:self.server.send_signal(signal.SIGTERM)
        self.wait(lambda:self.server.poll() is not None,5,'server shutdown',server_alive=False)
        require(self.server.returncode==0,f'server exit code {self.server.returncode}')
        client_groups={p.pid for name,p in self.processes if name.startswith('ai-')}
        self.wait(lambda:all(p.poll() is not None for name,p in self.processes if name.startswith('ai-')) and not members(client_groups),7,'natural client and child exit',server_alive=False)
        for name,p in self.processes:require(p.poll()==0,f'{name} exit code {p.returncode}')
        self.check_logs(allow_eof=True)
    def cleanup(self):
        # On any failure, only the isolated groups created by this harness are signalled.
        for group in self.groups:
            try:os.killpg(group,signal.SIGTERM)
            except ProcessLookupError:pass
        deadline=time.monotonic()+2
        while members(self.groups) and time.monotonic()<deadline:time.sleep(.05)
        for group in self.groups:
            try:os.killpg(group,signal.SIGKILL)
            except ProcessLookupError:pass
        for _,p in self.processes:
            try:p.wait(timeout=2)
            except subprocess.TimeoutExpired:pass
        if self.socket:self.socket.close()
        self.selector.close();self.observer.close()
        for log in self.logs:log.close()
        require(not members(self.groups),'cleanup left live owned processes')

def multi(args):
    teams=['A','B','C','D'];g=Game(args,'multi',teams,10)
    try:
        g.start()
        for team in teams:
            for _ in range(10):g.actor(team)
        g.wait(lambda:len(g.players)==40,12,'40 real AI logins')
        require(Counter(g.players.values())==Counter({t:10 for t in teams}),'incorrect team population')
        g.toggle(False);g.pump(5);require(len(g.live_actors())==40,'actor exited before the pause test')
        g.toggle(True);g.pump(.3);before=g.gameplay();g.speed(1);g.pump(4)
        require(g.gameplay()==before,'game advanced while paused');require(len(g.live_actors())==40,'paused actor timed out')
        g.speed(150);g.pump(.3);require(g.gameplay()==before,'changing t unpaused the game')
        g.toggle(False);g.pump(6);require(g.gameplay()>before,'no progress after resume')
        g.speed(25);g.pump(3);g.speed(100);g.pump(args.multi_seconds)
        require(all(g.moves[t]>=5 for t in teams),f'not all teams moved: {dict(g.moves)}')
        require(max(g.levels.values(),default=1)>=2,'no observed level progress')
        require(len(g.live_actors())>=20,'fewer than half the actors survived the bounded run')
        g.check_logs();summary={'initial_actors':40,'surviving_actors':len(g.live_actors()),'moves':dict(g.moves),'max_level':max(g.levels.values()),'observer_events':len(g.events)}
        g.shutdown();return summary
    finally:g.cleanup()

def reproduction(args):
    overrides={'DENSITY_NOURRITURE':'20','DENSITY_LINEMATE':'2','DENSITY_DERAUMERE':'2','DENSITY_SIBUR':'2','DENSITY_MENDIANE':'2','DENSITY_PHIRAS':'2','DENSITY_THYSTAME':'1','SPAWN_MORE_RESOURCES':'y'}
    g=Game(args,'reproduction',['T'],1,diagnostic=overrides)
    try:
        g.start();parent=g.actor('T',fork=True);g.wait(lambda:len(g.players)==1,5,'parent login');g.toggle(False)
        g.wait(lambda:g.count('enw ')>=1,args.reproduction_timeout,'AI-initiated fork')
        egg=next(e['line'].split()[1] for e in g.events if e['line'].startswith('enw '))
        require(g.count('eht '+egg)==0,'egg hatched before controlled pause')
        g.toggle(True);g.speed(1);g.pump(4)
        require(g.count('eht '+egg)==0 and parent.poll() is None,'hatch or parent failure during pause')
        g.speed(200);g.toggle(False)
        g.wait(lambda:g.count('ebo '+egg)>=1 and len(g.players)>=2,15,'real child exec and egg claim')
        require(g.count('ebo '+egg)==1,'duplicate claim of the same egg')
        group=members({parent.pid});require(len(group)>=2,'observer saw a claim but no live native child process')
        require(any(e['line'].startswith('eht '+egg) for e in g.events),'claim appeared without hatch')
        order=[next(i for i,e in enumerate(g.events) if e['line'].startswith(prefix+egg)) for prefix in ('enw ','eht ','ebo ')]
        require(order==sorted(order),'fork/hatch/claim order violated')
        g.pump(1);require(g.count('ebo '+egg)==1,'repeated claim after child joined');g.check_logs()
        summary={'egg':egg,'players':len(g.players),'native_processes':group,'diagnostic_resources':True,'easy_ascension':False}
        g.shutdown();return summary
    finally:g.cleanup()

def victory(args):
    g=Game(args,'victory',['V'],1,diagnostic={'DENSITY_NOURRITURE':'20','DENSITY_LINEMATE':'10'},easy=True)
    try:
        g.start();g.actor('V');g.wait(lambda:len(g.players)==1,5,'victory AI login');g.toggle(False)
        g.wait(lambda:g.count('seg V')>0,args.victory_timeout,'diagnostic real-AI victory',server_alive=False)
        require(max(g.levels.values())==8,'victory without observed level 8')
        g.wait(lambda:g.server.poll() is not None,5,'victory server exit',server_alive=False)
        g.shutdown();return {'winner':'V','level':8,'easy_ascension':True,'meaning':'diagnostic lifecycle only, not normal six-player victory proof'}
    finally:g.cleanup()

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--server',type=Path,default=ROOT/'bin/server');p.add_argument('--client',type=Path,default=ROOT/'bin/client')
    p.add_argument('--output',type=Path,default=ROOT/'logs'/time.strftime('native-acceptance-%Y%m%d-%H%M%S'))
    p.add_argument('--scenario',choices=['all','multi','reproduction','victory'],default='all');p.add_argument('--seed',type=int,default=42)
    p.add_argument('--multi-seconds',type=float,default=15,help='additional standard play after fixed clock-transition stages')
    p.add_argument('--reproduction-timeout',type=float,default=90);p.add_argument('--victory-timeout',type=float,default=45)
    a=p.parse_args();require(0<=a.multi_seconds<=300 and 2<=a.reproduction_timeout<=180 and 2<=a.victory_timeout<=120,'duration arguments outside safe bounds');require(sys.platform.startswith('linux') and Path('/proc').is_dir(),'Linux/WSL with /proc is required')
    for n in ('server','client'):
        path=getattr(a,n).resolve();require(path.is_file() and os.access(path,os.X_OK),f'build native first: {path}');setattr(a,n,path)
    a.output=a.output.resolve();a.output.mkdir(parents=True,exist_ok=False)
    (a.output/'manifest.json').write_text(json.dumps({'server':str(a.server),'client':str(a.client),'server_sha256':hashlib.sha256(a.server.read_bytes()).hexdigest(),'client_sha256':hashlib.sha256(a.client.read_bytes()).hexdigest(),'seed':a.seed},indent=2))
    summary={};status=0
    try:
        for name,fn in [('multi',multi),('reproduction',reproduction),('victory',victory)]:
            if a.scenario not in ('all',name):continue
            print('RUN '+name,flush=True);summary[name]={'status':'RUNNING'}
            summary[name]={'status':'PASS','details':fn(a)};print('PASS '+name+': '+json.dumps(summary[name]['details']),flush=True)
    except BaseException as error:
        status=1;summary[name]={'status':'FAIL','error':str(error)};print('FAIL '+name+': '+str(error),file=sys.stderr,flush=True)
    finally:
        (a.output/'summary.json').write_text(json.dumps(summary,indent=2));print('Reports: '+str(a.output),flush=True)
    return status
if __name__=='__main__':sys.exit(main())
