# tests/buffer_test.chs — Unit tests for clef MVP text buffer operations and edge cases.

import "../src/buffer.chs" as buffer

test "empty buffer always has one blank line and is clean":
    imm buf = buffer.buffer_empty()
    assert_eq(buffer.buffer_line_count(buf), 1)
    assert_eq(buffer.buffer_line_at(buf, 0), "")
    assert buf.dirty == false

test "insert_char inserts at start, middle, end and marks dirty":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "h")
    imm r2 = buffer.buffer_insert_char(r1.buf, r1.row, r1.col, "o")
    imm r3 = buffer.buffer_insert_char(r2.buf, 0, 1, "e")
    imm r4 = buffer.buffer_insert_char(r3.buf, 0, 2, "l")
    imm r5 = buffer.buffer_insert_char(r4.buf, 0, 3, "l")
    imm b5 = r5.buf
    assert_eq(buffer.buffer_line_at(b5, 0), "hello")
    assert_eq(r5.col, 4)
    assert b5.dirty == true

test "insert_newline splits line and moves cursor to col 0 of new line":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "hello world")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 5)
    assert_eq(buffer.buffer_line_count(r2.buf), 2)
    assert_eq(buffer.buffer_line_at(r2.buf, 0), "hello")
    assert_eq(buffer.buffer_line_at(r2.buf, 1), " world")
    assert_eq(r2.row, 1)
    assert_eq(r2.col, 0)

test "delete_char backspaces within line and joins at col 0":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "ab")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 2)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "cd")
    imm r4 = buffer.buffer_delete_char(r3.buf, 1, 1)
    assert_eq(buffer.buffer_line_at(r4.buf, 1), "d")
    assert_eq(r4.col, 0)
    imm r5 = buffer.buffer_delete_char(r4.buf, 1, 0)
    assert_eq(buffer.buffer_line_count(r5.buf), 1)
    assert_eq(buffer.buffer_line_at(r5.buf, 0), "abd")
    assert_eq(r5.row, 0)
    assert_eq(r5.col, 2)

test "delete_char at origin is a safe no-op":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_delete_char(b0, 0, 0)
    imm b1 = r1.buf
    assert_eq(buffer.buffer_line_count(b1), 1)
    assert_eq(r1.row, 0)
    assert_eq(r1.col, 0)
    assert b1.dirty == false

test "delete_forward deletes at cursor and joins next line at EOL":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "hi")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 2)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "yo")
    imm r4 = buffer.buffer_delete_forward(r3.buf, 0, 0)
    assert_eq(buffer.buffer_line_at(r4.buf, 0), "i")
    imm r5 = buffer.buffer_delete_forward(r4.buf, 0, 1)
    assert_eq(buffer.buffer_line_count(r5.buf), 1)
    assert_eq(buffer.buffer_line_at(r5.buf, 0), "iyo")
    assert_eq(r5.row, 0)
    assert_eq(r5.col, 1)

test "delete_line always preserves at least one line":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "only")
    imm r2 = buffer.buffer_delete_line(r1.buf, 0)
    imm b2 = r2.buf
    assert_eq(buffer.buffer_line_count(b2), 1)
    assert_eq(buffer.buffer_line_at(b2, 0), "")
    assert b2.dirty == true

test "find_forward finds across lines and wraps around":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "alpha beta")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 10)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "gamma alpha")
    imm hit1 = buffer.buffer_find_forward(r3.buf, "alpha", 0, 1)
    assert hit1.found == true
    assert_eq(hit1.row, 1)
    assert_eq(hit1.col, 6)
    imm hit2 = buffer.buffer_find_forward(r3.buf, "alpha", 1, 7)
    assert hit2.found == true
    assert_eq(hit2.row, 0)
    assert_eq(hit2.col, 0)
    imm miss = buffer.buffer_find_forward(r3.buf, "zzz", 0, 0)
    assert miss.found == false

test "atomic save and reload round-trip clears dirty flag":
    imm path: TEXT = "/tmp/clef_buffer_roundtrip_test.txt"
    imm b0 = buffer.buffer_new_named(path)
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "line one")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 8)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "line two")
    imm b3 = r3.buf
    assert b3.dirty == true
    imm saved = buffer.buffer_save(b3)
    assert saved.dirty == false
    imm loaded = buffer.buffer_load(path)
    assert_eq(buffer.buffer_line_count(loaded), 2)
    assert_eq(buffer.buffer_line_at(loaded, 0), "line one")
    assert_eq(buffer.buffer_line_at(loaded, 1), "line two")
    assert loaded.dirty == false
    imm _rm = fs_remove(path)

test "piece table splits original piece on middle insert and delete":
    imm path: TEXT = "/tmp/clef_piece_split_test.txt"
    write "abcdef" to path or stop "write failed"
    imm b0 = buffer.buffer_load(path)
    imm r1 = buffer.buffer_insert_char(b0, 0, 3, "XY")
    assert_eq(buffer.buffer_to_text(r1.buf), "abcXYdef")
    imm r2 = buffer.buffer_delete_char(r1.buf, 0, 4)
    assert_eq(buffer.buffer_to_text(r2.buf), "abcYdef")
    imm r3 = buffer.buffer_delete_forward(r2.buf, 0, 3)
    assert_eq(buffer.buffer_to_text(r3.buf), "abcdef")
    imm _rm = fs_remove(path)

test "undo and redo replay insert and delete operations cleanly":
    imm b0 = buffer.buffer_empty()
    assert buffer.buffer_can_undo(b0) == false
    assert buffer.buffer_can_redo(b0) == false
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "hello")
    imm r2 = buffer.buffer_insert_newline(r1.buf, r1.row, r1.col)
    imm r3 = buffer.buffer_insert_char(r2.buf, r2.row, r2.col, "world")
    assert_eq(buffer.buffer_to_text(r3.buf), "hello\nworld")
    assert buffer.buffer_can_undo(r3.buf) == true

    imm u1 = buffer.buffer_undo(r3.buf, r3.row, r3.col)
    assert_eq(buffer.buffer_to_text(u1.buf), "hello\n")
    assert_eq(u1.row, 1)
    assert_eq(u1.col, 0)
    assert buffer.buffer_can_redo(u1.buf) == true

    imm u2 = buffer.buffer_undo(u1.buf, u1.row, u1.col)
    assert_eq(buffer.buffer_to_text(u2.buf), "hello")
    assert_eq(u2.row, 0)
    assert_eq(u2.col, 5)

    imm rd1 = buffer.buffer_redo(u2.buf, u2.row, u2.col)
    assert_eq(buffer.buffer_to_text(rd1.buf), "hello\n")
    assert_eq(rd1.row, 1)
    assert_eq(rd1.col, 0)

    imm rd2 = buffer.buffer_redo(rd1.buf, rd1.row, rd1.col)
    assert_eq(buffer.buffer_to_text(rd2.buf), "hello\nworld")
    assert_eq(rd2.row, 1)
    assert_eq(rd2.col, 5)

test "new edit clears redo stack":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "abc")
    imm u1 = buffer.buffer_undo(r1.buf, r1.row, r1.col)
    assert buffer.buffer_can_redo(u1.buf) == true
    imm r2 = buffer.buffer_insert_char(u1.buf, u1.row, u1.col, "z")
    assert buffer.buffer_can_redo(r2.buf) == false
    assert_eq(buffer.buffer_to_text(r2.buf), "z")

test "undo restores deleted text across newline boundary":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "ab")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 2)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "cd")
    imm d1 = buffer.buffer_delete_char(r3.buf, 1, 0)
    assert_eq(buffer.buffer_to_text(d1.buf), "abcd")
    imm u1 = buffer.buffer_undo(d1.buf, d1.row, d1.col)
    assert_eq(buffer.buffer_to_text(u1.buf), "ab\ncd")
    assert_eq(u1.row, 1)
    assert_eq(u1.col, 0)

test "replace_at replaces exact span and advances cursor":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "hello world")
    imm rep = buffer.buffer_replace_at(r1.buf, 0, 6, 5, "clef")
    assert_eq(buffer.buffer_to_text(rep.buf), "hello clef")
    assert_eq(rep.row, 0)
    assert_eq(rep.col, 10)

test "replace_all replaces every non-overlapping match cleanly":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "foo bar foo baz foo")
    imm rep = buffer.buffer_replace_all(r1.buf, "foo", "qux!")
    assert_eq(buffer.buffer_to_text(rep.buf), "qux! bar qux! baz qux!")
    imm rb = rep.buf
    assert rb.dirty == true

test "extract_range and delete_range support multi-line cut and undo":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "line1")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 5)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "line2")
    imm r4 = buffer.buffer_insert_newline(r3.buf, 1, 5)
    imm r5 = buffer.buffer_insert_char(r4.buf, 2, 0, "line3")
    imm copied = buffer.buffer_extract_range(r5.buf, 0, 3, 2, 2)
    assert_eq(copied, "e1\nline2\nli")
    imm cut = buffer.buffer_delete_range(r5.buf, 0, 3, 2, 2)
    assert_eq(buffer.buffer_to_text(cut.buf), "linne3")
    imm undone = buffer.buffer_undo(cut.buf, cut.row, cut.col)
    assert_eq(buffer.buffer_to_text(undone.buf), "line1\nline2\nline3")

test "line-offset index stays consistent after newline, delete, and undo/redo":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "ab")
    imm r2 = buffer.buffer_insert_newline(r1.buf, 0, 2)
    imm r3 = buffer.buffer_insert_char(r2.buf, 1, 0, "cde")
    imm r4 = buffer.buffer_insert_newline(r3.buf, 1, 3)
    imm r5 = buffer.buffer_insert_char(r4.buf, 2, 0, "f")
    imm off1 = buffer.buffer_line_offsets(r5.buf)
    assert_eq(count of off1, 3)
    assert_eq(buffer.buffer_offset_for_row(off1, 0), 0)
    assert_eq(buffer.buffer_offset_for_row(off1, 1), 3)
    assert_eq(buffer.buffer_offset_for_row(off1, 2), 7)
    imm d1 = buffer.buffer_delete_char(r5.buf, 1, 0)
    imm off2 = buffer.buffer_line_offsets(d1.buf)
    assert_eq(count of off2, 2)
    assert_eq(buffer.buffer_offset_for_row(off2, 1), 6)
    imm u1 = buffer.buffer_undo(d1.buf, d1.row, d1.col)
    imm off3 = buffer.buffer_line_offsets(u1.buf)
    assert_eq(count of off3, 3)
    assert_eq(buffer.buffer_offset_for_row(off3, 1), 3)
    assert_eq(buffer.buffer_offset_for_row(off3, 2), 7)

test "undo coalesces adjacent word typing into a single step":
    imm b0 = buffer.buffer_empty()
    imm r1 = buffer.buffer_insert_char(b0, 0, 0, "h")
    imm r2 = buffer.buffer_insert_char(r1.buf, r1.row, r1.col, "i")
    imm r3 = buffer.buffer_insert_char(r2.buf, r2.row, r2.col, " ")
    imm r4 = buffer.buffer_insert_char(r3.buf, r3.row, r3.col, "y")
    imm r5 = buffer.buffer_insert_char(r4.buf, r4.row, r4.col, "o")
    assert_eq(buffer.buffer_to_text(r5.buf), "hi yo")
    imm u1 = buffer.buffer_undo(r5.buf, r5.row, r5.col)
    assert_eq(buffer.buffer_to_text(u1.buf), "hi ")
    imm u2 = buffer.buffer_undo(u1.buf, u1.row, u1.col)
    assert_eq(buffer.buffer_to_text(u2.buf), "hi")
    imm u3 = buffer.buffer_undo(u2.buf, u2.row, u2.col)
    assert_eq(buffer.buffer_to_text(u3.buf), "")
