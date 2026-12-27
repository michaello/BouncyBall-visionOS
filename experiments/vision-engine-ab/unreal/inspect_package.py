"""Inspect an unsigned visionOS archive and its companion cook metadata on the build host."""
from pathlib import Path
import json, hashlib, subprocess, sys, os, plistlib
base=Path(__file__).resolve().parent
out=Path(sys.argv[1]).resolve()
app=out/'unreal/device/VisionOS/RallyAB.app'
metadata=base/'Saved/Cooked/VisionOS/RallyAB/Metadata/ReferencedSet.txt'
def check(value,reason):
    if not value:raise ValueError(reason)
def call(*args):
    return subprocess.check_output(args,text=True,stderr=subprocess.STDOUT)
binary=app/'RallyAB'
check(call('lipo','-archs',binary).strip()=='arm64','expected arm64 only')
target=call('xcrun','vtool','-show-build',binary)
check('platform VISIONOS' in target and 'sdk 27.' in target,'unexpected SDK or platform')
info=plistlib.loads((app/'Info.plist').read_bytes())
check(info['CFBundleIdentifier']=='com.test.RallyABUnreal','bundle ID')
check(info['NSHandsTrackingUsageDescription'] and info['UIApplicationSceneManifest'],'permissions')
companion=metadata.read_text().lower().splitlines()
needed=['/engine/maps/entry','/engine/enginematerials/emissivetexturedmaterial','/engine/enginematerials/emissivemeshmaterial','/engine/basicshapes/basicshapematerial','/engine/basicshapes/sphere','/engine/basicshapes/cube']
for m in needed:check(m in companion,'missing cooked asset '+m)
pak=app/'cookeddata/rallyab/content/paks/rallyab-visionos.pak'
engine=Path(os.environ.get('UE_ROOT',Path.cwd().parent/'install/UE_5.9'))
index=call(engine/'Engine/Binaries/Mac/UnrealPak',pak,'-List')
manifest=json.loads((out/'unreal/recipe.json').read_text())
inputs=['AuthoredPaddle.bin','FoldingTable.bin','rally.jsonl','recipe.json','rain.pcm']
if manifest.get('baked'):
    check(len(manifest['layers'])==3,'missing layer')
    inputs.extend(layer[k] for layer in manifest['layers'] for k in ('mesh','atlas'))
else:
    inputs.append('wet.png')
for filename in inputs:
    check('/Content/Evidence/'+filename+'"' in index,'missing staged file '+filename)
for ext in ['.pak','.ucas','.utoc']:
    check(pak.with_suffix(ext).stat().st_size>0,ext)
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
files=[p for p in app.rglob('*') if p.is_file()]
record=dict(bundle=info['CFBundleIdentifier'],architecture='arm64',build=target,bytes=sum(p.stat().st_size for p in files),
            signed=subprocess.run(['codesign','--verify',app],capture_output=True).returncode==0,
            hashes={str(p.relative_to(app)):sha(p) for p in files},materials=needed,inputs=inputs)
(out/'unreal/archive.json').write_text(json.dumps(record,indent=2))
print(record['bundle'],'arm64 visionOS',record['bytes'],'bytes, signed',record['signed'],len(files),'files,',len(inputs),'staged inputs,',len(needed),'required assets')
