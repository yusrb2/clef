# clef

Lightweight, zero-dependency terminal text editor and **Chant (`.chs`) Micro-IDE** written in **Chant** and compiled to **C99**.

- Zero external TUI libraries (no `ncurses`, no `readline`, no LSP bloat).
- Static 256 KiB **Per-Frame Scratch Arena** (`src/term_posix.c`) for zero-`malloc` ANSI rendering.
- **Piece Table (SoA)** buffer with Undo/Redo, Line-Offset Index, and atomic saves (`.tmp` → `rename`).
- Deterministic terminal restoration via Chant `defer` + `#[must_close]`.
- Cross-platform C99 terminal shim (POSIX `termios`/`SIGWINCH`/`fork`/`pipe` on Linux, Win32 Console VT API on Windows).

## Usage

```bash
./clef                      # Open an empty untitled buffer
./clef src/main.chs         # Open a single file
./clef a.chs b.chs c.chs    # Open multiple files as tabs
./clef .                    # Open folder with interactive sidebar explorer
./clef --readonly notes.md  # Open read-only ([RO] badge)
./clef -R notes.md          # Short read-only flag
./clef --resume             # Restore last workspace session for current directory
```

## Keybindings

| Category | Key | Action |
|---|---|---|
| File | `Ctrl+S` | Atomic save (format-on-save if enabled, mtime conflict guard, auto `chant check`) |
| File | `Ctrl+Q` | Quit (prompts once if unsaved changes exist) |
| Navigation | Arrows / `Home` / `End` / `PgUp` / `PgDn` | Move cursor (UTF-8 aware, Smart Home toggles indent/col 0) |
| Navigation | `Ctrl+G` | Go to line |
| Navigation | `Alt+M` / `Ctrl+]` | Jump to matching bracket `( )`, `[ ]`, `{ }` |
| Editing | `Enter` | Auto-indent newline (inherits leading whitespace) |
| Editing | `Tab` | Insert `tab_width` spaces or expand `.chs` snippet (`func`/`task`/`rec`/`impl`/`match`/`for`) |
| Editing | `Ctrl+Z` / `Ctrl+Y` | Undo / Redo |
| Editing | `Ctrl+/` | Toggle line comment (`#` or `//` by extension) |
| Editing | `Ctrl+J` | Join current line with next line |
| Editing | `Ctrl+D` | Select word / jump to next occurrence |
| Selection | `Shift+Arrows` | Extend multi-line selection |
| Clipboard | `Ctrl+C` / `Ctrl+X` / `Ctrl+V` | Copy (with OSC 52 helper) / Cut / Paste |
| Search | `Ctrl+F` | Find text forward (wrap-around) |
| Search | `Ctrl+H` | Interactive Search & Replace (`y`/`n`/`a`/`Esc`) |
| Search | `Alt+F` | Project-wide `.chs` grep into Quickfix panel |
| Tabs & Split | `Alt+Left`/`Alt+Right` or `Ctrl+PgUp`/`Ctrl+PgDn` | Switch tab |
| Tabs & Split | `Ctrl+W` then `v` / `s` / `w` / `q` | Vertical split / Horizontal split / Switch pane / Close split |
| Explorer | `Ctrl+E` | Toggle sidebar file explorer (auto-hides if width < 60 cols) |
| Palette | `Ctrl+P` | Fuzzy Quick Open file switcher |
| Palette | `Alt+P` | Command Palette (`Toggle Line Numbers`, `Reload File`, `LF/CRLF`, `Toggle Wrap`, `Run chant check`, `Format Document`) |
| Micro-IDE | `F12` / `Alt+.` | Go to definition |
| Micro-IDE | `Alt+,` | Jump back |
| Micro-IDE | `Ctrl+O` | Document outline popup |
| Micro-IDE | `Ctrl+Space` | Autocomplete popup (builtins + indexed symbols) |
| Micro-IDE | `Ctrl+B` | Run `chant check` and open Quickfix panel |
| Micro-IDE | `F5` / `F6` / `` Ctrl+` `` | Run file / Run tests / Toggle output drawer |

## Configuration (`~/.config/clef/config`)

Flat `key=value` format (lines starting with `#` are ignored):

```ini
tab_width=4
line_numbers=true
soft_wrap=false
color_column=80
format_on_save=false
sidebar_width=22
```

Set `color_column=0` to disable the vertical guide.

## Build, Test & Install

```bash
make check       # chant check --strict src/main.chs
make test        # run all unit test suites (tests/*_test.chs)
make fmt-check   # verify canonical 4-space formatting
make build       # emit build/clef.c and compile ./clef
bash tests/stress_bench.sh
```

Install on Linux:

```bash
sudo install -m 755 clef /usr/local/bin/clef
```

Install on Windows (with MinGW/clang C99 toolchain):

```powershell
cc -std=c99 -O2 build/clef.c src/term_posix.c -o clef.exe
# Move clef.exe into a directory listed in %PATH%
```

## License

MIT — see [LICENSE](LICENSE).
