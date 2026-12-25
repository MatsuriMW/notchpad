#!/usr/bin/env python3
"""Cross-platform pre-commit guard blocking oversized staged blobs (> 1024 KB)."""
from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys

DEFAULT_MAX_BYTES = 1024 * 1024
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0) if os.name == "nt" else 0
ALLOWLIST: frozenset[str] = frozenset()


def parse_raw_staged_entries(raw_stdout: str) -> list[tuple[str, str]]:
    tokens = raw_stdout.split("\0")
    entries: list[tuple[str, str]] = []
    idx = 0
    while idx < len(tokens):
        meta = tokens[idx]
        idx += 1
        if not meta:
            continue
        if not meta.startswith(":"):
            break
        parts = meta[1:].split()
        if len(parts) < 5:
            break
        _old_mode, new_mode, _old_sha, new_sha, status = parts[:5]
        if status.startswith(("R", "C")):
            if idx + 1 >= len(tokens):
                break
            rel_path = tokens[idx + 1]
            idx += 2
        else:
            if idx >= len(tokens):
                break
            rel_path = tokens[idx]
            idx += 1
        if new_mode not in {"100644", "100755"} or not rel_path:
            continue
        entries.append((rel_path, new_sha))
    return entries


def _git_run(root: Path, args: list[str], *, input_text: str | None = None) -> subprocess.CompletedProcess[str]:
    # Preserve GIT_INDEX_FILE so partial commits inspect the real staged index.
    return subprocess.run(
        ["git", "-c", "core.quotepath=false", *args],
        cwd=root,
        input=input_text,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=30,
        check=False,
        creationflags=CREATE_NO_WINDOW,
    )


def validate_staged_files(
    *,
    root: Path | None = None,
    max_bytes: int = DEFAULT_MAX_BYTES,
    allowlist: frozenset[str] = ALLOWLIST,
    allow_large: bool | None = None,
) -> dict[str, object]:
    repo_root = Path.cwd() if root is None else root
    bypass = (os.environ.get("ALLOW_LARGE_ASSET") == "1") if allow_large is None else allow_large
    raw_res = _git_run(repo_root, ["diff", "--cached", "--raw", "--no-abbrev", "-z", "--diff-filter=ACMRT"])
    if raw_res.returncode != 0:
        return {"ok": False, "errors": [f"git diff --cached failed: {(raw_res.stderr or raw_res.stdout).strip()}"], "warnings": [], "checked": 0}

    entries = parse_raw_staged_entries(raw_res.stdout)
    if not entries:
        return {"ok": True, "errors": [], "warnings": [], "checked": 0}

    unique_shas = list(dict.fromkeys(sha for _rel, sha in entries))
    cat_res = _git_run(repo_root, ["cat-file", "--batch-check"], input_text="\n".join(unique_shas) + "\n")
    if cat_res.returncode != 0:
        return {"ok": False, "errors": [f"git cat-file failed: {(cat_res.stderr or cat_res.stdout).strip()}"], "warnings": [], "checked": len(entries)}

    sizes: dict[str, int] = {}
    for line in cat_res.stdout.splitlines():
        fields = line.split()
        if len(fields) == 3 and fields[1] == "blob" and fields[2].isdigit():
            sizes[fields[0]] = int(fields[2])

    errors: list[str] = []
    warnings: list[str] = []
    for rel, sha in entries:
        if rel in allowlist:
            continue
        size = sizes.get(sha)
        if size is None:
            errors.append(f"Unable to determine staged blob size for {rel} ({sha})")
            continue
        if size <= max_bytes:
            continue
        kb = size / 1024
        lim_kb = max_bytes / 1024
        msg = f"{rel} is {kb:.1f}KB (limit {lim_kb:.0f}KB); avoid committing large files/artifacts. Set ALLOW_LARGE_ASSET=1 if intentional."
        if bypass:
            warnings.append(f"ALLOW_LARGE_ASSET=1: {msg}")
        else:
            errors.append(f"Staged oversized file blocked: {msg}")

    return {"ok": not errors, "errors": errors, "warnings": warnings, "checked": len(entries)}


def main() -> int:
    result = validate_staged_files()
    for warning in result["warnings"]:  # type: ignore[attr-defined]
        print(f"WARN: {warning}", file=sys.stderr)
    if not result["ok"]:
        errs = result["errors"]  # type: ignore[assignment]
        print("FAIL staged file guard:\n- " + "\n- ".join(errs), file=sys.stderr)  # type: ignore[arg-type]
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
