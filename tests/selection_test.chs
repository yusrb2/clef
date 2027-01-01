# tests/selection_test.chs — Unit tests for multi-line selection normalization and OSC 52.

import "../src/selection.chs" as sel

test "sel_normalize orders backward multi-line selections":
    imm s0 = sel.sel_extend(sel.sel_none(), 4, 10, 1, 2)
    assert sel.sel_has_range(s0) == true
    imm n = sel.sel_normalize(s0)
    assert_eq(n.start_row, 1)
    assert_eq(n.start_col, 2)
    assert_eq(n.end_row, 4)
    assert_eq(n.end_col, 10)

test "sel_line_start and sel_line_end clip across lines":
    imm s0 = sel.sel_extend(sel.sel_none(), 1, 3, 3, 5)
    imm n = sel.sel_normalize(s0)
    assert_eq(sel.sel_line_start(n, 0, 10), -1)
    assert_eq(sel.sel_line_start(n, 1, 10), 3)
    assert_eq(sel.sel_line_end(n, 1, 10), 10)
    assert_eq(sel.sel_line_start(n, 2, 10), 0)
    assert_eq(sel.sel_line_end(n, 2, 10), 10)
    assert_eq(sel.sel_line_start(n, 3, 10), 0)
    assert_eq(sel.sel_line_end(n, 3, 10), 5)
    assert_eq(sel.sel_line_start(n, 4, 10), -1)

test "osc52_sequence wraps base64 payload":
    imm seq = sel.osc52_sequence("aGVsbG8=")
    assert_eq(seq, "\x1b]52;c;aGVsbG8=\x07")
