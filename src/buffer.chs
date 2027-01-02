# src/buffer.chs — Piece Table text buffer (SoA layout) with Undo/Redo and atomic save.
# Uses Structure-of-Arrays (`LIST<NUMBER>` / `LIST<TEXT>`) to match Chant 1.1.0 locked list types.
# Preserves the public `buffer_*` API used by `view.chs` and `main.chs`.

const SRC_ORIGINAL: NUMBER = 0
const SRC_ADD: NUMBER = 1

const OP_INSERT: NUMBER = 0
const OP_DELETE: NUMBER = 1
const MAX_UNDO_OPS: NUMBER = 500

# A single edit operation entry decoded from the undo/redo SoA logs.
pub record EditOp:
    kind: NUMBER
    pos: NUMBER
    text: TEXT
    row: NUMBER
    col: NUMBER

# Represents an open text document backed by a Structure-of-Arrays Piece Table.
pub record TextBuffer:
    original: TEXT
    add_buf: TEXT
    piece_src: LIST<NUMBER>
    piece_start: LIST<NUMBER>
    piece_len: LIST<NUMBER>
    path: TEXT
    dirty: FLAG
    undo_kind: LIST<NUMBER>
    undo_pos: LIST<NUMBER>
    undo_text: LIST<TEXT>
    undo_row: LIST<NUMBER>
    undo_col: LIST<NUMBER>
    redo_kind: LIST<NUMBER>
    redo_pos: LIST<NUMBER>
    redo_text: LIST<TEXT>
    redo_row: LIST<NUMBER>
    redo_col: LIST<NUMBER>
    cached_lines: NUMBER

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

# Clamps a value to [lo, hi].
pub task clamp_num(val: NUMBER, lo: NUMBER, hi: NUMBER) -> NUMBER:
    if val < lo:
        return lo
    if val > hi:
        return hi
    return val

# Fetches element at `target` from a LIST<NUMBER>, returning 0 if out of range.
task num_at(xs: LIST<NUMBER>, target: NUMBER) -> NUMBER:
    mut idx: NUMBER = 0
    for item in xs:
        if num_eq(idx, target):
            return item
        idx += 1
    return 0

# Fetches element at `target` from a LIST<TEXT>, returning "" if out of range.
task text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if num_eq(idx, target):
            return item
        idx += 1
    return ""

# Returns a copy of `xs` with the last element removed.
task pop_num(xs: LIST<NUMBER>) -> LIST<NUMBER>:
    imm n = count of xs
    mut out: LIST<NUMBER> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx < n - 1:
            add item to out
        idx += 1
    return out

# Returns a copy of `xs` with the last element removed.
task pop_text(xs: LIST<TEXT>) -> LIST<TEXT>:
    imm n = count of xs
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx < n - 1:
            add item to out
        idx += 1
    return out

# Returns a copy of `xs` with `val` appended.
task push_num(xs: LIST<NUMBER>, val: NUMBER) -> LIST<NUMBER>:
    mut out: LIST<NUMBER> = []
    for item in xs:
        add item to out
    add val to out
    return out

# Returns a copy of `xs` with `val` appended.
task push_text(xs: LIST<TEXT>, val: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    for item in xs:
        add item to out
    add val to out
    return out

# Creates a new TextBuffer from raw initial text and path.
task buffer_from_original(initial: TEXT, path: TEXT) -> TextBuffer:
    mut p_src: LIST<NUMBER> = []
    mut p_start: LIST<NUMBER> = []
    mut p_len: LIST<NUMBER> = []
    imm n = text_len(initial)
    if n > 0:
        add SRC_ORIGINAL to p_src
        add 0 to p_start
        add n to p_len
    imm empty_n1: LIST<NUMBER> = []
    imm empty_n2: LIST<NUMBER> = []
    imm empty_n3: LIST<NUMBER> = []
    imm empty_n4: LIST<NUMBER> = []
    imm empty_n5: LIST<NUMBER> = []
    imm empty_n6: LIST<NUMBER> = []
    imm empty_n7: LIST<NUMBER> = []
    imm empty_n8: LIST<NUMBER> = []
    imm empty_t1: LIST<TEXT> = []
    imm empty_t2: LIST<TEXT> = []
    return TextBuffer(
        original: initial,
        add_buf: "",
        piece_src: p_src,
        piece_start: p_start,
        piece_len: p_len,
        path: path,
        dirty: false,
        undo_kind: empty_n1,
        undo_pos: empty_n2,
        undo_text: empty_t1,
        undo_row: empty_n3,
        undo_col: empty_n4,
        redo_kind: empty_n5,
        redo_pos: empty_n6,
        redo_text: empty_t2,
        redo_row: empty_n7,
        redo_col: empty_n8,
        cached_lines: count_nl_in_range(initial, 0, text_len(initial)) + 1,
    )

# Creates an empty untitled buffer.
pub task buffer_empty() -> TextBuffer:
    return buffer_from_original("", "")

# Creates an empty named buffer (used when opening a file that does not yet exist).
pub task buffer_new_named(path: TEXT) -> TextBuffer:
    return buffer_from_original("", path)

# Restores a TextBuffer from serialized text, path, and dirty state (used when switching tabs).
pub task buffer_restore(content: TEXT, path: TEXT, is_dirty: FLAG) -> TextBuffer:
    imm base = buffer_from_original(content, path)
    if not is_dirty:
        return base
    return TextBuffer(
        original: base.original,
        add_buf: base.add_buf,
        piece_src: base.piece_src,
        piece_start: base.piece_start,
        piece_len: base.piece_len,
        path: base.path,
        dirty: true,
        undo_kind: base.undo_kind,
        undo_pos: base.undo_pos,
        undo_text: base.undo_text,
        undo_row: base.undo_row,
        undo_col: base.undo_col,
        redo_kind: base.redo_kind,
        redo_pos: base.redo_pos,
        redo_text: base.redo_text,
        redo_row: base.redo_row,
        redo_col: base.redo_col,
        cached_lines: base.cached_lines,
    )

# Returns a copy of `buf` with an updated file path (preserves pieces and history).
pub task buffer_with_path(buf: TextBuffer, new_path: TEXT) -> TextBuffer:
    return TextBuffer(
        original: buf.original,
        add_buf: buf.add_buf,
        piece_src: buf.piece_src,
        piece_start: buf.piece_start,
        piece_len: buf.piece_len,
        path: new_path,
        dirty: buf.dirty,
        undo_kind: buf.undo_kind,
        undo_pos: buf.undo_pos,
        undo_text: buf.undo_text,
        undo_row: buf.undo_row,
        undo_col: buf.undo_col,
        redo_kind: buf.redo_kind,
        redo_pos: buf.redo_pos,
        redo_text: buf.redo_text,
        redo_row: buf.redo_row,
        redo_col: buf.redo_col,
        cached_lines: buf.cached_lines,
    )

# Loads a file from disk into a Piece Table TextBuffer (single O(N) read).
pub task buffer_load(path: TEXT) -> TextBuffer:
    if path == "":
        return buffer_empty()
    if path does not exist:
        return buffer_new_named(path)
    read text from path = raw or:
        return buffer_new_named(path)
    return buffer_from_original(raw, path)

# Fetches the text slice for a single piece descriptor.
task piece_slice_text(buf: TextBuffer, src: NUMBER, start: NUMBER, plen: NUMBER) -> TEXT:
    if num_eq(src, SRC_ORIGINAL):
        return text_slice(buf.original, start, start + plen)
    return text_slice(buf.add_buf, start, start + plen)

# Materializes the full document text by concatenating all active pieces.
pub task buffer_to_text(buf: TextBuffer) -> TEXT:
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n:
        imm chunk = piece_slice_text(buf, num_at(p_src, i), num_at(p_start, i), num_at(p_len, i))
        out = f"{out}{chunk}"
        i += 1
    return out

# Returns the total byte length of the active document.
pub task buffer_byte_len(buf: TextBuffer) -> NUMBER:
    imm p_len = buf.piece_len
    mut total: NUMBER = 0
    for plen in p_len:
        total += plen
    return total

# Inserts `text` at byte offset `pos` in the Piece Table (without touching undo/redo logs).
task apply_piece_insert(buf: TextBuffer, pos: NUMBER, text: TEXT) -> TextBuffer:
    imm ins_len = text_len(text)
    if ins_len <= 0:
        return buf
    imm target = clamp_num(pos, 0, buffer_byte_len(buf))
    imm add_start = text_len(buf.add_buf)
    imm next_add: TEXT = f"{buf.add_buf}{text}"
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut o_src: LIST<NUMBER> = []
    mut o_start: LIST<NUMBER> = []
    mut o_len: LIST<NUMBER> = []
    mut cursor: NUMBER = 0
    mut inserted: FLAG = false
    mut i: NUMBER = 0
    while i < n:
        imm src = num_at(p_src, i)
        imm st = num_at(p_start, i)
        imm plen = num_at(p_len, i)
        imm p_end = cursor + plen
        if not inserted and target <= cursor:
            add SRC_ADD to o_src
            add add_start to o_start
            add ins_len to o_len
            inserted = true
        if not inserted and target > cursor and target < p_end:
            imm left_len = target - cursor
            imm right_len = p_end - target
            add src to o_src
            add st to o_start
            add left_len to o_len
            add SRC_ADD to o_src
            add add_start to o_start
            add ins_len to o_len
            add src to o_src
            add st + left_len to o_start
            add right_len to o_len
            inserted = true
        else:
            add src to o_src
            add st to o_start
            add plen to o_len
        cursor = p_end
        i += 1
    if not inserted:
        add SRC_ADD to o_src
        add add_start to o_start
        add ins_len to o_len
    return TextBuffer(
        original: buf.original,
        add_buf: next_add,
        piece_src: o_src,
        piece_start: o_start,
        piece_len: o_len,
        path: buf.path,
        dirty: true,
        undo_kind: buf.undo_kind,
        undo_pos: buf.undo_pos,
        undo_text: buf.undo_text,
        undo_row: buf.undo_row,
        undo_col: buf.undo_col,
        redo_kind: buf.redo_kind,
        redo_pos: buf.redo_pos,
        redo_text: buf.redo_text,
        redo_row: buf.redo_row,
        redo_col: buf.redo_col,
        cached_lines: buf.cached_lines + count_nl_in_range(text, 0, ins_len),
    )

# Deletes `del_len` bytes starting at byte offset `pos` in the Piece Table (without touching logs).
task apply_piece_delete(buf: TextBuffer, pos: NUMBER, del_len: NUMBER) -> TextBuffer:
    if del_len <= 0:
        return buf
    imm total_len = buffer_byte_len(buf)
    imm d_start = clamp_num(pos, 0, total_len)
    imm d_end = clamp_num(d_start + del_len, d_start, total_len)
    if d_end <= d_start:
        return buf
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut o_src: LIST<NUMBER> = []
    mut o_start: LIST<NUMBER> = []
    mut o_len: LIST<NUMBER> = []
    mut cursor: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm src = num_at(p_src, i)
        imm st = num_at(p_start, i)
        imm plen = num_at(p_len, i)
        imm p_end = cursor + plen
        if p_end <= d_start or cursor >= d_end:
            add src to o_src
            add st to o_start
            add plen to o_len
        if p_end > d_start and cursor < d_end and d_start > cursor:
            add src to o_src
            add st to o_start
            add d_start - cursor to o_len
        if p_end > d_start and cursor < d_end and p_end > d_end:
            add src to o_src
            add st + (d_end - cursor) to o_start
            add p_end - d_end to o_len
        cursor = p_end
        i += 1
    return TextBuffer(
        original: buf.original,
        add_buf: buf.add_buf,
        piece_src: o_src,
        piece_start: o_start,
        piece_len: o_len,
        path: buf.path,
        dirty: true,
        undo_kind: buf.undo_kind,
        undo_pos: buf.undo_pos,
        undo_text: buf.undo_text,
        undo_row: buf.undo_row,
        undo_col: buf.undo_col,
        redo_kind: buf.redo_kind,
        redo_pos: buf.redo_pos,
        redo_text: buf.redo_text,
        redo_row: buf.redo_row,
        redo_col: buf.redo_col,
        cached_lines: count_pieces_lines(buf.original, buf.add_buf, o_src, o_start, o_len),
    )

# Splits `text` on '\n' into a LIST<TEXT> (O(N) using byte_at, zero strlen inside loop).
task split_lines(text: TEXT) -> LIST<TEXT>:
    imm n = text_len(text)
    imm sl = text[0..]
    mut out: LIST<TEXT> = []
    mut line_start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if is_nl_byte(byte_at(sl, i)):
            imm seg: TEXT = if i > line_start then f"{sl[line_start..i]}" else ""
            add seg to out
            line_start = i + 1
        i += 1
    imm tail: TEXT = if n > line_start then f"{sl[line_start..n]}" else ""
    add tail to out
    return out

# Returns true if byte `b` is ASCII '\n' (10) without triggering [W014].
task is_nl_byte(b: NUMBER) -> FLAG:
    return b > 9.5 and b < 10.5

# Builds a flat line-start byte-offset table for O(1) line indexing (O(N), zero alloc per byte).
pub task buffer_line_offsets(buf: TextBuffer) -> LIST<NUMBER>:
    imm full = buffer_to_text(buf)
    imm n = text_len(full)
    imm sl = full[0..]
    mut offs: LIST<NUMBER> = []
    add 0 to offs
    mut i: NUMBER = 0
    while i < n:
        if is_nl_byte(byte_at(sl, i)):
            add i + 1 to offs
        i += 1
    return offs

# Returns the byte start offset of 0-based `row` from an offset index.
pub task buffer_offset_for_row(offsets: LIST<NUMBER>, row: NUMBER) -> NUMBER:
    imm n = count of offsets
    if n <= 0:
        return 0
    imm r = clamp_num(row, 0, n - 1)
    return num_at(offsets, r)

# Counts '\n' bytes in `s[start..start+plen]` (O(plen), zero strlen inside loop).
task count_nl_in_range(s: TEXT, start: NUMBER, plen: NUMBER) -> NUMBER:
    imm sl = s[0..]
    mut found: NUMBER = 0
    mut j: NUMBER = 0
    while j < plen:
        if is_nl_byte(byte_at(sl, start + j)):
            found += 1
        j += 1
    return found

# Counts total lines across Piece Table descriptors (used on delete).
task count_pieces_lines(orig: TEXT, add_b: TEXT, p_src: LIST<NUMBER>, p_start: LIST<NUMBER>, p_len: LIST<NUMBER>) -> NUMBER:
    imm n = count of p_src
    mut lines: NUMBER = 1
    mut i: NUMBER = 0
    while i < n:
        imm s = if num_eq(num_at(p_src, i), SRC_ORIGINAL) then orig else add_b
        lines += count_nl_in_range(s, num_at(p_start, i), num_at(p_len, i))
        i += 1
    return lines

# Returns the total number of lines in O(1) using the cached line count.
pub task buffer_line_count(buf: TextBuffer) -> NUMBER:
    return buf.cached_lines

record RangeScanState:
    out: LIST<TEXT>
    cur_row: NUMBER
    carry: TEXT

task find_nl_before_sl(sl: SLICE, from: NUMBER, limit: NUMBER) -> NUMBER:
    mut j: NUMBER = from
    while j < limit:
        if is_nl_byte(byte_at(sl, j)):
            return j
        j += 1
    return -1

task scan_piece_lines(state: RangeScanState, s: TEXT, st: NUMBER, plen: NUMBER, start_row: NUMBER, end_row: NUMBER) -> RangeScanState:
    imm sl = s[0..]
    imm seg_end = st + plen
    mut out = state.out
    mut cur_row = state.cur_row
    mut carry = state.carry
    mut pos: NUMBER = st
    while pos < seg_end and cur_row < end_row:
        imm nl = find_nl_before_sl(sl, pos, seg_end)
        if nl < 0:
            imm tail: TEXT = if cur_row >= start_row then f"{sl[pos..seg_end]}" else ""
            carry = f"{carry}{tail}"
            pos = seg_end
            continue
        if cur_row >= start_row:
            imm seg: TEXT = if nl > pos then f"{sl[pos..nl]}" else ""
            add f"{carry}{seg}" to out
            carry = ""
        cur_row += 1
        pos = nl + 1
    return RangeScanState(out: out, cur_row: cur_row, carry: carry)

# Materializes only rows `[start_row .. start_row + row_count)` directly from Piece Table descriptors.
# Avoids splitting the entire file on every frame (80x fewer allocations on large files).
pub task buffer_lines_range(buf: TextBuffer, start_row: NUMBER, row_count: NUMBER) -> LIST<TEXT>:
    imm out0: LIST<TEXT> = []
    if row_count <= 0:
        return out0
    imm end_row = start_row + row_count
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut st_acc = RangeScanState(out: out0, cur_row: 0, carry: "")
    mut i: NUMBER = 0
    while i < n and st_acc.cur_row < end_row:
        imm s = if num_eq(num_at(p_src, i), SRC_ORIGINAL) then buf.original else buf.add_buf
        st_acc = scan_piece_lines(st_acc, s, num_at(p_start, i), num_at(p_len, i), start_row, end_row)
        i += 1
    mut final_out = st_acc.out
    if st_acc.cur_row >= start_row and st_acc.cur_row < end_row:
        add st_acc.carry to final_out
    return final_out

# Materializes all lines of `buf` ONCE (for fast O(visible_rows) frame rendering).
pub task buffer_all_lines(buf: TextBuffer) -> LIST<TEXT>:
    return split_lines(buffer_to_text(buf))

# Safely fetches line at `row` from a pre-split LIST<TEXT>.
pub task buffer_list_line_at(lines: LIST<TEXT>, row: NUMBER) -> TEXT:
    return text_at(lines, row)

# Finds the end index of the first '\n' at or after `from` inside `s[0..limit]`, or -1.
task find_nl_before(s: TEXT, from: NUMBER, limit: NUMBER) -> NUMBER:
    imm sl = s[0..]
    mut j: NUMBER = from
    while j < limit:
        if is_nl_byte(byte_at(sl, j)):
            return j
        j += 1
    return -1

# Appends the slice of `s[st..st+plen]` belonging to `target_row` onto `out`.
task collect_row_from_piece(s: TEXT, st: NUMBER, plen: NUMBER, cur_row: NUMBER, target_row: NUMBER, out: TEXT) -> TEXT:
    imm sl = s[0..]
    imm seg_end = st + plen
    mut r: NUMBER = cur_row
    mut pos: NUMBER = st
    while pos < seg_end:
        imm nl = find_nl_before_sl(sl, pos, seg_end)
        if num_eq(r, target_row):
            imm end_idx = if nl < 0 then seg_end else nl
            imm part: TEXT = if end_idx > pos then f"{sl[pos..end_idx]}" else ""
            return f"{out}{part}"
        if nl < 0:
            return out
        r += 1
        pos = nl + 1
    return out

# Safely fetches line at `row` by scanning pieces directly (zero split_lines allocation).
pub task buffer_line_at(buf: TextBuffer, row: NUMBER) -> TEXT:
    if row < 0:
        return ""
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut cur_row: NUMBER = 0
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n:
        imm st = num_at(p_start, i)
        imm plen = num_at(p_len, i)
        imm s = if num_eq(num_at(p_src, i), SRC_ORIGINAL) then buf.original else buf.add_buf
        imm nls = count_nl_in_range(s, st, plen)
        if cur_row + nls >= row and cur_row <= row:
            out = collect_row_from_piece(s, st, plen, cur_row, row, out)
        cur_row += nls
        if cur_row > row:
            return out
        i += 1
    return out

# Counts bytes belonging to `target_row` inside a single piece slice.
task count_row_bytes_in_piece(s: TEXT, st: NUMBER, plen: NUMBER, cur_row: NUMBER, target_row: NUMBER) -> NUMBER:
    imm seg_end = st + plen
    mut r: NUMBER = cur_row
    mut pos: NUMBER = st
    while pos < seg_end:
        imm nl = find_nl_before(s, pos, seg_end)
        if nl < 0:
            return if num_eq(r, target_row) then seg_end - pos else 0
        if num_eq(r, target_row):
            return nl - pos
        r += 1
        pos = nl + 1
    return 0

# Returns byte length of line at `row` by scanning pieces directly (zero alloc).
pub task buffer_line_len(buf: TextBuffer, row: NUMBER) -> NUMBER:
    if row < 0:
        return 0
    imm p_src = buf.piece_src
    imm p_start = buf.piece_start
    imm p_len = buf.piece_len
    imm n = count of p_src
    mut cur_row: NUMBER = 0
    mut llen: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm st = num_at(p_start, i)
        imm plen = num_at(p_len, i)
        imm s = if num_eq(num_at(p_src, i), SRC_ORIGINAL) then buf.original else buf.add_buf
        imm nls = count_nl_in_range(s, st, plen)
        if cur_row + nls >= row and cur_row <= row:
            llen += count_row_bytes_in_piece(s, st, plen, cur_row, row)
        cur_row += nls
        if cur_row > row:
            return llen
        i += 1
    return llen

# Converts a (row, col) coordinate into a clamped byte offset in `full` (zero alloc).
task row_col_to_offset(full: TEXT, row: NUMBER, col: NUMBER) -> NUMBER:
    imm n = text_len(full)
    mut cur_row: NUMBER = 0
    mut line_start: NUMBER = 0
    while line_start <= n:
        imm nl = find_nl_before(full, line_start, n)
        imm line_end = if nl < 0 then n else nl
        if cur_row >= row or nl < 0:
            return line_start + clamp_num(col, 0, line_end - line_start)
        cur_row += 1
        line_start = nl + 1
    return n

# Converts a byte offset into a 0-based line index (O(N), zero strlen inside loop).
task offset_to_row(full: TEXT, offset: NUMBER) -> NUMBER:
    imm lim = clamp_num(offset, 0, text_len(full))
    imm sl = full[0..]
    mut row: NUMBER = 0
    mut i: NUMBER = 0
    while i < lim:
        if is_nl_byte(byte_at(sl, i)):
            row += 1
        i += 1
    return row

# Converts a byte offset into a 0-based column index (O(N), zero strlen inside loop).
task offset_to_col(full: TEXT, offset: NUMBER) -> NUMBER:
    imm lim = clamp_num(offset, 0, text_len(full))
    imm sl = full[0..]
    mut last_nl: NUMBER = -1
    mut i: NUMBER = 0
    while i < lim:
        if is_nl_byte(byte_at(sl, i)):
            last_nl = i
        i += 1
    return lim - (last_nl + 1)

# Returns a copy of `xs` with the first element removed (used for undo ring cap).
task drop_first_num(xs: LIST<NUMBER>) -> LIST<NUMBER>:
    mut out: LIST<NUMBER> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx > 0:
            add item to out
        idx += 1
    return out

# Returns a copy of `xs` with the first element removed (used for undo ring cap).
task drop_first_text(xs: LIST<TEXT>) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx > 0:
            add item to out
        idx += 1
    return out

# Returns true if `b` is an ASCII word byte (A-Z, a-z, 0-9, or '_').
task is_word_byte(b: NUMBER) -> FLAG:
    if b >= 48 and b <= 57:
        return true
    if b >= 65 and b <= 90:
        return true
    if b >= 97 and b <= 122:
        return true
    return b > 94.5 and b < 95.5

# Returns true if `op` can be coalesced into the previous undo insert entry.
task can_coalesce_insert(last_kind: NUMBER, last_pos: NUMBER, last_text: TEXT, op: EditOp) -> FLAG:
    if not num_eq(last_kind, OP_INSERT) or not num_eq(op.kind, OP_INSERT):
        return false
    if not num_eq(text_len(op.text), 1):
        return false
    imm llen = text_len(last_text)
    if llen <= 0 or llen >= 64:
        return false
    if not num_eq(last_pos + llen, op.pos):
        return false
    return is_word_byte(byte_at(op.text, 0)) and is_word_byte(byte_at(last_text, llen - 1))

# Records an edit op onto `undo_*` (coalescing adjacent word typing and capping depth) and clears `redo_*`.
task push_undo_op(buf: TextBuffer, op: EditOp) -> TextBuffer:
    imm empty_rk: LIST<NUMBER> = []
    imm empty_rp: LIST<NUMBER> = []
    imm empty_rt: LIST<TEXT> = []
    imm empty_rr: LIST<NUMBER> = []
    imm empty_rc: LIST<NUMBER> = []
    imm uk = buf.undo_kind
    imm up = buf.undo_pos
    imm ut = buf.undo_text
    imm ur = buf.undo_row
    imm uc = buf.undo_col
    imm n = count of uk
    if n > 0:
        imm last_kind = num_at(uk, n - 1)
        imm last_pos = num_at(up, n - 1)
        imm last_text = text_at(ut, n - 1)
        if can_coalesce_insert(last_kind, last_pos, last_text, op):
            imm merged: TEXT = f"{last_text}{op.text}"
            return TextBuffer(
                original: buf.original,
                add_buf: buf.add_buf,
                piece_src: buf.piece_src,
                piece_start: buf.piece_start,
                piece_len: buf.piece_len,
                path: buf.path,
                dirty: buf.dirty,
                undo_kind: uk,
                undo_pos: up,
                undo_text: push_text(pop_text(ut), merged),
                undo_row: ur,
                undo_col: uc,
                redo_kind: empty_rk,
                redo_pos: empty_rp,
                redo_text: empty_rt,
                redo_row: empty_rr,
                redo_col: empty_rc,
                cached_lines: buf.cached_lines,
            )
    mut base_uk = uk
    mut base_up = up
    mut base_ut = ut
    mut base_ur = ur
    mut base_uc = uc
    if n >= MAX_UNDO_OPS:
        base_uk = drop_first_num(uk)
        base_up = drop_first_num(up)
        base_ut = drop_first_text(ut)
        base_ur = drop_first_num(ur)
        base_uc = drop_first_num(uc)
    return TextBuffer(
        original: buf.original,
        add_buf: buf.add_buf,
        piece_src: buf.piece_src,
        piece_start: buf.piece_start,
        piece_len: buf.piece_len,
        path: buf.path,
        dirty: buf.dirty,
        undo_kind: push_num(base_uk, op.kind),
        undo_pos: push_num(base_up, op.pos),
        undo_text: push_text(base_ut, op.text),
        undo_row: push_num(base_ur, op.row),
        undo_col: push_num(base_uc, op.col),
        redo_kind: empty_rk,
        redo_pos: empty_rp,
        redo_text: empty_rt,
        redo_row: empty_rr,
        redo_col: empty_rc,
        cached_lines: buf.cached_lines,
    )

# Returns true if there is at least one operation available to undo.
pub task buffer_can_undo(buf: TextBuffer) -> FLAG:
    imm log = buf.undo_kind
    return (count of log) > 0

# Returns true if there is at least one operation available to redo.
pub task buffer_can_redo(buf: TextBuffer) -> FLAG:
    imm log = buf.redo_kind
    return (count of log) > 0

# Atomically writes buffer content to `<path>.tmp` and renames it over `<path>`.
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
    return TextBuffer(
        original: buf.original,
        add_buf: buf.add_buf,
        piece_src: buf.piece_src,
        piece_start: buf.piece_start,
        piece_len: buf.piece_len,
        path: buf.path,
        dirty: false,
        undo_kind: buf.undo_kind,
        undo_pos: buf.undo_pos,
        undo_text: buf.undo_text,
        undo_row: buf.undo_row,
        undo_col: buf.undo_col,
        redo_kind: buf.redo_kind,
        redo_pos: buf.redo_pos,
        redo_text: buf.redo_text,
        redo_row: buf.redo_row,
        redo_col: buf.redo_col,
        cached_lines: buf.cached_lines,
    )

# Inserts `text` at byte offset `pos`, records the operation for undo, and computes new cursor.
task record_insert(buf: TextBuffer, pos: NUMBER, text: TEXT, row: NUMBER, col: NUMBER) -> EditResult:
    imm op = EditOp(kind: OP_INSERT, pos: pos, text: text, row: row, col: col)
    imm b1 = apply_piece_insert(buf, pos, text)
    imm b2 = push_undo_op(b1, op)
    imm tlen = text_len(text)
    if num_eq(tlen, 1):
        if is_nl_byte(byte_at(text, 0)):
            return EditResult(buf: b2, row: row + 1, col: 0)
        return EditResult(buf: b2, row: row, col: col + 1)
    imm full = buffer_to_text(b2)
    imm new_pos = pos + tlen
    return EditResult(buf: b2, row: offset_to_row(full, new_pos), col: offset_to_col(full, new_pos))

# Deletes `del_len` bytes at `pos`, records the deleted text for undo, and computes new cursor.
task record_delete(buf: TextBuffer, pos: NUMBER, del_len: NUMBER, row: NUMBER, col: NUMBER) -> EditResult:
    imm before = buffer_to_text(buf)
    imm removed = text_slice(before, pos, pos + del_len)
    if text_len(removed) <= 0:
        return EditResult(buf: buf, row: row, col: col)
    imm op = EditOp(kind: OP_DELETE, pos: pos, text: removed, row: row, col: col)
    imm b1 = apply_piece_delete(buf, pos, text_len(removed))
    imm b2 = push_undo_op(b1, op)
    return EditResult(buf: b2, row: offset_to_row(before, pos), col: offset_to_col(before, pos))

# Inserts `ch` at (`row`, `col`) and advances the cursor.
pub task buffer_insert_char(buf: TextBuffer, row: NUMBER, col: NUMBER, ch: TEXT) -> EditResult:
    if text_len(ch) <= 0:
        return EditResult(buf: buf, row: row, col: col)
    imm full = buffer_to_text(buf)
    imm pos = row_col_to_offset(full, row, col)
    return record_insert(buf, pos, ch, row, col)

# Splits the current line at (`row`, `col`) by inserting '\n'.
pub task buffer_insert_newline(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm pos = row_col_to_offset(full, row, col)
    return record_insert(buf, pos, "\n", row, col)

# Replaces the contents of `row` with `new_text` and places cursor at `next_col`.
# Records delete + insert in the Piece Table undo log so it reverts cleanly.
pub task buffer_replace_line(buf: TextBuffer, row: NUMBER, new_text: TEXT, next_col: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm total_rows = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total_rows - 1)
    imm old_line = buffer_line_at(buf, r)
    if old_line == new_text:
        return EditResult(buf: buf, row: r, col: clamp_num(next_col, 0, text_len(new_text)))
    imm start_off = row_col_to_offset(full, r, 0)
    imm old_len = text_len(old_line)
    mut cur = buf
    if old_len > 0:
        imm d_res = record_delete(cur, start_off, old_len, r, next_col)
        cur = d_res.buf
    if text_len(new_text) > 0:
        imm i_res = record_insert(cur, start_off, new_text, r, next_col)
        cur = i_res.buf
    return EditResult(buf: cur, row: r, col: clamp_num(next_col, 0, text_len(new_text)))

# Replaces `del_len` bytes at (`row`, `col`) with `replacement`, recorded for Undo/Redo.
pub task buffer_replace_at(buf: TextBuffer, row: NUMBER, col: NUMBER, del_len: NUMBER, replacement: TEXT) -> EditResult:
    imm full = buffer_to_text(buf)
    imm pos = row_col_to_offset(full, row, col)
    mut cur = buf
    if del_len > 0:
        imm d_res = record_delete(cur, pos, del_len, row, col)
        cur = d_res.buf
    if text_len(replacement) > 0:
        imm i_res = record_insert(cur, pos, replacement, row, col)
        cur = i_res.buf
    imm after = buffer_to_text(cur)
    imm end_pos = pos + text_len(replacement)
    return EditResult(buf: cur, row: offset_to_row(after, end_pos), col: offset_to_col(after, end_pos))

# Replaces all non-overlapping occurrences of `query` with `replacement`.
# Uses recursion to avoid Chant's loop scratch-arena reset across Piece Table allocations.
pub task buffer_replace_all(buf: TextBuffer, query: TEXT, replacement: TEXT) -> EditResult:
    imm qlen = text_len(query)
    if qlen <= 0:
        return EditResult(buf: buf, row: 0, col: 0)
    return replace_all_step(buf, query, replacement, 0, 500)

task replace_all_step(buf: TextBuffer, query: TEXT, replacement: TEXT, pos: NUMBER, remaining: NUMBER) -> EditResult:
    if remaining <= 0:
        return EditResult(buf: buf, row: 0, col: 0)
    imm full = buffer_to_text(buf)
    imm hit = find_in_line(full, query, pos)
    if hit < 0:
        return EditResult(buf: buf, row: 0, col: 0)
    imm qlen = text_len(query)
    imm rlen = text_len(replacement)
    imm d_res = record_delete(buf, hit, qlen, offset_to_row(full, hit), offset_to_col(full, hit))
    if rlen <= 0:
        return replace_all_step(d_res.buf, query, replacement, hit, remaining - 1)
    imm i_res = record_insert(d_res.buf, hit, replacement, offset_to_row(full, hit), offset_to_col(full, hit))
    return replace_all_step(i_res.buf, query, replacement, hit + rlen, remaining - 1)

# Deletes one byte before (`row`, `col`), joining with the previous line when `col == 0`.
pub task buffer_delete_char(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm pos = row_col_to_offset(full, row, col)
    if pos <= 0:
        return EditResult(buf: buf, row: 0, col: 0)
    return record_delete(buf, pos - 1, 1, row, col)

# Deletes one byte at (`row`, `col`), joining the next line when at EOL.
pub task buffer_delete_forward(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm pos = row_col_to_offset(full, row, col)
    if pos >= text_len(full):
        return EditResult(buf: buf, row: row, col: col)
    return record_delete(buf, pos, 1, row, col)

# Deletes the line at `row`, preserving at least one empty line in the buffer.
pub task buffer_delete_line(buf: TextBuffer, row: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm total_len = text_len(full)
    imm total_rows = buffer_line_count(buf)
    imm r = clamp_num(row, 0, total_rows - 1)
    if total_rows <= 1:
        if total_len <= 0:
            return EditResult(buf: buf, row: 0, col: 0)
        return record_delete(buf, 0, total_len, r, 0)
    imm start_off = row_col_to_offset(full, r, 0)
    imm line_len = buffer_line_len(buf, r)
    if r < total_rows - 1:
        return record_delete(buf, start_off, line_len + 1, r, 0)
    return record_delete(buf, start_off - 1, line_len + 1, r, 0)

# Applies the inverse of an edit op to the Piece Table.
task apply_undo_op(buf: TextBuffer, kind: NUMBER, pos: NUMBER, txt: TEXT) -> TextBuffer:
    if num_eq(kind, OP_INSERT):
        return apply_piece_delete(buf, pos, text_len(txt))
    return apply_piece_insert(buf, pos, txt)

# Applies an edit op forward to the Piece Table.
task apply_redo_op(buf: TextBuffer, kind: NUMBER, pos: NUMBER, txt: TEXT) -> TextBuffer:
    if num_eq(kind, OP_INSERT):
        return apply_piece_insert(buf, pos, txt)
    return apply_piece_delete(buf, pos, text_len(txt))

# Reverts the most recent edit operation from `undo_*` and pushes it onto `redo_*`.
pub task buffer_undo(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    if not buffer_can_undo(buf):
        return EditResult(buf: buf, row: row, col: col)
    imm u_kind = buf.undo_kind
    imm last = (count of u_kind) - 1
    imm kind = num_at(u_kind, last)
    imm pos = num_at(buf.undo_pos, last)
    imm txt = text_at(buf.undo_text, last)
    imm op_row = num_at(buf.undo_row, last)
    imm op_col = num_at(buf.undo_col, last)
    imm reverted = apply_undo_op(buf, kind, pos, txt)
    imm final_buf = TextBuffer(
        original: reverted.original,
        add_buf: reverted.add_buf,
        piece_src: reverted.piece_src,
        piece_start: reverted.piece_start,
        piece_len: reverted.piece_len,
        path: reverted.path,
        dirty: true,
        undo_kind: pop_num(buf.undo_kind),
        undo_pos: pop_num(buf.undo_pos),
        undo_text: pop_text(buf.undo_text),
        undo_row: pop_num(buf.undo_row),
        undo_col: pop_num(buf.undo_col),
        redo_kind: push_num(buf.redo_kind, kind),
        redo_pos: push_num(buf.redo_pos, pos),
        redo_text: push_text(buf.redo_text, txt),
        redo_row: push_num(buf.redo_row, op_row),
        redo_col: push_num(buf.redo_col, op_col),
        cached_lines: reverted.cached_lines,
    )
    return EditResult(buf: final_buf, row: op_row, col: op_col)

# Re-applies the most recently undone operation from `redo_*`.
pub task buffer_redo(buf: TextBuffer, row: NUMBER, col: NUMBER) -> EditResult:
    if not buffer_can_redo(buf):
        return EditResult(buf: buf, row: row, col: col)
    imm r_kind = buf.redo_kind
    imm last = (count of r_kind) - 1
    imm kind = num_at(r_kind, last)
    imm pos = num_at(buf.redo_pos, last)
    imm txt = text_at(buf.redo_text, last)
    imm op_row = num_at(buf.redo_row, last)
    imm op_col = num_at(buf.redo_col, last)
    imm reapplied = apply_redo_op(buf, kind, pos, txt)
    imm next_pos: NUMBER = if num_eq(kind, OP_INSERT) then pos + text_len(txt) else pos
    imm final_buf = TextBuffer(
        original: reapplied.original,
        add_buf: reapplied.add_buf,
        piece_src: reapplied.piece_src,
        piece_start: reapplied.piece_start,
        piece_len: reapplied.piece_len,
        path: reapplied.path,
        dirty: true,
        undo_kind: push_num(buf.undo_kind, kind),
        undo_pos: push_num(buf.undo_pos, pos),
        undo_text: push_text(buf.undo_text, txt),
        undo_row: push_num(buf.undo_row, op_row),
        undo_col: push_num(buf.undo_col, op_col),
        redo_kind: pop_num(buf.redo_kind),
        redo_pos: pop_num(buf.redo_pos),
        redo_text: pop_text(buf.redo_text),
        redo_row: pop_num(buf.redo_row),
        redo_col: pop_num(buf.redo_col),
        cached_lines: reapplied.cached_lines,
    )
    imm full = buffer_to_text(final_buf)
    return EditResult(buf: final_buf, row: offset_to_row(full, next_pos), col: offset_to_col(full, next_pos))

# Extracts text between normalized (start_row, start_col) and (end_row, end_col).
pub task buffer_extract_range(buf: TextBuffer, sr: NUMBER, sc: NUMBER, er: NUMBER, ec: NUMBER) -> TEXT:
    imm full = buffer_to_text(buf)
    imm s_off = row_col_to_offset(full, sr, sc)
    imm e_off = row_col_to_offset(full, er, ec)
    if e_off <= s_off:
        return ""
    return text_slice(full, s_off, e_off)

# Deletes text between normalized (start_row, start_col) and (end_row, end_col), recorded for Undo.
pub task buffer_delete_range(buf: TextBuffer, sr: NUMBER, sc: NUMBER, er: NUMBER, ec: NUMBER) -> EditResult:
    imm full = buffer_to_text(buf)
    imm s_off = row_col_to_offset(full, sr, sc)
    imm e_off = row_col_to_offset(full, er, ec)
    if e_off <= s_off:
        return EditResult(buf: buf, row: sr, col: sc)
    return record_delete(buf, s_off, e_off - s_off, sr, sc)

# Returns the disk modification timestamp (mtime) of `path`, or 0 if missing/unreadable.
pub task buffer_disk_mtime(path: TEXT) -> NUMBER:
    if path == "" or path does not exist:
        return 0
    capture exec ["stat", "-c", "%Y", path] = out or:
        return 0
    imm cleaned = trim out
    to number cleaned = ts or:
        return 0
    return ts

# Returns true if the file at `path` has a newer/different mtime on disk than `expected_mtime`.
pub task buffer_mtime_changed(path: TEXT, expected_mtime: NUMBER) -> FLAG:
    if path == "" or expected_mtime <= 0:
        return false
    imm cur = buffer_disk_mtime(path)
    if cur <= 0:
        return false
    return (cur - expected_mtime) > 0.001 or (expected_mtime - cur) > 0.001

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
    imm lines = split_lines(buffer_to_text(buf))
    imm total = count of lines
    mut r: NUMBER = clamp_num(start_row, 0, total - 1)
    mut col: NUMBER = start_col
    mut checked: NUMBER = 0
    while checked < total:
        imm cur_line = text_at(lines, r)
        imm hit_col = find_in_line(cur_line, query, col)
        if hit_col >= 0:
            return SearchHit(found: true, row: r, col: hit_col)
        r += 1
        if r >= total:
            r = 0
        col = 0
        checked += 1
    return SearchHit(found: false, row: start_row, col: start_col)
