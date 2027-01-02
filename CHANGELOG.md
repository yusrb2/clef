# Changelog

## v1.1.0
### Added
- **Rightbar vertical scrolling:** Mouse wheel over the Explorer rightbar scrolls its entry list independently from the editor viewport, with click offset tracking (`scroll_off`).
- **Live Find preview (`Ctrl+F`):** Typing inside `Find:` jumps to and previews the matching occurrence immediately before pressing `Enter`.
- **Prompt word delete (`Alt+Backspace`):** Deletes the previous word or path segment inside all prompts (`Open folder:`, `Find:`, `Replace:`, `Go to line:`, `Save as:`, `Palette`).
- **Multi-language lightweight syntax highlighting:** Extended zero-regex highlighter beyond `.chs` to `.c`, `.h`, `.py`, `.rs`, `.js`, `.ts`, `.sh`, `.json`, and `.md`, including `//` line comments.

### Performance
- **O(1) cached `line_count`** in `TextBuffer` (zero full-file scan on arrow keys/render).
- **Viewport-only rendering (`buffer_lines_range`)** and eliminated `strlen` inside newline scan loops (`find_nl_before_sl`).
  - `src/view.chs` (3,185 lines): typing p50 `22.34ms -> 5.51ms`, arrows p50 `23.35ms -> 9.43ms`.
- **Binary size:** `503 KB -> 239 KB` (`-Os -ffunction-sections -fdata-sections -Wl,--gc-sections -s`, `libc.so.6` only).
- **Static `.bss`:** `590 KB -> 262 KB` (`-55.5%`), flat RSS (`2.2 MB`, `+0 KB` growth over 100 arrows).

### Fixed & Polished
- Fixed `Ctrl+Space` autocomplete popup trap (`Esc`/`Ctrl+C` close, `Up`/`Down` navigate, `Enter`/`Tab` accept).
- Removed 6-item cap in Command Palette / Quick Open / Outline scrolling.
- Replaced per-entry `test -d` fork loop in Explorer with 2 portable `find` calls.
- Fixed `^Dir` pre-filled `.` bug, added `~` home expansion, dynamic folder header title, and `../` navigation relative to `root_dir`.
- Renamed rightbar action button `^Dir` → `Open` (` +New   Open   Hide`) with aligned click hitboxes.
- Handled terminal resize universally across all prompts/modals with direct `TIOCGWINSZ` fallback polling (throttled idle).
- Enabled visible cursor inside bottom-bar prompts and immediate mouse-click / `Ctrl+Q` dismissal.
- Redesigned borderless minimalist welcome screen, structured rightbar with `≡` header icon and `.chs` glyphs, and cohesive **Chant Blue** (`75` / `111` / `153`) palette.

## v1.0.0
- Initial zero-dependency Chant (`.chs`) Micro-IDE and terminal text editor compiled to C99.
