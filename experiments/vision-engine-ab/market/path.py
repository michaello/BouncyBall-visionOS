"""Bake diffuse illumination against the same table triangles used in the game."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

from PIL import Image, ImageChops, ImageFilter, ImageStat

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / 'unreal'))
from export_court import export


def bake(dest):
    dest.mkdir(parents=True, exist_ok=True)
    export('FoldingTable', dest)
    exe = dest / 'path'
    subprocess.run(['xcrun', 'clang++', '-std=c++17', '-O3', '-Wall', '-Wextra',
                    '-Werror', here/'path.cpp', '-o', exe], check=True)
    stats = json.loads(subprocess.check_output([exe], cwd=dest))
    assert all(v > 0 for v in stats['mean_linear_luma_by_bounce'])
    images = []
    for name in ['direct', 'path']:
        pixels = (dest/f'{name}.rgb').read_bytes()
        assert len(pixels) == 1024*512*3
        # Blur only across two pixels (2.3 cm) to suppress Monte Carlo speckle.
        im = Image.frombytes('RGB', (1024, 512), pixels).filter(ImageFilter.GaussianBlur(1.15))
        im.save(dest/f'{name}.png')
        images.append(im)
        luma = im.convert('L')
        def average(box):
            return round(ImageStat.Stat(luma.crop(box)).mean[0]/255, 4)
        stats[name] = {
            'srgb_mean': average((0, 0, 1024, 512)),
            'under_table': average((416, 208, 608, 304)),
            'open_road': average((695, 130, 966, 382)),
            'sha256': hashlib.sha256((dest/f'{name}.png').read_bytes()).hexdigest(),
        }
        assert stats[name]['open_road'] > stats[name]['under_table']
    assert not ImageChops.subtract(*images).getbbox()
    assert ImageChops.difference(*images).getbbox()
    report = json.dumps(stats, indent=2)
    (dest/'stats.json').write_text(report+'\n')
    print(report)


if __name__ == '__main__':
    bake(Path(sys.argv[1]).resolve())
