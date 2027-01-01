# tests/tabs_test.chs — Unit tests for multiple buffers and minimal tabline.

import "../src/tabs.chs" as tabs

test "single tab hides tabline":
    imm tb = tabs.tabs_single("a.chs", "hello")
    assert_eq(tabs.tabs_count(tb), 1)
    assert tabs.tabs_visible(tb) == false
    assert_eq(tabs.render_tabline(tb, 80), "")

test "multiple tabs show tabline with active and dirty markers":
    imm t0 = tabs.tabs_single("src/a.chs", "aaa")
    imm t1 = tabs.tabs_add(t0, "src/b.chs", "bbb")
    imm t2 = tabs.tabs_store_active(t1, "src/a.chs", "aaa!", true, 2, 4, 1, 0)
    assert_eq(tabs.tabs_count(t2), 2)
    assert tabs.tabs_visible(t2) == true
    imm bar = tabs.render_tabline(t2, 80)
    assert bar != ""
    assert_eq(tabs.tabs_text_at(t2.texts, 0), "aaa!")
    assert_eq(tabs.tabs_flag_at(t2.dirty, 0), true)
    assert_eq(tabs.tabs_num_at(t2.rows, 0), 2)
    assert_eq(tabs.tabs_num_at(t2.cols, 0), 4)

test "step index wraps around cleanly":
    imm t0 = tabs.tabs_single("a.chs", "")
    imm t1 = tabs.tabs_add(t0, "b.chs", "")
    imm t2 = tabs.tabs_add(t1, "c.chs", "")
    assert_eq(tabs.tabs_step_index(t2, -1), 2)
    assert_eq(tabs.tabs_step_index(t2, 1), 1)
    imm t3 = tabs.tabs_set_active(t2, 2)
    assert_eq(tabs.tabs_step_index(t3, 1), 0)

test "tab_display_name extracts basename or untitled":
    assert_eq(tabs.tab_display_name("src/main.chs"), "main.chs")
    assert_eq(tabs.tab_display_name("README.md"), "README.md")
    assert_eq(tabs.tab_display_name(""), "[untitled]")
