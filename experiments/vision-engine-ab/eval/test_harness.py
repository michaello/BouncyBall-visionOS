"""Replay mutations of the last real GPU run without a second build."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

from PIL import Image

from score import assess_region, evaluate, inspect_mesh, physics

source = Path(sys.argv.pop(1)).resolve()


class Checks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for p in source.iterdir():
            if p.name != 'bin':
                (self.root/p.name).symlink_to(p)
        self.plan = json.loads((source/'cases.json').read_text())

    def replace(self, path, data):
        item = self.root/path
        item.unlink()
        item.write_bytes(data)

    def test_replay(self):
        self.assertEqual(evaluate(self.root),json.loads((source/'score.json').read_text()))

    def test_missing_tick(self):
        trace = (source/'visibility.csv').read_bytes().splitlines(keepends=True)
        self.replace('visibility.csv', b''.join(trace[:-1]))
        with self.assertRaisesRegex(ValueError,'measurements'):
            evaluate(self.root)

    def test_changed_trajectory(self):
        rows = list(map(json.loads,(source/'rally.jsonl').read_text().splitlines()))
        rows[600]['ball'][0] += .01
        with self.assertRaisesRegex(ValueError,'trajectory'):
            physics(rows,self.plan)

    def test_missing_asset(self):
        path = self.root/'broken.bin'
        path.write_bytes((source/'assets/city0.bin').read_bytes()[:-4])
        with self.assertRaisesRegex(ValueError,'mesh size'):
            inspect_mesh(path,4096)

    def test_empty_or_blown_out_shop(self):
        rule = self.plan['regions'][0]
        for gray in (0,55,255):
            self.assertEqual(assess_region(Image.new('L',(1920,1080),gray),rule)['quality'],0)

    def test_hidden_five_second_ball(self):
        rows = (source/'visibility.csv').read_text().splitlines()
        for i,line in enumerate(rows):
            if line.startswith('player,600,'):
                parts=line.split(',')
                parts[5]='0'
                rows[i]=','.join(parts)
        self.replace('visibility.csv', ('\n'.join(rows)+'\n').encode())
        score = evaluate(self.root)
        self.assertFalse(score['pass'])
        self.assertEqual(score['scores']['player at five seconds'][0],0)


if __name__ == '__main__':
    unittest.main()
