## Summary / Intent Contract

- What problem does this change solve and what is the intended behavior?
- Keep changes focused and scoped to the task.

## Scope

- [ ] `Sources/NotchPadCore/` (pure Foundation logic)
- [ ] `Sources/NotchPad/App/` or `Infrastructure/`
- [ ] `Sources/NotchPad/Backends/` or `State/`
- [ ] `Sources/NotchPad/Components/` or `Features/`
- [ ] `Tests/NotchPadTests/`
- [ ] `scripts/`, `.github/`, or docs

## Invariants (`CONTRIBUTING.md`)

- [ ] Dual build compatibility (`public` in `NotchPadCore` + `#if canImport(NotchPadCore)` in `NotchPad`)
- [ ] Obsidian writebacks preserve line endings, metadata, AI filtering, and Agent Deck section boundaries
- [ ] External CLI calls route through `ShellRunner.run(...)`
- [ ] Keyboard/focus handlers respect `NSTextView.hasMarkedText()` and multi-field focus
- [ ] No personal paths, private vault names, or secrets in tracked files

## Verification

- [ ] `./scripts/verify.sh` (`test-lint-arch.py`, `test-verify-loop.py`, `lint-arch.py`, `swift test`, `./build.sh`)
- [ ] Demo snapshot checked via `--snapshot` (if UI changed)

## Notes

- Exact commands run and any follow-up or non-blocking notes.
