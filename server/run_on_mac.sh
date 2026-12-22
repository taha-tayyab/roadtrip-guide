#!/bin/bash
# Runs the voice server on this Mac, for an iPhone on the same Wi-Fi. No Docker needed.
#   server/run_on_mac.sh
# First run: sets up Python packages and downloads the voice model (about 340 MB).
# Keeps the Mac awake while it runs; Ctrl-C to stop.
set -euo pipefail
cd "$(dirname "$0")"

command -v ffmpeg >/dev/null || { echo "Needs ffmpeg first:  brew install ffmpeg"; exit 1; }
PY=""
for candidate in python3.13 python3.12 python3.11 python3; do
  if command -v "$candidate" >/dev/null && "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then
    PY=$candidate; break
  fi
done
[ -n "$PY" ] || { echo "Needs Python 3.11 or later first:  brew install python@3.12"; exit 1; }

if [ ! -x .venv/bin/python ]; then
  echo "Setting up Python packages…"
  "$PY" -m venv .venv
fi
.venv/bin/pip install -q --disable-pip-version-check -r requirements.txt

mkdir -p models
for f in kokoro-v1.0.onnx voices-v1.0.bin; do
  if [ ! -s "models/$f" ]; then
    echo "Downloading $f…"
    curl -fL --progress-bar -o "models/$f.part" \
      "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/$f"
    mv "models/$f.part" "models/$f"
  fi
done

# A token so others on the network can't use it. Made once, kept in server/.token (not in git).
if [ -z "${ROADTRIP_VOICE_TOKEN:-}" ]; then
  [ -s .token ] || .venv/bin/python -c 'import secrets; print(secrets.token_urlsafe(18))' > .token
  ROADTRIP_VOICE_TOKEN=$(cat .token)
fi
export ROADTRIP_VOICE_TOKEN KOKORO_MODELS="$PWD/models" VOICE_CACHE="$PWD/cache" PORT="${PORT:-8080}"

IP=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}' || true)
echo
echo "On your iPhone (same Wi-Fi): Preferences › Voice"
[ -n "$IP" ] || IP="<this Mac's IP address>"
echo "  Voice server:  http://$IP:$PORT"
echo "  Token:         $ROADTRIP_VOICE_TOKEN"
echo "Then tap Test voice server."
echo

if command -v caffeinate >/dev/null; then
  exec caffeinate -is .venv/bin/python voice_server.py
else
  exec .venv/bin/python voice_server.py
fi
