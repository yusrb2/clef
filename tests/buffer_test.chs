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
