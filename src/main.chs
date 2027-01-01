# src/main.chs — Entry point, CLI argument handling, raw-mode defer guard, and main editor loop.

import "./view.chs" as view

# Main loop: render -> read_key -> handle_key.
task run_editor(initial: view.EditorState):
    mut state = initial
    mut dirty_screen: FLAG = true
    while not state.should_quit:
        if dirty_screen:
            imm frame = view.render_frame(state)
            view.flush_frame(frame)
            dirty_screen = false
        imm ev = view.read_next_key()
        if view.is_actionable_event(ev):
            state = view.handle_key(state, ev)
            dirty_screen = true

# Enters raw mode with deterministic `defer view.close_terminal(guard)` cleanup.
task main():
    arg 1 or "" = file_path
    imm guard = view.open_terminal()
    defer view.close_terminal(guard)
    if not guard.active:
        stop "clef requires an interactive POSIX terminal (TTY)."
    imm initial = view.open_initial_state(file_path)
    run_editor(initial)

main()
