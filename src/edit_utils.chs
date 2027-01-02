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

# Returns the closing pair delimiter for auto-pair/surround, or "" if not an opener.
pub task closing_pair_for(ch: TEXT) -> TEXT:
    if ch == "(":
        return ")"
    if ch == "[":
        return "]"
    if ch == r"{":
        return "}"
    if ch == "\"":
        return "\""
    if ch == "'":
        return "'"
    return ""

# Returns true if `ch` is a closing delimiter eligible for auto-pair overtype.
pub task is_closing_delim(ch: TEXT) -> FLAG:
    return ch == ")" or ch == "]" or ch == "}" or ch == "\"" or ch == "'"

# Joins two lines with a single separating space (trimming leading indent of `b`).
pub task join_lines_text(a: TEXT, b: TEXT) -> TEXT:
    imm b_trim = trim b
    if b_trim == "":
        return a
    if a == "":
        return b_trim
    return f"{a} {b_trim}"

# Finds the matching bracket position in `text` for `( )`, `[ ]`, or `{ }` at `pos`.
# Returns -1 if `text[pos]` is not a bracket or has no match.
pub task find_matching_bracket(text: TEXT, pos: NUMBER) -> NUMBER:
    imm n = eu_len(text)
    if pos < 0 or pos >= n:
        return -1
    imm ch = eu_slice(text, pos, pos + 1)
    if ch == "(" or ch == "[" or ch == r"{":
        return scan_bracket_fwd(text, n, pos, ch, closing_pair_for(ch))
    if ch == ")" or ch == "]" or ch == "}":
        imm open = open_pair_for(ch)
        return scan_bracket_bwd(text, pos, open, ch)
    return -1

task open_pair_for(ch: TEXT) -> TEXT:
    match ch:
        ")" -> return "("
        "]" -> return "["
        "}" -> return r"{"
        _ -> return ""

task scan_bracket_fwd(text: TEXT, n: NUMBER, start: NUMBER, open_ch: TEXT, close_ch: TEXT) -> NUMBER:
    mut depth: NUMBER = 0
    mut i: NUMBER = start
    while i < n:
        imm c = eu_slice(text, i, i + 1)
        if c == open_ch:
            depth += 1
        if c == close_ch:
            depth -= 1
        if c == close_ch and eu_eq(depth, 0):
            return i
        i += 1
    return -1

task scan_bracket_bwd(text: TEXT, start: NUMBER, open_ch: TEXT, close_ch: TEXT) -> NUMBER:
    mut depth: NUMBER = 0
    mut i: NUMBER = start
    while i >= 0:
        imm c = eu_slice(text, i, i + 1)
        if c == close_ch:
            depth += 1
        if c == open_ch:
            depth -= 1
        if c == open_ch and eu_eq(depth, 0):
            return i
        i -= 1
    return -1

# Returns true if byte `b` is horizontal whitespace (' ' or '\t').
task eu_is_ws_byte(b: NUMBER) -> FLAG:
    return (b > 31.5 and b < 32.5) or (b > 8.5 and b < 9.5)

# Returns true if byte `b` is an identifier/word byte (A-Z, a-z, 0-9, '_', or '-').
task eu_is_word_byte(b: NUMBER) -> FLAG:
    if b >= 48 and b <= 57:
        return true
    if b >= 65 and b <= 90:
        return true
    if b >= 97 and b <= 122:
        return true
    return (b > 94.5 and b < 95.5) or (b > 44.5 and b < 45.5)

# Finds the start column of the previous word (for Ctrl+Left / Alt+Backspace).
pub task prev_word_col(line: TEXT, col: NUMBER) -> NUMBER:
    imm n = eu_len(line)
    imm sl = line[0..]
    mut i: NUMBER = col
    if i > n:
        i = n
    if i <= 0:
        return 0
    while i > 0 and eu_is_ws_byte(byte_at(sl, i - 1)):
        i -= 1
    if i <= 0:
        return 0
    imm want_word = eu_is_word_byte(byte_at(sl, i - 1))
    while i > 0 and not eu_is_ws_byte(byte_at(sl, i - 1)) and eu_is_word_byte(byte_at(sl, i - 1)) == want_word:
        i -= 1
    return i

# Finds the end column of the next word (for Ctrl+Right / Ctrl+Delete).
pub task next_word_col(line: TEXT, col: NUMBER) -> NUMBER:
    imm n = eu_len(line)
    imm sl = line[0..]
    mut i: NUMBER = col
    if i < 0:
        i = 0
    if i >= n:
        return n
    while i < n and eu_is_ws_byte(byte_at(sl, i)):
        i += 1
    if i >= n:
        return n
    imm want_word = eu_is_word_byte(byte_at(sl, i))
    while i < n and not eu_is_ws_byte(byte_at(sl, i)) and eu_is_word_byte(byte_at(sl, i)) == want_word:
        i += 1
    return i
