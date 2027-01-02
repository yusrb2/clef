# src/explorer.chs — Minimal collapsible project explorer sidebar (~22 cols, Ctrl+E).
# Standalone module (zero imports).

pub record ExplorerState:
    open: FLAG
    selected: NUMBER
    entries: LIST<TEXT>

task ex_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

task ex_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task ex_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = ex_len(s)
    mut lo: NUMBER = start
    mut hi: NUMBER = end
    if lo < 0:
        lo = 0
    if hi > n:
        hi = n
    if hi <= lo:
        return ""
    imm out: TEXT = f"{s[lo..hi]}"
    return out

pub task explorer_empty() -> ExplorerState:
    imm es: LIST<TEXT> = []
    return ExplorerState(open: false, selected: 0, entries: es)

pub task explorer_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if ex_eq(idx, target):
            return item
        idx += 1
    return ""

task ex_skip(p: TEXT) -> FLAG:
    if p starts with "./.git/" or p starts with ".git/":
        return true
    if p starts with "./build/" or p starts with "build/":
        return true
    if p starts with "./target/" or p starts with "target/":
        return true
    if p == "./clef" or p == "clef":
        return true
    return false

# Returns true if byte `b` is ASCII '\n' (10).
task ex_is_nl(b: NUMBER) -> FLAG:
    return b > 9.5 and b < 10.5

# Finds the index of the next '\n' at or after `from`, or `n` if none.
task ex_next_nl(sl: SLICE, from: NUMBER, n: NUMBER) -> NUMBER:
    mut j: NUMBER = from
    while j < n:
        if ex_is_nl(byte_at(sl, j)):
            return j
        j += 1
    return n

# Returns true when a path returned by `find` should be displayed in the sidebar.
task ex_is_visible(raw: TEXT) -> FLAG:
    if raw == "" or ex_skip(raw):
        return false
    return true

# Scans files under `root_dir` in O(N), pruning hidden/heavy dirs and capping at 300 entries.
pub task explorer_scan_dir(root_dir: TEXT) -> LIST<TEXT>:
    imm dir: TEXT = if root_dir == "" then "." else root_dir
    mut out: LIST<TEXT> = []
    capture exec ["find", dir, "-maxdepth", "3", "-mindepth", "1", "(", "-name", ".*", "-o", "-name", "node_modules", "-o", "-name", "target", "-o", "-name", "build", ")", "-prune", "-o", "-type", "f", "-print"] = raw or:
        return out
    imm n = ex_len(raw)
    imm sl = raw[0..]
    mut start: NUMBER = 0
    mut added: NUMBER = 0
    while start < n and added < 300:
        imm nl = ex_next_nl(sl, start, n)
        imm line = ex_slice(raw, start, nl)
        if ex_is_visible(line):
            imm clean: TEXT = if line starts with "./" then ex_slice(line, 2, ex_len(line)) else line
            add clean to out
            added += 1
        start = nl + 1
    return out

# Scans project files in current directory (`.`).
pub task explorer_scan() -> LIST<TEXT>:
    return explorer_scan_dir(".")

# Returns true if terminal width is large enough to display the sidebar cleanly (>= 60 cols).
pub task explorer_fits_terminal(term_cols: NUMBER) -> FLAG:
    return term_cols >= 60

pub task explorer_toggle(ex: ExplorerState) -> ExplorerState:
    if ex.open:
        return ExplorerState(open: false, selected: ex.selected, entries: ex.entries)
    return ExplorerState(open: true, selected: 0, entries: explorer_scan())

pub task explorer_step(ex: ExplorerState, delta: NUMBER) -> ExplorerState:
    imm es = ex.entries
    imm n = count of es
    if n <= 0:
        return ex
    mut sel: NUMBER = ex.selected + delta
    if sel < 0:
        sel = n - 1
    if sel >= n:
        sel = 0
    return ExplorerState(open: ex.open, selected: sel, entries: ex.entries)

task ex_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Renders a single row of the collapsible right sidebar (divider on left edge, width `w`).
pub task explorer_render_row(ex: ExplorerState, row_idx: NUMBER, w: NUMBER) -> TEXT:
    if not ex.open:
        return ""
    if ex_eq(row_idx, 0):
        imm hdr = ex_slice(" EXPLORER", 0, w)
        imm sp = ex_spaces(w - ex_len(hdr))
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;236;1;38;5;73m{hdr}{sp}\x1b[0m"
    imm item_idx = row_idx - 1
    imm es = ex.entries
    imm total = count of es
    if item_idx >= total:
        imm sp = ex_spaces(w)
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234m{sp}\x1b[0m"
    imm raw_name = explorer_text_at(es, item_idx)
    mut label: TEXT = f" {raw_name}"
    if ex_len(label) > w:
        label = ex_slice(label, 0, w)
    imm sp = ex_spaces(w - ex_len(label))
    if ex_eq(item_idx, ex.selected):
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;24;1;38;5;255m{label}{sp}\x1b[0m"
    return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;250m{label}{sp}\x1b[0m"
