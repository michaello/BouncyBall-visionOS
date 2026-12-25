#!/bin/zsh
set -u

REPO="/Users/mike/Developer/test-projects/BouncyBall"
PROJECT="$REPO/BouncyBall.xcodeproj"
SCHEME="BouncyBall"
BUNDLE_ID="com.test.BouncyBall"
ARTIFACT_ROOT="$REPO/artifacts/vision-validation"
SIMULATOR_NAME="Apple Vision Pro"
OS_VERSION=""
REPEAT_COUNT=1
DURATION=8
RUN_MODE="simulator"
XCODE_CHOICE="auto"
PRIMARY_XCODE_APP=""
BASELINE="$REPO/scripts/vision_validation_baseline.json"
UPDATE_BASELINE=0
PROOF_DETAIL="normal"
DEVICE_ID=""
RUN_TIMESTAMP="$(/bin/date +"%Y-%m-%d-%H-%M-%S")"

usage() {
  /bin/cat <<EOF
Usage: $0 [options]

Options:
  --repeat N                 Run N complete attempts and aggregate results.
  --out DIR                  Artifact root. Default: $ARTIFACT_ROOT
  --simulator-name NAME      Simulator name. Default: $SIMULATOR_NAME
  --os VERSION               Simulator OS version, for example 27.0.
  --duration SECONDS         Seconds to let the validation scenario run. Default: $DURATION
  --xcode APP_PATH           Xcode app path for the primary run.
  --xcode-choice auto|stable|beta
  --run-mode simulator|device
  --device ID                Physical device identifier/name override for --run-mode device.
  --baseline PATH            Baseline threshold JSON. Default: $BASELINE
  --update-baseline          Update baseline after this run.
  --proof-detail normal|strict
  --help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repeat) REPEAT_COUNT="$2"; shift 2 ;;
    --out) ARTIFACT_ROOT="$2"; shift 2 ;;
    --simulator-name) SIMULATOR_NAME="$2"; shift 2 ;;
    --os) OS_VERSION="$2"; shift 2 ;;
    --duration) DURATION="$2"; shift 2 ;;
    --xcode) PRIMARY_XCODE_APP="$2"; XCODE_CHOICE="custom"; shift 2 ;;
    --xcode-choice) XCODE_CHOICE="$2"; shift 2 ;;
    --run-mode) RUN_MODE="$2"; shift 2 ;;
    --device) DEVICE_ID="$2"; shift 2 ;;
    --baseline) BASELINE="$2"; shift 2 ;;
    --update-baseline) UPDATE_BASELINE=1; shift ;;
    --proof-detail) PROOF_DETAIL="$2"; shift 2 ;;
    --help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if ! [[ "$REPEAT_COUNT" =~ '^[0-9]+$' ]] || [[ "$REPEAT_COUNT" -lt 1 ]]; then
  echo "--repeat must be a positive integer" >&2
  exit 2
fi
if [[ "$RUN_MODE" != "simulator" && "$RUN_MODE" != "device" ]]; then
  echo "--run-mode must be simulator or device" >&2
  exit 2
fi
if [[ "$PROOF_DETAIL" != "normal" && "$PROOF_DETAIL" != "strict" ]]; then
  echo "--proof-detail must be normal or strict" >&2
  exit 2
fi

timestamp() {
  /bin/date +"%Y-%m-%d-%H-%M-%S"
}

xcode_developer_dir() {
  echo "$1/Contents/Developer"
}

has_xcode_app() {
  [[ -d "$1/Contents/Developer" ]]
}

run_with_xcode() {
  local xcode_app="$1"
  shift
  DEVELOPER_DIR="$(xcode_developer_dir "$xcode_app")" "$@"
}

has_vision_runtime() {
  local xcode_app="$1"
  local version="$2"
  has_xcode_app "$xcode_app" || return 1
  if [[ -n "$version" ]]; then
    run_with_xcode "$xcode_app" /usr/bin/xcrun simctl list devices available 2>/dev/null | /usr/bin/grep -q -- "visionOS $version"
  else
    run_with_xcode "$xcode_app" /usr/bin/xcrun simctl list devices available 2>/dev/null | /usr/bin/grep -q -- "$SIMULATOR_NAME"
  fi
}

choose_primary_xcode() {
  if [[ "$XCODE_CHOICE" == "custom" ]]; then
    echo "$PRIMARY_XCODE_APP"
    return
  fi
  if [[ "$XCODE_CHOICE" == "beta" ]]; then
    [[ -z "$OS_VERSION" ]] && OS_VERSION="27.0"
    echo "/Applications/Xcode-beta.app"
    return
  fi
  if [[ "$XCODE_CHOICE" == "stable" ]]; then
    echo "/Applications/Xcode.app"
    return
  fi
  if has_vision_runtime "/Applications/Xcode-beta.app" "27.0"; then
    [[ -z "$OS_VERSION" ]] && OS_VERSION="27.0"
    echo "/Applications/Xcode-beta.app"
    return
  fi
  echo "/Applications/Xcode.app"
}

select_simulator() {
  local xcode_app="$1"
  local sim_json="$2"
  local selection_json="$3"
  run_with_xcode "$xcode_app" /usr/bin/xcrun simctl list devices -j > "$sim_json"
  /usr/bin/python3 - "$sim_json" "$SIMULATOR_NAME" "$OS_VERSION" "$selection_json" <<'PY'
import json
import re
import sys

path, wanted_name, wanted_os, selection_path = sys.argv[1:5]
data = json.load(open(path, encoding="utf-8"))
candidates = []
for runtime, devices in data.get("devices", {}).items():
    version_match = re.search(r"(\d+(?:-\d+)*)$", runtime)
    version = version_match.group(1).replace("-", ".") if version_match else ""
    if wanted_os and version != wanted_os:
        continue
    for device in devices:
        if not device.get("isAvailable", True):
            continue
        name = device.get("name", "")
        if wanted_name not in name:
            continue
        candidates.append({
            "simulatorUdid": device.get("udid"),
            "simulatorName": name,
            "simulatorRuntime": runtime,
            "simulatorOS": version,
        })
if not candidates:
    raise SystemExit(f"No available simulator matching name={wanted_name!r} os={wanted_os or 'any'}")
def version_key(item):
    return tuple(int(part) for part in item["simulatorOS"].split(".") if part.isdigit())
candidates.sort(key=version_key, reverse=True)
selected = candidates[0]
open(selection_path, "w", encoding="utf-8").write(json.dumps(selected, indent=2, sort_keys=True))
print(selected["simulatorUdid"])
PY
}

append_build_entry() {
  local matrix_file="$1"
  local role="$2"
  local xcode_app="$3"
  local destination="$4"
  local derived_data="$5"
  local log_path="$6"
  local available="$7"
  local exit_code="$8"
  local command="$9"
  /usr/bin/python3 - "$matrix_file" "$role" "$xcode_app" "$destination" "$derived_data" "$log_path" "$available" "$exit_code" "$command" <<'PY'
import json
import sys
from pathlib import Path

path, role, xcode_app, destination, derived_data, log_path, available, exit_code, command = sys.argv[1:10]
entry = {
    "role": role,
    "xcodeApp": xcode_app,
    "developerDir": f"{xcode_app}/Contents/Developer",
    "destination": destination,
    "derivedDataPath": derived_data,
    "logPath": log_path,
    "available": available == "1",
    "exitCode": int(exit_code),
    "command": command,
}
with Path(path).open("a", encoding="utf-8") as handle:
    handle.write(json.dumps(entry, sort_keys=True) + "\n")
PY
}

build_gate() {
  local role="$1"
  local xcode_app="$2"
  local derived_data="$3"
  local log_path="$4"
  local destination="$5"
  local matrix_file="$6"
  local available="$7"
  local command="/usr/bin/xcodebuild -project $PROJECT -scheme $SCHEME -configuration Debug -destination $destination -derivedDataPath $derived_data build"
  if [[ "$available" != "1" ]]; then
    : > "$log_path"
    append_build_entry "$matrix_file" "$role" "$xcode_app" "$destination" "$derived_data" "$log_path" "0" "0" "$command"
    return 0
  fi
  {
    echo "xcode_app=$xcode_app"
    echo "developer_dir=$(xcode_developer_dir "$xcode_app")"
    echo "destination=$destination"
    echo "command=$command"
    run_with_xcode "$xcode_app" /usr/bin/xcodebuild \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration Debug \
      -destination "$destination" \
      -derivedDataPath "$derived_data" \
      build
  } 2>&1 | /usr/bin/tee "$log_path"
  local build_status=${pipestatus[1]}
  append_build_entry "$matrix_file" "$role" "$xcode_app" "$destination" "$derived_data" "$log_path" "1" "$build_status" "$command"
  return "$build_status"
}

build_device_gate() {
  local role="$1"
  local xcode_app="$2"
  local derived_data="$3"
  local log_path="$4"
  local destination="$5"
  local matrix_file="$6"
  local command="/usr/bin/xcodebuild -project $PROJECT -scheme $SCHEME -configuration Debug -destination $destination -derivedDataPath $derived_data -allowProvisioningUpdates build"
  {
    echo "xcode_app=$xcode_app"
    echo "developer_dir=$(xcode_developer_dir "$xcode_app")"
    echo "destination=$destination"
    echo "command=$command"
    run_with_xcode "$xcode_app" /usr/bin/xcodebuild \
      -project "$PROJECT" \
      -scheme "$SCHEME" \
      -configuration Debug \
      -destination "$destination" \
      -derivedDataPath "$derived_data" \
      -allowProvisioningUpdates \
      build
  } 2>&1 | /usr/bin/tee "$log_path"
  local build_status=${pipestatus[1]}
  append_build_entry "$matrix_file" "$role" "$xcode_app" "$destination" "$derived_data" "$log_path" "1" "$build_status" "$command"
  return "$build_status"
}

copy_latest_trace() {
  local xcode_app="$1"
  local udid="$2"
  local output="$3"
  local simctl_log="$4"
  local data_container
  data_container="$(run_with_xcode "$xcode_app" /usr/bin/xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data 2>>"$simctl_log")"
  local trace_source
  trace_source="$(/usr/bin/find "$data_container/Documents/VisionHandTraces" -type f -name '*.jsonl' -print0 2>/dev/null | /usr/bin/xargs -0 /bin/ls -t 2>/dev/null | /usr/bin/head -1)"
  if [[ -n "$trace_source" && -s "$trace_source" ]]; then
    /bin/cp "$trace_source" "$output"
  else
    : > "$output"
  fi
}

wait_for_trace_flush() {
  local xcode_app="$1"
  local udid="$2"
  local output="$3"
  local simctl_log="$4"
  local timeout_seconds=6
  local started="$(/bin/date +%s)"
  while true; do
    copy_latest_trace "$xcode_app" "$udid" "$output" "$simctl_log"
    if /usr/bin/grep -q 'traceFlush\|validationTraceFlush' "$output" 2>/dev/null; then
      echo "1"
      return 0
    fi
    local now="$(/bin/date +%s)"
    if [[ $(( now - started )) -ge "$timeout_seconds" ]]; then
      echo "0"
      return 1
    fi
    /bin/sleep 0.5
  done
}

select_physical_vision_device() {
  local devices_json="$1"
  local selection_json="$2"
  /usr/bin/xcrun devicectl list devices --json-output "$devices_json" > /dev/null
  /usr/bin/python3 - "$devices_json" "$selection_json" "$DEVICE_ID" <<'PY'
import json
import sys

devices_path, selection_path, override = sys.argv[1:4]
data = json.load(open(devices_path, encoding="utf-8"))
matches = []
for device in data.get("result", {}).get("devices", []):
    identifier = device.get("identifier", "")
    hardware = device.get("hardwareProperties", {})
    properties = device.get("deviceProperties", {})
    name = properties.get("name", "")
    udid = hardware.get("udid", "")
    if override and override not in {identifier, udid, name}:
        continue
    if hardware.get("reality") != "physical":
        continue
    if hardware.get("platform") != "visionOS":
        continue
    if "Vision" not in name and "Vision" not in hardware.get("marketingName", ""):
        continue
    matches.append({
        "deviceIdentifier": identifier,
        "deviceUdid": udid,
        "deviceName": name,
        "deviceOS": properties.get("osVersionNumber", ""),
        "deviceBuild": properties.get("osBuildUpdate", ""),
        "devicePlatform": hardware.get("platform", ""),
        "deviceRuntime": "physical",
        "deviceProductType": hardware.get("productType", ""),
        "deviceConnection": device.get("connectionProperties", {}),
    })
if not matches:
    wanted = override or "any paired physical Apple Vision Pro"
    raise SystemExit(f"No available physical Vision Pro matching {wanted}")
matches.sort(key=lambda item: item["deviceName"])
selected = matches[0]
open(selection_path, "w", encoding="utf-8").write(json.dumps(selected, indent=2, sort_keys=True))
print(selected["deviceIdentifier"])
PY
}

copy_latest_device_trace() {
  local device_id="$1"
  local output="$2"
  local raw_dir="$3"
  local device_log="$4"
  local trace_dir="$raw_dir/device-traces"
  local selected_json="$raw_dir/selected-device-trace.json"
  local selected_trace=""
  local copied_trace=""
  /bin/rm -rf "$trace_dir"
  /bin/mkdir -p "$trace_dir"

  /usr/bin/xcrun devicectl device info files \
    --device "$device_id" \
    --domain-type appDataContainer \
    --domain-identifier "$BUNDLE_ID" \
    --subdirectory Documents/VisionHandTraces \
    --json-output "$raw_dir/device-trace-list.json" \
    --log-output "$raw_dir/device-trace-list.log" \
    --timeout 20 >> "$device_log" 2>&1 || true

  selected_trace="$(/usr/bin/python3 - "$raw_dir/device-trace-list.json" "$selected_json" <<'PY'
import json
import sys
from pathlib import Path

list_path = Path(sys.argv[1])
selected_path = Path(sys.argv[2])
selected = {}
if list_path.exists() and list_path.stat().st_size:
    try:
        data = json.loads(list_path.read_text(encoding="utf-8"))
        files = [
            item for item in data.get("result", {}).get("files", [])
            if item.get("name", "").endswith(".jsonl") and not item.get("resources", {}).get("isDirectory")
        ]
        files.sort(key=lambda item: (item.get("metadata", {}).get("lastModDate", ""), item.get("name", "")))
        selected = files[-1] if files else {}
    except Exception as error:
        selected = {"error": str(error)}
selected_path.write_text(json.dumps(selected, indent=2, sort_keys=True), encoding="utf-8")
print(selected.get("relativePath") or selected.get("name") or "")
PY
)"

  if [[ -n "$selected_trace" ]]; then
    local selected_name="${selected_trace##*/}"
    /usr/bin/xcrun devicectl device copy from \
      --device "$device_id" \
      --domain-type appDataContainer \
      --domain-identifier "$BUNDLE_ID" \
      --source "Documents/VisionHandTraces/$selected_trace" \
      --destination "$trace_dir/$selected_name" \
      --json-output "$raw_dir/device-trace-copy.json" \
      --log-output "$raw_dir/device-trace-copy.log" \
      --timeout 240 >> "$device_log" 2>&1 || true
  fi

  copied_trace="$(/usr/bin/find "$trace_dir" -type f -name '*.jsonl' -print0 2>/dev/null | /usr/bin/xargs -0 /bin/ls -t 2>/dev/null | /usr/bin/head -1)"
  if [[ -n "$copied_trace" && -s "$copied_trace" ]]; then
    /bin/cp "$copied_trace" "$output"
  elif [[ ! -e "$output" ]]; then
    : > "$output"
  fi
}

wait_for_device_trace_flush() {
  local device_id="$1"
  local output="$2"
  local raw_dir="$3"
  local device_log="$4"
  local timeout_seconds=10
  local started="$(/bin/date +%s)"
  while true; do
    copy_latest_device_trace "$device_id" "$output" "$raw_dir" "$device_log"
    if /usr/bin/grep -q 'traceFlush\|validationTraceFlush' "$output" 2>/dev/null; then
      echo "1"
      return 0
    fi
    local now="$(/bin/date +%s)"
    if [[ $(( now - started )) -ge "$timeout_seconds" ]]; then
      echo "0"
      return 1
    fi
    /bin/sleep 1
  done
}

extract_device_launch_pid() {
  local launch_json="$1"
  /usr/bin/python3 - "$launch_json" <<'PY'
import json
import sys

def walk(value):
    if isinstance(value, dict):
        for key in ("processIdentifier", "pid"):
            item = value.get(key)
            if isinstance(item, int):
                return item
        for item in value.values():
            found = walk(item)
            if found is not None:
                return found
    elif isinstance(value, list):
        for item in value:
            found = walk(item)
            if found is not None:
                return found
    return None

try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    data = {}
pid = walk(data)
print(pid or "")
PY
}

write_run_json() {
  local path="$1"
  local attempt_dir="$2"
  local result="$3"
  local xcode_app="$4"
  local selection_json="$5"
  local app_path="$6"
  local started_at="$7"
  local ended_at="$8"
  local matrix_file="$9"
  local destination="${10}"
  local trace_flush_seen="${11}"
  local trace_flush_timeout="${12}"
  /usr/bin/python3 - "$path" "$attempt_dir" "$result" "$xcode_app" "$selection_json" "$app_path" "$started_at" "$ended_at" "$RUN_MODE" "$BUNDLE_ID" "$SCHEME" "$matrix_file" "$destination" "$trace_flush_seen" "$trace_flush_timeout" <<'PY'
import json
import sys
from pathlib import Path

(
    path,
    attempt_dir,
    result,
    xcode_app,
    selection_json,
    app_path,
    started,
    ended,
    run_mode,
    bundle_id,
    scheme,
    matrix_file,
    destination,
    trace_flush_seen,
    trace_flush_timeout,
) = sys.argv[1:16]
selection = {}
if Path(selection_json).exists():
    selection = json.loads(Path(selection_json).read_text(encoding="utf-8"))
build_matrix = []
if Path(matrix_file).exists():
    for line in Path(matrix_file).read_text(encoding="utf-8").splitlines():
        if line.strip():
            build_matrix.append(json.loads(line))
bak_resources = []
app = Path(app_path)
if app.exists():
    bak_resources = [str(item) for item in app.rglob("*.swift.bak")]
raw_dir = Path(attempt_dir) / "raw"
screenshot_logs = [
    raw_dir / "device-screenshot-startup.log",
    raw_dir / "device-screenshot-diagnostics.log",
]
screenshot_log_text = "\n".join(
    path.read_text(encoding="utf-8", errors="replace")
    for path in screenshot_logs
    if path.exists()
)
device_screenshot_capture = {
    "attempted": any(path.exists() for path in screenshot_logs),
    "unsupported": "Capture Screenshot" in screenshot_log_text and "not supported" in screenshot_log_text,
}
selected_trace = {}
selected_trace_path = raw_dir / "selected-device-trace.json"
if selected_trace_path.exists() and selected_trace_path.stat().st_size:
    try:
        selected_trace = json.loads(selected_trace_path.read_text(encoding="utf-8"))
    except Exception as error:
        selected_trace = {"error": str(error)}
trace_copy_json = {}
trace_copy_path = raw_dir / "device-trace-copy.json"
if trace_copy_path.exists() and trace_copy_path.stat().st_size:
    try:
        trace_copy_json = json.loads(trace_copy_path.read_text(encoding="utf-8"))
    except Exception as error:
        trace_copy_json = {"error": str(error)}
payload = {
    "result": result,
    "artifactDirectory": attempt_dir,
    "runMode": run_mode,
    "bundleId": bundle_id,
    "scheme": scheme,
    "xcodeApp": xcode_app,
    "developerDir": f"{xcode_app}/Contents/Developer" if xcode_app else "",
    "appPath": app_path,
    "destination": destination,
    "startedAt": started,
    "endedAt": ended,
    "traceFlushMarkerSeen": trace_flush_seen == "1",
    "traceFlushTimeoutSeconds": int(trace_flush_timeout),
    "deviceScreenshotCapture": device_screenshot_capture,
    "deviceTraceExport": {
        "selected": selected_trace,
        "copyJsonExists": trace_copy_path.exists(),
        "copyResult": trace_copy_json,
    },
    "buildMatrix": build_matrix,
    "projectHygiene": {"bakResources": bak_resources},
}
payload.update(selection)
Path(path).write_text(json.dumps(payload, indent=2, sort_keys=True), encoding="utf-8")
PY
}

append_device_blocker() {
  local attempt_dir="$1"
  mkdir -p "$attempt_dir/raw" "$attempt_dir/screenshots" "$attempt_dir/proof"
  : > "$attempt_dir/app.log"
  : > "$attempt_dir/hand-trace.jsonl"
  : > "$attempt_dir/raw/simctl.log"
  /usr/bin/xcrun devicectl list devices > "$attempt_dir/raw/devicectl.log" 2>&1
  /usr/bin/python3 - "$attempt_dir/run.json" "$attempt_dir/analysis.json" "$attempt_dir/summary.md" "$attempt_dir" <<'PY'
import json
import sys
from pathlib import Path

run_path, analysis_path, summary_path, attempt_dir = sys.argv[1:5]
blocker = "Physical Vision Pro validation hook is present, but no paired physical Vision Pro was selected by this simulator-first version."
Path(run_path).write_text(json.dumps({
    "result": "blocked",
    "runMode": "device",
    "artifactDirectory": attempt_dir,
    "blocker": blocker,
}, indent=2), encoding="utf-8")
Path(analysis_path).write_text(json.dumps({
    "passed": False,
    "blocked": True,
    "runMode": "device",
    "artifactDirectory": attempt_dir,
    "blocker": blocker,
    "gates": {},
}, indent=2, sort_keys=True), encoding="utf-8")
Path(summary_path).write_text(
    "# BouncyBall Vision Validation Summary\n\n"
    "Result: BLOCKED\n\n"
    f"Artifact directory: `{attempt_dir}`\n\n"
    f"Blocker: {blocker}\n",
    encoding="utf-8",
)
PY
  return 2
}

run_device_attempt() {
  local attempt_dir="$1"
  local attempt_index="$2"
  local started_at="$3"
  local raw_dir="$attempt_dir/raw"
  local screenshot_dir="$attempt_dir/screenshots"
  local proof_dir="$attempt_dir/proof"
  local app_log="$attempt_dir/app.log"
  local run_json="$attempt_dir/run.json"
  local analysis_json="$attempt_dir/analysis.json"
  local summary_md="$attempt_dir/summary.md"
  local trace_path="$attempt_dir/hand-trace.jsonl"
  local startup_png="$screenshot_dir/startup.png"
  local diagnostics_png="$screenshot_dir/diagnostics.png"
  local startup_annotated="$screenshot_dir/startup-annotated.png"
  local diagnostics_annotated="$screenshot_dir/diagnostics-annotated.png"
  local primary_xcode="$(choose_primary_xcode)"
  local derived_data="/Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Device-Validation-$attempt_index"
  local devices_json="$raw_dir/devices.json"
  local selection_json="$raw_dir/selected-device.json"
  local device_log="$raw_dir/devicectl.log"
  local build_matrix="$raw_dir/build-matrix.jsonl"
  local device_id=""
  local destination=""
  local app_path="$derived_data/Build/Products/Debug-xros/BouncyBall.app"
  local log_pid=""
  local process_pid=""
  local attempt_status=0
  local trace_flush_seen=0
  local trace_flush_timeout=10

  : > "$app_log"
  : > "$device_log"
  : > "$build_matrix"

  device_id="$(select_physical_vision_device "$devices_json" "$selection_json")"
  destination="platform=visionOS,id=$device_id"
  echo "attempt=$attempt_index primary_xcode=$primary_xcode destination=$destination baseline=$BASELINE" | /usr/bin/tee -a "$device_log"

  build_device_gate "primary" "$primary_xcode" "$derived_data" "$raw_dir/xcodebuild.log" "$destination" "$build_matrix"
  attempt_status=$?
  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "device_build_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "0" "$trace_flush_timeout"
    echo "# BouncyBall Vision Validation Summary\n\nResult: FAIL\n\nDevice build failed. See raw/xcodebuild.log." > "$summary_md"
    return "$attempt_status"
  fi

  /usr/bin/xcrun devicectl device install app \
    --device "$device_id" \
    "$app_path" \
    --json-output "$raw_dir/device-install.json" \
    --log-output "$raw_dir/device-install.log" >> "$device_log" 2>&1
  attempt_status=$?
  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "device_install_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "0" "$trace_flush_timeout"
    echo "# BouncyBall Vision Validation Summary\n\nResult: FAIL\n\nDevice install failed. See raw/device-install.log." > "$summary_md"
    return "$attempt_status"
  fi

  /usr/bin/log stream --predicate 'process == "BouncyBall"' --style compact --level debug > "$raw_dir/log-stream.log" 2>&1 &
  log_pid=$!
  /bin/sleep 0.5

  /usr/bin/xcrun devicectl device process launch \
    --device "$device_id" \
    --terminate-existing \
    --environment-variables '{"BOUNCYBALL_VALIDATION_SUITE":"1","BOUNCYBALL_RECORD_HAND_TRACE":"1"}' \
    --json-output "$raw_dir/device-launch.json" \
    --log-output "$raw_dir/device-launch.log" \
    --timeout 45 \
    "$BUNDLE_ID" \
    --visual-proof --validation-suite >> "$device_log" 2>&1
  attempt_status=$?
  process_pid="$(extract_device_launch_pid "$raw_dir/device-launch.json")"
  if [[ "$attempt_status" -ne 0 ]]; then
    if [[ -n "$log_pid" ]]; then
      /bin/kill "$log_pid" 2>/dev/null || true
      wait "$log_pid" 2>/dev/null || true
    fi
    /bin/cat "$raw_dir/log-stream.log" "$raw_dir/device-launch.log" "$raw_dir/device-install.log" > "$app_log" 2>/dev/null || true
    write_run_json "$run_json" "$attempt_dir" "device_launch_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "0" "$trace_flush_timeout"
    echo "# BouncyBall Vision Validation Summary\n\nResult: FAIL\n\nDevice launch failed or timed out. See raw/device-launch.log." > "$summary_md"
    return "$attempt_status"
  fi

  if [[ "$DURATION" -gt 0 ]]; then
    /bin/sleep 2
    /usr/bin/xcrun devicectl device capture screenshot \
      --device "$device_id" \
      --destination "$startup_png" \
      --json-output "$raw_dir/device-screenshot-startup.json" \
      --log-output "$raw_dir/device-screenshot-startup.log" >> "$device_log" 2>&1 || true
    local remaining=$(( DURATION - 2 ))
    if [[ "$remaining" -gt 0 ]]; then
      /bin/sleep "$remaining"
    fi
    /usr/bin/xcrun devicectl device capture screenshot \
      --device "$device_id" \
      --destination "$diagnostics_png" \
      --json-output "$raw_dir/device-screenshot-diagnostics.json" \
      --log-output "$raw_dir/device-screenshot-diagnostics.log" >> "$device_log" 2>&1 || true
  fi

  if [[ -n "$process_pid" ]]; then
    /usr/bin/xcrun devicectl device process terminate --device "$device_id" --pid "$process_pid" --kill >> "$device_log" 2>&1 || true
  fi
  if [[ -n "$log_pid" ]]; then
    /bin/kill "$log_pid" 2>/dev/null || true
    wait "$log_pid" 2>/dev/null || true
  fi
  /bin/cat "$raw_dir/log-stream.log" "$raw_dir/device-launch.log" "$raw_dir/device-install.log" > "$app_log" 2>/dev/null || true
  copy_latest_device_trace "$device_id" "$trace_path" "$raw_dir" "$device_log"
  if /usr/bin/grep -q 'traceFlush\|validationTraceFlush' "$trace_path" 2>/dev/null; then
    trace_flush_seen=1
  fi

  write_run_json "$run_json" "$attempt_dir" "device_launched" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
  local baseline_args=(--baseline "$BASELINE" --proof-detail "$PROOF_DETAIL")
  if [[ "$UPDATE_BASELINE" -eq 1 ]]; then
    baseline_args+=(--update-baseline)
  fi
  /usr/bin/python3 "$REPO/scripts/vision_validation_analyze.py" \
    --trace "$trace_path" \
    --app-log "$app_log" \
    --run-json "$run_json" \
    --startup-screenshot "$startup_png" \
    --diagnostics-screenshot "$diagnostics_png" \
    --out "$analysis_json" \
    --summary "$summary_md" \
    --visual-analysis "$proof_dir/visual-analysis.json" \
    --trace-quality "$proof_dir/trace-quality.json" \
    --natural-swing-contact "$proof_dir/natural-swing-contact.json" \
    --baseline-comparison "$attempt_dir/baseline-comparison.json" \
    --startup-annotated "$startup_annotated" \
    --diagnostics-annotated "$diagnostics_annotated" \
    "${baseline_args[@]}"
  attempt_status=$?
  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "device_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
    return "$attempt_status"
  fi
  write_run_json "$run_json" "$attempt_dir" "device_passed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
  return 0
}

run_attempt() {
  local attempt_dir="$1"
  local attempt_index="$2"
  local started_at="$(timestamp)"
  local raw_dir="$attempt_dir/raw"
  local screenshot_dir="$attempt_dir/screenshots"
  local proof_dir="$attempt_dir/proof"
  local app_log="$attempt_dir/app.log"
  local run_json="$attempt_dir/run.json"
  local analysis_json="$attempt_dir/analysis.json"
  local summary_md="$attempt_dir/summary.md"
  local trace_path="$attempt_dir/hand-trace.jsonl"
  local stamp="$(/bin/date +%y-%m-%d-%H-%M-%S)"
  local startup_png="/tmp/vision-start-$attempt_index-$stamp.png"
  local diagnostics_png="/tmp/vision-diag-$attempt_index-$stamp.png"
  local startup_annotated="/tmp/vision-start-marked-$attempt_index-$stamp.png"
  local diagnostics_annotated="/tmp/vision-diag-marked-$attempt_index-$stamp.png"
  local primary_xcode="$(choose_primary_xcode)"
  local derived_data="/Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-$attempt_index"
  local destination="platform=visionOS Simulator,name=$SIMULATOR_NAME"
  local sim_json="$raw_dir/simulators.json"
  local selection_json="$raw_dir/selected-simulator.json"
  local simctl_log="$raw_dir/simctl.log"
  local build_matrix="$raw_dir/build-matrix.jsonl"
  local udid=""
  local app_path="$derived_data/Build/Products/Debug-xrsimulator/BouncyBall.app"
  local log_pid=""
  local attempt_status=0
  local trace_flush_seen=0
  local trace_flush_timeout=6

  mkdir -p "$raw_dir" "$screenshot_dir" "$proof_dir"
  : > "$app_log"
  : > "$simctl_log"
  : > "$build_matrix"

  if [[ "$RUN_MODE" == "device" ]]; then
    run_device_attempt "$attempt_dir" "$attempt_index" "$started_at"
    return $?
  fi

  if [[ -n "$OS_VERSION" ]]; then
    destination="$destination,OS=$OS_VERSION"
  fi

  echo "attempt=$attempt_index primary_xcode=$primary_xcode destination=$destination baseline=$BASELINE" | /usr/bin/tee -a "$simctl_log"
  udid="$(select_simulator "$primary_xcode" "$sim_json" "$selection_json")"

  build_gate "primary" "$primary_xcode" "$derived_data" "$raw_dir/xcodebuild.log" "$destination" "$build_matrix" "1"
  attempt_status=$?

  local stable_available=0
  has_vision_runtime "/Applications/Xcode.app" "" && stable_available=1
  build_gate "stable" "/Applications/Xcode.app" "/Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Stable" "$raw_dir/xcodebuild-stable.log" "platform=visionOS Simulator,name=$SIMULATOR_NAME" "$build_matrix" "$stable_available" || attempt_status=$?

  local beta_available=0
  has_vision_runtime "/Applications/Xcode-beta.app" "27.0" && beta_available=1
  build_gate "beta" "/Applications/Xcode-beta.app" "/Users/mike/Library/Developer/Xcode/DerivedData/BouncyBall-Validation-Beta" "$raw_dir/xcodebuild-beta.log" "platform=visionOS Simulator,name=$SIMULATOR_NAME,OS=27.0" "$build_matrix" "$beta_available" || attempt_status=$?

  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "build_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "0" "$trace_flush_timeout"
    echo "# BouncyBall Vision Validation Summary\n\nResult: FAIL\n\nBuild matrix failed. See raw/xcodebuild*.log." > "$summary_md"
    return "$attempt_status"
  fi

  {
    echo "selected_udid=$udid"
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl boot "$udid" || true
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl bootstatus "$udid" -b
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl install "$udid" "$app_path"
  } >> "$simctl_log" 2>&1
  attempt_status=$?
  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "simulator_setup_failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "0" "$trace_flush_timeout"
    echo "# BouncyBall Vision Validation Summary\n\nResult: FAIL\n\nSimulator setup failed. See raw/simctl.log." > "$summary_md"
    return "$attempt_status"
  fi

  run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl spawn "$udid" log stream --predicate 'process == "BouncyBall"' --style compact --level debug > "$raw_dir/log-stream.log" 2>&1 &
  log_pid=$!
  /bin/sleep 0.5

  {
    SIMCTL_CHILD_BOUNCYBALL_VALIDATION_SUITE=1 \
    SIMCTL_CHILD_BOUNCYBALL_RECORD_HAND_TRACE=1 \
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl launch \
      --stdout="$raw_dir/app-stdout.log" \
      --stderr="$raw_dir/app-stderr.log" \
      --terminate-running-process \
      "$udid" "$BUNDLE_ID" \
      --visual-proof --sim-hand --sim-hand-swing --validation-suite
  } >> "$simctl_log" 2>&1
  attempt_status=$?

  if [[ "$DURATION" -gt 0 ]]; then
    /bin/sleep 2
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl io "$udid" screenshot "$startup_png" >> "$simctl_log" 2>&1 || true
    local remaining=$(( DURATION - 2 ))
    if [[ "$remaining" -gt 0 ]]; then
      /bin/sleep "$remaining"
    fi
    run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl io "$udid" screenshot "$diagnostics_png" >> "$simctl_log" 2>&1 || true
  fi

  trace_flush_seen="$(wait_for_trace_flush "$primary_xcode" "$udid" "$trace_path" "$simctl_log" || true)"

  run_with_xcode "$primary_xcode" /usr/bin/xcrun simctl terminate "$udid" "$BUNDLE_ID" >> "$simctl_log" 2>&1 || true
  if [[ -n "$log_pid" ]]; then
    /bin/kill "$log_pid" 2>/dev/null || true
    wait "$log_pid" 2>/dev/null || true
  fi
  /bin/cat "$raw_dir/log-stream.log" "$raw_dir/app-stdout.log" "$raw_dir/app-stderr.log" > "$app_log" 2>/dev/null || true
  copy_latest_trace "$primary_xcode" "$udid" "$trace_path" "$simctl_log"

  write_run_json "$run_json" "$attempt_dir" "launched" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
  local baseline_args=(--baseline "$BASELINE" --proof-detail "$PROOF_DETAIL")
  if [[ "$UPDATE_BASELINE" -eq 1 ]]; then
    baseline_args+=(--update-baseline)
  fi
  /usr/bin/python3 "$REPO/scripts/vision_validation_analyze.py" \
    --trace "$trace_path" \
    --app-log "$app_log" \
    --run-json "$run_json" \
    --startup-screenshot "$startup_png" \
    --diagnostics-screenshot "$diagnostics_png" \
    --out "$analysis_json" \
    --summary "$summary_md" \
    --visual-analysis "$proof_dir/visual-analysis.json" \
    --trace-quality "$proof_dir/trace-quality.json" \
    --natural-swing-contact "$proof_dir/natural-swing-contact.json" \
    --baseline-comparison "$attempt_dir/baseline-comparison.json" \
    --startup-annotated "$startup_annotated" \
    --diagnostics-annotated "$diagnostics_annotated" \
    "${baseline_args[@]}"
  attempt_status=$?
  if [[ "$attempt_status" -ne 0 ]]; then
    write_run_json "$run_json" "$attempt_dir" "failed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
    return "$attempt_status"
  fi
  write_run_json "$run_json" "$attempt_dir" "passed" "$primary_xcode" "$selection_json" "$app_path" "$started_at" "$(timestamp)" "$build_matrix" "$destination" "$trace_flush_seen" "$trace_flush_timeout"
  return 0
}

write_aggregate() {
  local root="$1"
  shift
  /usr/bin/python3 - "$root" "$@" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
attempts = [Path(value) for value in sys.argv[2:]]
items = []
for attempt in attempts:
    analysis_path = attempt / "analysis.json"
    run_path = attempt / "run.json"
    analysis = json.loads(analysis_path.read_text(encoding="utf-8")) if analysis_path.exists() else {"passed": False, "missing": "analysis.json"}
    run = json.loads(run_path.read_text(encoding="utf-8")) if run_path.exists() else {}
    items.append({
        "attempt": attempt.name,
        "artifactDirectory": str(attempt),
        "passed": bool(analysis.get("passed")),
        "runResult": run.get("result"),
        "gates": analysis.get("gates", {}),
    })
passed = bool(items) and all(item["passed"] for item in items)
(root / "aggregate.json").write_text(json.dumps({"passed": passed, "attempts": items}, indent=2, sort_keys=True), encoding="utf-8")
lines = ["# BouncyBall Vision Validation Aggregate", "", f"Result: {'PASS' if passed else 'FAIL'}", "", "## Attempts", ""]
for item in items:
    lines.append(f"- {'PASS' if item['passed'] else 'FAIL'}: {item['attempt']} `{item['artifactDirectory']}`")
(root / "summary.md").write_text("\n".join(lines), encoding="utf-8")
sys.exit(0 if passed else 1)
PY
}

main() {
  local root_dir="$ARTIFACT_ROOT/$RUN_TIMESTAMP"
  local final_status=0
  mkdir -p "$root_dir"

  if [[ "$REPEAT_COUNT" -eq 1 ]]; then
    run_attempt "$root_dir" "001"
    final_status=$?
    echo "$root_dir"
    return "$final_status"
  fi

  local attempts=()
  for index in $(/usr/bin/seq 1 "$REPEAT_COUNT"); do
    local label="$(/usr/bin/printf "%03d" "$index")"
    local attempt_dir="$root_dir/attempts/$label"
    attempts+=("$attempt_dir")
    run_attempt "$attempt_dir" "$label" || final_status=$?
  done
  write_aggregate "$root_dir" "${attempts[@]}" || final_status=$?
  echo "$root_dir"
  return "$final_status"
}

main "$@"
