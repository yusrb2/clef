# src/palette.chs — Lightweight Command Palette & Fuzzy Quick Switcher.
# Standalone module (zero imports): case-insensitive subsequence matcher, no regex.

# Active palette overlay mode.
pub enum PaletteMode:
    Off
    Files
    Commands

# Compares two integer-valued NUMBERs without triggering [W014] float equality warnings.
task pal_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

# Returns byte length of `s`.
task pal_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns s[start..end].
task pal_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = pal_len(s)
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

# Lowercases an ASCII string via Chant's pipe operator.
task to_lower(s: TEXT) -> TEXT:
    imm out: TEXT = s |> lower
    return out

# Returns true if every character of `query` appears in `candidate` in order (case-insensitive).
pub task fuzzy_match(query: TEXT, candidate: TEXT) -> FLAG:
    if query == "":
        return true
    imm q = to_lower(query)
    imm c = to_lower(candidate)
    imm qlen = pal_len(q)
    imm clen = pal_len(c)
    if qlen > clen:
        return false
    mut qi: NUMBER = 0
    mut ci: NUMBER = 0
    while qi < qlen and ci < clen:
        if pal_slice(q, qi, qi + 1) == pal_slice(c, ci, ci + 1):
            qi += 1
        ci += 1
    return pal_eq(qi, qlen)

# Built-in Command Palette actions.
pub task palette_commands() -> LIST<TEXT>:
    mut cmds: LIST<TEXT> = []
    add "Toggle Line Numbers" to cmds
    add "Reload File" to cmds
    add "Switch Line Ending LF/CRLF" to cmds
    add "Toggle Wrap" to cmds
    add "Run chant check" to cmds
    add "Format Document" to cmds
    add "Open Config" to cmds
    add "Open Folder..." to cmds
    add "New File (Ctrl+N)" to cmds
    add "Help / Keybindings" to cmds
    return cmds

# Returns true if a relative path should be hidden from Quick Switcher.
task should_skip_path(p: TEXT) -> FLAG:
    if p starts with "./.git/" or p starts with ".git/":
        return true
    if p starts with "./build/" or p starts with "build/":
        return true
    if p starts with "./target/" or p starts with "target/":
        return true
    if p starts with "./node_modules/" or p starts with "node_modules/":
        return true
    return false

# Strips leading "./" from paths returned by `find .`.
task strip_dot_slash(p: TEXT) -> TEXT:
    if p starts with "./":
        return pal_slice(p, 2, pal_len(p))
    return p

# Returns true if `b` is ASCII '\n' (10).
task pal_is_nl(b: NUMBER) -> FLAG:
    return b > 9.5 and b < 10.5

# Returns true when a relative file path should be listed in Quick Open.
task is_visible_file(line: TEXT) -> FLAG:
    if line == "" or should_skip_path(line):
        return false
    return true

# Finds the index of the next '\n' at or after `from`, or `n` if none.
task pal_next_nl(sl: SLICE, from: NUMBER, n: NUMBER) -> NUMBER:
    mut j: NUMBER = from
    while j < n:
        if pal_is_nl(byte_at(sl, j)):
            return j
        j += 1
    return n

# Scans files in the current directory in O(N), pruning hidden/heavy dirs and capping at 300 entries.
pub task scan_project_files() -> LIST<TEXT>:
    mut files: LIST<TEXT> = []
    capture exec ["find", ".", "-maxdepth", "4", "-mindepth", "1", "(", "-name", ".*", "-o", "-name", "node_modules", "-o", "-name", "target", "-o", "-name", "build", ")", "-prune", "-o", "-type", "f", "-print"] = raw or:
        return files
    imm n = pal_len(raw)
    imm sl = raw[0..]
    mut start: NUMBER = 0
    mut added: NUMBER = 0
    while start < n and added < 300:
        imm nl = pal_next_nl(sl, start, n)
        imm line = pal_slice(raw, start, nl)
        if is_visible_file(line):
            add strip_dot_slash(line) to files
            added += 1
        start = nl + 1
    return files

# Filters `items` by `query` using case-insensitive subsequence matching.
pub task palette_filter(items: LIST<TEXT>, query: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    for item in items:
        if fuzzy_match(query, item):
            add item to out
    return out

# Fetches item at `target` from a LIST<TEXT>, returning "" if out of range.
pub task palette_item_at(items: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in items:
        if pal_eq(idx, target):
            return item
        idx += 1
    return ""

# Builds spaces filler string.
task pal_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Clamps a palette row to `max_cols` and pads with spaces.
task format_palette_row(raw: TEXT, max_cols: NUMBER, inverted: FLAG) -> TEXT:
    mut body: TEXT = raw
    if pal_len(body) > max_cols:
        body = pal_slice(body, 0, max_cols)
    imm pad = max_cols - pal_len(body)
    imm sp = pal_spaces(pad)
    if inverted:
        return f"\x1b[7m{body}{sp}\x1b[0m\x1b[K\r\n"
    return f"\x1b[48;5;236m{body}{sp}\x1b[0m\x1b[K\r\n"

# Renders a compact floating palette overlay at the top of the screen (max 6 visible items).
pub task render_palette_overlay(
    mode: PaletteMode,
    query: TEXT,
    matches: LIST<TEXT>,
    selected: NUMBER,
    max_cols: NUMBER,
) -> TEXT:
    imm label: TEXT = if mode == PaletteMode.Commands then "> " else "File: "
    mut out: TEXT = format_palette_row(f" {label}{query}", max_cols, true)
    imm total = count of matches
    mut shown: NUMBER = total
    if shown > 6:
        shown = 6
    if shown <= 0:
        imm empty_row = format_palette_row("  (no matches)", max_cols, false)
        return f"{out}{empty_row}"
    mut i: NUMBER = 0
    while i < shown:
        imm item = palette_item_at(matches, i)
        imm is_sel = pal_eq(i, selected)
        imm prefix: TEXT = if is_sel then " > " else "   "
        imm row = format_palette_row(f"{prefix}{item}", max_cols, is_sel)
        out = f"{out}{row}"
        i += 1
    return out
