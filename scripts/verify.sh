#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

FAST_MODE=0
SNAPSHOT_DIR=""
SNAPSHOT_TRANSPARENT=0
SNAPSHOT_ONLY=0
SNAPSHOT_LANG="zh"

while (( $# > 0 )); do
  case "$1" in
    --fast)
      FAST_MODE=1
      shift
      ;;
    --snapshot-only)
      SNAPSHOT_ONLY=1
      shift
      ;;
    --snapshot)
      if (( $# >= 2 )) && [[ "$2" != --* ]]; then
        SNAPSHOT_DIR="$2"
        shift 2
      else
        SNAPSHOT_DIR="/tmp/notchpad-verify-snap"
        shift
      fi
      ;;
    --snapshot-transparent)
      SNAPSHOT_TRANSPARENT=1
      shift
      ;;
    --lang)
      if (( $# >= 2 )) && [[ "$2" != --* ]]; then
        SNAPSHOT_LANG="$2"
        shift 2
      else
        echo "Missing value for --lang (expected zh|en|both)" >&2
        exit 1
      fi
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

case "$SNAPSHOT_LANG" in
  zh|en|both) ;;
  *)
    echo "Invalid --lang value: $SNAPSHOT_LANG (expected zh|en|both)" >&2
    exit 1
    ;;
esac

if (( SNAPSHOT_ONLY == 0 )); then
  echo "▶ Running architecture lint self-tests…"
  python3 scripts/test-lint-arch.py

  echo "▶ Running verify-loop self-tests…"
  python3 scripts/test-verify-loop.py

  echo "▶ Running architecture lint…"
  python3 scripts/lint-arch.py

  echo "▶ Running unit tests…"
  swift test

  echo "▶ Building SwiftPM app target…"
  swift build

  if (( FAST_MODE == 1 )); then
    echo "✓ Fast verification gates passed (skipped build.sh)."
    exit 0
  fi

  echo "▶ Building app bundle…"
  ./build.sh

  echo "▶ Verifying bundle integrity…"
  test -x build/NotchPad.app/Contents/MacOS/NotchPad
  test -f build/NotchPad.app/Contents/Resources/LICENSE
elif [[ -z "$SNAPSHOT_DIR" ]]; then
  SNAPSHOT_DIR="/tmp/notchpad-verify-snap"
fi

if [[ -n "$SNAPSHOT_DIR" ]]; then
  if [[ ! -x build/NotchPad.app/Contents/MacOS/NotchPad ]]; then
    echo "build/NotchPad.app missing; run ./build.sh first." >&2
    exit 1
  fi
  mkdir -p "$SNAPSHOT_DIR"
  rm -f "$SNAPSHOT_DIR/last-run-shots.json"
  echo "▶ Capturing demo snapshots ($SNAPSHOT_LANG) to $SNAPSHOT_DIR…"
  BEFORE_SNAP=$(python3 -c 'import json, pathlib, sys; d=pathlib.Path(sys.argv[1]); print(json.dumps({p.name: p.stat().st_mtime_ns for p in sorted(d.glob("*.png"))}))' "$SNAPSHOT_DIR")
  LANGS=("$SNAPSHOT_LANG")
  if [[ "$SNAPSHOT_LANG" == "both" ]]; then
    LANGS=(zh en)
  fi
  for lang in "${LANGS[@]}"; do
    SNAP_ARGS=(--demo --preset personal --lang "$lang" --snapshot "$SNAPSHOT_DIR")
    if (( SNAPSHOT_TRANSPARENT == 1 )); then
      SNAP_ARGS+=(--snapshot-transparent)
    fi
    build/NotchPad.app/Contents/MacOS/NotchPad "${SNAP_ARGS[@]}"
  done
  python3 - "$SNAPSHOT_DIR" "$BEFORE_SNAP" <<'PY'
from datetime import datetime, timezone
import json
from pathlib import Path
import sys

out_dir = Path(sys.argv[1])
before = json.loads(sys.argv[2])
shots = []
for png in sorted(out_dir.glob("*.png")):
    st = png.stat()
    if before.get(png.name) != st.st_mtime_ns:
        shots.append({"name": png.stem, "path": str(png), "bytes": st.st_size})
manifest = {
    "generatedAt": datetime.now(timezone.utc).isoformat(),
    "outDir": str(out_dir),
    "shots": shots,
}
manifest_path = out_dir / "last-run-shots.json"
manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"SHOTS_WRITTEN: {len(shots)} -> {manifest_path}")
PY
fi

echo "✓ All verification gates passed."
