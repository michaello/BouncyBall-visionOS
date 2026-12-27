"""Check existing visionOS profile coverage with optional AB_TEAM and AB_DEVICE_ID."""
import datetime
import fnmatch
import os
import plistlib
from pathlib import Path

team = os.environ.get('AB_TEAM') or 'AS5AAW6A59'
device = os.environ.get('AB_DEVICE_ID')
ids = ['com.test.BouncyBall.AB', 'com.test.RallyABUnreal']
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
covered = set()
for folder in ['Library/Developer/Xcode/UserData/Provisioning Profiles', 'Library/MobileDevice/Provisioning Profiles']:
    for path in (Path.home() / folder).glob('*.mobileprovision'):
        try:
            data = path.read_bytes()
            start = data.index(b'<?xml')
            profile = plistlib.loads(data[start:data.index(b'</plist>', start) + 8])
        except (OSError, ValueError, plistlib.InvalidFileException):
            continue
        entitlements = profile.get('Entitlements', {})
        if team not in profile.get('TeamIdentifier', []) or not entitlements.get('get-task-allow'):
            continue
        if not {'visionOS', 'xrOS'}.intersection(profile.get('Platform', [])):
            continue
        if profile.get('ExpirationDate', datetime.datetime.min) <= now:
            continue
        if device and device not in profile.get('ProvisionedDevices', []):
            continue
        pattern = entitlements.get('application-identifier', '')
        for bundle in ids:
            if fnmatch.fnmatchcase(team + '.' + bundle, pattern):
                print(bundle, profile['Platform'], profile['ExpirationDate'].date())
                covered.add(bundle)
print('Missing existing profile:', sorted(set(ids) - covered))
if len(covered) != len(ids):
    raise SystemExit(1)
