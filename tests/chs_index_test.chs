# tests/chs_index_test.chs — Unit tests for native .chs symbol indexer and jump stack.

import "../src/chs_index.chs" as ix

test "indexes task, func, record, enum, contract, impl, and const":
    imm src = "pub record Foo:\n    x: NUMBER\nenum Mode:\n    On\ncontract Run:\n    task go()\nimpl Foo:\n    task bar(self):\n        return\nconst MAX: NUMBER = 10\npub task greet(name: TEXT) -> TEXT:\n    return name\n"
    imm idx = ix.idx_index_text(ix.idx_empty(), "demo.chs", src)
    assert_eq(ix.idx_count(idx), 8)
    imm hit = ix.idx_lookup(idx, "greet")
    assert hit.found == true
    assert_eq(hit.kind, "Func")
    assert_eq(hit.line, 11)
    imm rec = ix.idx_lookup(idx, "Foo")
    assert rec.found == true
    assert_eq(rec.kind, "Record")

test "reindex replaces stale symbols for a file":
    imm i1 = ix.idx_index_text(ix.idx_empty(), "a.chs", "task old_fn():\n    return\n")
    imm i2 = ix.idx_reindex_file(i1, "a.chs", "task new_fn():\n    return\n")
    assert ix.idx_lookup(i2, "old_fn").found == false
    assert ix.idx_lookup(i2, "new_fn").found == true

test "jump stack pushes, peeks, and pops LIFO":
    imm s0 = ix.jump_empty()
    assert ix.jump_has(s0) == false
    imm s1 = ix.jump_push(s0, "a.chs", 3, 2)
    imm s2 = ix.jump_push(s1, "b.chs", 10, 0)
    imm top = ix.jump_peek(s2)
    assert top.found == true
    assert_eq(top.file, "b.chs")
    assert_eq(top.row, 10)
    imm s3 = ix.jump_pop(s2)
    assert_eq(ix.jump_peek(s3).file, "a.chs")

test "idx_enclosing_symbol returns closest preceding symbol in file":
    imm src = "record Box:\n    v: NUMBER\ntask alpha():\n    return\ntask beta():\n    return\n"
    imm idx = ix.idx_index_text(ix.idx_empty(), "m.chs", src)
    assert_eq(ix.idx_enclosing_symbol(idx, "m.chs", 2), "Box")
    assert_eq(ix.idx_enclosing_symbol(idx, "m.chs", 4), "alpha")
    assert_eq(ix.idx_enclosing_symbol(idx, "m.chs", 6), "beta")
    assert_eq(ix.idx_enclosing_symbol(idx, "other.chs", 4), "")
