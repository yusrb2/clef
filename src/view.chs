# src/view.chs — Viewport scrolling, line-number gutter, status bar, ANSI renderer, and key handling.

import "./term.chs" as term
import "./buffer.chs" as buffer
import "./syntax.chs" as syntax
import "./edit_utils.chs" as eu
import "./tabs.chs" as tabs

# Interactive prompt mode shown in the status bar area.
pub enum PromptMode:
    None
    GotoLine
    Find
    SaveAs

# Complete editor UI state (buffer, cursor, scroll offsets, tabs, prompt, and quit flag).
pub record EditorState:
    buf: buffer.TextBuffer
    tabbar: tabs.TabBar
    row: NUMBER
    col: NUMBER
    row_offset: NUMBER
    col_offset: NUMBER
    rows: NUMBER
    cols: NUMBER
    status_msg: TEXT
    quit_warned: FLAG
    should_quit: FLAG
    prompt_mode: PromptMode
    prompt_input: TEXT
    last_query: TEXT

# Creates initial editor state for a loaded or empty buffer.
pub task state_new(buf: buffer.TextBuffer, rows: NUMBER, cols: NUMBER) -> EditorState:
    imm tb = tabs.tabs_single(buf.path, buffer.buffer_to_text(buf))
    return state_new_with_tabs(buf, tb, rows, cols)

# Creates initial editor state with an explicit TabBar (supports multi-file CLI).
pub task state_new_with_tabs(buf: buffer.TextBuffer, tb: tabs.TabBar, rows: NUMBER, cols: NUMBER) -> EditorState:
    mut msg: TEXT = "Ctrl+S Save | Ctrl+Q Quit | Ctrl+Z/Y Undo/Redo | Ctrl+/ Comment | Ctrl+F Find"
    if buf.path != "" and buf.path does not exist:
        msg = f"New file: {buf.path}"
    return EditorState(
        buf: buf,
        tabbar: tb,
        row: 0,
        col: 0,
        row_offset: 0,
        col_offset: 0,
        rows: rows,
        cols: cols,
        status_msg: msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: "",
    )

# Clones `st` with an updated `tabbar`.
task with_tabs(st: EditorState, tb: tabs.TabBar) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: tb,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: st.quit_warned,
        should_quit: st.should_quit,
        prompt_mode: st.prompt_mode,
        prompt_input: st.prompt_input,
        last_query: st.last_query,
    )

# Switches active buffer slot by `delta` (-1 previous, +1 next).
task switch_tab(st: EditorState, delta: NUMBER) -> EditorState:
    if not tabs.tabs_visible(st.tabbar):
        return st
    imm b = st.buf
    imm saved_tb = tabs.tabs_store_active(
        st.tabbar,
        b.path,
        buffer.buffer_to_text(b),
        b.dirty,
        st.row,
        st.col,
        st.row_offset,
        st.col_offset,
    )
    imm target_idx = tabs.tabs_step_index(saved_tb, delta)
    imm next_tb = tabs.tabs_set_active(saved_tb, target_idx)
    imm next_path = tabs.tabs_text_at(next_tb.paths, target_idx)
    imm next_text = tabs.tabs_text_at(next_tb.texts, target_idx)
    imm next_dirty = tabs.tabs_flag_at(next_tb.dirty, target_idx)
    imm next_row = tabs.tabs_num_at(next_tb.rows, target_idx)
    imm next_col = tabs.tabs_num_at(next_tb.cols, target_idx)
    imm next_ro = tabs.tabs_num_at(next_tb.row_offs, target_idx)
    imm next_co = tabs.tabs_num_at(next_tb.col_offs, target_idx)
    imm next_buf = buffer.buffer_restore(next_text, next_path, next_dirty)
    return scroll_to_cursor(EditorState(
        buf: next_buf,
        tabbar: next_tb,
        row: next_row,
        col: next_col,
        row_offset: next_ro,
        col_offset: next_co,
        rows: st.rows,
        cols: st.cols,
        status_msg: tabs.tab_display_name(next_path),
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    ))

# Number of decimal digits needed to display `n` in the line-number gutter.
task num_digits(n: NUMBER) -> NUMBER:
    mut val: NUMBER = n
    mut d: NUMBER = 1
    while val >= 10:
        val = val / 10
        d += 1
    return d

# Gutter width in columns (minimum 3 digits + 1 separator space).
task gutter_width(line_count: NUMBER) -> NUMBER:
    mut digits = num_digits(line_count)
    if digits < 3:
        digits = 3
    return digits + 1

# Pads a line number on the left with spaces to width `w`.
task pad_line_num(line_no: NUMBER, w: NUMBER) -> TEXT:
    imm label: TEXT = f"{line_no}"
    mut pad: NUMBER = w - buffer.text_len(label)
    mut out: TEXT = ""
    while pad > 0:
        out = f"{out} "
        pad -= 1
    return f"{out}{label}"

# Builds a string of `n` spaces.
task make_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Number of text viewport rows (reserves 1 row for status bar, plus 1 row for tabline when visible).
task text_rows(st: EditorState) -> NUMBER:
    imm tab_rows: NUMBER = if tabs.tabs_visible(st.tabbar) then 1 else 0
    mut r: NUMBER = st.rows - 1 - tab_rows
    if r < 1:
        r = 1
    return r

# Adjusts scroll offsets so cursor stays inside the visible viewport.
pub task scroll_to_cursor(st: EditorState) -> EditorState:
    imm vrows = text_rows(st)
    imm total = buffer.buffer_line_count(st.buf)
    imm gw = gutter_width(total)
    mut vcols: NUMBER = st.cols - gw
    if vcols < 1:
        vcols = 1

    mut ro: NUMBER = st.row_offset
    mut co: NUMBER = st.col_offset
    if st.row < ro:
        ro = st.row
    if st.row >= ro + vrows:
        ro = st.row - vrows + 1
    if st.col < co:
        co = st.col
    if st.col >= co + vcols:
        co = st.col - vcols + 1
    if ro < 0:
        ro = 0
    if co < 0:
        co = 0
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: ro,
        col_offset: co,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: st.quit_warned,
        should_quit: st.should_quit,
        prompt_mode: st.prompt_mode,
        prompt_input: st.prompt_input,
        last_query: st.last_query,
    )

# Formats the single status bar line at the bottom of the screen.
task render_status_bar(st: EditorState) -> TEXT:
    imm b = st.buf
    imm file_label: TEXT = if b.path == "" then "[untitled]" else b.path
    imm dirty_mark: TEXT = if b.dirty then " [*]" else ""
    imm ln: NUMBER = st.row + 1
    imm col: NUMBER = st.col + 1
    imm right: TEXT = f"Ln {ln}, Col {col} "
    mut left: TEXT = ""
    match st.prompt_mode:
        PromptMode.GotoLine -> left = f" Go to line: {st.prompt_input}"
        PromptMode.Find -> left = f" Find: {st.prompt_input}"
        PromptMode.SaveAs -> left = f" Save as: {st.prompt_input}"
        PromptMode.None -> left = f" {file_label}{dirty_mark}  |  {st.status_msg}"
    imm avail = st.cols - buffer.text_len(right)
    mut ltrim: TEXT = left
    if avail > 0 and buffer.text_len(ltrim) > avail:
        ltrim = buffer.text_slice(ltrim, 0, avail)
    mut gap: NUMBER = st.cols - buffer.text_len(ltrim) - buffer.text_len(right)
    if gap < 0:
        gap = 0
    imm filler = make_spaces(gap)
    return f"\x1b[7m{ltrim}{filler}{right}\x1b[0m"

# Renders the entire screen into one ANSI string buffer (flicker-free single write).
pub task render_frame(st: EditorState) -> TEXT:
    imm vrows = text_rows(st)
    imm total = buffer.buffer_line_count(st.buf)
    imm gw = gutter_width(total)
    imm digits = gw - 1
    mut vcols: NUMBER = st.cols - gw
    if vcols < 1:
        vcols = 1

    imm b = st.buf
    imm synced_tb = tabs.tabs_store_active(
        st.tabbar,
        b.path,
        buffer.buffer_to_text(b),
        b.dirty,
        st.row,
        st.col,
        st.row_offset,
        st.col_offset,
    )
    imm tab_hdr = tabs.render_tabline(synced_tb, st.cols)
    imm top_offset: NUMBER = if tabs.tabs_visible(synced_tb) then 2 else 1
    imm use_hl = syntax.is_chs_file(b.path)
    mut frame: TEXT = f"\x1b[?25l\x1b[H{tab_hdr}"
    mut y: NUMBER = 0
    while y < vrows:
        imm file_row = st.row_offset + y
        if file_row < total:
            imm line = buffer.buffer_line_at(st.buf, file_row)
            imm visible = if use_hl then syntax.highlight_line_window(line, st.col_offset, st.col_offset + vcols) else buffer.text_slice(line, st.col_offset, st.col_offset + vcols)
            imm num_str = pad_line_num(file_row + 1, digits)
            frame = f"{frame}\x1b[90m{num_str} \x1b[0m{visible}\x1b[K\r\n"
        else:
            imm tilde_pad = make_spaces(digits - 1)
            frame = f"{frame}\x1b[90m{tilde_pad}~ \x1b[0m\x1b[K\r\n"
        y += 1

    imm bar = render_status_bar(st)
    imm cur_r: NUMBER = (st.row - st.row_offset) + top_offset
    imm cur_c: NUMBER = gw + (st.col - st.col_offset) + 1
    frame = f"{frame}{bar}\x1b[K\x1b[{cur_r};{cur_c}H\x1b[?25h"
    return frame

# Helper to update editor state with a buffer edit result.
task apply_edit(st: EditorState, res: buffer.EditResult, msg: TEXT) -> EditorState:
    return scroll_to_cursor(EditorState(
        buf: res.buf,
        tabbar: st.tabbar,
        row: res.row,
        col: res.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    ))

# Moves the cursor to (`new_row`, `new_col`), clamped to valid buffer bounds.
task move_cursor(st: EditorState, new_row: NUMBER, new_col: NUMBER) -> EditorState:
    imm total = buffer.buffer_line_count(st.buf)
    imm r = buffer.clamp_num(new_row, 0, total - 1)
    imm line_len = buffer.buffer_line_len(st.buf, r)
    imm c = buffer.clamp_num(new_col, 0, line_len)
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: r,
        col: c,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: st.quit_warned,
        should_quit: st.should_quit,
        prompt_mode: st.prompt_mode,
        prompt_input: st.prompt_input,
        last_query: st.last_query,
    ))

# Handles Ctrl+S atomic save (prompts for filename if buffer is untitled).
task handle_save(st: EditorState) -> EditorState:
    imm b = st.buf
    if b.path == "":
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: "",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.SaveAs,
            prompt_input: "",
            last_query: st.last_query,
        )
    imm saved = buffer.buffer_save(st.buf)
    imm msg: TEXT = if saved.dirty then "Save failed!" else f"Saved {saved.path}"
    return EditorState(
        buf: saved,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    )

# Handles Ctrl+Q with one-time confirmation if buffer has unsaved changes.
task handle_quit(st: EditorState) -> EditorState:
    imm b = st.buf
    if b.dirty and not st.quit_warned:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: "Unsaved changes! Press Ctrl+Q again to quit.",
            quit_warned: true,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: st.last_query,
        )
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: true,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    )

# Enters a status-bar prompt mode (GotoLine or Find).
task enter_prompt(st: EditorState, mode: PromptMode, initial: TEXT) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: mode,
        prompt_input: initial,
        last_query: st.last_query,
    )

# Cancels the active prompt mode.
task cancel_prompt(st: EditorState) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "Cancelled",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    )

# Executes the active prompt input on Enter.
task submit_prompt(st: EditorState) -> EditorState:
    match st.prompt_mode:
        PromptMode.GotoLine -> return submit_goto_line(st)
        PromptMode.Find -> return submit_find(st)
        PromptMode.SaveAs -> return submit_save_as(st)
        PromptMode.None -> return st

# Parses a 1-based line number from prompt input and jumps to it.
task submit_goto_line(st: EditorState) -> EditorState:
    imm raw_in: TEXT = st.prompt_input
    to number raw_in = target_ln or:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: "Invalid line number",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: st.last_query,
        )
    imm total = buffer.buffer_line_count(st.buf)
    imm dest = buffer.clamp_num(target_ln - 1, 0, total - 1)
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: dest,
        col: 0,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Line {dest + 1}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    ))

# Performs a forward wrap-around substring search for the prompt query.
task submit_find(st: EditorState) -> EditorState:
    imm q: TEXT = st.prompt_input
    if q == "":
        return cancel_prompt(st)
    imm hit = buffer.buffer_find_forward(st.buf, q, st.row, st.col + 1)
    if not hit.found:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: f"Not found: {q}",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: q,
        )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: hit.row,
        col: hit.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Found: {q}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: q,
    ))

# Assigns a path to an untitled buffer and saves it atomically.
task submit_save_as(st: EditorState) -> EditorState:
    imm target: TEXT = trim st.prompt_input
    if target == "":
        return cancel_prompt(st)
    imm named = buffer.buffer_with_path(st.buf, target)
    imm saved = buffer.buffer_save(named)
    imm msg: TEXT = if saved.dirty then "Save failed!" else f"Saved {saved.path}"
    return EditorState(
        buf: saved,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
    )

# Handles key input when a status-bar prompt is active.
task handle_prompt_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    match ev.kind:
        term.KeyKind.Esc -> return cancel_prompt(st)
        term.KeyKind.CtrlC -> return cancel_prompt(st)
        term.KeyKind.Enter -> return submit_prompt(st)
        term.KeyKind.Backspace -> return prompt_backspace(st)
        term.KeyKind.Char -> return prompt_append(st, ev.ch)
        _ -> return st

# Removes one byte from prompt input.
task prompt_backspace(st: EditorState) -> EditorState:
    imm n = buffer.text_len(st.prompt_input)
    imm next_in: TEXT = if n > 0 then buffer.text_slice(st.prompt_input, 0, n - 1) else ""
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: st.prompt_mode,
        prompt_input: next_in,
        last_query: st.last_query,
    )

# Appends a printable character to prompt input.
task prompt_append(st: EditorState, ch: TEXT) -> EditorState:
    imm next_in: TEXT = f"{st.prompt_input}{ch}"
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: st.prompt_mode,
        prompt_input: next_in,
        last_query: st.last_query,
    )

# Applies a terminal resize event to editor dimensions.
pub task apply_resize(st: EditorState) -> EditorState:
    imm sz = term.term_size()
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: sz.rows,
        cols: sz.cols,
        status_msg: st.status_msg,
        quit_warned: st.quit_warned,
        should_quit: st.should_quit,
        prompt_mode: st.prompt_mode,
        prompt_input: st.prompt_input,
        last_query: st.last_query,
    ))

# Moves cursor horizontally by `delta`, wrapping across line boundaries cleanly.
task move_left(st: EditorState) -> EditorState:
    if st.col > 0:
        return move_cursor(st, st.row, st.col - 1)
    if st.row > 0:
        imm prev_len = buffer.buffer_line_len(st.buf, st.row - 1)
        return move_cursor(st, st.row - 1, prev_len)
    return st

task move_right(st: EditorState) -> EditorState:
    imm line_len = buffer.buffer_line_len(st.buf, st.row)
    if st.col < line_len:
        return move_cursor(st, st.row, st.col + 1)
    imm total = buffer.buffer_line_count(st.buf)
    if st.row < total - 1:
        return move_cursor(st, st.row + 1, 0)
    return st

# Main keyboard event dispatcher.
pub task handle_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    match st.prompt_mode:
        PromptMode.None -> return handle_normal_key(st, ev)
        _ -> return handle_prompt_key(st, ev)

# Dispatches keys in normal editing mode using an exhaustive match on KeyKind.
task handle_normal_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    imm vrows = text_rows(st)
    match ev.kind:
        term.KeyKind.None -> return st
        term.KeyKind.Resize -> return apply_resize(st)
        term.KeyKind.Eof -> return handle_quit(st)
        term.KeyKind.CtrlQ -> return handle_quit(st)
        term.KeyKind.CtrlC -> return handle_quit(st)
        term.KeyKind.CtrlS -> return handle_save(st)
        term.KeyKind.CtrlG -> return enter_prompt(st, PromptMode.GotoLine, "")
        term.KeyKind.CtrlF -> return enter_prompt(st, PromptMode.Find, st.last_query)
        term.KeyKind.CtrlZ -> return handle_undo(st)
        term.KeyKind.CtrlY -> return handle_redo(st)
        term.KeyKind.CtrlSlash -> return handle_toggle_comment(st)
        term.KeyKind.Up -> return move_cursor(st, st.row - 1, st.col)
        term.KeyKind.Down -> return move_cursor(st, st.row + 1, st.col)
        term.KeyKind.Left -> return move_left(st)
        term.KeyKind.Right -> return move_right(st)
        term.KeyKind.Home -> return handle_smart_home(st)
        term.KeyKind.End -> return move_cursor(st, st.row, buffer.buffer_line_len(st.buf, st.row))
        term.KeyKind.PageUp -> return move_cursor(st, st.row - vrows, st.col)
        term.KeyKind.PageDown -> return move_cursor(st, st.row + vrows, st.col)
        term.KeyKind.PrevTab -> return switch_tab(st, -1)
        term.KeyKind.NextTab -> return switch_tab(st, 1)
        term.KeyKind.Enter -> return handle_auto_indent_enter(st)
        term.KeyKind.Backspace -> return apply_edit(st, buffer.buffer_delete_char(st.buf, st.row, st.col), "")
        term.KeyKind.Delete -> return apply_edit(st, buffer.buffer_delete_forward(st.buf, st.row, st.col), "")
        term.KeyKind.Tab -> return apply_edit(st, buffer.buffer_insert_char(st.buf, st.row, st.col, "    "), "")
        term.KeyKind.Char -> return apply_edit(st, buffer.buffer_insert_char(st.buf, st.row, st.col, ev.ch), "")
        term.KeyKind.Esc -> return st

# Reverts the last edit operation in the buffer.
task handle_undo(st: EditorState) -> EditorState:
    if not buffer.buffer_can_undo(st.buf):
        return st
    return apply_edit(st, buffer.buffer_undo(st.buf, st.row, st.col), "Undo")

# Re-applies the last undone operation in the buffer.
task handle_redo(st: EditorState) -> EditorState:
    if not buffer.buffer_can_redo(st.buf):
        return st
    return apply_edit(st, buffer.buffer_redo(st.buf, st.row, st.col), "Redo")

# Inserts a newline inheriting leading indentation from the current line.
task handle_auto_indent_enter(st: EditorState) -> EditorState:
    imm cur_line = buffer.buffer_line_at(st.buf, st.row)
    imm indent = eu.leading_indent(cur_line)
    imm payload: TEXT = f"\n{indent}"
    return apply_edit(st, buffer.buffer_insert_char(st.buf, st.row, st.col, payload), "")

# Jumps to first non-whitespace column, or column 0 on second press.
task handle_smart_home(st: EditorState) -> EditorState:
    imm cur_line = buffer.buffer_line_at(st.buf, st.row)
    imm target = eu.smart_home_col(cur_line, st.col)
    return move_cursor(st, st.row, target)

# Toggles a line comment prefix on the current line (preserving indentation).
task handle_toggle_comment(st: EditorState) -> EditorState:
    imm b = st.buf
    imm cur_line = buffer.buffer_line_at(b, st.row)
    imm prefix = eu.comment_prefix_for(b.path)
    imm updated = eu.toggle_comment_line(cur_line, prefix)
    if updated == cur_line:
        return st
    imm next_col = eu.adjust_comment_col(cur_line, updated, st.col)
    return apply_edit(st, buffer.buffer_replace_line(b, st.row, updated, next_col), "")

# Loads one or more paths into a TabBar and opens the first buffer.
pub task open_initial_files(paths: LIST<TEXT>) -> EditorState:
    imm sz = term.term_size()
    if paths is empty:
        return state_new(buffer.buffer_empty(), sz.rows, sz.cols)
    imm first_path = tabs.tabs_text_at(paths, 0)
    imm first_buf = buffer.buffer_load(first_path)
    mut tb = tabs.tabs_single(first_buf.path, buffer.buffer_to_text(first_buf))
    imm total = count of paths
    mut i: NUMBER = 1
    while i < total:
        imm p = tabs.tabs_text_at(paths, i)
        imm b = buffer.buffer_load(p)
        tb = tabs.tabs_add(tb, b.path, buffer.buffer_to_text(b))
        i += 1
    return state_new_with_tabs(first_buf, tb, sz.rows, sz.cols)

# Loads an optional path or initializes an empty buffer (keeps main.chs free of diamond imports).
pub task open_initial_state(file_path: TEXT) -> EditorState:
    imm sz = term.term_size()
    if file_path == "":
        return state_new(buffer.buffer_empty(), sz.rows, sz.cols)
    return state_new(buffer.buffer_load(file_path), sz.rows, sz.cols)

# Enters terminal raw mode with #[must_close] guard semantics.
#[must_close]
pub task open_terminal() -> term.TermGuard:
    return term.term_open()

# Restores terminal to cooked mode and exits alternate screen.
pub task close_terminal(guard: term.TermGuard):
    term.term_close(guard)

# Reads next keyboard or resize event.
pub task read_next_key() -> term.KeyEvent:
    return term.term_read_key()

# Returns true if the event should be processed and trigger a redraw.
pub task is_actionable_event(ev: term.KeyEvent) -> FLAG:
    return ev.kind != term.KeyKind.None

# Writes one complete ANSI frame buffer in a single write() loop.
pub task flush_frame(frame: TEXT):
    term.term_write(frame)
