# tests/utf8_test.chs — Unit tests for lightweight UTF-8 decoding and cursor boundary navigation.

import "../src/utf8.chs" as u8

test "utf8_lead_width decodes 1..4 byte lead bytes and falls back to 1 on invalid":
    assert_eq(u8.utf8_lead_width(65), 1)
    assert_eq(u8.utf8_lead_width(195), 2)
    assert_eq(u8.utf8_lead_width(226), 3)
    assert_eq(u8.utf8_lead_width(240), 4)
    assert_eq(u8.utf8_lead_width(128), 1)
    assert_eq(u8.utf8_lead_width(255), 1)

test "utf8_char_width_at handles ASCII and multibyte box/arrow glyphs":
    assert_eq(u8.utf8_char_width_at("abc", 0), 1)
    assert_eq(u8.utf8_char_width_at("a→b", 0), 1)
    assert_eq(u8.utf8_char_width_at("a→b", 1), 3)
    assert_eq(u8.utf8_char_width_at("a→b", 4), 1)
    assert_eq(u8.utf8_char_width_at("│", 0), 3)

test "utf8_next_col and utf8_prev_col step across full codepoints":
    imm s = "a→b"
    assert_eq(u8.utf8_next_col(s, 0), 1)
    assert_eq(u8.utf8_next_col(s, 1), 4)
    assert_eq(u8.utf8_next_col(s, 4), 5)
    assert_eq(u8.utf8_prev_col(s, 5), 4)
    assert_eq(u8.utf8_prev_col(s, 4), 1)
    assert_eq(u8.utf8_prev_col(s, 1), 0)
    assert_eq(u8.utf8_prev_col(s, 0), 0)

test "utf8_display_col counts codepoints instead of raw bytes":
    imm s = "a→│b"
    assert_eq(u8.utf8_display_col(s, 0), 0)
    assert_eq(u8.utf8_display_col(s, 1), 1)
    assert_eq(u8.utf8_display_col(s, 4), 2)
    assert_eq(u8.utf8_display_col(s, 7), 3)
    assert_eq(u8.utf8_display_col(s, 8), 4)
