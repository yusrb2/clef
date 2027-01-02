# clef

Lightweight, zero-dependency terminal text editor and **Chant (`.chs`) Micro-IDE** written in **Chant** and compiled to **C99**.

- Zero external TUI libraries (no `ncurses`, no `readline`, no LSP bloat).
- Static 256 KiB **Per-Frame Scratch Arena** with duplicate-frame skip (`src/term_posix.c`) for zero-`malloc`, flicker-free ANSI rendering.
- **Piece Table (SoA)** buffer with Undo Coalescing/Cap (`500` ops), Redo, Line-Offset Index, and atomic saves (`.tmp` → `rename`).
- Deterministic terminal restoration via Chant `defer` + `#[must_close]`.
- Cross-platform C99 terminal shim:
  - **Linux & macOS:** POSIX `termios`, `SIGWINCH`, `poll()` 20 ms timeout, non-blocking `fork`/`pipe`.
  - **Windows:** Win32 Console VT API (`ENABLE_VIRTUAL_TERMINAL_PROCESSING` / `ENABLE_VIRTUAL_TERMINAL_INPUT`), UTF-8 output, alternate screen, SGR mouse, resize polling, and duplicate-frame skip.

## Usage

```bash
clef                      # Open an empty untitled buffer (with welcome banner)
clef src/main.chs         # Open a single file
clef a.chs b.chs c.chs    # Open multiple files as tabs
clef .                    # Open folder with interactive sidebar explorer
clef --readonly notes.md  # Open read-only ([RO] badge)
clef -R notes.md          # Short read-only flag
clef --resume             # Restore last workspace session for current directory
```

## Keybindings

| Category | Key | Action |
|---|---|---|
| Help | `F1` / `Alt+?` | Open keybinding cheatsheet overlay |
| File | `Ctrl+S` | Atomic save (format-on-save if enabled, mtime conflict guard, auto `chant check`) |
| File | `Ctrl+Q` | Quit (prompts once if unsaved changes exist) |
| Navigation | Arrows / `Home` / `End` / `PgUp` / `PgDn` | Move cursor (UTF-8 aware, Smart Home toggles indent/col 0) |
| Navigation | `Ctrl+G` | Go to line |
| Navigation | `Alt+M` / `Ctrl+]` | Jump to matching bracket `( )`, `[ ]`, `{ }` |
| Editing | `Enter` | Auto-indent newline (configurable via `auto_indent`) |
| Editing | `Tab` | Insert `tab_width` spaces or expand `.chs` snippet (`func`/`task`/`rec`/`impl`/`match`/`for`) |
| Editing | `Ctrl+Z` / `Ctrl+Y` | Undo (coalesced by word) / Redo |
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
| Palette | `Alt+P` | Command Palette (`Toggle Line Numbers`, `Reload File`, `LF/CRLF`, `Toggle Wrap`, `Run chant check`, `Format Document`, `Open Config`, `Help / Keybindings`) |
| Micro-IDE | `F12` / `Alt+.` | Go to definition |
| Micro-IDE | `Shift+F12` | Find all references across `.chs` files |
| Micro-IDE | `F2` | Rename symbol in active buffer (undoable) |
| Micro-IDE | `Alt+K` | Quick info / signature & location in status bar |
| Micro-IDE | `F8` / `Shift+F8` | Jump to next / previous diagnostic |
| Micro-IDE | `Alt+,` | Jump back |
| Micro-IDE | `Ctrl+O` | Document outline popup |
| Micro-IDE | `Ctrl+Space` | Autocomplete popup (builtins + indexed symbols) |
| Micro-IDE | `Ctrl+B` | Run `chant check` and open Quickfix panel |
| Micro-IDE | `F5` / `F6` / `` Ctrl+` `` | Run file / Run tests / Toggle output drawer |
| Mouse | Click / Wheel | Move cursor, switch tabs, select explorer items, scroll |

## Configuration (`~/.config/clef/config`)

Open or auto-generate the config file directly from Command Palette (`Alt+P` → `Open Config`).

Flat `key=value` format (lines starting with `#` are ignored):

```ini
tab_width=4
line_numbers=true
soft_wrap=false
color_column=80
format_on_save=false
sidebar_width=22
auto_pair=true
auto_indent=true
```

Set `color_column=0` to disable the vertical guide.

## Installation

### Prerequisites
- A C99 compiler (`gcc` or `clang`)
- `make` and `python3` (for bundling/building from `.chs` source)
- **Chant compiler** (`chant`) — set `CHANT=/path/to/chant` if it is not at the default path in `Makefile`.

### Linux (Arch / Artix, Debian / Ubuntu, Fedora)

Install build tools (pick your distro):

```bash
# Arch / Artix
sudo pacman -S gcc make python

# Debian / Ubuntu
sudo apt update && sudo apt install -y build-essential python3

# Fedora
sudo dnf install -y gcc make python3
```

Clone, build, and install:

```bash
git clone https://github.com/yusrb2/clef.git
cd clef
make build
```

Install system-wide (`/usr/local/bin/clef`):

```bash
sudo make install
```

Or install for the current user without `sudo` (`~/.local/bin/clef`):

```bash
make install PREFIX="$HOME/.local"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc   # or ~/.zshrc
source ~/.bashrc
```

Verify:

```bash
which clef && clef
```

### macOS (Terminal.app, iTerm2, Ghostty, Kitty)

Install Xcode Command Line Tools (provides `clang`, `make`, and `python3`):

```bash
xcode-select --install
```

Clone, build, and install:

```bash
git clone https://github.com/yusrb2/clef.git
cd clef
make build CC=clang
```

Install to `/usr/local/bin/clef` (Intel Mac) or `/opt/homebrew/bin/clef` (Apple Silicon):

```bash
# Intel Mac
sudo make install

# Apple Silicon (Homebrew prefix)
make install PREFIX=/opt/homebrew
```

Or install without `sudo` to `~/.local/bin`:

```bash
make install PREFIX="$HOME/.local"
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

### Windows (PowerShell / Windows Terminal)

Recommended terminal: **Windows Terminal** (supports full UTF-8, truecolor, SGR mouse, and alternate screen).

1. Install a C99 toolchain (`gcc` via MSYS2/MinGW-w64 or `clang` via LLVM/Scoop):

```powershell
# Option A: Scoop
scoop install gcc make python

# Option B: Winget (LLVM Clang + Python)
winget install -e --id LLVM.LLVM
winget install -e --id Python.Python.3.12
```

2. Clone and build `clef.exe`:

```powershell
git clone https://github.com/yusrb2/clef.git
cd clef

# If build/clef.c is already generated (from Chant):
python scripts/bundle.py
chant build build/clef_bundle.chs --emit-c=build/clef.c
python scripts/patch_c.py build/clef.c
cc -std=c99 -O2 -Wall -Wextra -Wno-unused-function build/clef.c src/term_posix.c -o clef.exe
```

3. Move `clef.exe` to a dedicated folder and add it to your **User `PATH`** (PowerShell):

```powershell
$binDir = "$env:LOCALAPPDATA\Programs\clef"
New-Item -ItemType Directory -Force -Path $binDir | Out-Null
Copy-Item .\clef.exe "$binDir\clef.exe" -Force

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$binDir*") {
    [Environment]::SetEnvironmentVariable("Path", "$userPath;$binDir", "User")
}
```

4. Restart PowerShell / Windows Terminal, then run:

```powershell
clef .
```

### Windows (Git Bash / MSYS2)

```bash
git clone https://github.com/yusrb2/clef.git
cd clef
cc -std=c99 -O2 -Wall -Wextra -Wno-unused-function build/clef.c src/term_posix.c -o clef.exe
mkdir -p "$HOME/.local/bin" && cp clef.exe "$HOME/.local/bin/clef.exe"
```

## Development & Verification

```bash
make check       # chant check --strict src/main.chs
make test        # run all 18 unit test suites (tests/*_test.chs)
make test-pty    # end-to-end PTY keyboard, auto-pair, undo, latency & RSS test
make fmt-check   # verify canonical 4-space formatting
make build       # emit build/clef.c, patch render arena, and compile ./clef
bash tests/stress_bench.sh
```

## License

MIT — see [LICENSE](LICENSE).
