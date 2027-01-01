# clef

Lightweight, fast, zero-dependency terminal text editor written in **Chant (`.chs`)** and compiled to **C99**.

- No `ncurses`, `readline`, or external TUI libraries.
- Pure ANSI escape sequences rendered in a single `write()` batch per frame (flicker-free).
- Minimal POSIX C99 shim (`src/term_posix.c`) strictly for `termios`, `ioctl(TIOCGWINSZ)`, `SIGWINCH`, and raw `read`/`write`.
- Deterministic terminal restoration via Chant `defer` + `#[must_close]` (plus `atexit` backup).

## Structure

```text
clef/
├── src/
│   ├── main.chs        # Entry point, CLI args, main loop
│   ├── term.chs        # Raw mode wrapper, input parser, resize, ANSI writer
│   ├── term_posix.c    # Minimal POSIX termios/ioctl/SIGWINCH/raw I/O shim
│   ├── buffer.chs      # Line-based text buffer, load, atomic save
│   └── view.chs        # Viewport scrolling, gutter, status bar, keybindings
├── tests/
│   └── buffer_test.chs # Unit tests for buffer ops & edge cases
├── Makefile
└── README.md
```

## Build, Check & Test

```bash
make check       # chant check src/main.chs
make test        # chant test tests/buffer_test.chs
make fmt-check   # chant fmt --check ...
make build       # emits build/clef.c and compiles ./clef
```

Override compiler binary if needed:

```bash
make CHANT=chant build
```

## Usage

```bash
./clef                  # Start with an empty untitled buffer
./clef <filename>       # Open an existing file or create a new named buffer
```

## MVP Keybindings

| Key | Action |
|---|---|
| `Ctrl+S` | Save file (atomic `.tmp` + `rename`) |
| `Ctrl+Q` | Quit (prompts once if unsaved changes exist) |
| `Ctrl+G` | Go to line |
| `Ctrl+F` | Find text (forward, wrap-around) |
| Arrows / `Home` / `End` / `PgUp` / `PgDn` | Navigate |
| `Tab` | Insert 4 spaces |
| `Backspace` / `Delete` | Delete char / join lines |
