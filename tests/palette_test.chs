# tests/palette_test.chs — Unit tests for Command Palette and fuzzy quick switcher.

import "../src/palette.chs" as pal

test "fuzzy_match performs case-insensitive subsequence matching":
    assert pal.fuzzy_match("", "src/main.chs") == true
    assert pal.fuzzy_match("smn", "src/main.chs") == true
    assert pal.fuzzy_match("BUF", "src/buffer.chs") == true
    assert pal.fuzzy_match("zzz", "src/main.chs") == false
    assert pal.fuzzy_match("nm", "src/main.chs") == false
    assert pal.fuzzy_match("mn", "src/main.chs") == true
    assert pal.fuzzy_match("zma", "src/main.chs") == false

test "palette_commands includes required core commands":
    imm cmds = pal.palette_commands()
    assert_eq(count of cmds, 11)
    assert_eq(pal.palette_item_at(cmds, 0), "Open Folder...")
    assert_eq(pal.palette_item_at(cmds, 1), "Toggle Explorer (Ctrl+E)")
    assert_eq(pal.palette_item_at(cmds, 2), "New File (Ctrl+N)")
    assert_eq(pal.palette_item_at(cmds, 3), "Help / Keybindings")
    assert_eq(pal.palette_item_at(cmds, 4), "Toggle Line Numbers")
    assert_eq(pal.palette_item_at(cmds, 5), "Toggle Wrap")

test "palette_filter narrows items by fuzzy query":
    imm cmds = pal.palette_commands()
    imm hits = pal.palette_filter(cmds, "tlnu")
    assert_eq(count of hits, 1)
    assert_eq(pal.palette_item_at(hits, 0), "Toggle Line Numbers")

test "render_palette_overlay renders header and matches":
    imm cmds = pal.palette_commands()
    imm out = pal.render_palette_overlay(pal.PaletteMode.Commands, "tog", cmds, 0, 40)
    assert out != ""
