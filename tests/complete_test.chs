# tests/complete_test.chs — Unit tests for autocomplete candidates and .chs snippets.

import "../src/complete.chs" as cp

test "word_prefix_at and word_at_col extract identifiers accurately":
    imm line = "    imm x = greet(name)"
    assert_eq(cp.word_prefix_at(line, 17), "greet")
    assert_eq(cp.word_at_col(line, 14), "greet")
    assert_eq(cp.word_at_col(line, 0), "")

test "complete_candidates merges builtins and indexed symbols":
    mut syms: LIST<TEXT> = []
    add "record_helper" to syms
    imm cands = cp.complete_candidates("rec", syms, 5)
    assert_eq(count of cands, 2)

test "expand_snippet expands Chant templates with 4-space indentation":
    imm s1 = cp.expand_snippet("rec", "    ")
    assert s1 != ""
    imm s2 = cp.expand_snippet("func", "")
    assert s2 != ""
    assert_eq(cp.expand_snippet("unknown", ""), "")

test "enclosing_call_name detects function name for live signature help":
    assert_eq(cp.enclosing_call_name("greet(a, b", 10), "greet")
    assert_eq(cp.enclosing_call_name("outer(inner(1), ", 16), "outer")
    assert_eq(cp.enclosing_call_name("plain text", 5), "")
