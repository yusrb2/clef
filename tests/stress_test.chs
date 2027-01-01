# tests/stress_test.chs — Stress test for Piece Table, Line-Offset Index, and Undo/Redo consistency.

import "../src/buffer.chs" as buffer

test "piece table and line-offset index survive 50 chained edits and undo/redo":
    mut b = buffer.buffer_empty()
    mut r: NUMBER = 0
    mut c: NUMBER = 0
    mut step: NUMBER = 0
    while step < 25:
        imm res1 = buffer.buffer_insert_char(b, r, c, "imm x = 1")
        imm res2 = buffer.buffer_insert_newline(res1.buf, res1.row, res1.col)
        b = res2.buf
        r = res2.row
        c = res2.col
        step += 1
    assert_eq(buffer.buffer_line_count(b), 26)
    imm offs = buffer.buffer_line_offsets(b)
    assert_eq(count of offs, 26)
    assert_eq(buffer.buffer_offset_for_row(offs, 0), 0)
    assert_eq(buffer.buffer_offset_for_row(offs, 1), 10)
    assert_eq(buffer.buffer_offset_for_row(offs, 25), 250)
    mut undos: NUMBER = 0
    while undos < 10:
        imm u = buffer.buffer_undo(b, r, c)
        b = u.buf
        r = u.row
        c = u.col
        undos += 1
    assert_eq(buffer.buffer_line_count(b), 21)
    mut redos: NUMBER = 0
    while redos < 10:
        imm rd = buffer.buffer_redo(b, r, c)
        b = rd.buf
        r = rd.row
        c = rd.col
        redos += 1
    assert_eq(buffer.buffer_line_count(b), 26)
