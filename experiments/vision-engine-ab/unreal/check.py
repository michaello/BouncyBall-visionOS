"""Exercise the same portable C++ code called by ARallyPawn."""
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent

def portable(root):
    descriptor = json.loads((HERE/'RallyAB.uproject').read_text())
    assert descriptor['Modules'][0]['Name']=='RallyAB'
    assert {p['Name'] for p in descriptor['Plugins']} >= {'OpenXR','OpenXRVisionOS'}
    pawn=(HERE/'Source/RallyAB/RallyPawn.cpp').read_text()
    for method in ['Game.tick(', 'rally::input(', 'rally::playback(']:
        assert method in pawn
    exe=root/'unreal'/'portable'
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror','-I'+str(HERE/'Source/RallyAB'),
                    str(HERE/'Tests/Portable.cpp'),'-o',str(exe)],check=True)
    lines=[]
    for i,line in enumerate((root/'rally.jsonl').read_text().splitlines()):
        r=json.loads(line)
        assert r['tick']==i and abs(r['t']-i/120)<1e-5
        lines.append(' '.join(map(str,[i,*r['ball'],*r['paddle'],*r['rotation'],len(r['events'])])))
    assert len(lines)==7200
    subprocess.run([str(exe)],input='\n'.join(lines),text=True,check=True)

if __name__=='__main__':
    cmd, folder=sys.argv[1:]
    root=Path(folder).resolve()
    (root/'unreal').mkdir(exist_ok=True)
    if cmd=='test':
        portable(root)
    elif cmd=='stage':
        from export_court import stage
        from recipe import verify
        verify(root)
        stage(root)
    elif cmd=='verify-import':
        from recipe import verify
        verify(root)
    else:
        raise SystemExit('expected test, stage or verify-import')
