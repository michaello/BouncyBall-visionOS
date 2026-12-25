"""Headless, run-local Blender toolchain. Never register or launch a GUI app."""
from pathlib import Path
import hashlib
import subprocess
import tempfile

VERSION = '5.2.0'
SHA = 'ed4d8390166dec5ea0a2813a03db6221f206ce016442be7f59f41d760972568a'


def tool(work):
    work.mkdir(parents=True,exist_ok=True)
    app = work/'Blender.app'
    exe = app/'Contents/MacOS/Blender'
    if not exe.exists():
        dmg = work/f'blender-{VERSION}-macos-arm64.dmg'
        if not dmg.exists():
            url = 'https://download.blender.org/release/Blender5.2/'+dmg.name
            subprocess.run(['curl','-fsSL','--retry','2',url,'-o',str(dmg)],check=True)
        if hashlib.sha256(dmg.read_bytes()).hexdigest()!=SHA:
            raise ValueError('unexpected Blender disk image')
        with tempfile.TemporaryDirectory(dir=work) as mount:
            subprocess.run(['hdiutil','attach','-readonly','-nobrowse','-noautoopen','-mountpoint',mount,str(dmg)],check=True)
            try:
                subprocess.run(['ditto',mount+'/Blender.app',str(app)],check=True)
            finally:
                subprocess.run(['hdiutil','detach',mount],check=True)
    subprocess.run(['codesign','--verify','--deep',str(app)],check=True)
    version = subprocess.check_output([str(exe),'--background','--version']).decode()
    if not version.startswith('Blender '+VERSION):
        raise ValueError(version)
    return str(exe)
