# tests/recovery_test.chs — Unit tests for crash recovery auto-swap backups.

import "../src/recovery.chs" as rv

test "recovery_key sanitizes path separators into flat swap filename":
    assert_eq(rv.recovery_key("src/main.chs"), "src_main.chs.swp")
    assert_eq(rv.recovery_key(""), "untitled.swp")

test "recovery_save, exists, and clear round-trip atomically":
    imm dir = "/tmp/clef_recovery_test_dir"
    imm swp = "/tmp/clef_recovery_test_dir/demo.swp"
    assert rv.recovery_save(dir, swp, "unsaved draft") == true
    assert rv.recovery_exists(swp) == true
    rv.recovery_clear(swp)
    assert rv.recovery_exists(swp) == false
    imm _rd = fs_remove_all(dir)
