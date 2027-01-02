# tests/edit_utils_test.chs — Unit tests for Auto-Indent, Smart Home, and Toggle Comment.

import "../src/edit_utils.chs" as eu

test "leading_indent handles spaces, tabs, empty, and unindented lines":
    assert_eq(eu.leading_indent("    imm x = 1"), "    ")
    assert_eq(eu.leading_indent("\t  foo"), "\t  ")
    assert_eq(eu.leading_indent("no indent"), "")
    assert_eq(eu.leading_indent(""), "")
    assert_eq(eu.leading_indent("   "), "   ")

test "smart_home_col toggles between first non-space and col 0":
    imm line = "    hello world"
    assert_eq(eu.smart_home_col(line, 10), 4)
    assert_eq(eu.smart_home_col(line, 0), 4)
    assert_eq(eu.smart_home_col(line, 4), 0)
    assert_eq(eu.smart_home_col("plain", 3), 0)
    assert_eq(eu.smart_home_col("", 0), 0)
    assert_eq(eu.smart_home_col("    ", 2), 0)

test "comment_prefix_for selects prefix by extension":
    assert_eq(eu.comment_prefix_for("src/main.chs"), "#")
    assert_eq(eu.comment_prefix_for("script.py"), "#")
    assert_eq(eu.comment_prefix_for(""), "#")
    assert_eq(eu.comment_prefix_for("src/term_posix.c"), "//")
    assert_eq(eu.comment_prefix_for("lib.rs"), "//")

test "toggle_comment_line handles add, remove with/without space, and blank lines":
    assert_eq(eu.toggle_comment_line("    imm x = 1", "#"), "    # imm x = 1")
    assert_eq(eu.toggle_comment_line("    # imm x = 1", "#"), "    imm x = 1")
    assert_eq(eu.toggle_comment_line("    #imm x = 1", "#"), "    imm x = 1")
    assert_eq(eu.toggle_comment_line("  int a = 0;", "//"), "  // int a = 0;")
    assert_eq(eu.toggle_comment_line("  // int a = 0;", "//"), "  int a = 0;")
    assert_eq(eu.toggle_comment_line("  //int a = 0;", "//"), "  int a = 0;")
    assert_eq(eu.toggle_comment_line("", "#"), "")
    assert_eq(eu.toggle_comment_line("    ", "#"), "    ")

test "adjust_comment_col keeps cursor clamped inside line":
    assert_eq(eu.adjust_comment_col("abc", "# abc", 2), 4)
    assert_eq(eu.adjust_comment_col("# abc", "abc", 4), 2)
    assert_eq(eu.adjust_comment_col("# abc", "abc", 0), 0)

test "auto-pair helpers match opening and closing delimiters":
    assert_eq(eu.closing_pair_for("("), ")")
    assert_eq(eu.closing_pair_for("["), "]")
    assert_eq(eu.closing_pair_for(r"{"), "}")
    assert_eq(eu.closing_pair_for("\""), "\"")
    assert_eq(eu.closing_pair_for("a"), "")
    assert eu.is_closing_delim(")") == true
    assert eu.is_closing_delim("x") == false

test "find_matching_bracket handles nested pairs forward and backward":
    imm s = "fn(a, [b + (c)])"
    assert_eq(eu.find_matching_bracket(s, 2), 15)
    assert_eq(eu.find_matching_bracket(s, 15), 2)
    assert_eq(eu.find_matching_bracket(s, 6), 14)
    assert_eq(eu.find_matching_bracket(s, 11), 13)
    assert_eq(eu.find_matching_bracket(s, 0), -1)

test "join_lines_text trims leading whitespace of joined line":
    assert_eq(eu.join_lines_text("hello", "    world"), "hello world")
    assert_eq(eu.join_lines_text("hello", "   "), "hello")

test "prev_word_col and next_word_col navigate across word boundaries":
    imm line = "imm foo = bar(baz)"
    assert_eq(eu.prev_word_col(line, 18), 17)
    assert_eq(eu.prev_word_col(line, 17), 14)
    assert_eq(eu.prev_word_col(line, 7), 4)
    assert_eq(eu.prev_word_col(line, 0), 0)
    assert_eq(eu.next_word_col(line, 0), 3)
    assert_eq(eu.next_word_col(line, 3), 7)
    assert_eq(eu.next_word_col(line, 10), 13)
    assert_eq(eu.next_word_col(line, 18), 18)
