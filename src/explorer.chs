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

task ex_push_if_visible(xs: LIST<TEXT>, raw: TEXT) -> LIST<TEXT>:
    if raw == "" or ex_skip(raw):
        return xs
    imm clean: TEXT = if raw starts with "./" then ex_slice(raw, 2, ex_len(raw)) else raw
    mut out: LIST<TEXT> = []
    for item in xs:
        add item to out
    add clean to out
    return out

# Scans files under `root_dir` using shell-free `capture exec ["find", ...]`.
pub task explorer_scan_dir(root_dir: TEXT) -> LIST<TEXT>:
    imm dir: TEXT = if root_dir == "" then "." else root_dir
    mut out: LIST<TEXT> = []
    capture exec ["find", dir, "-maxdepth", "3", "-type", "f"] = raw or:
        return out
    imm n = ex_len(raw)
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if ex_slice(raw, i, i + 1) == "\n":
            out = ex_push_if_visible(out, ex_slice(raw, start, i))
            start = i + 1
        i += 1
    if start < n:
        out = ex_push_if_visible(out, ex_slice(raw, start, n))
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

# Renders a single row of the collapsible left sidebar (fixed width `w`, default 22).
pub task explorer_render_row(ex: ExplorerState, row_idx: NUMBER, w: NUMBER) -> TEXT:
    if not ex.open:
        return ""
    if ex_eq(row_idx, 0):
        imm hdr = ex_slice(" FILES", 0, w)
        imm sp = ex_spaces(w - ex_len(hdr))
        return f"\x1b[7m{hdr}{sp}\x1b[0m\x1b[90m|\x1b[0m"
    imm item_idx = row_idx - 1
    imm es = ex.entries
    imm total = count of es
    if item_idx >= total:
        imm sp = ex_spaces(w)
        return f"{sp}\x1b[90m|\x1b[0m"
    imm raw_name = explorer_text_at(es, item_idx)
    mut label: TEXT = f" {raw_name}"
    if ex_len(label) > w:
        label = ex_slice(label, 0, w)
    imm sp = ex_spaces(w - ex_len(label))
    if ex_eq(item_idx, ex.selected):
        return f"\x1b[7m{label}{sp}\x1b[0m\x1b[90m|\x1b[0m"
    return f"{label}{sp}\x1b[90m|\x1b[0m"
