#!/usr/bin/env bash
# serve_vr.sh - serve this folder at http://localhost:PORT and map the same port on a USB-connected
# Meta Quest (adb reverse), so Quest Browser can open the globe as a secure localhost page (WebXR needs that).
#   ./serve_vr.sh [PORT] [PAGE]        defaults: 8000  docs/izmir_vr.html
# Stop with Ctrl-C. See VR_SETUP.md for the one-time Mac and Quest setup.
set -euo pipefail
PORT="${1:-8000}"; PAGE="${2:-docs/izmir_vr.html}"
cd "$(dirname "${BASH_SOURCE[0]}")"
command -v python3 >/dev/null || { echo "python3 not found - run: xcode-select --install" >&2; exit 1; }
[[ -f "$PAGE" ]] || { echo "page not found: $PAGE" >&2; exit 1; }

if ! command -v adb >/dev/null; then
  echo ">> adb not found - install Android Platform Tools (see VR_SETUP.md). Serving anyway."
else
  state=$(adb devices | awk 'NR>1 && NF>=2 {print $2}' | head -1)
  case "$state" in
    device)       adb reverse "tcp:$PORT" "tcp:$PORT" >/dev/null
                  echo ">> Quest connected. In Quest Browser open:  http://localhost:$PORT/$PAGE";;
    unauthorized) echo ">> Quest found but not authorised: put the headset on and accept 'Allow USB debugging', then run this again.";;
    "")           echo ">> No headset found by adb: check the USB-C data cable and developer mode (VR_SETUP.md).";;
    *)            echo ">> adb reports the headset as '$state' - replug the cable and run this again.";;
  esac
fi
echo ">> On this Mac:  http://localhost:$PORT/$PAGE"
exec python3 -m http.server "$PORT" --bind 127.0.0.1
