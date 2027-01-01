# src/main.chs — Entry point, CLI args (`--resume`, `--readonly`/`-R`, multi-file), defer guard, main loop.

import "./view.chs" as view

# Main loop: render -> read_key -> handle_key; saves session atomically on exit.
task run_editor(initial: view.EditorState):
    mut state = initial
    mut dirty_screen: FLAG = true
    mut _last_bytes: INT = 0
    while not state.should_quit:
        if dirty_screen:
            imm frame = view.render_frame(state)
            _last_bytes = view.flush_frame(frame)
            dirty_screen = false
        imm ev = view.read_next_key()
        if view.is_actionable_event(ev):
            state = view.handle_key(state, ev)
            dirty_screen = true
    imm zero: INT = 0
    if _last_bytes < zero:
        state = view.apply_resize(state)
    view.save_workspace_session(state)

# Opens resumed session if `--resume` is present, otherwise opens CLI file arguments.
task init_editor_state() -> view.EditorState:
    mut file_paths: LIST<TEXT> = []
    mut resume_mode: FLAG = false
    mut read_only: FLAG = false
    for a in args:
        if a == "--resume":
            resume_mode = true
        if a == "--readonly" or a == "-R":
            read_only = true
        if a != "--resume" and a != "--readonly" and a != "-R":
            add a to file_paths
    if resume_mode and (file_paths is empty):
        return view.open_resumed_session_ro(read_only)
    return view.open_initial_files_ro(file_paths, read_only)

# Enters raw mode with deterministic `defer view.close_terminal(guard)` cleanup.
task main():
    imm guard = view.open_terminal()
    defer view.close_terminal(guard)
    if not guard.active:
        stop "clef requires an interactive POSIX terminal (TTY)."
    imm initial = init_editor_state()
    run_editor(initial)

main()
