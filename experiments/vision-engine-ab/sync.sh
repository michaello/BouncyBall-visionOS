#!/bin/bash
set -euo pipefail
: "${RUN:?}"
out=artifacts/engine-ab/$RUN
remote=Developer/test-projects/BouncyBall-AB/$RUN/source
git ls-files --cached --others --exclude-standard -- BouncyBall BouncyBall-Watch BouncyBall-iOS BouncyBall-iPad BouncyBallVisionTests BouncyBall.xcodeproj Packages experiments/vision-engine-ab | grep -Ev '(^|/)(\.build|xcuserdata|\.swiftpm|__pycache__|Intermediate|Binaries|Saved)/' > "$out/inputs"
echo "$out/rally.jsonl" >> "$out/inputs"
while IFS= read -r f; do test -f "$f" || echo "Missing $f"; done < "$out/inputs"
python3 - "$out" <<'PY'
from pathlib import Path
import hashlib,sys
p=Path(sys.argv[1])
(p/'inputs.sha256').write_text(''.join(hashlib.sha256(Path(f).read_bytes()).hexdigest()+'  '+f+'\n' for f in (p/'inputs').read_text().splitlines()))
PY
echo "$out/inputs.sha256" >> "$out/inputs"
rsync -acz --files-from="$out/inputs" . "shrimpy:$remote/"
ssh shrimpy "cd $remote && shasum -a 256 -c $out/inputs.sha256 >$out/sync.log && wc -l $out/sync.log"
ssh shrimpy "cat $remote/$out/rally.jsonl" | cmp - "$out/rally.jsonl"
echo 'rally round trip identical'
