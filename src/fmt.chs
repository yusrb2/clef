# src/fmt.chs — Lightweight .chs auto-formatter and 4-space indentation guard.
# Standalone module (zero imports).

task fm_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task fm_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = fm_len(s)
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

# Replaces hard tabs with 4 spaces.
pub task fmt_tabs_to_spaces(line: TEXT) -> TEXT:
    imm n = fm_len(line)
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n:
        imm ch = fm_slice(line, i, i + 1)
        if ch == "\t":
            out = f"{out}    "
        else:
            out = f"{out}{ch}"
        i += 1
    return out

# Strips trailing spaces and tabs from the end of a single line.
pub task fmt_trim_trailing(line: TEXT) -> TEXT:
    mut end: NUMBER = fm_len(line)
    while end > 0:
        imm ch = fm_slice(line, end - 1, end)
        if ch != " " and ch != "\t":
            return fm_slice(line, 0, end)
        end -= 1
    return ""

# Formats a single line (tabs -> 4 spaces, strip trailing whitespace).
pub task fmt_line(line: TEXT) -> TEXT:
    return fmt_trim_trailing(fmt_tabs_to_spaces(line))

# Returns true if leading space count is divisible by 4 (or line is blank).
pub task fmt_is_valid_indent(line: TEXT) -> FLAG:
    imm clean = fmt_tabs_to_spaces(line)
    imm n = fm_len(clean)
    mut spaces: NUMBER = 0
    while spaces < n and fm_slice(clean, spaces, spaces + 1) == " ":
        spaces += 1
    if spaces >= n:
        return true
    mut rem: NUMBER = spaces
    while rem >= 4:
        rem -= 4
    return rem < 0.5

# Formats an entire document and guarantees a single POSIX trailing newline.
pub task fmt_document(content: TEXT) -> TEXT:
    imm n = fm_len(content)
    mut out: TEXT = ""
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if fm_slice(content, i, i + 1) == "\n":
            imm fmtd = fmt_line(fm_slice(content, start, i))
            out = f"{out}{fmtd}\n"
            start = i + 1
        i += 1
    if start < n:
        imm tail = fmt_line(fm_slice(content, start, n))
        out = f"{out}{tail}\n"
    if out == "":
        return "\n"
    return out

# Returns the 1-based line number of the first non-4-space indented line (or 0 if all valid).
pub task fmt_first_bad_indent_line(content: TEXT) -> NUMBER:
    imm n = fm_len(content)
    mut start: NUMBER = 0
    mut line_no: NUMBER = 1
    mut i: NUMBER = 0
    while i < n:
        imm ch = fm_slice(content, i, i + 1)
        if ch == "\n" and not fmt_is_valid_indent(fm_slice(content, start, i)):
            return line_no
        if ch == "\n":
            start = i + 1
            line_no += 1
        i += 1
    if start < n and not fmt_is_valid_indent(fm_slice(content, start, n)):
        return line_no
    return 0
