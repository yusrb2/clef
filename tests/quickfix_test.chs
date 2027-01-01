# tests/quickfix_test.chs — Unit tests for integrated chant check quickfix parser.

import "../src/quickfix.chs" as qf

test "qf_parse_output extracts arrow and colon-format diagnostics":
    imm sample = "  --> src/main.chs:12:5\nother/file.chs:3:9: unused variable\nplain line\n"
    imm list = qf.qf_parse_output(sample)
    assert list.open == true
    assert_eq(qf.qf_count(list), 2)
    assert_eq(qf.qf_text_at(list.files, 0), "src/main.chs")
    assert_eq(qf.qf_num_at(list.lines, 0), 12)
    assert_eq(qf.qf_num_at(list.cols, 0), 5)
    assert_eq(qf.qf_text_at(list.files, 1), "other/file.chs")
    assert_eq(qf.qf_num_at(list.lines, 1), 3)
    assert_eq(qf.qf_text_at(list.msgs, 1), "unused variable")

test "qf_step wraps selection and qf_close hides panel":
    imm sample = "a.chs:1:1: e1\nb.chs:2:2: e2\n"
    imm l0 = qf.qf_parse_output(sample)
    imm l1 = qf.qf_step(l0, -1)
    assert_eq(l1.selected, 1)
    imm l2 = qf.qf_step(l1, 1)
    assert_eq(l2.selected, 0)
    imm l3 = qf.qf_close(l2)
    assert l3.open == false
    assert_eq(qf.qf_panel_height(l3), 0)
