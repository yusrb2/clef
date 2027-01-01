# tests/syntax_test.chs — Unit tests for lightweight .chs syntax highlighter.

import "../src/syntax.chs" as syntax

task join_kinds(xs: LIST<TEXT>) -> TEXT:
    mut out: TEXT = ""
    mut first: FLAG = true
    for item in xs:
        if first:
            out = item
            first = false
        else:
            out = f"{out},{item}"
    return out

test "detects .chs extension":
    assert syntax.is_chs_file("src/main.chs") == true
    assert syntax.is_chs_file("README.md") == false
    assert syntax.is_chs_file("notes.txt") == false

test "classifies keywords, types, strings, numbers, and comments":
    imm k1 = syntax.tokenize_kinds("imm count: NUMBER = 42 # answer")
    assert_eq(join_kinds(k1), "keyword,keyword,type,number,comment")

test "handles f-strings, r-strings, and escaped quotes":
    imm k1 = syntax.tokenize_kinds("imm msg: TEXT = f\"hi \\\"world\\\"\"")
    assert_eq(join_kinds(k1), "keyword,plain,type,string")
    imm k2 = syntax.tokenize_kinds("imm pat = r\"a#b\"")
    assert_eq(join_kinds(k2), "keyword,plain,string")

test "viewport clipping preserves highlighting for mid-line tokens":
    imm line = "# full line comment"
    imm clipped = syntax.highlight_line_window(line, 2, 6)
    assert_eq(clipped, "\x1b[90mfull\x1b[0m")

test "plain line has no ANSI escapes":
    imm out = syntax.highlight_line_window("hello world", 0, 20)
    assert_eq(out, "hello world")
