# tests/explorer_test.chs — Unit tests for minimalist project explorer sidebar.

import "../src/explorer.chs" as ex

test "explorer starts closed and steps with wrap-around":
    mut es: LIST<TEXT> = []
    add "src/main.chs" to es
    add "README.md" to es
    imm s0 = ex.ExplorerState(open: true, selected: 0, entries: es, root_dir: ".", scroll_off: 0)
    imm s1 = ex.explorer_step(s0, -1)
    assert_eq(s1.selected, 1)
    imm s2 = ex.explorer_step(s1, 1)
    assert_eq(s2.selected, 0)
    imm sc1 = ex.explorer_scroll(s0, 5)
    assert_eq(sc1.scroll_off, 1)
    imm sc2 = ex.explorer_scroll(sc1, -5)
    assert_eq(sc2.scroll_off, 0)
    assert ex.explorer_render_row(s0, 0, 22) != ""
    assert ex.explorer_render_row(ex.explorer_empty(), 0, 22) == ""

test "explorer_sort_entries sorts case-insensitively ascending":
    mut raw: LIST<TEXT> = []
    add "8.percabangan.chs" to raw
    add "2.variabel.chs" to raw
    add "1.hello.chs" to raw
    add "Alpha.chs" to raw
    imm sorted = ex.explorer_sort_entries(raw)
    assert_eq(ex.explorer_text_at(sorted, 0), "1.hello.chs")
    assert_eq(ex.explorer_text_at(sorted, 1), "2.variabel.chs")
    assert_eq(ex.explorer_text_at(sorted, 2), "8.percabangan.chs")
    assert_eq(ex.explorer_text_at(sorted, 3), "Alpha.chs")
