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

# Returns true if byte `b` is ASCII '\n' (10).
task gr_is_nl(b: NUMBER) -> FLAG:
    return b > 9.5 and b < 10.5

# Finds the index of the next '\n' at or after `from`, or `n` if none.
task gr_next_nl(sl: SLICE, from: NUMBER, n: NUMBER) -> NUMBER:
    mut j: NUMBER = from
    while j < n:
        if gr_is_nl(byte_at(sl, j)):
            return j
        j += 1
    return n

# Runs project-wide search for `query` across `*.chs` files via shell-free `capture exec`.
# Returns raw `path:line:text` lines separated by '\n', excluding heavy/hidden dirs.
pub task grep_project_raw(query: TEXT) -> TEXT:
    if query == "":
        return ""
    capture exec ["grep", "-rn", "--exclude-dir=.git", "--exclude-dir=.cache", "--exclude-dir=.local", "--exclude-dir=build", "--exclude-dir=target", "--exclude-dir=node_modules", "--include=*.chs", query, "."] = out or:
        return ""
    return out

# Normalizes grep output (`./src/a.chs:12:foo`) into `src/a.chs:12:1:foo` for Quickfix parsing.
pub task grep_to_quickfix_text(raw: TEXT) -> TEXT:
    imm n = gr_len(raw)
    imm sl = raw[0..]
    mut out: TEXT = ""
    mut start: NUMBER = 0
    mut added: NUMBER = 0
    while start < n and added < 200:
        imm nl = gr_next_nl(sl, start, n)
        out = append_grep_line(out, gr_slice(raw, start, nl))
        start = nl + 1
        added += 1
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
