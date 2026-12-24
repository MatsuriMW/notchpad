#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "▶ Running architecture lint self-tests…"
python3 scripts/test-lint-arch.py

echo "▶ Running architecture lint…"
python3 scripts/lint-arch.py

echo "▶ Running unit tests…"
swift test

echo "▶ Building app bundle…"
./build.sh

echo "▶ Verifying bundle integrity…"
test -x build/NotchPad.app/Contents/MacOS/NotchPad
test -f build/NotchPad.app/Contents/Resources/LICENSE

if [[ ${1:-} == --snapshot ]]; then
  OUT_DIR=${2:-/tmp/notchpad-verify-snap}
  echo "▶ Capturing demo snapshots to $OUT_DIR…"
  build/NotchPad.app/Contents/MacOS/NotchPad --demo --preset personal --lang zh --snapshot "$OUT_DIR"
fi

echo "✓ All verification gates passed."
