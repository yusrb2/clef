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

# Built-in Command Palette actions (most-used IDE actions first).
pub task palette_commands() -> LIST<TEXT>:
    mut cmds: LIST<TEXT> = []
    add "Open Folder..." to cmds
    add "Toggle Explorer (Ctrl+E)" to cmds
    add "New File (Ctrl+N)" to cmds
    add "Help / Keybindings" to cmds
    add "Toggle Line Numbers" to cmds
    add "Toggle Wrap" to cmds
    add "Switch Line Ending LF/CRLF" to cmds
    add "Reload File" to cmds
    add "Run chant check" to cmds
    add "Format Document" to cmds
    add "Open Config" to cmds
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

# Repeats `ch` exactly `n` times.
task pal_repeat(ch: TEXT, n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out}{ch}"
        rem -= 1
    return out

# Counts UTF-8 codepoints (skipping continuation bytes 0x80..0xBF) so box borders align.
task pal_display_len(s: TEXT) -> NUMBER:
    imm n = pal_len(s)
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
task pal_truncate_cols(s: TEXT, max_cols: NUMBER) -> TEXT:
    if max_cols <= 0:
        return ""
    imm n = pal_len(s)
    imm sl = s[0..]
    mut cols: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm b = byte_at(sl, i)
        imm is_lead = b < 128 or b >= 192
        if is_lead and cols >= max_cols:
            return pal_slice(s, 0, i)
        if is_lead:
            cols += 1
        i += 1
    return s

# Renders one framed interior row inside the floating modal card.
task format_modal_row(raw: TEXT, inner_w: NUMBER, col0: NUMBER, row_num: NUMBER, is_sel: FLAG, is_dim: FLAG) -> TEXT:
    imm body: TEXT = pal_truncate_cols(raw, inner_w)
    mut pad: NUMBER = inner_w - pal_display_len(body)
    if pad < 0:
        pad = 0
    imm sp = pal_spaces(pad)
    if is_sel:
        return f"\x1b[{row_num};{col0}H\x1b[38;5;179m│\x1b[0m\x1b[48;5;238;1;38;5;223m{body}{sp}\x1b[0m\x1b[38;5;179m│\x1b[0m"
    if is_dim:
        return f"\x1b[{row_num};{col0}H\x1b[38;5;179m│\x1b[0m\x1b[48;5;235;38;5;244m{body}{sp}\x1b[0m\x1b[38;5;179m│\x1b[0m"
    return f"\x1b[{row_num};{col0}H\x1b[38;5;179m│\x1b[0m\x1b[48;5;235;38;5;252m{body}{sp}\x1b[0m\x1b[38;5;179m│\x1b[0m"

# Exact integer floor(x / 2) so ANSI cursor coordinates never contain ".5".
task pal_half_floor(x: NUMBER) -> NUMBER:
    mut rem: NUMBER = x
    mut acc: NUMBER = 0
    while rem >= 2:
        rem -= 2
        acc += 1
    return acc

# Renders a sleek centered floating modal card (used by Palette, Quick Open, Outline, Complete, Help).
pub task render_palette_overlay(
    mode: PaletteMode,
    query: TEXT,
    matches: LIST<TEXT>,
    selected: NUMBER,
    max_cols: NUMBER,
) -> TEXT:
    mut box_w: NUMBER = 64
    if max_cols - 4 < box_w:
        box_w = max_cols - 4
    if box_w < 24:
        box_w = 24
    imm inner_w: NUMBER = box_w - 2
    mut col0: NUMBER = pal_half_floor(max_cols - box_w) + 1
    if col0 < 1:
        col0 = 1
    imm rule = pal_repeat("─", inner_w)
    imm label: TEXT = if mode == PaletteMode.Commands then " > " else " File: "
    imm hdr_txt: TEXT = f"{label}{query}"
    imm hdr_body: TEXT = pal_truncate_cols(hdr_txt, inner_w)
    mut hdr_pad: NUMBER = inner_w - pal_display_len(hdr_body)
    if hdr_pad < 0:
        hdr_pad = 0
    mut out: TEXT = f"\x1b[2;{col0}H\x1b[38;5;179m╭{rule}╮\x1b[0m"
    out = f"{out}\x1b[3;{col0}H\x1b[38;5;179m│\x1b[0m\x1b[48;5;236;1;38;5;223m{hdr_body}{pal_spaces(hdr_pad)}\x1b[0m\x1b[38;5;179m│\x1b[0m"
    out = f"{out}\x1b[4;{col0}H\x1b[38;5;179m├\x1b[38;5;238m{rule}\x1b[38;5;179m┤\x1b[0m"
    imm total = count of matches
    imm win_size: NUMBER = 12
    mut shown: NUMBER = total
    if shown > win_size:
        shown = win_size
    if shown <= 0:
        imm empty_row = format_modal_row("   (no matches)", inner_w, col0, 5, false, true)
        imm ftr = format_modal_row("   Esc Close", inner_w, col0, 6, false, true)
        return f"{out}{empty_row}{ftr}\x1b[7;{col0}H\x1b[38;5;179m╰{rule}╯\x1b[0m"
    mut start_idx: NUMBER = 0
    if selected >= win_size:
        start_idx = selected - win_size + 1
    if start_idx + shown > total:
        start_idx = total - shown
    if start_idx < 0:
        start_idx = 0
    mut i: NUMBER = 0
    while i < shown:
        imm idx = start_idx + i
        imm item = palette_item_at(matches, idx)
        imm is_sel = pal_eq(idx, selected)
        imm prefix: TEXT = if is_sel then " ▸ " else "   "
        imm row = format_modal_row(f"{prefix}{item}", inner_w, col0, 5 + i, is_sel, false)
        out = f"{out}{row}"
        i += 1
    imm div_r = 5 + shown
    imm ftr_r = 6 + shown
    imm bot_r = 7 + shown
    out = f"{out}\x1b[{div_r};{col0}H\x1b[38;5;179m├\x1b[38;5;238m{rule}\x1b[38;5;179m┤\x1b[0m"
    imm ftr = format_modal_row(f"  ↑↓ Navigate   Enter Select   Esc Close   ({total} items)", inner_w, col0, ftr_r, false, true)
    return f"{out}{ftr}\x1b[{bot_r};{col0}H\x1b[38;5;179m╰{rule}╯\x1b[0m"
