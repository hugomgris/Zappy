#!/usr/bin/env python3
"""Harness mechanics only. Python sleepers here are not AI acceptance proof."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
from native_acceptance import Game,members

@unittest.skipUnless(sys.platform.startswith('linux') and Path('/proc').is_dir(),'Linux/WSL only')
class HarnessTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        self.args=argparse.Namespace(output=self.root,client=Path(sys.executable),server=Path(sys.executable),seed=42)
        self.game=None
    def tearDown(self):
        if self.game:self.game.cleanup()
        self.temp.cleanup()
    def game_fixture(self):
        self.game=Game(self.args,'fixture',['T'],1);return self.game
    def test_cleanup_owns_only_its_groups_including_children(self):
        g=self.game_fixture()
        sentinel=subprocess.Popen([sys.executable,'-c','import time; time.sleep(30)'],start_new_session=True)
        try:
            owned=g.launch([sys.executable,'-c',"import subprocess,sys,time;subprocess.Popen([sys.executable,'-c','import time;time.sleep(30)']);time.sleep(30)"],'owned')
            end=time.monotonic()+3
            while len(members({owned.pid}))<2 and time.monotonic()<end:time.sleep(.03)
            self.assertEqual(2,len(members({owned.pid})))
            g.cleanup();self.game=None
            self.assertEqual([],members({owned.pid}));self.assertIsNone(sentinel.poll())
        finally:sentinel.terminate();sentinel.wait(timeout=3)
    def test_standard_fixture_removes_inherited_diagnostic_modes(self):
        with patch.dict(os.environ,{'ZAPPY_EASY_ASCENSION':'1','ZAPPY_TIME_UNIT':'1'}):g=self.game_fixture()
        self.assertNotIn('ZAPPY_EASY_ASCENSION',g.env);self.assertNotIn('ZAPPY_TIME_UNIT',g.env)
    def test_existing_report_is_not_overwritten(self):
        g=self.game_fixture();sentinel=g.directory/'keep.txt';sentinel.write_text('keep')
        with self.assertRaises(FileExistsError):Game(self.args,'fixture',['T'],1)
        self.assertEqual('keep',sentinel.read_text())
    def test_graphic_observation_tracks_players_levels_and_teams(self):
        g=self.game_fixture();g.line('pnw #8 2 3 1 2 T');g.line('ppo #8 3 3 1');g.line('plv #8 3')
        self.assertEqual({'#8':'T'},g.players);self.assertEqual(3,g.levels['#8']);self.assertEqual(1,g.moves['T'])
    def test_paused_actor_is_not_treated_as_a_negative_exit_code(self):
        g=self.game_fixture();proc=g.launch([sys.executable,'-c','import time;time.sleep(30)'],'ai-test')
        self.assertIsNone(proc.poll());g.check_logs()
    def test_unbounded_duration_is_rejected_before_creating_reports(self):
        script=Path(__file__).with_name('native_acceptance.py');out=self.root/'must-not-exist'
        result=subprocess.run([sys.executable,str(script),'--multi-seconds','nan','--output',str(out)],capture_output=True,text=True,timeout=3)
        self.assertNotEqual(0,result.returncode);self.assertFalse(out.exists())
if __name__=='__main__':unittest.main(verbosity=2)
