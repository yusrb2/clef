#!/usr/bin/env python3
"""Post-emit patch for build/clef.c.

1. Moves the generated loop arena reset in `chant_task_run_editor` so it wraps
   ONLY `render_frame` + `flush_frame` instead of resetting across
   `v_state = chant_task_handle_key(...)` (fixes use-after-free SIGSEGV).
2. Swaps `chant_perm_arena` with a dedicated reusable `clef_render_arena`
   during `render_frame` + `flush_frame` (and skips `chant_intern_short`).
   - Inner loop resets only touch `chant_arena`, never `clef_render_arena`.
   - `chant_perm_arena` and `chant_intern_slots` remain 100% untouched.
   - All render-frame memory is reclaimed in O(1) after each frame with
     zero `mmap`/`munmap` churn and zero O(chunks) slowdown.
"""
from pathlib import Path
import re
import sys


def main() -> None:
    path = Path(sys.argv[1] if len(sys.argv) > 1 else "build/clef.c")
    s = path.read_text()

    # 1. Declare `clef_in_render` and `clef_render_arena` right before `chant_choose_alloc`.
    choose_target = (
        "CHANT_UNUSED static inline void *chant_choose_alloc(bool persist, size_t sz) {"
    )
    choose_decl = (
        "static bool clef_in_render = false;\n"
        "static ChantArena clef_render_arena = { NULL };\n"
        "static void clef_render_arena_reset(void) {\n"
        "    while (clef_render_arena.head && clef_render_arena.head->next) {\n"
        "        ChantArenaChunk *old = clef_render_arena.head;\n"
        "        clef_render_arena.head = old->next;\n"
        "        CHANT_ASAN_UNPOISON(old->data, old->cap);\n"
        "        chant_page_free(old, old->total_cap);\n"
        "    }\n"
        "    if (clef_render_arena.head) {\n"
        "        if (clef_render_arena.head->used > 0) {\n"
        "            CHANT_ASAN_POISON(clef_render_arena.head->data, clef_render_arena.head->used);\n"
        "        }\n"
        "        clef_render_arena.head->used = 0;\n"
        "        clef_render_arena.head->high_water = 0;\n"
        "    }\n"
        "}\n"
    )
    if choose_target not in s:
        raise SystemExit("ERROR: could not find chant_choose_alloc in " + str(path))
    s = s.replace(choose_target, choose_decl + choose_target, 1)

    # 2. Skip `chant_intern_short` during `render_frame` so no intern slot points into `clef_render_arena`.
    intern_fn = "static char *chant_intern_short(const char * restrict s, size_t len) {\n"
    intern_fn_repl = (
        "static char *chant_intern_short(const char * restrict s, size_t len) {\n"
        "    if (clef_in_render) {\n"
        "        char *tmp = (char *)chant_arena_alloc_in(&chant_perm_arena, len + 1u);\n"
        "        if (len > 0) memcpy(tmp, s, len);\n"
        "        tmp[len] = '\\0';\n"
        "        return tmp;\n"
        "    }\n"
    )
    if intern_fn not in s:
        raise SystemExit("ERROR: could not find chant_intern_short in " + str(path))
    s = s.replace(intern_fn, intern_fn_repl, 1)

    # 3. Wrap `render_frame` + `flush_frame` with arena mark/reset AND `clef_render_arena` swap.
    pat = re.compile(
        r"(static void chant_task_run_editor\(chant_rec_EditorState v_initial\) \{\n"
        r"    \(void\)v_initial;\n"
        r"    chant_recursion_enter\(\);\n"
        r"    CHANT_UNUSED chant_rec_EditorState v_state = v_initial;\n"
        r"    CHANT_UNUSED bool v_dirty_screen = true;\n"
        r"    CHANT_UNUSED int64_t v__last_bytes = \(int64_t\)\(0\.0\);\n)"
        r"    ChantArenaMark (\w+) = chant_arena_mark\(\);\n"
        r"    for \(;;\) \{\n"
        r"        chant_arena_reset\(\2\);\n"
        r"(        CHANT_UNUSED bool \w+ = \(\(v_state\)\.should_quit\);\n"
        r"        if \(\w+\) \{\n"
        r"            break;\n"
        r"        \}\n"
        r"        if \(v_dirty_screen\) \{\n)"
        r"(            CHANT_UNUSED const char \*\w+ = chant_task_render_frame\(v_state\);\n"
        r"            CHANT_UNUSED const char \*v_frame = \w+;\n"
        r"            CHANT_UNUSED int64_t \w+ = chant_task_flush_frame\(v_frame\);\n"
        r"            v__last_bytes = \w+;\n"
        r"            v_dirty_screen = false;\n)"
        r"(        \})"
    )

    m = pat.search(s)
    if not m:
        raise SystemExit("ERROR: could not find chant_task_run_editor loop arena mark in " + str(path))
    mark_name = m.group(2)
    repl = (
        m.group(1)
        + "    for (;;) {\n"
        + m.group(3)
        + "            ChantArenaMark _clef_render_mark = chant_arena_mark();\n"
        + "            ChantArena _clef_saved_perm = chant_perm_arena;\n"
        + "            chant_perm_arena = clef_render_arena;\n"
        + "            clef_in_render = true;\n"
        + m.group(4)
        + "            clef_in_render = false;\n"
        + "            clef_render_arena = chant_perm_arena;\n"
        + "            chant_perm_arena = _clef_saved_perm;\n"
        + "            clef_render_arena_reset();\n"
        + "            chant_arena_reset(_clef_render_mark);\n"
        + m.group(5)
    )
    s = s[: m.start()] + repl + s[m.end() :]
    s = s.replace(f"    chant_arena_reset({mark_name});\n", "", 1)
    path.write_text(s)
    print(f"Patched {path}: moved {mark_name} and installed reusable clef_render_arena.")


if __name__ == "__main__":
    main()
