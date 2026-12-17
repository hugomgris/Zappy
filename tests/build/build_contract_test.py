#!/usr/bin/env python3
"""Root build/publication contracts using tiny component and Godot test doubles.
These are NOT real GUI export/runtime tests. Native production builds are separate.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
ROOT=Path(__file__).resolve().parents[2]

class BuildContract(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        shutil.copy2(ROOT/'Makefile',self.root/'Makefile')
        (self.root/'tools').mkdir();shutil.copy2(ROOT/'tools/export_gui.py',self.root/'tools/export_gui.py')
        for folder,binary in [('server','zappy'),('client','client')]:
            d=self.root/folder;d.mkdir();(d/'input').write_text(folder+' executable\n');(d/'libs').mkdir();(d/'libs/keep').write_text('dependency')
            (d/'Makefile').write_text(f'''all: {binary}
{binary}: input
\tcp input {binary}
\tchmod +x {binary}
clean:
\trm -f scratch.o
fclean: clean
\trm -f {binary}
.PHONY: all clean fclean
''')
        project=self.root/'gui/zappy';project.mkdir(parents=True)
        (project/'project.godot').write_text('config_version=5\nconfig/features=PackedStringArray("4.7")\n')
        shutil.copy2(ROOT/'gui/zappy/export_presets.cfg',project/'export_presets.cfg')
        self.engine=self.root/'fake-godot'
        self.engine.write_text('''#!/usr/bin/env python3
import pathlib,sys
root=pathlib.Path(__file__).parent
if '--version' in sys.argv:print('4.7.stable.test-double');sys.exit(0)
if (root/'fail-export').exists():sys.exit(3)
with (root/'exports').open('a') as f:f.write('export\\n')
pathlib.Path(sys.argv[-1]).write_text('test executable, not a real Godot binary')
if (root/'sidecar').exists():pathlib.Path(sys.argv[-1]).with_suffix('.pck').write_text('test pack')
''');self.engine.chmod(0o755)
    def tearDown(self):self.temp.cleanup()
    def make(self,*args,ok=True):
        p=subprocess.run(['make',*args],cwd=self.root,capture_output=True,text=True)
        if ok:self.assertEqual(p.returncode,0,p.stdout+p.stderr)
        else:self.assertNotEqual(p.returncode,0,p.stdout+p.stderr)
        return p
    def gfx(self,ok=True):return self.make('gfx','GODOT='+str(self.engine),ok=ok)
    def exports(self):
        p=self.root/'exports';return len(p.read_text().splitlines()) if p.exists() else 0
    def test_01_native_publication(self):
        self.make('-j2','native');self.assertEqual((self.root/'bin/server').read_bytes(),(self.root/'server/zappy').read_bytes());self.assertTrue((self.root/'bin/client').is_file())
    def test_02_native_noop_preserves_timestamps(self):
        self.make('native');before={p:p.stat().st_mtime_ns for p in (self.root/'bin').iterdir()};self.make('native')
        self.assertTrue(all(p.stat().st_mtime_ns==t for p,t in before.items()))
    def test_03_component_failure_propagates(self):
        (self.root/'client/Makefile').write_text('all:\n\t@false\n');self.make('native',ok=False)
    def test_04_clean_preserves_published_outputs_and_dependencies(self):
        self.make('native');self.make('clean');self.assertTrue((self.root/'bin/server').is_file());self.assertTrue((self.root/'client/libs/keep').is_file())
    def test_05_fclean_preserves_unrelated_files_and_dependencies(self):
        self.make('native');(self.root/'bin/keep').write_text('user file');self.make('fclean')
        self.assertFalse((self.root/'bin/server').exists());self.assertTrue((self.root/'bin/keep').exists());self.assertTrue((self.root/'server/libs/keep').exists())
    def test_06_all_fails_if_godot_missing(self):
        self.make('all','GODOT=/not/a/godot',ok=False);self.assertFalse((self.root/'bin/gfx').exists())
    def test_07_export_cache_noop(self):
        self.gfx();self.gfx();self.assertEqual(self.exports(),1)
    def test_08_export_changes_when_json_changes(self):
        self.gfx();(self.root/'gui/zappy/data.json').write_text('{"changed":true}');self.gfx();self.assertEqual(self.exports(),2)
    def test_09_missing_sidecar_invalidates_cache(self):
        (self.root/'sidecar').touch();self.gfx();(self.root/'bin/gfx.pck').unlink();self.gfx();self.assertEqual(self.exports(),2)
    def test_10_export_failure_preserves_previous_artifact(self):
        self.gfx();old=(self.root/'bin/gfx').read_bytes();(self.root/'fail-export').touch();(self.root/'gui/zappy/new.txt').write_text('changed');self.gfx(ok=False)
        self.assertEqual((self.root/'bin/gfx').read_bytes(),old)
    def test_11_missing_preset_is_an_error(self):
        (self.root/'gui/zappy/export_presets.cfg').unlink();self.gfx(ok=False)
    def test_12_parallel_re_is_sequenced(self):
        self.make('native');self.make('-j4','re','GODOT='+str(self.engine));self.assertTrue((self.root/'bin/server').is_file());self.assertTrue((self.root/'bin/client').is_file());self.assertTrue((self.root/'bin/gfx').is_file())
    def test_13_modified_output_invalidates_cache(self):
        self.gfx();(self.root/'bin/gfx').write_text('damaged');self.gfx();self.assertEqual(self.exports(),2)
    def test_14_partial_gtest_directory_is_preserved_without_network(self):
        d=self.root/'gtest';d.mkdir();(d/'keep').write_text('local work')
        p=subprocess.run(['make','check_gtest','GTEST_DIR='+str(d)],cwd=ROOT/'client',capture_output=True,text=True)
        self.assertNotEqual(p.returncode,0);self.assertIn('deps-gtest',p.stdout+p.stderr);self.assertEqual((d/'keep').read_text(),'local work')
    def test_15_component_cleanup_retains_real_dependency_directories(self):
        for folder,dependency in [('client','libs'),('server','third_party/openssl_install')]:
            d=self.root/('cleanup-'+folder);d.mkdir();shutil.copy2(ROOT/folder/'Makefile',d/'Makefile');sentinel=d/dependency/'keep';sentinel.parent.mkdir(parents=True);sentinel.write_text('prepared dependency')
            p=subprocess.run(['make','fclean'],cwd=d,capture_output=True,text=True);self.assertEqual(p.returncode,0,p.stdout+p.stderr);self.assertTrue(sentinel.is_file())

if __name__=='__main__':unittest.main(verbosity=2)
