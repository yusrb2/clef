# tests/session_test.chs — Unit tests for flat workspace session save/restore.

import "../src/session.chs" as ses

test "session_format and session_parse round-trip matching cwd":
    mut ps: LIST<TEXT> = []
    mut rs: LIST<NUMBER> = []
    mut cs: LIST<NUMBER> = []
    mut ros: LIST<NUMBER> = []
    add "src/main.chs" to ps
    add "src/view.chs" to ps
    add 12 to rs
    add 40 to rs
    add 4 to cs
    add 8 to cs
    add 5 to ros
    add 20 to ros
    imm raw = ses.session_format("/home/dev/clef", 1, ps, rs, cs, ros)
    imm parsed = ses.session_parse(raw, "/home/dev/clef")
    assert parsed.found == true
    assert_eq(parsed.active, 1)
    imm pps = parsed.paths
    assert_eq(count of pps, 2)

test "session_parse rejects mismatched cwd":
    mut ps: LIST<TEXT> = []
    mut rs: LIST<NUMBER> = []
    mut cs: LIST<NUMBER> = []
    mut ros: LIST<NUMBER> = []
    add "src/main.chs" to ps
    add 0 to rs
    add 0 to cs
    add 0 to ros
    imm raw = ses.session_format("/home/dev/other", 0, ps, rs, cs, ros)
    imm parsed = ses.session_parse(raw, "/home/dev/clef")
    assert parsed.found == false

test "atomic session_write_file and session_load_file round-trip":
    imm dir = "/tmp/clef_session_test_dir"
    imm path = "/tmp/clef_session_test_dir/session"
    mut ps: LIST<TEXT> = []
    mut rs: LIST<NUMBER> = []
    mut cs: LIST<NUMBER> = []
    mut ros: LIST<NUMBER> = []
    add "README.md" to ps
    add 3 to rs
    add 2 to cs
    add 0 to ros
    imm payload = ses.session_format("/tmp/proj", 0, ps, rs, cs, ros)
    assert ses.session_write_file(path, dir, payload) == true
    imm loaded = ses.session_load_file(path, "/tmp/proj")
    assert loaded.found == true
    imm lps = loaded.paths
    assert_eq(count of lps, 1)
    imm _rm = fs_remove(path)
    imm _rd = fs_remove_all(dir)
