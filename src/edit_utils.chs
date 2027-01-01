# src/edit_utils.chs — Pure text helpers for Auto-Indent, Smart Home, and Toggle Comment.
# Standalone module (zero imports) for fast testing and clean composition.

# Returns the byte length of a TEXT string.
task eu_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns substring s[start..end] with clamped bounds.
task eu_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = eu_len(s)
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

# Returns true if single-byte string `ch` is a space or tab.
task is_ws(ch: TEXT) -> FLAG:
    return ch == " " or ch == "\t"

# Returns true if two integer-valued NUMBERs match without [W014] float equality warnings.
task eu_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

# Returns the leading whitespace prefix (spaces and tabs) of `line`.
pub task leading_indent(line: TEXT) -> TEXT:
    imm n = eu_len(line)
    mut i: NUMBER = 0
    while i < n:
        if not is_ws(eu_slice(line, i, i + 1)):
            return eu_slice(line, 0, i)
        i += 1
    return line

# Returns the column of the first non-whitespace byte in `line`, or 0 if blank/all-whitespace.
pub task first_non_ws_col(line: TEXT) -> NUMBER:
    imm n = eu_len(line)
    mut i: NUMBER = 0
    while i < n:
        if not is_ws(eu_slice(line, i, i + 1)):
            return i
        i += 1
    return 0

# Computes the next column for Smart Home:
# first press jumps to the first non-whitespace char; second press jumps to col 0.
pub task smart_home_col(line: TEXT, cur_col: NUMBER) -> NUMBER:
    imm target = first_non_ws_col(line)
    if target <= 0:
        return 0
    if eu_eq(cur_col, target):
        return 0
    return target

# Picks line-comment prefix based on file extension.
pub task comment_prefix_for(path: TEXT) -> TEXT:
    if path ends with ".c" or path ends with ".h" or path ends with ".cpp":
        return "//"
    if path ends with ".rs" or path ends with ".go" or path ends with ".js":
        return "//"
    if path ends with ".ts" or path ends with ".java":
        return "//"
    return "#"

# Toggles a line comment prefix right after leading whitespace.
# Empty and whitespace-only lines are returned unchanged.
pub task toggle_comment_line(line: TEXT, prefix: TEXT) -> TEXT:
    imm n = eu_len(line)
    imm indent = leading_indent(line)
    imm indent_len = eu_len(indent)
    if indent_len >= n:
        return line
    imm body = eu_slice(line, indent_len, n)
    imm plen = eu_len(prefix)
    imm with_space: TEXT = f"{prefix} "
    imm body_head_sp = eu_slice(body, 0, plen + 1)
    if body_head_sp == with_space:
        imm rest = eu_slice(body, plen + 1, eu_len(body))
        return f"{indent}{rest}"
    imm body_head = eu_slice(body, 0, plen)
    if body_head == prefix:
        imm rest = eu_slice(body, plen, eu_len(body))
        return f"{indent}{rest}"
    return f"{indent}{with_space}{body}"

# Adjusts cursor column after toggling a comment on the current line.
pub task adjust_comment_col(old_line: TEXT, new_line: TEXT, cur_col: NUMBER) -> NUMBER:
    imm delta = eu_len(new_line) - eu_len(old_line)
    mut next_col: NUMBER = cur_col + delta
    if next_col < 0:
        next_col = 0
    imm max_col = eu_len(new_line)
    if next_col > max_col:
        next_col = max_col
    return next_col
