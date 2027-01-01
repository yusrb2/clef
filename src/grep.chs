# src/grep.chs — Project-wide grep across .chs files (uses grep -rn, zero shell injection).
# Standalone module (zero imports).

task gr_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task gr_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = gr_len(s)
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

# Runs project-wide search for `query` across `*.chs` files via shell-free `capture exec`.
# Returns raw `path:line:text` lines separated by '\n'.
pub task grep_project_raw(query: TEXT) -> TEXT:
    if query == "":
        return ""
    capture exec ["grep", "-rn", "--include=*.chs", query, "."] = out or:
        return ""
    return out

# Normalizes grep output (`./src/a.chs:12:foo`) into `src/a.chs:12:1:foo` for Quickfix parsing.
pub task grep_to_quickfix_text(raw: TEXT) -> TEXT:
    imm n = gr_len(raw)
    mut out: TEXT = ""
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm ch = gr_slice(raw, i, i + 1)
        if ch == "\n":
            out = append_grep_line(out, gr_slice(raw, start, i))
            start = i + 1
        i += 1
    if start < n:
        out = append_grep_line(out, gr_slice(raw, start, n))
    return out

task append_grep_line(acc: TEXT, raw_line: TEXT) -> TEXT:
    imm norm = normalize_grep_line(raw_line)
    if norm == "":
        return acc
    return f"{acc}{norm}\n"

task normalize_grep_line(raw: TEXT) -> TEXT:
    mut line: TEXT = raw
    if line starts with "./":
        line = gr_slice(line, 2, gr_len(line))
    if line starts with "build/" or line starts with ".git/":
        return ""
    imm n = gr_len(line)
    mut c1: NUMBER = -1
    mut c2: NUMBER = -1
    mut i: NUMBER = 0
    while i < n:
        imm ch = gr_slice(line, i, i + 1)
        if ch == ":" and c1 >= 0 and c2 < 0:
            c2 = i
            break
        if ch == ":" and c1 < 0:
            c1 = i
        i += 1
    if c1 <= 0 or c2 <= c1 + 1:
        return ""
    imm fp = gr_slice(line, 0, c1)
    imm ln = gr_slice(line, c1 + 1, c2)
    imm txt = trim gr_slice(line, c2 + 1, n)
    return f"{fp}:{ln}:1:{txt}"
