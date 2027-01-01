# src/buffer.chs — Line-based MVP text buffer with safe slicing, dirty tracking, and atomic save.
# The public `buffer_*` API is decoupled from internal storage so a Piece Table can replace `lines` later.

# Represents an open text document in memory.
pub record TextBuffer:
    lines: LIST<TEXT>
    path: TEXT
    dirty: FLAG

# Result of a forward text search within a buffer.
pub record SearchHit:
    found: FLAG
    row: NUMBER
    col: NUMBER

# Result of a cursor-aware edit (updated buffer plus new cursor coordinates).
pub record EditResult:
    buf: TextBuffer
    row: NUMBER
    col: NUMBER

# Compares two integer-valued NUMBERs without triggering [W014] float equality warnings.
pub task num_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

# Returns the byte length of a TEXT string.
pub task text_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns substring s[start..end] with clamped bounds.
pub task text_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = text_len(s)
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

# Strips a single trailing '\r' (CRLF normalization on load).
task strip_trailing_cr(line: TEXT) -> TEXT:
    imm n = text_len(line)
    if n <= 0:
        return ""
    imm last: TEXT = text_slice(line, n - 1, n)
    if last == "\r":
        return text_slice(line, 0, n - 1)
    return line

# Clamps a value to [lo, hi].
pub task clamp_num(val: NUMBER, lo: NUMBER, hi: NUMBER) -> NUMBER:
    if val < lo:
        return lo
    if val > hi:
        return hi
    return val

# Creates an empty untitled buffer containing one blank line.
pub task buffer_empty() -> TextBuffer:
    mut lines: LIST<TEXT> = []
    add "" to lines
    return TextBuffer(lines: lines, path: "", dirty: false)

# Creates an empty named buffer (used when opening a file that does not yet exist).
pub task buffer_new_named(path: TEXT) -> TextBuffer:
    mut lines: LIST<TEXT> = []
    add "" to lines
    return TextBuffer(lines: lines, path: path, dirty: false)

# Loads a file from disk into a TextBuffer. Missing files open as a new named buffer.
pub task buffer_load(path: TEXT) -> TextBuffer:
    if path == "":
        return buffer_empty()
    if path does not exist:
        return buffer_new_named(path)
    mut clean: LIST<TEXT> = []
    for line in file path or stop "Failed to open file":
        add strip_trailing_cr(line) to clean
    if clean is empty:
        add "" to clean
    return TextBuffer(lines: clean, path: path, dirty: false)

# Serializes buffer lines separated by '\n'.
pub task buffer_to_text(buf: TextBuffer) -> TEXT:
    mut out: TEXT = ""
    imm lines = buf.lines
    imm total = count of lines
    mut idx: NUMBER = 0
    for line in lines:
        if idx > 0:
            out = f"{out}\n{line}"
        else:
            out = line
        idx += 1
    if num_eq(total, 0):
        return ""
    return out

# Atomically writes buffer content to `<path>.tmp` and renames it over `<path>`.
# Returns true on success and marks the returned buffer clean; otherwise leaves original untouched.
pub task buffer_save(buf: TextBuffer) -> TextBuffer:
    if buf.path == "":
        return buf
    imm tmp_path: TEXT = f"{buf.path}.tmp"
    imm payload: TEXT = buffer_to_text(buf)
    write payload to tmp_path or:
        return buf
    imm ok = fs_rename(tmp_path, buf.path)
    if not ok.is_ok():
        return buf
    return TextBuffer(lines: buf.lines, path: buf.path, dirty: false)

# Returns the total number of lines (always >= 1).
pub task buffer_line_count(buf: TextBuffer) -> NUMBER:
    imm lines = buf.lines
    imm n = count of lines
    if n < 1:
        return 1
    return n

# Safely fetches line at `row`, returning "" if out of range.
pub task buffer_line_at(buf: TextBuffer, row: NUMBER) -> TEXT:
    imm lines = buf.lines
    mut idx: NUMBER = 0
    for line in lines:
        if num_eq(idx, row):
            return line
        idx += 1
    return ""

# Returns byte length of line at `row`.
pub task buffer_line_len(buf: TextBuffer, row: NUMBER) -> NUMBER:
    return text_len(buffer_line_at(buf, row))

# Rebuilds lines with element at `target_row` replaced by `new_line`.
task replace_line(lines: LIST<TEXT>, target_row: NUMBER, new_line: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for line in lines:
        if num_eq(idx, target_row):
            add new_line to out
        else:
            add line to out
        idx += 1
    return out

# Inserts `ch` at (`row`, `col`) and advances the cursor column by length of `ch`.
pub task buffer_insert_char(buf: TextBuffer, row: NUMBER, col: NUMBER, ch: TEXT) -> EditResult:
    imm total = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total - 1)
    imm line = buffer_line_at(buf, r)
    imm c = clamp_num(col, 0, text_len(line))
    imm left = text_slice(line, 0, c)
    imm right = text_slice(line, c, text_len(line))
    imm updated: TEXT = f"{left}{ch}{right}"
    imm new_lines = replace_line(buf.lines, r, updated)
    imm next_buf = TextBuffer(lines: new_lines, path: buf.path, dirty: true)
    return EditResult(buf: next_buf, row: r, col: c + text_len(ch))

# Splits the current line at (`row`, `col`) and moves the cursor to start of the new line.
pub task buffer_insert_newline(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm total = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total - 1)
    imm cur_line = buffer_line_at(buf, r)
    imm c = clamp_num(col, 0, text_len(cur_line))
    imm left = text_slice(cur_line, 0, c)
    imm right = text_slice(cur_line, c, text_len(cur_line))
    imm lines = buf.lines
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for line in lines:
        if num_eq(idx, r):
            add left to out
            add right to out
        else:
            add line to out
        idx += 1
    imm next_buf = TextBuffer(lines: out, path: buf.path, dirty: true)
    return EditResult(buf: next_buf, row: r + 1, col: 0)

# Joins line `row` with `row + 1` (helper for backspace at col 0 and forward delete at EOL).
task join_with_next(buf: TextBuffer, row: NUMBER) -> EditResult:
    imm total = buffer_line_count(buf)
    if row < 0 or row >= total - 1:
        return EditResult(buf: buf, row: row, col: buffer_line_len(buf, row))
    imm first = buffer_line_at(buf, row)
    imm second = buffer_line_at(buf, row + 1)
    imm join_col = text_len(first)
    imm merged: TEXT = f"{first}{second}"
    imm lines = buf.lines
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for line in lines:
        if num_eq(idx, row):
            add merged to out
        if not num_eq(idx, row) and not num_eq(idx, row + 1):
            add line to out
        idx += 1
    imm next_buf = TextBuffer(lines: out, path: buf.path, dirty: true)
    return EditResult(buf: next_buf, row: row, col: join_col)

# Deletes one byte before (`row`, `col`), or joins with the previous line when `col == 0`.
pub task buffer_delete_char(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm total = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total - 1)
    imm line = buffer_line_at(buf, r)
    imm c = clamp_num(col, 0, text_len(line))
    if c > 0:
        imm left = text_slice(line, 0, c - 1)
        imm right = text_slice(line, c, text_len(line))
        imm updated: TEXT = f"{left}{right}"
        imm new_lines = replace_line(buf.lines, r, updated)
        imm next_buf = TextBuffer(lines: new_lines, path: buf.path, dirty: true)
        return EditResult(buf: next_buf, row: r, col: c - 1)
    if r > 0:
        return join_with_next(buf, r - 1)
    return EditResult(buf: buf, row: 0, col: 0)

# Deletes one byte at (`row`, `col`), or joins the next line when at end of line.
pub task buffer_delete_forward(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm total = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total - 1)
    imm line = buffer_line_at(buf, r)
    imm n = text_len(line)
    imm c = clamp_num(col, 0, n)
    if c < n:
        imm left = text_slice(line, 0, c)
        imm right = text_slice(line, c + 1, n)
        imm updated: TEXT = f"{left}{right}"
        imm new_lines = replace_line(buf.lines, r, updated)
        imm next_buf = TextBuffer(lines: new_lines, path: buf.path, dirty: true)
        return EditResult(buf: next_buf, row: r, col: c)
    if r < total - 1:
        return join_with_next(buf, r)
    return EditResult(buf: buf, row: r, col: c)

# Deletes the line at `row`, preserving at least one empty line in the buffer.
pub task buffer_delete_line(buf: TextBuffer, row: NUMBER) -> EditResult:
    imm total = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total - 1)
    if total <= 1:
        mut empty_lines: LIST<TEXT> = []
        add "" to empty_lines
        imm next_buf = TextBuffer(lines: empty_lines, path: buf.path, dirty: true)
        return EditResult(buf: next_buf, row: 0, col: 0)
    imm lines = buf.lines
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for line in lines:
        if not num_eq(idx, r):
            add line to out
        idx += 1
    mut next_row: NUMBER = r
    if next_row >= total - 1:
        next_row = total - 2
    imm next_buf = TextBuffer(lines: out, path: buf.path, dirty: true)
    return EditResult(buf: next_buf, row: next_row, col: 0)

# Finds the first occurrence of `query` in `haystack` starting at or after `start_col`.
# Returns -1 if not found.
pub task find_in_line(haystack: TEXT, query: TEXT, start_col: NUMBER) -> NUMBER:
    imm hlen = text_len(haystack)
    imm qlen = text_len(query)
    if qlen <= 0 or qlen > hlen:
        return -1
    mut col: NUMBER = start_col
    if col < 0:
        col = 0
    imm limit = hlen - qlen
    while col <= limit:
        imm cand = text_slice(haystack, col, col + qlen)
        if cand == query:
            return col
        col += 1
    return -1

# Searches forward from (`start_row`, `start_col`) and wraps around once.
pub task buffer_find_forward(buf: TextBuffer, query: TEXT, start_row: NUMBER, start_col: NUMBER) -> SearchHit:
    if query == "":
        return SearchHit(found: false, row: start_row, col: start_col)
    imm total = buffer_line_count(buf)
    mut r: NUMBER = clamp_num(start_row, 0, total - 1)
    mut col: NUMBER = start_col
    mut checked: NUMBER = 0
    while checked < total:
        imm line = buffer_line_at(buf, r)
        imm hit_col = find_in_line(line, query, col)
        if hit_col >= 0:
            return SearchHit(found: true, row: r, col: hit_col)
        r += 1
        if r >= total:
            r = 0
        col = 0
        checked += 1
    return SearchHit(found: false, row: start_row, col: start_col)
