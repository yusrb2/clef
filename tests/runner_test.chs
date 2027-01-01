# tests/runner_test.chs — Unit tests for build/run/test output drawer.

import "../src/runner.chs" as rn

test "runner drawer toggles open/closed and reports height":
    imm r0 = rn.runner_empty()
    assert r0.open == false
    assert_eq(rn.runner_height(r0), 0)
    imm r1 = rn.runner_toggle(r0)
    assert r1.open == true
    assert_eq(rn.runner_height(r1), 6)
    assert rn.render_runner_drawer(r1, 40) != ""
    imm r2 = rn.runner_close(r1)
    assert r2.open == false
