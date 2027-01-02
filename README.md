# clef

`clef` (1.1.0) is a terminal text editor and micro-IDE for Chant (`.chs`).
Written in Chant, lowered to C99, linked only against `libc.so.6` (~239 KB stripped).

No `ncurses`. No garbage collector. No LSP server.

```text
  src/*.chs
     │
     ▼  scripts/bundle.py
     ▼  chant build --emit-c=build/clef.c
     ▼  scripts/patch_c.py  (reusable render arena)
     ▼  cc -std=c99 -Os -Wl,--gc-sections -s  (+ src/term_posix.c)
     │
     ▼
  clef  (239 KB, single-write ANSI, 128 KiB static frame buffer)
```

---

## Usage

```sh
clef                       # empty buffer
clef src/main.chs          # open file
clef a.chs b.chs c.chs     # open files as tabs
clef .                     # open folder in rightbar explorer
clef --readonly notes.md   # read-only (-R also works)
clef --resume              # restore session for current directory
```

---

## Keys

```text
F1 / Alt+?             help overlay
Ctrl+S / Ctrl+Q        save (atomic .tmp -> rename) / quit
Ctrl+P / Alt+P         quick open file / command palette (Open Folder, Config, etc.)
Ctrl+N                 new untitled tab
Ctrl+E                 toggle rightbar explorer (Alt+- / Alt+= to resize)
Alt+Left / Alt+Right   switch tab (or Ctrl+PgUp / Ctrl+PgDn)
Ctrl+W v|s|w|q         vertical split / horizontal split / switch pane / close split

Ctrl+Z / Ctrl+Y        undo (word-coalesced, 500 ops) / redo
Ctrl+C / Ctrl+X / Ctrl+V   copy (OSC 52) / cut / paste
Ctrl+A / Ctrl+L        select all / select line
Shift+Arrows           extend selection
Ctrl+Backspace         delete previous word (editor & prompts; Alt+Backspace too)
Ctrl+Delete            delete next word
Ctrl+K / Ctrl+J        delete line / join lines
Alt+Up / Alt+Down      move line
Ctrl+/                 toggle comment (# or //)
Ctrl+D                 select word / jump to next occurrence
Ctrl+G / Alt+M         go to line / jump matching bracket

Ctrl+F                 find (live preview as you type)
Ctrl+R                 search and replace (y / n / a / Esc)
Alt+F                  grep across .chs files into quickfix

F12 / Alt+.            go to definition (Alt+, jump back)
Shift+F12              find references
F2                     rename symbol in buffer
Alt+K                  quick info / signature
Ctrl+O                 document outline
Ctrl+Space             autocomplete popup
Ctrl+B                 chant check -> quickfix panel
F8 / Shift+F8          next / previous diagnostic
F5 / F6 / Alt+`        run file / make test / toggle output drawer
```

Mouse: click places cursor, switches tabs, or triggers rightbar actions (`+New  Open  Hide`, `../`, files/folders). Drag the rightbar border to resize. Wheel scrolls whichever pane the pointer is over.

Prompts (`Open folder:`, `Find:`, `Replace:`, `Go to line:`, `Save as:`): `~` expands to `$HOME`, clicking outside or pressing `Ctrl+Q` / `Esc` closes the prompt immediately.

---

## Config

Optional flat `key=value` file at `~/.config/clef/config` (or `Alt+P` -> `Open Config`):

```ini
tab_width=4
line_numbers=true
soft_wrap=false
color_column=0
format_on_save=false
sidebar_width=28
auto_pair=true
auto_indent=true
```

Lines starting with `#` are ignored. Set `color_column=80` (or `100`) to show the vertical guide.

---

## Build & Install

Needs a C99 compiler (`gcc` or `clang`), `make`, `python3`, and the `chant` compiler.

Linux (Arch / Artix, Debian / Ubuntu, Fedora):

```sh
git clone https://github.com/yusrb2/clef.git
cd clef
make build
sudo make install
```

Without `sudo` (`~/.local/bin`):

```sh
make install PREFIX="$HOME/.local"
```

macOS:

```sh
xcode-select --install
git clone https://github.com/yusrb2/clef.git
cd clef
make build CC=clang
make install PREFIX=/opt/homebrew   # or: sudo make install
```

Windows (PowerShell, with `gcc`/`clang` and `chant` on `PATH`):

```powershell
git clone https://github.com/yusrb2/clef.git
cd clef
python3 scripts/bundle.py
chant build build/clef_bundle.chs --emit-c=build/clef.c
python3 scripts/patch_c.py build/clef.c
cc -std=c99 -Os build/clef.c src/term_posix.c -o clef.exe
```

If `chant` is not at the default path in `Makefile`, pass `CHANT=/path/to/chant`.

---

## Checks & Tests

```sh
make check       # chant check --strict src/main.chs
make fmt-check   # verify 4-space canonical formatting
make test        # 18 Chant unit test suites
make test-pty    # end-to-end PTY keyboard, latency, and RSS check
```

---

## Notes

- Syntax highlighting covers `.chs`, `.c`, `.h`, `.py`, `.rs`, `.js`, `.ts`, `.sh`, `.json`, and `.md` (zero regex, viewport-clipped).
- Folder scanning uses `find` with `-maxdepth 1`; project grep uses `rg` or `grep`.
- Terminal font zoom (`Ctrl+Scroll`) is controlled by your terminal emulator, not by `clef`. Use `Ctrl+Shift+Scroll` or `Ctrl+Shift++/-` when mouse tracking is active.
- `src/term_posix.c` handles both POSIX (`termios`, `SIGWINCH`, `poll` 10 ms, non-blocking `fork`/`pipe`) and Win32 Console VT mode.

---

## Repo Layout

```text
src/
  main.chs         entry point, CLI flags, main loop
  term.chs         raw mode wrapper, escape/mouse parser
  term_posix.c     POSIX & Win32 terminal shim, frame buffer, async pipe
  buffer.chs       SoA piece table, O(1) cached line count, undo/redo, atomic save
  view.chs         viewport, status bar, prompts, key dispatch, welcome
  explorer.chs     rightbar folder explorer, file glyphs, vertical scroll
  palette.chs      quick open & command palette (fuzzy subsequence)
  syntax.chs       zero-regex highlighter (.chs + common languages)
  chs_index.chs    native .chs symbol index & jump-back stack
  complete.chs     autocomplete & snippets
  quickfix.chs     chant check / grep diagnostics panel
  runner.chs       F5/F6 output drawer
  tabs.chs         multi-buffer tabline
  split.chs        horizontal/vertical split state
  edit_utils.chs   auto-indent, smart home, toggle comment, word moves
  selection.chs    multi-line selection
  utf8.chs         UTF-8 width & cursor stepping
  config.chs       flat key=value config loader
  fmt.chs          .chs format-on-save
  grep.chs         project-wide search wrapper
  session.chs      --resume session storage
  recovery.chs     periodic swap backup
  async.chs        non-blocking subprocess wrapper
scripts/
  bundle.py        flattens module imports for C emission
  patch_c.py       installs reusable render arena in generated C
tests/             18 unit test suites + pty_test.py
```
