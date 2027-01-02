# src/explorer.chs — Minimal collapsible project explorer sidebar (~22 cols, Ctrl+E).
# Standalone module (zero imports).

pub record ExplorerState:
    open: FLAG
    selected: NUMBER
    entries: LIST<TEXT>
    root_dir: TEXT
    scroll_off: NUMBER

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
    return ExplorerState(open: false, selected: 0, entries: es, root_dir: ".", scroll_off: 0)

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

# Strips leading "./" or directory prefix so only the entry name is shown cleanly.
task ex_basename(p: TEXT) -> TEXT:
    imm n = ex_len(p)
    mut last_slash: NUMBER = -1
    mut i: NUMBER = 0
    while i < n:
        if ex_slice(p, i, i + 1) == "/":
            last_slash = i
        i += 1
    if last_slash >= 0 and last_slash + 1 < n:
        return ex_slice(p, last_slash + 1, n)
    return p

# Counts UTF-8 codepoints (skipping continuation bytes 0x80..0xBF).
task ex_display_len(s: TEXT) -> NUMBER:
    imm n = ex_len(s)
    imm sl = s[0..]
    mut cols: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm b = byte_at(sl, i)
        if b < 128 or b >= 192:
            cols += 1
        i += 1
    return cols

# Truncates `s` to at most `max_cols` UTF-8 codepoints without splitting multi-byte chars.
task ex_truncate_cols(s: TEXT, max_cols: NUMBER) -> TEXT:
    if max_cols <= 0:
        return ""
    imm n = ex_len(s)
    imm sl = s[0..]
    mut cols: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm b = byte_at(sl, i)
        imm is_lead = b < 128 or b >= 192
        if is_lead and cols >= max_cols:
            return ex_slice(s, 0, i)
        if is_lead:
            cols += 1
        i += 1
    return s

# Appends lines from `find` output to `out`, optionally tagging entries with trailing '/'.
task ex_append_find_lines(raw: TEXT, is_dir: FLAG, out: LIST<TEXT>, limit: NUMBER) -> LIST<TEXT>:
    mut acc: LIST<TEXT> = out
    imm n = ex_len(raw)
    imm sl = raw[0..]
    mut start: NUMBER = 0
    mut added: NUMBER = count of acc
    while start < n and added < limit:
        imm nl = ex_next_nl(sl, start, n)
        imm line = ex_slice(raw, start, nl)
        if ex_is_visible(line):
            imm clean: TEXT = if line starts with "./" then ex_slice(line, 2, ex_len(line)) else line
            imm tagged: TEXT = if is_dir then f"{clean}/" else clean
            add tagged to acc
            added += 1
        start = nl + 1
    return acc

# Lowercases an ASCII byte code for case-insensitive alphabetical sorting.
task ex_lower_byte(b: NUMBER) -> NUMBER:
    if b > 64.5 and b < 90.5:
        return b + 32
    return b

# Returns true if `a` sorts strictly before `b` (case-insensitive, byte order).
task ex_str_lt(a: TEXT, b: TEXT) -> FLAG:
    imm na = ex_len(a)
    imm nb = ex_len(b)
    imm sla = a[0..]
    imm slb = b[0..]
    mut i: NUMBER = 0
    while i < na and i < nb:
        imm ba = ex_lower_byte(byte_at(sla, i))
        imm bb = ex_lower_byte(byte_at(slb, i))
        if ba < bb:
            return true
        if ba > bb:
            return false
        i += 1
    return na < nb

# Inserts `item` into already-sorted `sorted` list in ascending alphabetical order.
task ex_insert_sorted(sorted: LIST<TEXT>, item: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    mut placed: FLAG = false
    for cur in sorted:
        if not placed and ex_str_lt(item, cur):
            add item to out
            placed = true
        add cur to out
    if not placed:
        add item to out
    return out

# Sorts a list of paths alphabetically (case-insensitive, zero external subprocess).
pub task explorer_sort_entries(xs: LIST<TEXT>) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    for item in xs:
        out = ex_insert_sorted(out, item)
    return out

# Scans only the opened folder (`-maxdepth 1`) in 2 fast subprocesses (sorted dirs first, then files).
pub task explorer_scan_dir(root_dir: TEXT) -> LIST<TEXT>:
    imm dir: TEXT = if root_dir == "" then "." else root_dir
    mut out: LIST<TEXT> = []
    add "../" to out
    mut dirs_only: LIST<TEXT> = []
    capture exec ["find", dir, "-maxdepth", "1", "-mindepth", "1", "(", "-name", ".*", "-o", "-name", "node_modules", "-o", "-name", "target", "-o", "-name", "build", ")", "-prune", "-o", "-type", "d", "-print"] = dirs_raw or:
        return out
    dirs_only = explorer_sort_entries(ex_append_find_lines(dirs_raw, true, dirs_only, 300))
    for d in dirs_only:
        add d to out
    mut files_only: LIST<TEXT> = []
    capture exec ["find", dir, "-maxdepth", "1", "-mindepth", "1", "(", "-name", ".*", "-o", "-name", "node_modules", "-o", "-name", "target", "-o", "-name", "build", ")", "-prune", "-o", "-type", "f", "-print"] = files_raw or:
        return out
    files_only = explorer_sort_entries(ex_append_find_lines(files_raw, false, files_only, 300))
    for f_item in files_only:
        add f_item to out
    return out

# Returns true when `path` is a directory (portable POSIX `test -d`).
pub task explorer_is_dir(path: TEXT) -> FLAG:
    if path == "":
        return false
    capture exec ["test", "-d", path] = _ok or:
        return false
    return true

# Formats the sidebar header from an opened folder path (defaults to "EXPLORER").
pub task explorer_header_title(folder_path: TEXT) -> TEXT:
    if folder_path == "" or folder_path == ".":
        return "EXPLORER"
    return ex_basename(folder_path)

# Scans project files in current directory (`.`).
pub task explorer_scan() -> LIST<TEXT>:
    return explorer_scan_dir(".")

# Returns true if terminal width is large enough to display the sidebar cleanly (>= 60 cols).
pub task explorer_fits_terminal(term_cols: NUMBER) -> FLAG:
    return term_cols >= 60

# Returns the parent directory of `p` (never empty; falls back to "/").
pub task explorer_parent_dir(p: TEXT) -> TEXT:
    imm n = ex_len(p)
    mut end: NUMBER = n
    if end > 1 and ex_slice(p, end - 1, end) == "/":
        end -= 1
    if end == 0 or ex_slice(p, 0, end) == ".":
        return ".."
    if ex_slice(p, 0, end) == "..":
        return "../.."
    mut last_slash: NUMBER = -1
    mut i: NUMBER = 0
    while i < end:
        if ex_slice(p, i, i + 1) == "/":
            last_slash = i
        i += 1
    if last_slash < 0:
        return "."
    if last_slash == 0:
        return "/"
    return ex_slice(p, 0, last_slash)

pub task explorer_toggle(ex: ExplorerState) -> ExplorerState:
    if ex.open:
        return ExplorerState(open: false, selected: ex.selected, entries: ex.entries, root_dir: ex.root_dir, scroll_off: ex.scroll_off)
    imm dir: TEXT = if ex.root_dir == "" then "." else ex.root_dir
    return ExplorerState(open: true, selected: 0, entries: explorer_scan_dir(dir), root_dir: dir, scroll_off: 0)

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
    return ExplorerState(open: ex.open, selected: sel, entries: ex.entries, root_dir: ex.root_dir, scroll_off: ex.scroll_off)

# Scrolls the rightbar entry list vertically, clamped cleanly to [0 .. max(0, total - 1)].
pub task explorer_scroll(ex: ExplorerState, delta: NUMBER) -> ExplorerState:
    imm es = ex.entries
    imm n = count of es
    if n <= 1:
        return ex
    mut next_off: NUMBER = ex.scroll_off + delta
    if next_off < 0:
        next_off = 0
    if next_off >= n:
        next_off = n - 1
    return ExplorerState(open: ex.open, selected: ex.selected, entries: ex.entries, root_dir: ex.root_dir, scroll_off: next_off)

task ex_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Renders a single row of the collapsible right sidebar (divider on left edge, width `w`).
pub task explorer_render_row_titled_h(ex: ExplorerState, row_idx: NUMBER, w: NUMBER, title: TEXT, max_rows: NUMBER) -> TEXT:
    if not ex.open:
        return ""
    if ex_eq(row_idx, 0):
        imm hdr_raw: TEXT = if title == "" then " ≡ EXPLORER" else f" ≡ {title}"
        imm hdr = ex_truncate_cols(hdr_raw, w)
        imm sp = ex_spaces(w - ex_display_len(hdr))
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;236;1;38;5;75m{hdr}{sp}\x1b[0m"
    if ex_eq(row_idx, 1):
        imm bar_raw = ex_truncate_cols(" +New   Open   Hide", w)
        imm bar_sp = ex_spaces(w - ex_display_len(bar_raw))
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;235;38;5;250m{bar_raw}{bar_sp}\x1b[0m"
    if ex_eq(row_idx, 2):
        imm rule = ex_repeat("─", w)
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;238m{rule}\x1b[0m"
    imm es = ex.entries
    imm total = count of es
    if max_rows >= 6 and ex_eq(row_idx, max_rows - 2):
        imm rule = ex_repeat("─", w)
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;238m{rule}\x1b[0m"
    if max_rows >= 6 and ex_eq(row_idx, max_rows - 1):
        imm ftr_raw = ex_truncate_cols(f" {total} items · .chs", w)
        imm ftr_sp = ex_spaces(w - ex_display_len(ftr_raw))
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;235;38;5;242m{ftr_raw}{ftr_sp}\x1b[0m"
    imm item_idx = ex.scroll_off + (row_idx - 3)
    if item_idx >= total:
        imm sp = ex_spaces(w)
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234m{sp}\x1b[0m"
    imm raw_path = explorer_text_at(es, item_idx)
    imm is_dir_entry = raw_path ends with "/"
    imm trimmed_path: TEXT = if is_dir_entry then ex_slice(raw_path, 0, ex_len(raw_path) - 1) else raw_path
    imm raw_name = ex_basename(trimmed_path)
    imm is_chs_entry = raw_name ends with ".chs"
    imm is_doc_entry = (raw_name ends with ".md") or (raw_name ends with ".json") or (raw_name ends with ".toml")
    mut glyph: TEXT = "·"
    if is_dir_entry:
        glyph = "▸"
    if is_chs_entry:
        glyph = "◆"
    if is_doc_entry:
        glyph = "▫"
    imm label: TEXT = ex_truncate_cols(f" {glyph} {raw_name}", w)
    mut pad: NUMBER = w - ex_display_len(label)
    if pad < 0:
        pad = 0
    imm sp = ex_spaces(pad)
    if ex_eq(item_idx, ex.selected):
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;24;1;38;5;255m{label}{sp}\x1b[0m"
    if is_dir_entry:
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;1;38;5;111m{label}{sp}\x1b[0m"
    if is_chs_entry:
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;75m{label}{sp}\x1b[0m"
    if is_doc_entry:
        return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;246m{label}{sp}\x1b[0m"
    return f"\x1b[38;5;238m│\x1b[0m\x1b[48;5;234;38;5;250m{label}{sp}\x1b[0m"

# Repeats `ch` exactly `n` times.
task ex_repeat(ch: TEXT, n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out}{ch}"
        rem -= 1
    return out

# Renders a single row with a custom title and no pinned footer.
pub task explorer_render_row_titled(ex: ExplorerState, row_idx: NUMBER, w: NUMBER, title: TEXT) -> TEXT:
    return explorer_render_row_titled_h(ex, row_idx, w, title, 0)

# Renders a single row with the default "EXPLORER" header title.
pub task explorer_render_row(ex: ExplorerState, row_idx: NUMBER, w: NUMBER) -> TEXT:
    return explorer_render_row_titled(ex, row_idx, w, "EXPLORER")
