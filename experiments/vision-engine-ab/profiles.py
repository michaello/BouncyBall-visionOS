"""Check bundle coverage without displaying profile contents or device IDs."""
import datetime,fnmatch,plistlib,subprocess
from pathlib import Path
team='AS5AAW6A59'
ids=['com.test.BouncyBall.AB','com.test.RallyABUnreal']
covered=set()
for folder in ['Library/Developer/Xcode/UserData/Provisioning Profiles','Library/MobileDevice/Provisioning Profiles']:
    for p in (Path.home()/folder).glob('*.mobileprovision'):
        b=p.read_bytes()
        i=b.find(b'<?xml')
        if i<0:continue
        try:d=plistlib.loads(b[i:b.index(b'</plist>',i)+8])
        except (ValueError,plistlib.InvalidFileException):continue
        ent=d.get('Entitlements',{})
        if team not in d.get('TeamIdentifier',[]) or d['ExpirationDate']<datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None) or not ent.get('get-task-allow'):continue
        for bundle in ids:
            if fnmatch.fnmatchcase(team+'.'+bundle,ent.get('application-identifier','')):
                print(bundle,d['Platform'],d['ExpirationDate'].date())
                covered.add(bundle)
print('Missing existing profile:', sorted(set(ids)-covered))
if len(covered)!=len(ids):raise SystemExit(1)
