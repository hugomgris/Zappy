#!/usr/bin/env python3
"""Incremental Godot export. No downloads, fallback launcher, or renderer changes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


def export(args):
    project=Path(args.project).resolve();output=Path(args.output).resolve()
    if not (project/'project.godot').is_file():raise RuntimeError(f"Godot project not found: {project}")
    if not (project/'export_presets.cfg').is_file():raise RuntimeError("Godot export_presets.cfg is missing; create and review a real export preset first.")
    engine=shutil.which(args.godot)
    if not engine:raise RuntimeError(f"Godot executable not found: {args.godot}. Install the matching editor and export templates, or set GODOT.")
    version=subprocess.check_output([engine,'--version'],text=True).strip()
    actual=re.match(r'(\d+)\.(\d+)',version)
    required=re.search(r'config/features=.*?"(\d+)\.(\d+)"',(project/'project.godot').read_text())
    if not actual or (required and (int(actual[1])!=int(required[1]) or int(actual[2])<int(required[2]))):
        raise RuntimeError(f"Godot {version} does not match the project engine requirement")
    digest=hashlib.sha256()
    digest.update(Path(__file__).read_bytes())
    digest.update((str(Path(engine).resolve())+'\n'+version+'\n'+args.preset).encode())
    for path in sorted(project.rglob('*')):
        relative=path.relative_to(project)
        if any(p in {'.godot','.git','.import','exports','__pycache__'} for p in relative.parts):continue
        if path.is_file():
            digest.update(str(relative).encode()+b'\0');digest.update(path.read_bytes())
    stamp=output.parent/'.gfx-inputs';identity=digest.hexdigest()
    # Missing or modified published artifacts invalidate the cache, including PCK.
    try:
        cached=json.loads(stamp.read_text())
        outputs=cached.get('outputs',{})
        allowed={output.name,output.with_suffix('.pck').name}
        if cached.get('inputs')==identity and output.name in outputs and set(outputs)<=allowed and all(
            (output.parent/name).is_file() and hashlib.sha256((output.parent/name).read_bytes()).hexdigest()==value
            for name,value in outputs.items()):
            print('gfx is up to date');return
    except (OSError,ValueError,TypeError,AttributeError):pass
    output.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.gfx-build-',dir=output.parent) as temp:
        artifact=Path(temp)/output.name
        subprocess.run([engine,'--headless','--path',str(project),'--export-release',args.preset,str(artifact)],check=True)
        if not artifact.is_file() or not artifact.stat().st_size:raise RuntimeError('Godot exited without producing a nonempty gfx executable')
        # Publish only after successful export. Keep an optional separate PCK too.
        sidecar=artifact.with_suffix('.pck')
        if sidecar.exists():os.replace(sidecar,output.with_suffix('.pck'))
        elif output.with_suffix('.pck').exists():output.with_suffix('.pck').unlink()
        artifact.chmod(artifact.stat().st_mode|0o111)
        os.replace(artifact,output)
    outputs={output.name:hashlib.sha256(output.read_bytes()).hexdigest()}
    if output.with_suffix('.pck').is_file():outputs[output.with_suffix('.pck').name]=hashlib.sha256(output.with_suffix('.pck').read_bytes()).hexdigest()
    temporary=stamp.with_suffix('.tmp');temporary.write_text(json.dumps({'inputs':identity,'outputs':outputs}));os.replace(temporary,stamp)
    print(f'Exported {output}')

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--godot',default='godot');parser.add_argument('--project',required=True);parser.add_argument('--preset',default='Linux');parser.add_argument('--output',required=True)
    try:export(parser.parse_args())
    except (OSError,RuntimeError,subprocess.CalledProcessError) as error:
        print(f'GUI export failed: {error}',file=sys.stderr);sys.exit(1)
