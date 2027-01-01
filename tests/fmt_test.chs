# tests/fmt_test.chs — Unit tests for .chs auto-formatter and 4-space indent guard.

import "../src/fmt.chs" as fm

test "fmt_line converts tabs to 4 spaces and trims trailing whitespace":
    assert_eq(fm.fmt_line("\timm x = 1   \t"), "    imm x = 1")

test "fmt_is_valid_indent enforces multiples of 4 spaces":
    assert fm.fmt_is_valid_indent("imm x = 1") == true
    assert fm.fmt_is_valid_indent("    imm x = 1") == true
    assert fm.fmt_is_valid_indent("        return") == true
    assert fm.fmt_is_valid_indent("  bad indent") == false
    assert fm.fmt_is_valid_indent("   ") == true

test "fmt_document guarantees single POSIX trailing newline":
    assert_eq(fm.fmt_document("a  \n\tb\t"), "a\n    b\n")
    assert_eq(fm.fmt_first_bad_indent_line("ok\n  bad\n    ok"), 2)
    assert_eq(fm.fmt_first_bad_indent_line("ok\n    ok\n"), 0)
