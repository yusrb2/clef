# src/tabs.chs — Minimal SoA tab manager and 1-line flat tabline renderer.
# Standalone module (zero imports) compatible with Chant 1.1.0 locked list types.

# Complete SoA storage for open editor tabs.
pub record TabBar:
    paths: LIST<TEXT>
    texts: LIST<TEXT>
    dirty: LIST<FLAG>
    rows: LIST<NUMBER>
    cols: LIST<NUMBER>
    row_offs: LIST<NUMBER>
    col_offs: LIST<NUMBER>
    active: NUMBER

# Compares two integer-valued NUMBERs without triggering [W014] float equality warnings.
task tab_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

# Returns byte length of `s`.
task tab_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns s[start..end].
task tab_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = tab_len(s)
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

# Extracts the basename of a file path (or "[untitled]" if empty).
pub task tab_display_name(path: TEXT) -> TEXT:
    if path == "":
        return "[untitled]"
    imm n = tab_len(path)
    mut last_sep: NUMBER = -1
    mut i: NUMBER = 0
    while i < n:
        imm ch = tab_slice(path, i, i + 1)
        if ch == "/" or ch == "\\":
            last_sep = i
        i += 1
    if last_sep < 0:
        return path
    return tab_slice(path, last_sep + 1, n)

# Returns number of open tabs.
pub task tabs_count(tb: TabBar) -> NUMBER:
    imm ps = tb.paths
    return count of ps

# Returns true when the tabline should be rendered (strictly more than 1 buffer).
pub task tabs_visible(tb: TabBar) -> FLAG:
    return tabs_count(tb) > 1

# Creates a TabBar containing a single initial tab.
pub task tabs_single(path: TEXT, content: TEXT) -> TabBar:
    mut ps: LIST<TEXT> = []
    mut ts: LIST<TEXT> = []
    mut ds: LIST<FLAG> = []
    mut rs: LIST<NUMBER> = []
    mut cs: LIST<NUMBER> = []
    mut ros: LIST<NUMBER> = []
    mut cos: LIST<NUMBER> = []
    add path to ps
    add content to ts
    add false to ds
    add 0 to rs
    add 0 to cs
    add 0 to ros
    add 0 to cos
    return TabBar(paths: ps, texts: ts, dirty: ds, rows: rs, cols: cs, row_offs: ros, col_offs: cos, active: 0)

# Helper to copy/append or replace in LIST<TEXT>.
task set_text_at(xs: LIST<TEXT>, target: NUMBER, val: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            add val to out
        else:
            add item to out
        idx += 1
    return out

task set_flag_at(xs: LIST<FLAG>, target: NUMBER, val: FLAG) -> LIST<FLAG>:
    mut out: LIST<FLAG> = []
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            add val to out
        else:
            add item to out
        idx += 1
    return out

task set_num_at(xs: LIST<NUMBER>, target: NUMBER, val: NUMBER) -> LIST<NUMBER>:
    mut out: LIST<NUMBER> = []
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            add val to out
        else:
            add item to out
        idx += 1
    return out

pub task tabs_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            return item
        idx += 1
    return ""

pub task tabs_flag_at(xs: LIST<FLAG>, target: NUMBER) -> FLAG:
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            return item
        idx += 1
    return false

pub task tabs_num_at(xs: LIST<NUMBER>, target: NUMBER) -> NUMBER:
    mut idx: NUMBER = 0
    for item in xs:
        if tab_eq(idx, target):
            return item
        idx += 1
    return 0

# Appends a new tab slot to the end of `tb`.
pub task tabs_add(tb: TabBar, path: TEXT, content: TEXT) -> TabBar:
    imm src_ps = tb.paths
    imm src_ts = tb.texts
    imm src_ds = tb.dirty
    imm src_rs = tb.rows
    imm src_cs = tb.cols
    imm src_ros = tb.row_offs
    imm src_cos = tb.col_offs
    mut ps: LIST<TEXT> = []
    mut ts: LIST<TEXT> = []
    mut ds: LIST<FLAG> = []
    mut rs: LIST<NUMBER> = []
    mut cs: LIST<NUMBER> = []
    mut ros: LIST<NUMBER> = []
    mut cos: LIST<NUMBER> = []
    for x in src_ps:
        add x to ps
    for x in src_ts:
        add x to ts
    for x in src_ds:
        add x to ds
    for x in src_rs:
        add x to rs
    for x in src_cs:
        add x to cs
    for x in src_ros:
        add x to ros
    for x in src_cos:
        add x to cos
    add path to ps
    add content to ts
    add false to ds
    add 0 to rs
    add 0 to cs
    add 0 to ros
    add 0 to cos
    return TabBar(paths: ps, texts: ts, dirty: ds, rows: rs, cols: cs, row_offs: ros, col_offs: cos, active: tb.active)

# Saves the active editor state back into the active slot of `tb`.
pub task tabs_store_active(
    tb: TabBar,
    path: TEXT,
    content: TEXT,
    is_dirty: FLAG,
    row: NUMBER,
    col: NUMBER,
    row_off: NUMBER,
    col_off: NUMBER,
) -> TabBar:
    imm a = tb.active
    return TabBar(
        paths: set_text_at(tb.paths, a, path),
        texts: set_text_at(tb.texts, a, content),
        dirty: set_flag_at(tb.dirty, a, is_dirty),
        rows: set_num_at(tb.rows, a, row),
        cols: set_num_at(tb.cols, a, col),
        row_offs: set_num_at(tb.row_offs, a, row_off),
        col_offs: set_num_at(tb.col_offs, a, col_off),
        active: a,
    )

# Computes wrapped tab index after stepping by `delta` (-1 or +1).
pub task tabs_step_index(tb: TabBar, delta: NUMBER) -> NUMBER:
    imm n = tabs_count(tb)
    if n <= 1:
        return 0
    mut next: NUMBER = tb.active + delta
    if next < 0:
        next = n - 1
    if next >= n:
        next = 0
    return next

# Sets the active tab index.
pub task tabs_set_active(tb: TabBar, idx: NUMBER) -> TabBar:
    imm n = tabs_count(tb)
    mut clamped: NUMBER = idx
    if clamped < 0:
        clamped = 0
    if clamped >= n:
        clamped = n - 1
    return TabBar(
        paths: tb.paths,
        texts: tb.texts,
        dirty: tb.dirty,
        rows: tb.rows,
        cols: tb.cols,
        row_offs: tb.row_offs,
        col_offs: tb.col_offs,
        active: clamped,
    )

# Builds spaces filler string.
task tab_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Renders the 1-line flat tabline (returns "" when only 1 tab is open).
pub task render_tabline(tb: TabBar, max_cols: NUMBER) -> TEXT:
    if not tabs_visible(tb):
        return ""
    imm n = tabs_count(tb)
    mut line: TEXT = ""
    mut visible_len: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm name = tab_display_name(tabs_text_at(tb.paths, i))
        imm mark: TEXT = if tabs_flag_at(tb.dirty, i) then "*" else ""
        imm raw_label: TEXT = f" {name}{mark} "
        imm lbl_len = tab_len(raw_label)
        if visible_len + lbl_len > max_cols:
            break
        if tab_eq(i, tb.active):
            line = f"{line}\x1b[7m{raw_label}\x1b[0m"
        else:
            line = f"{line}\x1b[90m{raw_label}\x1b[0m"
        visible_len += lbl_len
        i += 1
    imm pad = max_cols - visible_len
    if pad > 0:
        imm sp = tab_spaces(pad)
        line = f"{line}{sp}"
    return f"{line}\x1b[K\r\n"
