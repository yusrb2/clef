# tests/grep_test.chs — Unit tests for project-wide grep normalization.

import "../src/grep.chs" as gr

test "grep_to_quickfix_text normalizes grep output and skips build/.git":
    imm raw = "./src/main.chs:10:  task main():\n./build/clef.c:1:noise\n./.git/HEAD:1:ref\n"
    imm norm = gr.grep_to_quickfix_text(raw)
    assert_eq(norm, "src/main.chs:10:1:task main():\n")
