#!/usr/bin/env python3
"""Static architecture linter for NotchPad (18 rules).

Enforces layer boundaries, dual build-mode compatibility, safe subprocess/EventKit
ownership (including Tests/), theme color toning, visibleTabs & diarySource discipline,
no-swiftui-popover and no-tiny-menu-overlay boundaries, reasoned suppressions, keycap
font discipline, file size limits, and release hygiene.
"""

from __future__ import annotations

import posixpath
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

LEGACY_NEON_HEXES = {
    "#42FF8C",
    "#4DD9FF",
    "#FF61B3",
    "#FFCC47",
    "#B399FF",
}

HEX_LITERAL_RE = re.compile(r"#[0-9A-Fa-f]{6}\b")
IMPORT_RE = re.compile(r"^\s*(?:@preconcurrency\s+)?(?:@_exported\s+)?import\s+([A-Za-z_][A-Za-z0-9_]*)", re.MULTILINE)
TYPE_DECL_RE = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(public|private|fileprivate|internal|open)\s+)?(?:final\s+|indirect\s+)?"
    r"(?:struct|class|enum|protocol|actor)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)
MODIFIER_GLYPH_RE = re.compile(r"[⌘⌥⇧⌃]")
LINT_ALLOW_RE = re.compile(r"\blint-allow:\s*([a-z0-9-]+)(?:\s+--\s*(.*))?$")
SWIFTLINT_DISABLE_RE = re.compile(r"\bswiftlint:disable(?::(?:next|this|previous))?\s+(.+)$")
EVENT_STORE_RE = re.compile(r"\bEKEventStore\s*\(")
PROCESS_INIT_RE = re.compile(r"\bProcess\s*\(")
COLOR_HEX_RE = re.compile(r"\bColor\s*\(\s*hex\s*:")
CONFIG_TABS_RE = re.compile(r"\.config\.tabs\b")
CONFIG_OBSIDIAN_RE = re.compile(r"\.config\.obsidian\b")
EDITING_ASSIGN_RE = re.compile(r"\.editing\s*=(?!=)")
FOLD_STATE_RE = re.compile(r"@State\s+(?:private\s+)?var\s+(?:collapsed|expanded)[A-Za-z0-9_]*\b")
FOCUS_OWNER_RE = re.compile(r"\b(?:NSApp\.activate\s*\(|frontmostApplication\b)")
URL_SESSION_RE = re.compile(r"\bURLSession\b")

DIARY_SOURCE_RESTRICTED_PREFIXES = (
    "Sources/NotchPad/Features/Todo/",
    "Sources/NotchPad/Features/Doing/",
    "Sources/NotchPad/Features/Done/",
    "Sources/NotchPad/Features/Shell/",
    "Sources/NotchPad/Components/",
)
DIARY_SOURCE_RESTRICTED_FILES = {
    "Sources/NotchPad/Features/Settings/SettingsView.swift",
    "Sources/NotchPad/Features/Settings/SettingsCaptureCard.swift",
    "Sources/NotchPad/Features/Settings/SettingsModulesCard.swift",
}

MAX_UI_LINES = 560
MAX_STATE_LINES = 350
MAX_CORE_LINES = 600
MAX_APP_BACKEND_LINES = 600

SEMANTIC_DIR_HINTS: tuple[str, ...] = (
    "Sources/NotchPadCore/",
    "Sources/NotchPad/App/",
    "Sources/NotchPad/Backends/",
    "Sources/NotchPad/Components/",
    "Sources/NotchPad/Features/",
    "Sources/NotchPad/Infrastructure/",
    "Sources/NotchPad/State/",
)

LEGACY_GENERIC_FILES: frozenset[str] = frozenset()

GENERIC_DUMP_BASENAME_RE = re.compile(
    r"^(?:utils?|helpers?|common|shared|misc|temp|tmp|tools?|lib|base)\.swift$",
    re.IGNORECASE,
)
GENERIC_ROLE_BASENAME_RE = re.compile(
    r"^(?:service|manager|controller|handler)\.swift$",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class Violation:
    rule: str
    path: str
    line: int
    message: str

    def format(self) -> str:
        return f"[{self.rule}] {self.path}:{self.line}: {self.message}"


@dataclass
class LineComment:
    line: int
    text: str


def strip_swift_comments(source: str) -> tuple[str, list[LineComment]]:
    """Strip // and nested /* ... */ comments while preserving exact line numbers.

    String literals are preserved so URLs or hex literals aren't misread as comments.
    """
    out: list[str] = []
    comments: list[LineComment] = []
    n = len(source)
    i = 0
    line = 1
    in_string = False
    in_multiline_string = False
    block_depth = 0
    block_buf: list[str] = []
    block_start_line = 1

    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""

        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                block_buf.append("/*")
                i += 2
                continue
            if ch == "*" and nxt == "/":
                block_depth -= 1
                block_buf.append("*/")
                if block_depth == 0:
                    comments.append(LineComment(block_start_line, "".join(block_buf)))
                    block_buf = []
                i += 2
                continue
            if ch == "\n":
                out.append("\n")
                line += 1
            block_buf.append(ch)
            i += 1
            continue

        if in_multiline_string:
            out.append(ch)
            if ch == "\\" and nxt:
                out.append(nxt)
                if nxt == "\n":
                    line += 1
                i += 2
                continue
            if source.startswith('"""', i):
                out.append('""')
                in_multiline_string = False
                i += 3
                continue
            if ch == "\n":
                line += 1
            i += 1
            continue

        if in_string:
            out.append(ch)
            if ch == "\\" and nxt:
                out.append(nxt)
                if nxt == "\n":
                    line += 1
                i += 2
                continue
            if ch == '"':
                in_string = False
            elif ch == "\n":
                in_string = False
                line += 1
            i += 1
            continue

        if ch == "/" and nxt == "/":
            end = source.find("\n", i)
            if end == -1:
                comments.append(LineComment(line, source[i + 2 :]))
                break
            comments.append(LineComment(line, source[i + 2 : end]))
            i = end
            continue

        if ch == "/" and nxt == "*":
            block_depth = 1
            block_start_line = line
            block_buf = ["/*"]
            i += 2
            continue

        if source.startswith('"""', i):
            out.append('"""')
            in_multiline_string = True
            i += 3
            continue

        if ch == '"':
            out.append(ch)
            in_string = True
            i += 1
            continue

        if ch == "\n":
            line += 1
        out.append(ch)
        i += 1

    return "".join(out), comments


def line_number_at(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def find_tiny_menu_label_lines(code: str) -> list[int]:
    """Find `Menu { ... } label: { Color.clear / Color.*.opacity(0.0...) }` line numbers."""
    hits: list[int] = []
    menu_start_re = re.compile(r'""".*?"""|"(?:\\.|[^"\\])*"|\bMenu\s*(?:\(\s*content:\s*)?(\{)', re.DOTALL)
    transparent_label_re = re.compile(
        r'\s*,?\s*(label:\s*\{\s*Color\.(?:clear|[A-Za-z_][A-Za-z0-9_]*\.opacity\(\s*0\.0+\d*\s*\))\s*\})',
        re.DOTALL,
    )
    n = len(code)
    for m in menu_start_re.finditer(code):
        if not m.group(1):
            continue
        i = m.end(1)
        depth = 1
        while i < n and depth > 0:
            ch = code[i]
            if code.startswith('"""', i):
                end_str = code.find('"""', i + 3)
                i = n if end_str == -1 else end_str + 3
                continue
            if ch == '"':
                i += 1
                while i < n:
                    if code[i] == "\\":
                        i += 2
                        continue
                    if code[i] == '"':
                        i += 1
                        break
                    i += 1
                continue
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            i += 1
        if depth != 0:
            continue
        lm = transparent_label_re.match(code, i)
        if lm:
            hits.append(line_number_at(code, lm.start(1)))
    return hits


def rel_posix(root: Path, path: Path) -> str:
    return path.relative_to(root).as_posix()


def normalize_rel_posix(rel: str) -> str:
    norm = posixpath.normpath(rel.replace("\\", "/"))
    while norm.startswith("./"):
        norm = norm[2:]
    return norm


def _target_subrel(norm_rel: str) -> str | None:
    for prefix in ("Sources/NotchPadCore/", "Sources/NotchPad/"):
        if norm_rel.startswith(prefix):
            return norm_rel[len(prefix) :]
    return None


def check_generic_filename_ratchet(
    root: Path,
    swift_rels: Iterable[str],
    legacy_set: frozenset[str] | set[str] = LEGACY_GENERIC_FILES,
    hints: tuple[str, ...] = SEMANTIC_DIR_HINTS,
) -> list[Violation]:
    del root
    violations: list[Violation] = []
    hint_text = ", ".join(hints)
    normalized_files: set[str] = set()
    for raw_rel in swift_rels:
        rel = normalize_rel_posix(raw_rel)
        if rel and rel != ".":
            normalized_files.add(rel)
    normalized_legacy: set[str] = {
        norm
        for raw in legacy_set
        if (norm := normalize_rel_posix(raw)) and norm != "."
    }

    for rel in sorted(normalized_files):
        subrel = _target_subrel(rel)
        if subrel is None:
            continue
        base = posixpath.basename(subrel)
        depth = subrel.count("/")
        is_tier1 = bool(GENERIC_DUMP_BASENAME_RE.match(base))
        is_tier2 = not is_tier1 and depth <= 1 and bool(GENERIC_ROLE_BASENAME_RE.match(base))
        if not is_tier1 and not is_tier2:
            continue
        if rel in normalized_legacy:
            continue
        if is_tier1:
            violations.append(Violation(
                "generic-filename-ratchet",
                rel,
                1,
                f"catch-all generic Swift filename is forbidden; use a domain-prefixed name under ({hint_text})",
            ))
        else:
            violations.append(Violation(
                "generic-filename-ratchet",
                rel,
                1,
                f"bare role filename at target depth {depth} (<= 1) is forbidden; move under a domain subdir (depth >= 2) or add a domain prefix ({hint_text})",
            ))

    for rel in sorted(normalized_legacy):
        if rel not in normalized_files:
            violations.append(Violation(
                "generic-filename-ratchet",
                rel,
                1,
                "stale LEGACY_GENERIC_FILES entry no longer exists; remove it to tighten the ratchet",
            ))
            continue
        subrel = _target_subrel(rel)
        if subrel is None:
            violations.append(Violation(
                "generic-filename-ratchet",
                rel,
                1,
                "stale LEGACY_GENERIC_FILES entry is outside Sources targets; remove it to tighten the ratchet",
            ))
            continue
        base = posixpath.basename(subrel)
        depth = subrel.count("/")
        still_flagged = bool(GENERIC_DUMP_BASENAME_RE.match(base)) or (
            depth <= 1 and bool(GENERIC_ROLE_BASENAME_RE.match(base))
        )
        if not still_flagged:
            violations.append(Violation(
                "generic-filename-ratchet",
                rel,
                1,
                "stale LEGACY_GENERIC_FILES entry no longer violates the ratchet; remove it to tighten the ratchet",
            ))
    return violations


def iter_swift_files(directory: Path) -> Iterable[Path]:
    if not directory.exists():
        return []
    return sorted(p for p in directory.rglob("*.swift") if p.is_file())


def allowed_rules_by_line(comments: list[LineComment]) -> dict[int, set[str]]:
    allowed: dict[int, set[str]] = {}
    for c in comments:
        m = LINT_ALLOW_RE.search(c.text.strip())
        if not m:
            continue
        rule = m.group(1)
        reason = (m.group(2) or "").strip()
        if reason:
            allowed.setdefault(c.line, set()).add(rule)
            allowed.setdefault(c.line + 1, set()).add(rule)
    return allowed


def check_reasoned_suppressions(rel: str, comments: list[LineComment], violations: list[Violation]) -> None:
    for c in comments:
        text = c.text.strip()
        m_allow = LINT_ALLOW_RE.search(text)
        if m_allow:
            reason = (m_allow.group(2) or "").strip()
            if not reason:
                violations.append(Violation(
                    "reasoned-lint-allow",
                    rel,
                    c.line,
                    f"lint-allow for '{m_allow.group(1)}' must include '-- <reason>'",
                ))
        elif "lint-allow:" in text:
            violations.append(Violation(
                "reasoned-lint-allow",
                rel,
                c.line,
                "malformed lint-allow directive; use '// lint-allow: <rule> -- <reason>'",
            ))

        m_sl = SWIFTLINT_DISABLE_RE.search(text)
        if m_sl:
            body = m_sl.group(1)
            if "--" not in body or not body.split("--", 1)[1].strip():
                violations.append(Violation(
                    "reasoned-lint-allow",
                    rel,
                    c.line,
                    "swiftlint:disable must include '-- <reason>'",
                ))


def check_core_file(root: Path, path: Path, code: str, raw: str, comments: list[LineComment], violations: list[Violation]) -> None:
    rel = rel_posix(root, path)
    allowed = allowed_rules_by_line(comments)

    # 1. core-pure-foundation
    for m in IMPORT_RE.finditer(code):
        mod = m.group(1)
        if mod != "Foundation":
            violations.append(Violation(
                "core-pure-foundation",
                rel,
                line_number_at(code, m.start()),
                f"NotchPadCore may only import Foundation (found 'import {mod}')",
            ))

    # 2. core-public-types (top-level brace depth == 0)
    depth = 0
    for idx, raw_line in enumerate(code.splitlines(), start=1):
        stripped = raw_line.strip()
        if depth == 0 and stripped:
            m = TYPE_DECL_RE.match(stripped)
            if m:
                vis, name = m.group(1), m.group(2)
                if vis not in {"public", "private", "fileprivate"}:
                    violations.append(Violation(
                        "core-public-types",
                        rel,
                        idx,
                        f"top-level type '{name}' in NotchPadCore must be explicitly public (or private/fileprivate)",
                    ))
        depth += raw_line.count("{") - raw_line.count("}")
        if depth < 0:
            depth = 0

    # 5. safe-subprocess inside Core
    if rel != "Sources/NotchPadCore/Runtime/ShellRunner.swift":
        for pattern, label in [(PROCESS_INIT_RE, "Process("), (re.compile(r"\breadDataToEndOfFile\b"), "readDataToEndOfFile")]:
            for m in pattern.finditer(code):
                ln = line_number_at(code, m.start())
                if "safe-subprocess" not in allowed.get(ln, set()):
                    violations.append(Violation(
                        "safe-subprocess",
                        rel,
                        ln,
                        f"use ShellRunner.run(...) instead of direct {label}",
                    ))

    # 11. file-size-guard inside Core
    line_count = len(raw.splitlines())
    if line_count > MAX_CORE_LINES:
        violations.append(Violation(
            "file-size-guard",
            rel,
            line_count,
            f"core file has {line_count} lines (limit {MAX_CORE_LINES}); split shared primitives or helpers",
        ))


def check_app_file(root: Path, path: Path, code: str, raw: str, comments: list[LineComment], violations: list[Violation]) -> None:
    rel = rel_posix(root, path)
    allowed = allowed_rules_by_line(comments)
    code_lines = code.splitlines()

    # 3. dual-build-canimport
    for idx, line in enumerate(code_lines, start=1):
        if re.match(r"^\s*import\s+NotchPadCore\b", line):
            prev = code_lines[idx - 2].strip() if idx >= 2 else ""
            if prev != "#if canImport(NotchPadCore)":
                violations.append(Violation(
                    "dual-build-canimport",
                    rel,
                    idx,
                    "import NotchPadCore must be immediately guarded by '#if canImport(NotchPadCore)'",
                ))

    # 4. single-eventkit-store
    if rel != "Sources/NotchPad/Infrastructure/EventKitHub.swift":
        for m in EVENT_STORE_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "single-eventkit-store" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "single-eventkit-store",
                    rel,
                    ln,
                    "EKEventStore() may only be created inside Infrastructure/EventKitHub.swift",
                ))
        if not rel.startswith("Sources/NotchPad/Backends/"):
            for m in IMPORT_RE.finditer(code):
                if m.group(1) == "EventKit":
                    violations.append(Violation(
                        "single-eventkit-store",
                        rel,
                        line_number_at(code, m.start()),
                        "import EventKit is restricted to Infrastructure/EventKitHub.swift and Backends/",
                    ))

    # 5. safe-subprocess inside App
    for pattern, label in [(PROCESS_INIT_RE, "Process("), (re.compile(r"\breadDataToEndOfFile\b"), "readDataToEndOfFile")]:
        for m in pattern.finditer(code):
            ln = line_number_at(code, m.start())
            if "safe-subprocess" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "safe-subprocess",
                    rel,
                    ln,
                    f"use ShellRunner.run(...) instead of direct {label}",
                ))

    # 6. theme-color-boundary
    if rel != "Sources/NotchPad/Infrastructure/Theme.swift":
        for m in COLOR_HEX_RE.finditer(code):
            violations.append(Violation(
                "theme-color-boundary",
                rel,
                line_number_at(code, m.start()),
                "use Theme.accentColor(hex:fallback:) instead of raw Color(hex:)",
            ))

    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")):
        for m in HEX_LITERAL_RE.finditer(code):
            violations.append(Violation(
                "theme-color-boundary",
                rel,
                line_number_at(code, m.start()),
                f"avoid hardcoded hex color {m.group(0)} in Features/ or Components/; use Theme tokens",
            ))

    # 7. visible-tabs-boundary
    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")) and not rel.startswith("Sources/NotchPad/Features/Settings/"):
        for m in CONFIG_TABS_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "visible-tabs-boundary" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "visible-tabs-boundary",
                    rel,
                    ln,
                    "use model.visibleTabs instead of .config.tabs outside Settings/",
                ))

    # 7b. diary-source-boundary (keep Apple Notes fallback unified behind model.diarySource)
    if rel.startswith(DIARY_SOURCE_RESTRICTED_PREFIXES) or rel in DIARY_SOURCE_RESTRICTED_FILES:
        for m in CONFIG_OBSIDIAN_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "diary-source-boundary" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "diary-source-boundary",
                    rel,
                    ln,
                    "use model.diarySource instead of .config.obsidian so Apple Notes fallback stays consistent",
                ))

    # 8. no-raw-editing-write
    if rel != "Sources/NotchPad/State/AppModel.swift":
        for m in EDITING_ASSIGN_RE.finditer(code):
            violations.append(Violation(
                "no-raw-editing-write",
                rel,
                line_number_at(code, m.start()),
                "do not mutate .editing directly; use model.setFieldFocused(_:_:)",
            ))

    # 9. no-monospaced-keycap (avoid SF Mono glyph collision for ⌘ ⌥ ⇧ ⌃)
    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")):
        for idx, line in enumerate(code_lines, start=1):
            if ".monospaced" not in line or ".monospacedDigit" in line:
                continue
            window_start = max(0, idx - 6)
            window_end = min(len(code_lines), idx + 3)
            window = "\n".join(code_lines[window_start:window_end])
            if MODIFIER_GLYPH_RE.search(window) or "displayString" in window or "shortcutLegend" in window:
                if "no-monospaced-keycap" not in allowed.get(idx, set()):
                    violations.append(Violation(
                        "no-monospaced-keycap",
                        rel,
                        idx,
                        "use KeycapBadge (proportional font + tracking) instead of .monospaced for shortcut glyphs",
                    ))

    # 10. fold-state-ownership (persistent fold state must live in FoldState)
    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")):
        for m in FOLD_STATE_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "fold-state-ownership" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "fold-state-ownership",
                    rel,
                    ln,
                    "use model.fold (FoldState) instead of local @State collapsed*/expanded* variables",
                ))

    # 10b. no-swiftui-popover (keep hints in overlays; route alarms through reminderSchedule)
    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")):
        for m in re.finditer(r'""".*?"""|"(?:\\.|[^"\\])*"|(\bpopover\s*\()', code, re.DOTALL):
            if not m.group(1):
                continue
            ln = line_number_at(code, m.start(1))
            if "no-swiftui-popover" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "no-swiftui-popover", rel, ln,
                    "keep hints in a non-interactive overlay and route alarms through reminderSchedule",
                ))

        # 10c. no-tiny-menu-overlay (use DropdownMenuTrigger instead of transparent Menu labels)
        for ln in find_tiny_menu_label_lines(code):
            if "no-tiny-menu-overlay" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "no-tiny-menu-overlay", rel, ln,
                    "use DropdownMenuTrigger instead of transparent Color Menu label overlays",
                ))

    # 11. focus-ownership (centralize NSApp.activate / frontmostApplication in FocusCoordinator)
    if rel != "Sources/NotchPad/App/FocusCoordinator.swift":
        for m in FOCUS_OWNER_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "focus-ownership" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "focus-ownership",
                    rel,
                    ln,
                    "route app activation and frontmostApplication tracking through FocusCoordinator",
                ))

    # 12. backend-network-boundary (restrict URLSession to Backends/)
    if not rel.startswith("Sources/NotchPad/Backends/"):
        for m in URL_SESSION_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "backend-network-boundary" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "backend-network-boundary",
                    rel,
                    ln,
                    "URLSession is restricted to Sources/NotchPad/Backends/",
                ))

    # 13. file-size-guard
    line_count = len(raw.splitlines())
    if rel.startswith(("Sources/NotchPad/Features/", "Sources/NotchPad/Components/")) and line_count > MAX_UI_LINES:
        violations.append(Violation(
            "file-size-guard",
            rel,
            line_count,
            f"file has {line_count} lines (limit {MAX_UI_LINES}); split into focused modules",
        ))
    elif rel.startswith("Sources/NotchPad/State/") and line_count > MAX_STATE_LINES:
        violations.append(Violation(
            "file-size-guard",
            rel,
            line_count,
            f"state file has {line_count} lines (limit {MAX_STATE_LINES}); split into extensions",
        ))
    elif rel.startswith(("Sources/NotchPad/App/", "Sources/NotchPad/Backends/")) and line_count > MAX_APP_BACKEND_LINES:
        violations.append(Violation(
            "file-size-guard",
            rel,
            line_count,
            f"app/backend file has {line_count} lines (limit {MAX_APP_BACKEND_LINES}); split into focused modules",
        ))


def check_legacy_neon(root: Path, path: Path, code: str, violations: list[Violation]) -> None:
    rel = rel_posix(root, path)
    if rel in {
        "Sources/NotchPadCore/Theme/ThemeColorTone.swift",
        "Tests/NotchPadTests/ThemeColorToneTests.swift",
    }:
        return
    for m in HEX_LITERAL_RE.finditer(code):
        if m.group(0).upper() in LEGACY_NEON_HEXES:
            violations.append(Violation(
                "theme-color-boundary",
                rel,
                line_number_at(code, m.start()),
                f"legacy neon hex {m.group(0)} is forbidden outside ThemeColorTone.swift / its test",
            ))


def check_build_and_hygiene(root: Path, violations: list[Violation]) -> None:
    build_sh = root / "build.sh"
    if build_sh.exists():
        content = build_sh.read_text(encoding="utf-8")
        if "Contents/Resources/LICENSE" not in content:
            violations.append(Violation(
                "build-and-hygiene",
                "build.sh",
                1,
                "build.sh must copy LICENSE into Contents/Resources/LICENSE",
            ))
        if "ditto" in content and "--norsrc" not in content:
            violations.append(Violation(
                "build-and-hygiene",
                "build.sh",
                1,
                "build.sh must pass --norsrc to ditto to omit AppleDouble metadata files",
            ))
        if "ditto" in content and "COPYFILE_DISABLE=1" not in content:
            violations.append(Violation(
                "build-and-hygiene",
                "build.sh",
                1,
                "build.sh must set COPYFILE_DISABLE=1 before ditto to omit macOS AppleDouble files",
            ))

    if (root / ".git").exists():
        proc = subprocess.run(
            ["git", "-C", str(root), "ls-files", "AGENTS.md", "CLAUDE.md", "specs"],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode == 0:
            for tracked in proc.stdout.splitlines():
                if tracked.strip():
                    violations.append(Violation(
                        "build-and-hygiene",
                        tracked.strip(),
                        1,
                        "local-only spec/rules file must never be tracked in git",
                    ))


def check_repo(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    sources = root / "Sources"
    swift_rels: list[str] = []

    for path in iter_swift_files(sources / "NotchPadCore"):
        raw = path.read_text(encoding="utf-8")
        code, comments = strip_swift_comments(raw)
        rel = rel_posix(root, path)
        swift_rels.append(rel)
        check_reasoned_suppressions(rel, comments, violations)
        check_core_file(root, path, code, raw, comments, violations)
        check_legacy_neon(root, path, code, violations)

    for path in iter_swift_files(sources / "NotchPad"):
        raw = path.read_text(encoding="utf-8")
        code, comments = strip_swift_comments(raw)
        rel = rel_posix(root, path)
        swift_rels.append(rel)
        check_reasoned_suppressions(rel, comments, violations)
        check_app_file(root, path, code, raw, comments, violations)
        check_legacy_neon(root, path, code, violations)

    violations.extend(check_generic_filename_ratchet(root, swift_rels))

    for path in iter_swift_files(root / "Tests"):
        raw = path.read_text(encoding="utf-8")
        code, comments = strip_swift_comments(raw)
        rel = rel_posix(root, path)
        check_reasoned_suppressions(rel, comments, violations)
        allowed = allowed_rules_by_line(comments)
        for m in EVENT_STORE_RE.finditer(code):
            ln = line_number_at(code, m.start())
            if "single-eventkit-store" not in allowed.get(ln, set()):
                violations.append(Violation(
                    "single-eventkit-store",
                    rel,
                    ln,
                    "avoid constructing real EKEventStore() in tests; use mocks or Demo backends",
                ))
        check_legacy_neon(root, path, code, violations)

    presets_dir = root / "Resources" / "presets"
    if presets_dir.is_dir():
        for path in sorted(presets_dir.glob("*.json")):
            raw = path.read_text(encoding="utf-8")
            check_legacy_neon(root, path, raw, violations)

    check_build_and_hygiene(root, violations)
    return violations


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    violations = check_repo(root)
    if violations:
        print(f"Architecture lint failed with {len(violations)} violation(s):", file=sys.stderr)
        for v in violations:
            print(f"  {v.format()}", file=sys.stderr)
        return 1
    print("✓ lint-arch: all architecture invariants passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
