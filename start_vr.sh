#!/usr/bin/env bash
# start_vr.sh - serve the VR globe pages in docs/ to a headset. Ctrl-C stops it.
#
#   ./start_vr.sh                  Wi-Fi (default): https on this Mac's network address, port 8443.
#                                  Works for Quest Browser and Safari on Vision Pro on the same network.
#   ./start_vr.sh --usb            USB: http on localhost:8000 plus `adb reverse` (Quest in developer mode).
#   options: --port N   --page FILE (in docs/, default izmir_vr.html)   --ip ADDR (override the address)
#
# Needs only python3 and openssl, which macOS has. Nothing is installed; the only files it writes are
# the self-signed certificate in ./.vr/ next to this script.
set -euo pipefail
cd "$(dirname "$0")"
HERE=$(pwd); STATE="$HERE/.vr"; DOCS="$HERE/docs"
MODE=wifi; PORT=; PAGE=izmir_vr.html; IP=
while [ $# -gt 0 ]; do
  case "$1" in
    --usb)  MODE=usb ;;
    --port) PORT="$2"; shift ;;
    --page) PAGE="$2"; shift ;;
    --ip)   IP="$2"; shift ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
  esac
  shift
done

PY=$(command -v python3 || true)
if [ -z "$PY" ] || ! "$PY" -c 'import ssl, http.server' 2>/dev/null; then
  echo ">> python3 (with ssl) not found" >&2; exit 1
fi
[ -f "$DOCS/$PAGE" ] || { echo ">> no such page: docs/$PAGE" >&2; exit 1; }

# ---------- USB: plain http on localhost, mapped onto the Quest with adb reverse
if [ "$MODE" = usb ]; then
  PORT=${PORT:-8000}
  command -v adb >/dev/null || { echo ">> adb not found (Android Platform Tools); see VR_SETUP.md" >&2; exit 1; }
  state=$(adb devices 2>/dev/null | awk 'NR>1 && NF>=2 {print $2; exit}' || true)
  case "$state" in
    device)       adb reverse "tcp:$PORT" "tcp:$PORT" >/dev/null ;;
    unauthorized) echo ">> Quest found but not authorised: accept 'Allow USB debugging' in the headset, then rerun" >&2; exit 1 ;;
    "")           echo ">> no headset found by adb: check the USB-C data cable and developer mode" >&2; exit 1 ;;
    *)            echo ">> adb reports the headset as '$state': replug the cable and rerun" >&2; exit 1 ;;
  esac
  echo ">> in the headset open:   http://localhost:$PORT/$PAGE"
  echo ">> stop with Ctrl-C"
  exec "$PY" -m http.server "$PORT" --bind 127.0.0.1 --directory "$DOCS"
fi

# ---------- Wi-Fi: https with a self-signed certificate for this Mac's address
PORT=${PORT:-8443}
if [ -z "$IP" ]; then
  iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}' || true)
  for i in $iface en0 en1; do
    IP=$(ipconfig getifaddr "$i" 2>/dev/null || true)
    [ -n "$IP" ] && break
  done
fi
[ -n "$IP" ] || { echo ">> no network address found - is Wi-Fi on? (or pass --ip ADDR)" >&2; exit 1; }

mkdir -p "$STATE"
if [ -s "$STATE/cert.pem" ] && [ "$(cat "$STATE/cert.ip" 2>/dev/null)" = "$IP" ]; then
  echo ">> using the certificate in .vr/ for $IP"
else
  echo ">> making a self-signed certificate for $IP in .vr/"
  cat > "$STATE/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = GlobeVisualizer VR (local dev)
[ext]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:$IP,IP:127.0.0.1,DNS:localhost
CNF
  openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 397 -config "$STATE/openssl.cnf" \
    -keyout "$STATE/key.pem" -out "$STATE/cert.pem" 2>/dev/null
  chmod 600 "$STATE/key.pem"
  echo "$IP" > "$STATE/cert.ip"
fi
exec "$PY" "$HERE/serve_https.py" --root "$DOCS" --port "$PORT" --ip "$IP" --page "$PAGE" \
  --cert "$STATE/cert.pem" --key "$STATE/key.pem"
