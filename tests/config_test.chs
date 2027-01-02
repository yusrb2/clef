# tests/config_test.chs — Unit tests for flat key=value config parser.

import "../src/config.chs" as cfg

test "config_default sets expected defaults":
    imm c = cfg.config_default()
    assert_eq(c.tab_width, 4)
    assert c.show_gutter == true
    assert c.soft_wrap == false
    assert_eq(c.color_column, 80)
    assert c.auto_pair == true
    assert c.auto_indent == true

test "config_apply_line parses valid overrides and ignores comments":
    mut c = cfg.config_default()
    c = cfg.config_apply_line(c, "# comment")
    c = cfg.config_apply_line(c, "tab_width=2")
    c = cfg.config_apply_line(c, "line_numbers=false")
    c = cfg.config_apply_line(c, "soft_wrap=true")
    c = cfg.config_apply_line(c, "color_column=100")
    c = cfg.config_apply_line(c, "auto_pair=false")
    c = cfg.config_apply_line(c, "auto_indent=false")
    assert_eq(c.tab_width, 2)
    assert c.show_gutter == false
    assert c.soft_wrap == true
    assert_eq(c.color_column, 100)
    assert c.auto_pair == false
    assert c.auto_indent == false
