# src/view.chs — Viewport scrolling, gutter, status bar, highlighting, quickfix, selection, splits, and config.

import "./term.chs" as term
import "./buffer.chs" as buffer
import "./syntax.chs" as syntax
import "./edit_utils.chs" as eu
import "./tabs.chs" as tabs
import "./palette.chs" as pal
import "./session.chs" as ses
import "./utf8.chs" as u8
import "./quickfix.chs" as qfmod
import "./selection.chs" as selmod
import "./split.chs" as splitmod
import "./config.chs" as cfgmod
import "./chs_index.chs" as ixmod
import "./complete.chs" as cpmod
import "./fmt.chs" as fmmod
import "./explorer.chs" as exmod
import "./runner.chs" as rnmod
import "./async.chs" as asmod
import "./grep.chs" as grmod
import "./recovery.chs" as rvmod

# Interactive prompt mode shown in the status bar area or floating palette overlay.
pub enum PromptMode:
    None
    GotoLine
    Find
    ProjectGrep
    SaveAs
    PaletteFiles
    PaletteCmds
    Outline
    ReplaceQuery
    ReplaceWith
    ReplaceConfirm
    RenameSymbol
    OpenFolder
    Help

# Toggleable editor UI flags controlled from the Command Palette or config.
pub record UiOpts:
    show_gutter: FLAG
    wrap_lines: FLAG
    crlf_mode: FLAG
    tab_width: NUMBER
    color_column: NUMBER
    format_on_save: FLAG
    sidebar_width: NUMBER
    auto_pair: FLAG
    auto_indent: FLAG

# Grouped Fase 5 Micro-IDE state.
pub record IdeState:
    symbols: ixmod.SymbolIndex
    jumps: ixmod.JumpStack
    explorer: exmod.ExplorerState
    runner: rnmod.RunnerDrawer
    outline_lines: LIST<NUMBER>
    comp_items: LIST<TEXT>
    comp_sel: NUMBER
    comp_open: FLAG

# Grouped Fase 4 state (selection, clipboard, quickfix, read-only, mtime, split).
pub record EditorExtras:
    sel: selmod.Selection
    clipboard: TEXT
    qf: qfmod.QuickfixList
    read_only: FLAG
    loaded_mtime: NUMBER
    mtime_warned: FLAG
    split_mode: splitmod.SplitMode
    active_pane: NUMBER
    split_pending: FLAG

# Complete editor UI state.
pub record EditorState:
    buf: buffer.TextBuffer
    tabbar: tabs.TabBar
    opts: UiOpts
    ext: EditorExtras
    ide: IdeState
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
    pal_items: LIST<TEXT>
    pal_sel: NUMBER

# Default empty Micro-IDE state indexed with the initial buffer.
task default_ide(buf: buffer.TextBuffer) -> IdeState:
    imm empty_ol: LIST<NUMBER> = []
    imm empty_cp: LIST<TEXT> = []
    mut idx = ixmod.idx_empty()
    if syntax.is_chs_file(buf.path):
        idx = ixmod.idx_reindex_file(idx, buf.path, buffer.buffer_to_text(buf))
    return IdeState(
        symbols: idx,
        jumps: ixmod.jump_empty(),
        explorer: exmod.ExplorerState(open: true, selected: 0, entries: exmod.explorer_scan(), root_dir: ".", scroll_off: 0),
        runner: rnmod.runner_empty(),
        outline_lines: empty_ol,
        comp_items: empty_cp,
        comp_sel: 0,
        comp_open: false,
    )

# Loads default UI options merged with `~/.config/clef/config`.
task load_ui_opts() -> UiOpts:
    imm c = cfgmod.config_load()
    return UiOpts(
        show_gutter: c.show_gutter,
        wrap_lines: c.soft_wrap,
        crlf_mode: false,
        tab_width: c.tab_width,
        color_column: c.color_column,
        format_on_save: c.format_on_save,
        sidebar_width: c.sidebar_width,
        auto_pair: c.auto_pair,
        auto_indent: c.auto_indent,
    )

# Creates default Fase 4 extras for a buffer.
task default_extras(path: TEXT, read_only: FLAG) -> EditorExtras:
    return EditorExtras(
        sel: selmod.sel_none(),
        clipboard: "",
        qf: qfmod.qf_empty(),
        read_only: read_only,
        loaded_mtime: buffer.buffer_disk_mtime(path),
        mtime_warned: false,
        split_mode: splitmod.SplitMode.Single,
        active_pane: 0,
        split_pending: false,
    )

# Clones `st` with updated `ext`.
task with_ext(st: EditorState, next_ext: EditorExtras, msg: TEXT) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Clones `st` with updated `opts` and closes any active prompt/palette.
task with_opts_and_close(st: EditorState, next_opts: UiOpts, msg: TEXT) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: next_opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Creates initial editor state for a loaded or empty buffer.
pub task state_new(buf: buffer.TextBuffer, rows: NUMBER, cols: NUMBER) -> EditorState:
    imm tb = tabs.tabs_single(buf.path, buffer.buffer_to_text(buf))
    return state_new_with_tabs_ro(buf, tb, rows, cols, false)

# Creates initial editor state with explicit TabBar and read-only flag.
pub task state_new_with_tabs_ro(buf: buffer.TextBuffer, tb: tabs.TabBar, rows: NUMBER, cols: NUMBER, read_only: FLAG) -> EditorState:
    mut msg: TEXT = "Ctrl+S Save | Ctrl+Q Quit | Ctrl+P Files | Ctrl+B Check | Ctrl+W Split"
    if read_only:
        msg = "Read-only mode [RO]"
    if not read_only and buf.path != "" and buf.path does not exist:
        msg = f"New file: {buf.path}"
    imm empty_items: LIST<TEXT> = []
    return EditorState(
        buf: buf,
        tabbar: tb,
        opts: load_ui_opts(),
        ext: default_extras(buf.path, read_only),
        ide: default_ide(buf),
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
        pal_items: empty_items,
        pal_sel: 0,
    )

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

# Number of text viewport rows (reserves status bar, tabline if visible, quickfix, and runner drawer).
task text_rows(st: EditorState) -> NUMBER:
    imm e = st.ext
    imm d = st.ide
    imm tab_rows: NUMBER = if tabs.tabs_visible(st.tabbar) then 1 else 0
    imm qf_rows = qfmod.qf_panel_height(e.qf)
    imm rn_rows = rnmod.runner_height(d.runner)
    mut r: NUMBER = st.rows - 1 - tab_rows - qf_rows - rn_rows
    if r < 1:
        r = 1
    return r

# Adjusts scroll offsets so cursor stays inside the visible viewport.
pub task scroll_to_cursor(st: EditorState) -> EditorState:
    imm vrows = text_rows(st)
    imm total = buffer.buffer_line_count(st.buf)
    imm o = st.opts
    imm gw: NUMBER = if o.show_gutter then gutter_width(total) else 0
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
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: st.pal_sel,
    )

# Formats the single status bar line at the bottom of the screen (reuses pre-split `cur_line`).
task render_status_bar(st: EditorState, cur_line: TEXT) -> TEXT:
    imm b = st.buf
    imm e = st.ext
    imm d = st.ide
    imm o = st.opts
    imm file_label: TEXT = if b.path == "" then "[untitled]" else b.path
    imm crumb_name = ixmod.idx_enclosing_symbol(d.symbols, b.path, st.row + 1)
    imm crumb: TEXT = if crumb_name != "" then f" › {crumb_name}" else ""
    imm dirty_mark: TEXT = if b.dirty then " [*]" else ""
    imm ro_mark: TEXT = if e.read_only then " [RO]" else ""
    imm wrap_tag: TEXT = if o.wrap_lines then "WRAP  " else ""
    imm eol_tag: TEXT = if o.crlf_mode then "CRLF" else "LF"
    imm ln: NUMBER = st.row + 1
    imm dcol: NUMBER = u8.utf8_display_col(cur_line, st.col) + 1
    imm right: TEXT = f"{wrap_tag}{o.tab_width}sp  {eol_tag}  Ln {ln}, Col {dcol} "
    mut left: TEXT = ""
    match st.prompt_mode:
        PromptMode.GotoLine -> left = f" Go to line: {st.prompt_input}"
        PromptMode.Find -> left = f" Find: {st.prompt_input}"
        PromptMode.ProjectGrep -> left = f" Grep (.chs): {st.prompt_input}"
        PromptMode.SaveAs -> left = f" Save as: {st.prompt_input}"
        PromptMode.PaletteFiles -> left = f" Quick Open: {st.prompt_input}"
        PromptMode.PaletteCmds -> left = f" Command: {st.prompt_input}"
        PromptMode.Outline -> left = f" Outline: {st.prompt_input}"
        PromptMode.ReplaceQuery -> left = f" Replace find: {st.prompt_input}"
        PromptMode.ReplaceWith -> left = f" Replace '{st.last_query}' with: {st.prompt_input}"
        PromptMode.ReplaceConfirm -> left = f" '{st.last_query}' -> '{st.prompt_input}' [y:Replace n:Skip a:All Esc:Done]"
        PromptMode.RenameSymbol -> left = f" Rename '{st.last_query}' -> {st.prompt_input}"
        PromptMode.OpenFolder -> left = f" Open folder: {st.prompt_input}"
        PromptMode.Help -> left = " clef Help — Press Esc, Enter, or F1 to close"
        PromptMode.None -> left = f" {file_label}{crumb}{dirty_mark}{ro_mark}  |  {status_or_sig(st, cur_line)}"
    imm is_chs = syntax.is_chs_file(b.path) or b.path == ""
    imm badge_txt: TEXT = if is_chs then " clef · chs " else " clef "
    imm badge_len: NUMBER = if is_chs then 12 else 6
    imm badge: TEXT = if st.prompt_mode == PromptMode.None then f"\x1b[48;5;75;38;5;234;1m{badge_txt}\x1b[0m\x1b[48;5;236;38;5;252m" else ""
    imm badge_w: NUMBER = if st.prompt_mode == PromptMode.None then badge_len else 0
    imm avail = st.cols - buffer.text_len(right) - badge_w
    mut ltrim: TEXT = left
    if avail > 0 and buffer.text_len(ltrim) > avail:
        ltrim = buffer.text_slice(ltrim, 0, avail)
    mut gap: NUMBER = st.cols - buffer.text_len(ltrim) - buffer.text_len(right) - badge_w
    if gap < 0:
        gap = 0
    imm filler = make_spaces(gap)
    return f"{badge}\x1b[48;5;236;38;5;252m{ltrim}{filler}\x1b[38;5;75m{right}\x1b[0m"

# Shows live function signature help, status message, or a compact contextual hint.
task status_or_sig(st: EditorState, cur_line: TEXT) -> TEXT:
    imm call_name = cpmod.enclosing_call_name(cur_line, st.col)
    if call_name != "":
        imm d = st.ide
        imm hit = ixmod.idx_lookup(d.symbols, call_name)
        if hit.found and hit.sig != "":
            return hit.sig
    if st.status_msg == "":
        return "Ctrl+S Save · Ctrl+Q Quit · Ctrl+P Open · Alt+P Cmds · F1 Help"
    return st.status_msg

# Renders a subtle vertical color column marker when `color_column` falls inside the viewport.
task maybe_color_col_mark(st: EditorState, file_row: NUMBER, line: TEXT, vis: TEXT, vcols: NUMBER) -> TEXT:
    imm o = st.opts
    if o.color_column <= 0:
        return vis
    imm target_vis = o.color_column - st.col_offset
    if target_vis < 0 or target_vis >= vcols:
        return vis
    if buffer.text_len(line) >= o.color_column:
        return vis
    imm pad_len = target_vis - buffer.text_len(buffer.text_slice(line, st.col_offset, st.col_offset + vcols))
    if pad_len < 0 or file_row < 0:
        return vis
    imm sp = make_spaces(pad_len)
    return f"{vis}{sp}\x1b[90m|\x1b[0m"

# Highlights the active match span during ReplaceConfirm or active Shift+Arrow selection.
task maybe_highlight_line(st: EditorState, file_row: NUMBER, line: TEXT, fallback: TEXT, vcols: NUMBER) -> TEXT:
    if st.prompt_mode == PromptMode.ReplaceConfirm and buffer.num_eq(file_row, st.row):
        imm qlen = buffer.text_len(st.last_query)
        if qlen > 0:
            imm before = buffer.text_slice(line, st.col_offset, st.col)
            imm mid = buffer.text_slice(line, st.col, st.col + qlen)
            imm after = buffer.text_slice(line, st.col + qlen, st.col_offset + vcols)
            return f"{before}\x1b[7;33m{mid}\x1b[0m{after}"
    imm e = st.ext
    if selmod.sel_has_range(e.sel):
        imm norm = selmod.sel_normalize(e.sel)
        imm l_len = buffer.text_len(line)
        imm s_col = selmod.sel_line_start(norm, file_row, l_len)
        imm e_col = selmod.sel_line_end(norm, file_row, l_len)
        if s_col >= 0 and e_col > s_col:
            imm win_end = st.col_offset + vcols
            imm before = buffer.text_slice(line, st.col_offset, s_col)
            imm mid = buffer.text_slice(line, s_col, e_col)
            imm after = buffer.text_slice(line, e_col, win_end)
            return f"{before}\x1b[7m{mid}\x1b[0m{after}"
    return maybe_color_col_mark(st, file_row, line, fallback, vcols)

# Scrolls the viewport smoothly by `delta` lines (mouse wheel) and keeps cursor inside.
task scroll_viewport(st: EditorState, delta: NUMBER) -> EditorState:
    imm total = buffer.buffer_line_count(st.buf)
    imm vrows = text_rows(st)
    mut max_ro: NUMBER = total - vrows
    if max_ro < 0:
        max_ro = 0
    imm next_ro = buffer.clamp_num(st.row_offset + delta, 0, max_ro)
    mut next_r: NUMBER = st.row
    if next_r < next_ro:
        next_r = next_ro
    if next_r >= next_ro + vrows:
        next_r = next_ro + vrows - 1
    next_r = buffer.clamp_num(next_r, 0, total - 1)
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: next_r,
        col: st.col,
        row_offset: next_ro,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Returns true when the full-screen welcome banner is currently shown.
task is_welcome_active(st: EditorState) -> FLAG:
    imm vrows = text_rows(st)
    imm b = st.buf
    imm total = buffer.buffer_line_count(b)
    imm first = buffer.buffer_line_at(b, 0)
    imm show_tabs = tabs.tabs_visible(st.tabbar)
    return b.path == "" and not b.dirty and total <= 1 and first == "" and vrows >= 8 and st.cols >= 44 and not show_tabs

# Dispatches wheel scroll to the rightbar when the pointer is over it, otherwise scrolls editor.
task handle_mouse_scroll(st: EditorState, packed: NUMBER, delta: NUMBER) -> EditorState:
    imm wheel_col: NUMBER = packed % 10000
    imm d = st.ide
    imm ex = d.explorer
    imm o = st.opts
    imm show_sidebar = ex.open and exmod.explorer_fits_terminal(st.cols) and not is_welcome_active(st)
    if show_sidebar and wheel_col > st.cols - o.sidebar_width - 1:
        imm next_ex = exmod.explorer_scroll(ex, delta)
        imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: next_ex, runner: d.runner, outline_lines: d.outline_lines, comp_items: d.comp_items, comp_sel: d.comp_sel, comp_open: d.comp_open)
        return with_ide(st, next_ide, st.status_msg)
    return scroll_viewport(st, delta)

# Handles SGR left-click: switches tab on row 1, opens sidebar file, or places cursor in text.
task handle_mouse_click(st: EditorState, packed: NUMBER) -> EditorState:
    imm click_row: NUMBER = (packed - (packed % 10000)) / 10000
    imm click_col: NUMBER = packed % 10000
    imm show_tabs = tabs.tabs_visible(st.tabbar)
    if show_tabs and click_row < 1.5:
        return click_on_tabline(st, click_col)
    imm top_offset: NUMBER = if show_tabs then 2 else 1
    imm o = st.opts
    imm d = st.ide
    imm ex = d.explorer
    imm show_sidebar = ex.open and exmod.explorer_fits_terminal(st.cols) and not is_welcome_active(st)
    if show_sidebar and click_col > st.cols - o.sidebar_width - 1:
        imm rel_r = click_row - top_offset
        if buffer.num_eq(rel_r, 1):
            return click_sidebar_action(st, click_col - (st.cols - o.sidebar_width))
        if rel_r >= 3:
            return open_sidebar_file_at(st, rel_r - 3 + ex.scroll_off)
        return st
    imm total = buffer.buffer_line_count(st.buf)
    imm gw: NUMBER = if o.show_gutter then gutter_width(total) + 1 else 0
    imm target_r = st.row_offset + (click_row - top_offset)
    mut target_c: NUMBER = st.col_offset + (click_col - gw - 1)
    if target_c < 0:
        target_c = 0
    return move_cursor(st, target_r, target_c)

# Expands leading `~` or `~/` using `$HOME` so non-shell `exec` calls resolve user paths.
task expand_home(path: TEXT) -> TEXT:
    if path != "~" and not (path starts with "~/"):
        return path
    env "HOME" or "" = home
    if home == "":
        return path
    if path == "~":
        return home
    imm rest = buffer.text_slice(path, 1, buffer.text_len(path))
    return f"{home}{rest}"

# Dispatches clicks on the compact rightbar action row (` +New   Open   Hide`).
task click_sidebar_action(st: EditorState, local_x: NUMBER) -> EditorState:
    if local_x <= 6:
        return handle_new_file(st)
    if local_x <= 13:
        return enter_prompt(st, PromptMode.OpenFolder, "")
    return toggle_explorer(st)

# Opens a file or drills into a folder (resolving `../` against `ex.root_dir`) when clicked.
task open_sidebar_file_at(st: EditorState, idx: NUMBER) -> EditorState:
    imm d = st.ide
    imm ex = d.explorer
    imm chosen = exmod.explorer_text_at(ex.entries, idx)
    if chosen == "":
        return st
    if chosen == "../":
        imm parent = exmod.explorer_parent_dir(ex.root_dir)
        imm next_entries = exmod.explorer_scan_dir(parent)
        imm next_ex = exmod.ExplorerState(open: true, selected: 0, entries: next_entries, root_dir: parent, scroll_off: 0)
        imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: next_ex, runner: d.runner, outline_lines: d.outline_lines, comp_items: d.comp_items, comp_sel: 0, comp_open: false)
        return with_ide(st, next_ide, f"Folder: {parent}")
    if exmod.explorer_is_dir(chosen):
        imm clean_dir = if chosen ends with "/" then buffer.text_slice(chosen, 0, buffer.text_len(chosen) - 1) else chosen
        imm next_entries = exmod.explorer_scan_dir(clean_dir)
        imm next_ex = exmod.ExplorerState(open: true, selected: 0, entries: next_entries, root_dir: clean_dir, scroll_off: 0)
        imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: next_ex, runner: d.runner, outline_lines: d.outline_lines, comp_items: d.comp_items, comp_sel: 0, comp_open: false)
        return with_ide(st, next_ide, f"Folder: {clean_dir}")
    imm loaded = buffer.buffer_load(chosen)
    imm next_ex = exmod.ExplorerState(open: ex.open, selected: idx, entries: ex.entries, root_dir: ex.root_dir, scroll_off: ex.scroll_off)
    imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: next_ex, runner: d.runner, outline_lines: d.outline_lines, comp_items: d.comp_items, comp_sel: 0, comp_open: false)
    imm e = st.ext
    return EditorState(
        buf: loaded,
        tabbar: tabs.tabs_add(st.tabbar, loaded.path, buffer.buffer_to_text(loaded)),
        opts: st.opts,
        ext: default_extras(loaded.path, e.read_only),
        ide: next_ide,
        row: 0,
        col: 0,
        row_offset: 0,
        col_offset: 0,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Opened {chosen}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Resizes the Explorer sidebar when dragging its border, otherwise selects text in the editor.
task handle_mouse_drag(st: EditorState, packed: NUMBER) -> EditorState:
    imm click_row: NUMBER = (packed - (packed % 10000)) / 10000
    imm click_col: NUMBER = packed % 10000
    imm show_tabs = tabs.tabs_visible(st.tabbar)
    imm top_offset: NUMBER = if show_tabs then 2 else 1
    imm o = st.opts
    imm e = st.ext
    imm d = st.ide
    imm ex = d.explorer
    imm welcome = is_welcome_active(st)
    imm show_sidebar = ex.open and exmod.explorer_fits_terminal(st.cols) and not welcome
    imm border_col: NUMBER = st.cols - o.sidebar_width
    imm near_border = show_sidebar and click_col >= border_col - 2 and click_col <= border_col + 2 and not selmod.sel_has_range(e.sel)
    mut do_resize: FLAG = false
    mut next_w: NUMBER = o.sidebar_width
    if near_border:
        next_w = buffer.clamp_num(st.cols - click_col, 14, 48)
        do_resize = not buffer.num_eq(next_w, o.sidebar_width)
    imm total = buffer.buffer_line_count(st.buf)
    imm gw: NUMBER = if o.show_gutter then gutter_width(total) + 1 else 0
    imm do_select = not do_resize and not welcome and not (show_sidebar and click_col > border_col - 1)
    imm target_r = buffer.clamp_num(st.row_offset + (click_row - top_offset), 0, total - 1)
    imm line_len = buffer.buffer_line_len(st.buf, target_r)
    imm target_c = buffer.clamp_num(st.col_offset + (click_col - gw - 1), 0, line_len)
    imm next_opts = UiOpts(
        show_gutter: o.show_gutter,
        wrap_lines: o.wrap_lines,
        crlf_mode: o.crlf_mode,
        tab_width: o.tab_width,
        color_column: o.color_column,
        format_on_save: o.format_on_save,
        sidebar_width: next_w,
        auto_pair: o.auto_pair,
        auto_indent: o.auto_indent,
    )
    mut next_sel = e.sel
    if do_select:
        next_sel = selmod.sel_extend(e.sel, st.row, st.col, target_r, target_c)
    imm next_r: NUMBER = if do_select then target_r else st.row
    imm next_c: NUMBER = if do_select then target_c else st.col
    imm next_msg: TEXT = if do_resize then f"Sidebar: {next_w} cols" else st.status_msg
    imm next_ext = EditorExtras(
        sel: next_sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: next_opts,
        ext: next_ext,
        ide: d,
        row: next_r,
        col: next_c,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: next_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Switches directly to the clicked tab in the top tabline.
task click_on_tabline(st: EditorState, click_col: NUMBER) -> EditorState:
    imm tb = st.tabbar
    imm n = tabs.tabs_count(tb)
    mut x: NUMBER = 1
    mut i: NUMBER = 0
    while i < n:
        imm name = tabs.tab_display_name(tabs.tabs_text_at(tb.paths, i))
        imm mark: TEXT = if tabs.tabs_flag_at(tb.dirty, i) then "*" else ""
        imm lbl_len = buffer.text_len(f" {name}{mark} ")
        if click_col >= x and click_col < x + lbl_len:
            return switch_tab(st, i - tb.active)
        x += lbl_len
        i += 1
    return st

# Formats a single viewport row (supports working soft wrap at `vcols`).
task format_viewport_row(
    st: EditorState,
    lines: LIST<TEXT>,
    file_row: NUMBER,
    total: NUMBER,
    digits: NUMBER,
    vcols: NUMBER,
    use_hl: FLAG,
    show_gutter: FLAG,
    has_qf: FLAG,
) -> TEXT:
    if file_row < total:
        imm line = buffer.buffer_list_line_at(lines, file_row - st.row_offset)
        imm o = st.opts
        imm e = st.ext
        imm line_len = buffer.text_len(line)
        if o.wrap_lines and line_len > vcols:
            return format_wrapped_row(line, line_len, file_row, digits, vcols, use_hl, show_gutter)
        imm vis_base = if use_hl then syntax.highlight_line_window(line, st.col_offset, st.col_offset + vcols) else buffer.text_slice(line, st.col_offset, st.col_offset + vcols)
        imm vis_sel = maybe_highlight_line(st, file_row, line, vis_base, vcols)
        imm diag_msg: TEXT = if has_qf and buffer.num_eq(file_row, st.row) then qfmod.qf_msg_for_line(e.qf, file_row + 1) else ""
        imm visible: TEXT = if diag_msg != "" then f"{vis_sel}  \x1b[90m// {diag_msg}\x1b[0m" else vis_sel
        if show_gutter:
            imm mark: TEXT = if has_qf then qfmod.qf_marker_for_line(e.qf, file_row + 1) else ""
            imm gutter_mark: TEXT = format_diag_marker(mark)
            imm num_str = pad_line_num(file_row + 1, digits)
            return f"{gutter_mark}\x1b[90m{num_str} \x1b[0m{visible}\x1b[K\r\n"
        return f"{visible}\x1b[K\r\n"
    if show_gutter:
        imm tilde_pad = make_spaces(digits - 1)
        return f"\x1b[90m{tilde_pad}~ \x1b[0m\x1b[K\r\n"
    return "\x1b[90m~\x1b[0m\x1b[K\r\n"

# Wraps a long line cleanly across visual screen chunks of width `vcols`.
task format_wrapped_row(
    line: TEXT,
    line_len: NUMBER,
    file_row: NUMBER,
    digits: NUMBER,
    vcols: NUMBER,
    use_hl: FLAG,
    show_gutter: FLAG,
) -> TEXT:
    mut out: TEXT = ""
    mut off: NUMBER = 0
    mut first: FLAG = true
    imm cont_pad = make_spaces(digits + 2)
    while off < line_len:
        imm chunk_end = off + vcols
        imm seg = if use_hl then syntax.highlight_line_window(line, off, chunk_end) else buffer.text_slice(line, off, chunk_end)
        if show_gutter and first:
            imm num_str = pad_line_num(file_row + 1, digits)
            out = f"{out} \x1b[90m{num_str} \x1b[0m{seg}\x1b[K\r\n"
        if show_gutter and not first:
            out = f"{out}\x1b[90m{cont_pad}\x1b[0m{seg}\x1b[K\r\n"
        if not show_gutter:
            out = f"{out}{seg}\x1b[K\r\n"
        off = chunk_end
        first = false
    return out

# Renders a minimal split divider overlay when 2-pane split view is active.
task render_split_divider(st: EditorState, top_offset: NUMBER, vrows: NUMBER) -> TEXT:
    imm e = st.ext
    if e.split_mode == splitmod.SplitMode.Single:
        return ""
    if e.split_mode == splitmod.SplitMode.Horizontal:
        imm rect = splitmod.split_pane_rect(e.split_mode, 0, 1, top_offset, st.cols, vrows)
        imm div_y = rect.y + rect.h
        imm line = make_spaces(st.cols)
        return f"\x1b[{div_y};1H\x1b[7m{line}\x1b[0m"
    imm rect = splitmod.split_pane_rect(e.split_mode, 0, 1, top_offset, st.cols, vrows)
    imm div_x = rect.x + rect.w
    mut out: TEXT = ""
    mut y: NUMBER = 0
    while y < vrows:
        imm ry = top_offset + y
        out = f"{out}\x1b[{ry};{div_x}H\x1b[90m|\x1b[0m"
        y += 1
    return out

# Formats the 1-char inline diagnostic gutter marker (`E` red, `W` yellow, or space).
task format_diag_marker(mark: TEXT) -> TEXT:
    if mark == "E":
        return "\x1b[31mE\x1b[0m"
    if mark == "W":
        return "\x1b[33mW\x1b[0m"
    return " "

# Renders the Help overlay cheatsheet when `prompt_mode == Help`.
task render_help_overlay(cols: NUMBER, sel: NUMBER) -> TEXT:
    mut lines: LIST<TEXT> = []
    add "Ctrl+E   Toggle Explorer   Alt+-/=  Resize Sidebar" to lines
    add "Ctrl+P   Quick Open File   Alt+P    Open Folder..." to lines
    add "Ctrl+N   New File Tab      Ctrl+S   Save   Ctrl+Q Quit" to lines
    add "Ctrl+Z/Y Undo / Redo       Ctrl+A   Select All" to lines
    add "Ctrl+L   Select Line       Ctrl+K   Delete Line" to lines
    add "Alt+↑/↓  Move Line         Ctrl+/   Toggle Comment" to lines
    add "Ctrl+C/X/V Copy/Cut/Paste  Ctrl+BS/Del Del Word" to lines
    add "Ctrl+F   Find  Ctrl+R Replace  Ctrl+G Go to line" to lines
    add "F12/Alt+. Def   S-F12 Refs  F2 Rename   Alt+K Info" to lines
    add "Ctrl+B   Check  F8/S-F8 Err F5 Run  F6 Test  Alt+` Log" to lines
    return pal.render_palette_overlay(pal.PaletteMode.Commands, "clef v1.1.0 - Keybindings & Commands", lines, sel, cols)

# Exact integer floor(x / 2) so ANSI cursor coordinates never emit ".5".
task int_half_floor(x: NUMBER) -> NUMBER:
    mut rem: NUMBER = x
    mut acc: NUMBER = 0
    while rem >= 2:
        rem -= 2
        acc += 1
    return acc

# Renders a quiet, borderless editorial welcome screen on an empty untitled buffer.
task render_welcome_banner(st: EditorState, total: NUMBER, first_line: TEXT, vrows: NUMBER, sidebar_w: NUMBER) -> TEXT:
    imm b = st.buf
    if b.path != "" or total > 1 or first_line != "" or vrows < 8 or st.cols < 44:
        return ""
    imm avail_w: NUMBER = st.cols - sidebar_w
    if vrows < 18 or avail_w < 54:
        imm cr: NUMBER = int_half_floor(vrows) - 2
        imm cc: NUMBER = buffer.clamp_num(int_half_floor(avail_w - 30), 2, avail_w)
        imm s1: TEXT = f"\x1b[{cr};{cc}H\x1b[1;38;5;153mclef\x1b[0m  \x1b[38;5;75mchant\x1b[0m"
        imm s2: TEXT = f"\x1b[{cr + 2};{cc}H\x1b[38;5;75mCtrl+P\x1b[0m \x1b[38;5;248mopen\x1b[0m   \x1b[38;5;75mAlt+P\x1b[0m \x1b[38;5;248mcmds\x1b[0m   \x1b[38;5;75mF1\x1b[0m \x1b[38;5;248mhelp\x1b[0m"
        imm s3: TEXT = f"\x1b[{cr + 4};{cc}H\x1b[38;5;242mstart typing to begin\x1b[0m"
        return f"{s1}{s2}{s3}"
    imm block_w: NUMBER = 49
    imm r0: NUMBER = buffer.clamp_num(int_half_floor(vrows - 12), 3, vrows)
    imm c0: NUMBER = buffer.clamp_num(int_half_floor(avail_w - block_w), 2, avail_w)
    imm h0: TEXT = f"\x1b[{r0};{c0}H\x1b[1;38;5;153mclef\x1b[0m                                 \x1b[38;5;75mchant · .chs\x1b[0m"
    imm r1: TEXT = f"\x1b[{r0 + 1};{c0}H\x1b[38;5;238m─────────────────────────────────────────────────\x1b[0m"
    imm l1: TEXT = f"\x1b[{r0 + 2};{c0}H\x1b[38;5;248mOpen file\x1b[0m             \x1b[38;5;75mCtrl+P\x1b[0m"
    imm l2: TEXT = f"\x1b[{r0 + 3};{c0}H\x1b[38;5;248mOpen folder\x1b[0m           \x1b[38;5;75mAlt+P\x1b[0m"
    imm l3: TEXT = f"\x1b[{r0 + 4};{c0}H\x1b[38;5;248mExplorer\x1b[0m              \x1b[38;5;75mCtrl+E\x1b[0m"
    imm l4: TEXT = f"\x1b[{r0 + 5};{c0}H\x1b[38;5;248mCheck (.chs)\x1b[0m          \x1b[38;5;75mCtrl+B\x1b[0m"
    imm l5: TEXT = f"\x1b[{r0 + 6};{c0}H\x1b[38;5;248mGo to definition\x1b[0m      \x1b[38;5;75mF12\x1b[0m"
    imm l6: TEXT = f"\x1b[{r0 + 7};{c0}H\x1b[38;5;248mRun / Test\x1b[0m            \x1b[38;5;75mF5 / F6\x1b[0m"
    imm l7: TEXT = f"\x1b[{r0 + 8};{c0}H\x1b[38;5;248mKeybindings\x1b[0m           \x1b[38;5;75mF1\x1b[0m"
    imm l8: TEXT = f"\x1b[{r0 + 9};{c0}H\x1b[38;5;248mQuit\x1b[0m                  \x1b[38;5;75mCtrl+Q\x1b[0m"
    imm r2: TEXT = f"\x1b[{r0 + 10};{c0}H\x1b[38;5;238m─────────────────────────────────────────────────\x1b[0m"
    imm ft: TEXT = f"\x1b[{r0 + 11};{c0}H\x1b[38;5;242mstart typing to begin\x1b[0m"
    return f"{h0}{r1}{l1}{l2}{l3}{l4}{l5}{l6}{l7}{l8}{r2}{ft}"

# Renders the floating command palette, outline, help, or autocomplete popup overlay.
task render_active_palette(st: EditorState) -> TEXT:
    if st.prompt_mode == PromptMode.Help:
        return render_help_overlay(st.cols, st.pal_sel)
    if st.prompt_mode == PromptMode.PaletteFiles:
        imm filtered = pal.palette_filter(st.pal_items, st.prompt_input)
        return pal.render_palette_overlay(pal.PaletteMode.Files, st.prompt_input, filtered, st.pal_sel, st.cols)
    if st.prompt_mode == PromptMode.PaletteCmds or st.prompt_mode == PromptMode.Outline:
        imm filtered = pal.palette_filter(st.pal_items, st.prompt_input)
        return pal.render_palette_overlay(pal.PaletteMode.Commands, st.prompt_input, filtered, st.pal_sel, st.cols)
    imm d = st.ide
    if d.comp_open:
        return pal.render_palette_overlay(pal.PaletteMode.Commands, "complete", d.comp_items, d.comp_sel, st.cols)
    return ""

# Returns ANSI cursor placement at the end of the active bottom-bar prompt (or "" if none).
task prompt_cursor_seq(st: EditorState) -> TEXT:
    mut prefix: TEXT = ""
    match st.prompt_mode:
        PromptMode.GotoLine -> prefix = " Go to line: "
        PromptMode.Find -> prefix = " Find: "
        PromptMode.ProjectGrep -> prefix = " Grep (.chs): "
        PromptMode.SaveAs -> prefix = " Save as: "
        PromptMode.ReplaceQuery -> prefix = " Replace find: "
        PromptMode.ReplaceWith -> prefix = f" Replace '{st.last_query}' with: "
        PromptMode.RenameSymbol -> prefix = f" Rename '{st.last_query}' -> "
        PromptMode.OpenFolder -> prefix = " Open folder: "
        _ -> return ""
    imm pcol = buffer.clamp_num(buffer.text_len(prefix) + buffer.text_len(st.prompt_input) + 1, 1, st.cols)
    return f"\x1b[{st.rows};{pcol}H\x1b[?25h"

# Renders the entire screen in ONE pass over `buffer_all_lines` with synchronized output.
pub task render_frame(st: EditorState) -> TEXT:
    imm vrows = text_rows(st)
    if is_welcome_active(st):
        imm welcome = render_welcome_banner(st, 1, "", vrows, 0)
        imm overlay = render_active_palette(st)
        imm bar = render_status_bar(st, "")
        imm pcur = prompt_cursor_seq(st)
        return f"\x1b[?2026h\x1b[?25l\x1b[2J\x1b[H{welcome}{overlay}\x1b[{st.rows};1H{bar}\x1b[K{pcur}\x1b[?2026l"

    imm b = st.buf
    imm total = buffer.buffer_line_count(b)
    imm lines = buffer.buffer_lines_range(b, st.row_offset, vrows)
    imm o = st.opts
    imm e = st.ext
    imm d = st.ide
    imm ex = d.explorer
    imm has_qf = qfmod.qf_count(e.qf) > 0
    imm show_sidebar = ex.open and exmod.explorer_fits_terminal(st.cols)
    imm sb_w = o.sidebar_width
    imm sidebar_w: NUMBER = if show_sidebar then sb_w + 1 else 0
    imm gw: NUMBER = if o.show_gutter then gutter_width(total) + 1 else 0
    imm digits: NUMBER = if o.show_gutter then gutter_width(total) - 1 else 0
    mut vcols: NUMBER = st.cols - gw - sidebar_w
    if vcols < 1:
        vcols = 1

    imm show_tabs = tabs.tabs_visible(st.tabbar)
    imm cur_in_view = st.row >= st.row_offset and st.row < st.row_offset + vrows
    imm cur_line: TEXT = if cur_in_view then buffer.buffer_list_line_at(lines, st.row - st.row_offset) else buffer.buffer_line_at(b, st.row)
    mut sb_overlay: TEXT = ""
    if show_sidebar:
        imm sb_col = st.cols - sb_w
        imm sb_title = exmod.explorer_header_title(ex.root_dir)
        mut sy: NUMBER = 0
        while sy < vrows:
            imm ex_row = exmod.explorer_render_row_titled_h(ex, sy, sb_w, sb_title, vrows)
            imm screen_r: NUMBER = (if show_tabs then 2 else 1) + sy
            sb_overlay = f"{sb_overlay}\x1b[{screen_r};{sb_col}H{ex_row}"
            sy += 1

    imm tab_hdr: TEXT = if show_tabs then render_synced_tabline(st, b) else ""
    imm top_offset: NUMBER = if show_tabs then 2 else 1
    imm use_hl = syntax.has_highlighting(b.path)
    mut frame: TEXT = f"\x1b[?2026h\x1b[?25l\x1b[H{tab_hdr}"
    mut y: NUMBER = 0
    while y < vrows:
        imm file_row = st.row_offset + y
        imm row_txt = format_viewport_row(st, lines, file_row, total, digits, vcols, use_hl, o.show_gutter, has_qf)
        frame = f"{frame}{row_txt}"
        y += 1

    imm qf_txt = qfmod.render_quickfix_panel(e.qf, st.cols)
    imm rn_txt = rnmod.render_runner_drawer(d.runner, st.cols)
    imm bar = render_status_bar(st, cur_line)
    imm div = render_split_divider(st, top_offset, vrows)
    imm overlay = render_active_palette(st)
    imm cur_r: NUMBER = (st.row - st.row_offset) + top_offset
    imm cur_c: NUMBER = gw + (st.col - st.col_offset) + 1
    imm pcur = prompt_cursor_seq(st)
    imm cur_seq: TEXT = if pcur != "" then pcur else f"\x1b[{cur_r};{cur_c}H\x1b[?25h"
    frame = f"{frame}{qf_txt}{rn_txt}{bar}\x1b[K{sb_overlay}{div}{overlay}{cur_seq}\x1b[?2026l"
    return frame

# Syncs active tab metadata and renders the tabline (only called when >1 tab is open).
task render_synced_tabline(st: EditorState, b: buffer.TextBuffer) -> TEXT:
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
    return tabs.render_tabline(synced_tb, st.cols)

# Helper to update editor state with a buffer edit result (clears selection).
task apply_edit(st: EditorState, res: buffer.EditResult, msg: TEXT) -> EditorState:
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: selmod.sel_none(),
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: false,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: res.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Moves cursor to (new_row, new_col), clearing selection.
task move_cursor(st: EditorState, new_row: NUMBER, new_col: NUMBER) -> EditorState:
    imm total = buffer.buffer_line_count(st.buf)
    imm r = buffer.clamp_num(new_row, 0, total - 1)
    imm line_len = buffer.buffer_line_len(st.buf, r)
    imm c = buffer.clamp_num(new_col, 0, line_len)
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: selmod.sel_none(),
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: st.pal_sel,
    ))

# Extends multi-line selection to (new_row, new_col).
task extend_selection(st: EditorState, new_row: NUMBER, new_col: NUMBER) -> EditorState:
    imm total = buffer.buffer_line_count(st.buf)
    imm r = buffer.clamp_num(new_row, 0, total - 1)
    imm line_len = buffer.buffer_line_len(st.buf, r)
    imm c = buffer.clamp_num(new_col, 0, line_len)
    imm e = st.ext
    imm next_sel = selmod.sel_extend(e.sel, st.row, st.col, r, c)
    imm next_ext = EditorExtras(
        sel: next_sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
        row: r,
        col: c,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: st.status_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# UTF-8 aware horizontal navigation.
task move_left(st: EditorState) -> EditorState:
    if st.col > 0:
        imm line = buffer.buffer_line_at(st.buf, st.row)
        return move_cursor(st, st.row, u8.utf8_prev_col(line, st.col))
    if st.row > 0:
        imm prev_len = buffer.buffer_line_len(st.buf, st.row - 1)
        return move_cursor(st, st.row - 1, prev_len)
    return st

task move_right(st: EditorState) -> EditorState:
    imm line = buffer.buffer_line_at(st.buf, st.row)
    if st.col < buffer.text_len(line):
        return move_cursor(st, st.row, u8.utf8_next_col(line, st.col))
    imm total = buffer.buffer_line_count(st.buf)
    if st.row < total - 1:
        return move_cursor(st, st.row + 1, 0)
    return st

# Blocks edits when read-only mode is active.
task ro_blocked(st: EditorState) -> EditorState:
    return with_ext(st, st.ext, "Read-only buffer [RO]")

# Handles Ctrl+S atomic save with read-only guard and external mtime conflict detection.
task handle_save(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    if b.path == "":
        return enter_prompt(st, PromptMode.SaveAs, "")
    if not e.mtime_warned and buffer.buffer_mtime_changed(b.path, e.loaded_mtime):
        imm warn_ext = EditorExtras(
            sel: e.sel,
            clipboard: e.clipboard,
            qf: e.qf,
            read_only: e.read_only,
            loaded_mtime: e.loaded_mtime,
            mtime_warned: true,
            split_mode: e.split_mode,
            active_pane: e.active_pane,
            split_pending: false,
        )
        return with_ext(st, warn_ext, "File changed on disk! Press Ctrl+S again to overwrite.")
    imm o = st.opts
    imm fmt_buf = maybe_fmt_buf(b, o.format_on_save)
    imm saved = buffer.buffer_save(fmt_buf)
    if saved.dirty:
        return with_ext(st, e, "Save failed!")
    imm content = buffer.buffer_to_text(saved)
    imm bad_ln = if syntax.is_chs_file(saved.path) then fmmod.fmt_first_bad_indent_line(content) else 0
    imm d = st.ide
    imm next_idx = maybe_reindex(d.symbols, saved.path, content)
    imm next_ide = IdeState(
        symbols: next_idx,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: d.comp_sel,
        comp_open: false,
    )
    imm next_qf = maybe_run_check(e.qf, saved.path)
    imm ok_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: next_qf,
        read_only: e.read_only,
        loaded_mtime: buffer.buffer_disk_mtime(saved.path),
        mtime_warned: false,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    imm save_msg: TEXT = if bad_ln > 0 then f"Saved {saved.path} (indent!=4 at Ln {bad_ln})" else f"Saved {saved.path}"
    rvmod.recovery_clear(rvmod.recovery_path_for(saved.path))
    return EditorState(
        buf: saved,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: ok_ext,
        ide: next_ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: save_msg,
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

task maybe_fmt_buf(b: buffer.TextBuffer, enabled: FLAG) -> buffer.TextBuffer:
    if enabled and syntax.is_chs_file(b.path):
        return apply_format_to_buf(b)
    return b

task maybe_reindex(idx: ixmod.SymbolIndex, path: TEXT, content: TEXT) -> ixmod.SymbolIndex:
    if syntax.is_chs_file(path):
        return ixmod.idx_reindex_file(idx, path, content)
    return idx

task maybe_run_check(cur_qf: qfmod.QuickfixList, path: TEXT) -> qfmod.QuickfixList:
    if syntax.is_chs_file(path):
        return qfmod.qf_run_chant_check(path)
    return cur_qf

task apply_format_to_buf(b: buffer.TextBuffer) -> buffer.TextBuffer:
    imm raw = buffer.buffer_to_text(b)
    imm fmtd = fmmod.fmt_document(raw)
    if fmtd == raw:
        return b
    return buffer.buffer_restore(fmtd, b.path, true)

# Handles Ctrl+Q with one-time dirty confirmation.
task handle_quit(st: EditorState) -> EditorState:
    imm b = st.buf
    if b.dirty and not st.quit_warned:
        return EditorState(
            buf: b,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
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
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    return EditorState(
        buf: b,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Copies active selection into internal clipboard (or quits when no selection is active).
task handle_ctrl_c(st: EditorState) -> EditorState:
    imm e = st.ext
    if not selmod.sel_has_range(e.sel):
        return handle_quit(st)
    imm norm = selmod.sel_normalize(e.sel)
    imm copied = buffer.buffer_extract_range(st.buf, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: copied,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return with_ext(st, next_ext, "Copied selection")

# Cuts active selection into internal clipboard (recorded for Undo).
task handle_ctrl_x(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if not selmod.sel_has_range(e.sel):
        return st
    imm norm = selmod.sel_normalize(e.sel)
    imm copied = buffer.buffer_extract_range(st.buf, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
    imm res = buffer.buffer_delete_range(st.buf, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
    imm next_ext = EditorExtras(
        sel: selmod.sel_none(),
        clipboard: copied,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: false,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: res.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
        row: res.row,
        col: res.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "Cut selection",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Pastes internal clipboard at cursor (recorded for Undo).
task handle_ctrl_v(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if e.clipboard == "":
        return st
    return apply_edit(st, buffer.buffer_insert_char(st.buf, st.row, st.col, e.clipboard), "Pasted")

# Runs integrated `chant check` on the active file and opens the bottom quickfix panel.
task handle_run_check(st: EditorState) -> EditorState:
    imm b = st.buf
    if b.path == "":
        return with_ext(st, st.ext, "Save file before running chant check")
    imm qf = qfmod.qf_run_chant_check(b.path)
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    imm count = qfmod.qf_count(qf)
    imm msg: TEXT = if count > 0 then f"{count} diagnostic(s) (Esc closes)" else "chant check OK"
    return with_ext(st, next_ext, msg)

# Handles Ctrl+W prefix for split view commands (`v`, `s`, `w`, `q`).
task handle_split_cmd(st: EditorState, ch: TEXT) -> EditorState:
    imm e = st.ext
    imm next_mode = next_split_mode(e.split_mode, ch)
    imm next_pane = next_split_pane(e.active_pane, ch)
    imm msg: TEXT = if ch == "v" or ch == "s" or ch == "w" or ch == "q" then "" else "Split cancelled"
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: next_mode,
        active_pane: next_pane,
        split_pending: false,
    )
    return with_ext(st, next_ext, msg)

task next_split_mode(cur: splitmod.SplitMode, ch: TEXT) -> splitmod.SplitMode:
    match ch:
        "v" -> return splitmod.SplitMode.Vertical
        "s" -> return splitmod.SplitMode.Horizontal
        "q" -> return splitmod.SplitMode.Single
        _ -> return cur

task next_split_pane(cur: NUMBER, ch: TEXT) -> NUMBER:
    if ch != "w":
        return cur
    if cur < 0.5:
        return 1
    return 0

task enter_prompt(st: EditorState, mode: PromptMode, initial: TEXT) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

task cancel_prompt(st: EditorState) -> EditorState:
    return with_opts_and_close(st, st.opts, "Cancelled")

task submit_prompt(st: EditorState) -> EditorState:
    match st.prompt_mode:
        PromptMode.GotoLine -> return submit_goto_line(st)
        PromptMode.Find -> return submit_find(st)
        PromptMode.ProjectGrep -> return submit_project_grep(st)
        PromptMode.SaveAs -> return submit_save_as(st)
        PromptMode.PaletteFiles -> return submit_palette_file(st)
        PromptMode.PaletteCmds -> return submit_palette_cmd(st)
        PromptMode.Outline -> return submit_outline(st)
        PromptMode.ReplaceQuery -> return submit_replace_query(st)
        PromptMode.ReplaceWith -> return submit_replace_with(st)
        PromptMode.ReplaceConfirm -> return st
        PromptMode.RenameSymbol -> return submit_rename_symbol(st)
        PromptMode.OpenFolder -> return submit_open_folder(st)
        PromptMode.Help -> return cancel_prompt(st)
        PromptMode.None -> return st

task submit_goto_line(st: EditorState) -> EditorState:
    imm raw_in = st.prompt_input
    to number raw_in = target_ln or:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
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
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    imm total = buffer.buffer_line_count(st.buf)
    imm dest = buffer.clamp_num(target_ln - 1, 0, total - 1)
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task submit_find(st: EditorState) -> EditorState:
    imm q = st.prompt_input
    if q == "":
        return cancel_prompt(st)
    imm hit = buffer.buffer_find_forward(st.buf, q, st.row, st.col + 1)
    if not hit.found:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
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
            last_query: st.last_query,
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task submit_save_as(st: EditorState) -> EditorState:
    imm target = trim st.prompt_input
    if target == "":
        return cancel_prompt(st)
    imm named = buffer.buffer_with_path(st.buf, target)
    imm saved = buffer.buffer_save(named)
    imm msg: TEXT = if saved.dirty then "Save failed!" else f"Saved {saved.path}"
    return EditorState(
        buf: saved,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Opens `chosen` in a new tab while preserving the active tab's state.
task open_path_in_new_tab(st: EditorState, chosen: TEXT) -> EditorState:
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
    imm loaded = buffer.buffer_load(chosen)
    imm next_tb0 = tabs.tabs_add(saved_tb, loaded.path, buffer.buffer_to_text(loaded))
    imm next_tb = tabs.tabs_set_active(next_tb0, tabs.tabs_count(next_tb0) - 1)
    imm e = st.ext
    return EditorState(
        buf: loaded,
        tabbar: next_tb,
        opts: st.opts,
        ext: default_extras(loaded.path, e.read_only),
        ide: st.ide,
        row: 0,
        col: 0,
        row_offset: 0,
        col_offset: 0,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Opened {chosen}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

task submit_palette_file(st: EditorState) -> EditorState:
    imm filtered = pal.palette_filter(st.pal_items, st.prompt_input)
    imm chosen = pal.palette_item_at(filtered, st.pal_sel)
    if chosen == "":
        return cancel_prompt(st)
    return open_path_in_new_tab(st, chosen)

task submit_palette_cmd(st: EditorState) -> EditorState:
    imm filtered = pal.palette_filter(st.pal_items, st.prompt_input)
    imm chosen = pal.palette_item_at(filtered, st.pal_sel)
    match chosen:
        "Toggle Line Numbers" -> return toggle_gutter_cmd(st)
        "Toggle Wrap" -> return toggle_wrap_cmd(st)
        "Switch Line Ending LF/CRLF" -> return toggle_crlf_cmd(st)
        "Reload File" -> return reload_file_cmd(st)
        "Run chant check" -> return handle_run_check(st)
        "Format Document" -> return handle_format_doc(st)
        "Open Config" -> return open_config_cmd(st)
        "Open Folder..." -> return enter_prompt(st, PromptMode.OpenFolder, "")
        "Toggle Explorer (Ctrl+E)" -> return toggle_explorer(cancel_prompt(st))
        "New File (Ctrl+N)" -> return handle_new_file(st)
        "Help / Keybindings" -> return open_help_cmd(st)
        _ -> return cancel_prompt(st)

# Opens a folder path in the Explorer sidebar (from Alt+P -> Open Folder... or ^Dir).
task submit_open_folder(st: EditorState) -> EditorState:
    imm raw_target = trim st.prompt_input
    if raw_target == "":
        return cancel_prompt(st)
    imm target = expand_home(raw_target)
    if not exmod.explorer_is_dir(target):
        return with_ide(st, st.ide, f"Not a folder: {target}")
    imm entries = exmod.explorer_scan_dir(target)
    imm d = st.ide
    imm next_ex = exmod.ExplorerState(open: true, selected: 0, entries: entries, root_dir: target, scroll_off: 0)
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: d.jumps,
        explorer: next_ex,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return with_ide(st, next_ide, f"Folder: {target} ({count of entries} files)")

# Ctrl+N : Creates a new empty untitled tab and switches to it.
task handle_new_file(st: EditorState) -> EditorState:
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
    imm fresh = buffer.buffer_empty()
    imm next_tb0 = tabs.tabs_add(saved_tb, "", "")
    imm next_tb = tabs.tabs_set_active(next_tb0, tabs.tabs_count(next_tb0) - 1)
    imm e = st.ext
    return EditorState(
        buf: fresh,
        tabbar: next_tb,
        opts: st.opts,
        ext: default_extras("", e.read_only),
        ide: st.ide,
        row: 0,
        col: 0,
        row_offset: 0,
        col_offset: 0,
        rows: st.rows,
        cols: st.cols,
        status_msg: "New file",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Navigates the F1 Help cheatsheet overlay with Up/Down arrows and closes on Esc/Enter/F1/q/click.
task handle_help_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    if ev.kind == term.KeyKind.MouseClick:
        return handle_mouse_click(cancel_prompt(st), ev.code)
    if ev.kind == term.KeyKind.Up:
        mut next_sel: NUMBER = st.pal_sel - 1
        if next_sel < 0:
            next_sel = 9
        return with_help_sel(st, next_sel)
    if ev.kind == term.KeyKind.Down:
        mut next_sel: NUMBER = st.pal_sel + 1
        if next_sel > 9:
            next_sel = 0
        return with_help_sel(st, next_sel)
    if ev.kind == term.KeyKind.Esc or ev.kind == term.KeyKind.Enter or ev.kind == term.KeyKind.Help or ev.kind == term.KeyKind.CtrlC or ev.kind == term.KeyKind.CtrlQ:
        return cancel_prompt(st)
    if ev.kind == term.KeyKind.Char and ev.ch == "q":
        return cancel_prompt(st)
    return st

task with_help_sel(st: EditorState, sel: NUMBER) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: sel,
    )

task open_help_cmd(st: EditorState) -> EditorState:
    return enter_prompt(st, PromptMode.Help, "")

task open_config_cmd(st: EditorState) -> EditorState:
    env "HOME" or "" = home
    if home == "":
        return with_ide(st, st.ide, "HOME not set")
    imm dir: TEXT = f"{home}/.config/clef"
    imm cfg_path: TEXT = f"{dir}/config"
    if cfg_path does not exist:
        capture exec ["mkdir", "-p", dir] = _ignored or:
            return with_ide(st, st.ide, "Cannot create ~/.config/clef")
        imm tmpl: TEXT = "# clef configuration\ntab_width=4\nline_numbers=true\nsoft_wrap=false\ncolor_column=0\nformat_on_save=false\nsidebar_width=28\nauto_pair=true\nauto_indent=true\n"
        write tmpl to cfg_path or:
            return with_ide(st, st.ide, "Cannot write config template")
    return open_path_in_new_tab(st, cfg_path)

task toggle_gutter_cmd(st: EditorState) -> EditorState:
    imm o = st.opts
    imm next_opts = UiOpts(show_gutter: not o.show_gutter, wrap_lines: o.wrap_lines, crlf_mode: o.crlf_mode, tab_width: o.tab_width, color_column: o.color_column, format_on_save: o.format_on_save, sidebar_width: o.sidebar_width, auto_pair: o.auto_pair, auto_indent: o.auto_indent)
    imm msg: TEXT = if next_opts.show_gutter then "Line numbers ON" else "Line numbers OFF"
    return with_opts_and_close(st, next_opts, msg)

task toggle_wrap_cmd(st: EditorState) -> EditorState:
    imm o = st.opts
    imm next_opts = UiOpts(show_gutter: o.show_gutter, wrap_lines: not o.wrap_lines, crlf_mode: o.crlf_mode, tab_width: o.tab_width, color_column: o.color_column, format_on_save: o.format_on_save, sidebar_width: o.sidebar_width, auto_pair: o.auto_pair, auto_indent: o.auto_indent)
    imm msg: TEXT = if next_opts.wrap_lines then "Wrap ON" else "Wrap OFF"
    return with_opts_and_close(st, next_opts, msg)

task toggle_crlf_cmd(st: EditorState) -> EditorState:
    imm o = st.opts
    imm next_opts = UiOpts(show_gutter: o.show_gutter, wrap_lines: o.wrap_lines, crlf_mode: not o.crlf_mode, tab_width: o.tab_width, color_column: o.color_column, format_on_save: o.format_on_save, sidebar_width: o.sidebar_width, auto_pair: o.auto_pair, auto_indent: o.auto_indent)
    imm msg: TEXT = if next_opts.crlf_mode then "Line ending: CRLF" else "Line ending: LF"
    return with_opts_and_close(st, next_opts, msg)

task reload_file_cmd(st: EditorState) -> EditorState:
    imm b = st.buf
    if b.path == "":
        return cancel_prompt(st)
    imm reloaded = buffer.buffer_load(b.path)
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: selmod.sel_none(),
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: buffer.buffer_disk_mtime(b.path),
        mtime_warned: false,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: reloaded,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Reloaded {b.path}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task submit_replace_query(st: EditorState) -> EditorState:
    imm q = st.prompt_input
    if q == "":
        return cancel_prompt(st)
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.ReplaceWith,
        prompt_input: "",
        last_query: q,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

task submit_replace_with(st: EditorState) -> EditorState:
    imm repl = st.prompt_input
    imm hit = buffer.buffer_find_forward(st.buf, st.last_query, st.row, st.col)
    if not hit.found:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: f"Not found: {st.last_query}",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: st.last_query,
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: hit.row,
        col: hit.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.ReplaceConfirm,
        prompt_input: repl,
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task handle_replace_confirm_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    if ev.kind == term.KeyKind.MouseClick:
        return handle_mouse_click(cancel_prompt(st), ev.code)
    if ev.kind == term.KeyKind.Esc or ev.kind == term.KeyKind.CtrlC or ev.kind == term.KeyKind.CtrlQ:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: "Replace done",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: st.last_query,
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    if ev.kind != term.KeyKind.Char:
        return st
    match ev.ch:
        "y" -> return replace_next_match(st)
        "n" -> return skip_to_next_match(st)
        "a" -> return replace_all_matches(st)
        _ -> return st

task replace_next_match(st: EditorState) -> EditorState:
    imm qlen = buffer.text_len(st.last_query)
    imm repl = st.prompt_input
    imm res = buffer.buffer_replace_at(st.buf, st.row, st.col, qlen, repl)
    imm next_hit = buffer.buffer_find_forward(res.buf, st.last_query, res.row, res.col)
    if not next_hit.found:
        return apply_edit(st, res, "Replaced last match")
    return scroll_to_cursor(EditorState(
        buf: res.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: next_hit.row,
        col: next_hit.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.ReplaceConfirm,
        prompt_input: repl,
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task skip_to_next_match(st: EditorState) -> EditorState:
    imm hit = buffer.buffer_find_forward(st.buf, st.last_query, st.row, st.col + 1)
    if not hit.found:
        return EditorState(
            buf: st.buf,
            tabbar: st.tabbar,
            opts: st.opts,
            ext: st.ext,
        ide: st.ide,
            row: st.row,
            col: st.col,
            row_offset: st.row_offset,
            col_offset: st.col_offset,
            rows: st.rows,
            cols: st.cols,
            status_msg: "No more matches",
            quit_warned: false,
            should_quit: false,
            prompt_mode: PromptMode.None,
            prompt_input: "",
            last_query: st.last_query,
            pal_items: st.pal_items,
            pal_sel: 0,
        )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: hit.row,
        col: hit.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.ReplaceConfirm,
        prompt_input: st.prompt_input,
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task replace_all_matches(st: EditorState) -> EditorState:
    imm res = buffer.buffer_replace_all(st.buf, st.last_query, st.prompt_input)
    return apply_edit(st, res, f"Replaced all '{st.last_query}'")

task load_palette_items(mode: PromptMode) -> LIST<TEXT>:
    if mode == PromptMode.PaletteCmds:
        return pal.palette_commands()
    return pal.scan_project_files()

task open_palette(st: EditorState, mode: PromptMode) -> EditorState:
    imm items = load_palette_items(mode)
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        prompt_input: "",
        last_query: st.last_query,
        pal_items: items,
        pal_sel: 0,
    )

task move_palette_sel(st: EditorState, delta: NUMBER) -> EditorState:
    imm filtered = pal.palette_filter(st.pal_items, st.prompt_input)
    imm max_shown: NUMBER = count of filtered
    if max_shown <= 0:
        return st
    mut next_sel: NUMBER = st.pal_sel + delta
    if next_sel < 0:
        next_sel = max_shown - 1
    if next_sel >= max_shown:
        next_sel = 0
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        prompt_input: st.prompt_input,
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: next_sel,
    )

task handle_prompt_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    match ev.kind:
        term.KeyKind.Esc -> return cancel_prompt(st)
        term.KeyKind.CtrlC -> return cancel_prompt(st)
        term.KeyKind.CtrlQ -> return cancel_prompt(st)
        term.KeyKind.MouseClick -> return handle_mouse_click(cancel_prompt(st), ev.code)
        term.KeyKind.Enter -> return submit_prompt(st)
        term.KeyKind.Up -> return move_palette_sel(st, -1)
        term.KeyKind.Down -> return move_palette_sel(st, 1)
        term.KeyKind.Backspace -> return prompt_backspace(st)
        term.KeyKind.DeleteWordPrev -> return prompt_delete_word(st)
        term.KeyKind.Char -> return prompt_append(st, ev.ch)
        _ -> return st

# Applies live Find preview when typing inside `PromptMode.Find`.
task apply_live_find(st: EditorState, next_in: TEXT) -> EditorState:
    mut next_r: NUMBER = st.row
    mut next_c: NUMBER = st.col
    if st.prompt_mode == PromptMode.Find and next_in != "":
        imm hit = buffer.buffer_find_forward(st.buf, next_in, st.row, st.col)
        if hit.found:
            next_r = hit.row
            next_c = hit.col
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: next_r,
        col: next_c,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

task prompt_delete_word(st: EditorState) -> EditorState:
    imm n = buffer.text_len(st.prompt_input)
    imm cut = eu.prev_word_col(st.prompt_input, n)
    imm next_in: TEXT = if cut > 0 then buffer.text_slice(st.prompt_input, 0, cut) else ""
    return apply_live_find(st, next_in)

task prompt_backspace(st: EditorState) -> EditorState:
    imm n = buffer.text_len(st.prompt_input)
    imm next_in: TEXT = if n > 0 then buffer.text_slice(st.prompt_input, 0, n - 1) else ""
    return apply_live_find(st, next_in)

task prompt_append(st: EditorState, ch: TEXT) -> EditorState:
    imm next_in: TEXT = f"{st.prompt_input}{ch}"
    return apply_live_find(st, next_in)

# Handles navigation inside an open Quickfix panel (`Up`, `Down`, `Enter`, `Esc`).
task handle_quickfix_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    imm e = st.ext
    if ev.kind == term.KeyKind.Esc:
        imm next_ext = EditorExtras(
            sel: e.sel,
            clipboard: e.clipboard,
            qf: qfmod.qf_close(e.qf),
            read_only: e.read_only,
            loaded_mtime: e.loaded_mtime,
            mtime_warned: e.mtime_warned,
            split_mode: e.split_mode,
            active_pane: e.active_pane,
            split_pending: false,
        )
        return with_ext(st, next_ext, "Quickfix closed")
    if ev.kind == term.KeyKind.Up:
        imm next_ext = EditorExtras(
            sel: e.sel,
            clipboard: e.clipboard,
            qf: qfmod.qf_step(e.qf, -1),
            read_only: e.read_only,
            loaded_mtime: e.loaded_mtime,
            mtime_warned: e.mtime_warned,
            split_mode: e.split_mode,
            active_pane: e.active_pane,
            split_pending: false,
        )
        return with_ext(st, next_ext, st.status_msg)
    if ev.kind == term.KeyKind.Down:
        imm next_ext = EditorExtras(
            sel: e.sel,
            clipboard: e.clipboard,
            qf: qfmod.qf_step(e.qf, 1),
            read_only: e.read_only,
            loaded_mtime: e.loaded_mtime,
            mtime_warned: e.mtime_warned,
            split_mode: e.split_mode,
            active_pane: e.active_pane,
            split_pending: false,
        )
        return with_ext(st, next_ext, st.status_msg)
    if ev.kind == term.KeyKind.Enter:
        imm qf = e.qf
        imm ln = qfmod.qf_num_at(qf.lines, qf.selected)
        imm cl = qfmod.qf_num_at(qf.cols, qf.selected)
        imm msg = qfmod.qf_text_at(qf.msgs, qf.selected)
        return move_cursor_with_msg(st, ln - 1, cl - 1, msg)
    return handle_normal_key_inner(st, ev)

task move_cursor_with_msg(st: EditorState, new_row: NUMBER, new_col: NUMBER, msg: TEXT) -> EditorState:
    imm total = buffer.buffer_line_count(st.buf)
    imm r = buffer.clamp_num(new_row, 0, total - 1)
    imm c = buffer.clamp_num(new_col, 0, buffer.buffer_line_len(st.buf, r))
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: r,
        col: c,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Applies a terminal resize event to editor dimensions.
pub task apply_resize(st: EditorState) -> EditorState:
    imm sz = term.term_size()
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: st.pal_sel,
    ))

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
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: selmod.sel_none(),
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: buffer.buffer_disk_mtime(next_path),
        mtime_warned: false,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: next_buf,
        tabbar: next_tb,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Main keyboard event dispatcher.
pub task handle_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    if ev.kind == term.KeyKind.Resize:
        return apply_resize(st)
    match st.prompt_mode:
        PromptMode.None -> return handle_normal_key(st, ev)
        PromptMode.Help -> return handle_help_key(st, ev)
        PromptMode.ReplaceConfirm -> return handle_replace_confirm_key(st, ev)
        _ -> return handle_prompt_key(st, ev)

task close_autocomplete(st: EditorState) -> EditorState:
    imm d = st.ide
    imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: d.explorer, runner: d.runner, outline_lines: d.outline_lines, comp_items: d.comp_items, comp_sel: 0, comp_open: false)
    return with_ide(st, next_ide, "")

task autocomplete_action(k: term.KeyKind) -> NUMBER:
    match k:
        term.KeyKind.Esc -> return 0
        term.KeyKind.CtrlC -> return 0
        term.KeyKind.Up -> return 1
        term.KeyKind.Down -> return 2
        term.KeyKind.Enter -> return 3
        term.KeyKind.Tab -> return 3
        _ -> return 4

task handle_autocomplete_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    imm act = autocomplete_action(ev.kind)
    imm d = st.ide
    imm items = d.comp_items
    imm n = count of items
    mut next_sel: NUMBER = d.comp_sel
    mut next_open: FLAG = false
    mut msg: TEXT = ""
    if buffer.num_eq(act, 1) and n > 0:
        next_sel = d.comp_sel - 1
        if next_sel < 0:
            next_sel = n - 1
        next_open = true
        msg = "Autocomplete (Enter/Tab/Esc)"
    if buffer.num_eq(act, 2) and n > 0:
        next_sel = d.comp_sel + 1
        if next_sel >= n:
            next_sel = 0
        next_open = true
        msg = "Autocomplete (Enter/Tab/Esc)"
    imm next_ide = IdeState(symbols: d.symbols, jumps: d.jumps, explorer: d.explorer, runner: d.runner, outline_lines: d.outline_lines, comp_items: items, comp_sel: next_sel, comp_open: next_open)
    imm updated = with_ide(st, next_ide, msg)
    if buffer.num_eq(act, 3) and n > 0:
        imm chosen = pal.palette_item_at(items, d.comp_sel)
        if chosen != "":
            imm b = updated.buf
            imm line = buffer.buffer_line_at(b, updated.row)
            imm prefix = cpmod.word_prefix_at(line, updated.col)
            imm plen = buffer.text_len(prefix)
            imm del_res = buffer.buffer_delete_range(b, updated.row, updated.col - plen, updated.row, updated.col)
            return apply_edit(updated, buffer.buffer_insert_char(del_res.buf, del_res.row, del_res.col, chosen), "")
    if buffer.num_eq(act, 4):
        return handle_normal_key_inner(updated, ev)
    return updated

task handle_normal_key(st: EditorState, ev: term.KeyEvent) -> EditorState:
    imm e = st.ext
    if e.split_pending:
        return handle_split_cmd(st, ev.ch)
    imm d = st.ide
    if d.comp_open:
        return handle_autocomplete_key(st, ev)
    imm qf = e.qf
    if qf.open:
        return handle_quickfix_key(st, ev)
    return handle_normal_key_inner(st, ev)

task handle_normal_key_inner(st: EditorState, ev: term.KeyEvent) -> EditorState:
    imm vrows = text_rows(st)
    match ev.kind:
        term.KeyKind.None -> return st
        term.KeyKind.Resize -> return apply_resize(st)
        term.KeyKind.Eof -> return handle_quit(st)
        term.KeyKind.CtrlQ -> return handle_quit(st)
        term.KeyKind.CtrlA -> return handle_select_all(st)
        term.KeyKind.CtrlC -> return handle_ctrl_c(st)
        term.KeyKind.CtrlX -> return handle_ctrl_x(st)
        term.KeyKind.CtrlV -> return handle_ctrl_v(st)
        term.KeyKind.CtrlS -> return handle_save(st)
        term.KeyKind.CtrlB -> return handle_run_check(st)
        term.KeyKind.CtrlW -> return set_split_pending(st)
        term.KeyKind.CtrlG -> return enter_prompt(st, PromptMode.GotoLine, "")
        term.KeyKind.CtrlF -> return enter_prompt(st, PromptMode.Find, st.last_query)
        term.KeyKind.ProjectGrep -> return enter_prompt(st, PromptMode.ProjectGrep, st.last_query)
        term.KeyKind.CtrlD -> return handle_ctrl_d(st)
        term.KeyKind.CtrlJ -> return handle_join_lines(st)
        term.KeyKind.MatchBracket -> return handle_match_bracket(st)
        term.KeyKind.CtrlH -> return enter_prompt(st, PromptMode.ReplaceQuery, st.last_query)
        term.KeyKind.CtrlP -> return open_palette(st, PromptMode.PaletteFiles)
        term.KeyKind.CmdPalette -> return open_palette(st, PromptMode.PaletteCmds)
        term.KeyKind.CtrlZ -> return handle_undo(st)
        term.KeyKind.CtrlY -> return handle_redo(st)
        term.KeyKind.CtrlSlash -> return handle_toggle_comment(st)
        term.KeyKind.Up -> return move_cursor(st, st.row - 1, st.col)
        term.KeyKind.Down -> return move_cursor(st, st.row + 1, st.col)
        term.KeyKind.Left -> return move_left(st)
        term.KeyKind.Right -> return move_right(st)
        term.KeyKind.ShiftUp -> return extend_selection(st, st.row - 1, st.col)
        term.KeyKind.ShiftDown -> return extend_selection(st, st.row + 1, st.col)
        term.KeyKind.ShiftLeft -> return extend_selection(st, st.row, u8.utf8_prev_col(buffer.buffer_line_at(st.buf, st.row), st.col))
        term.KeyKind.ShiftRight -> return extend_selection(st, st.row, u8.utf8_next_col(buffer.buffer_line_at(st.buf, st.row), st.col))
        term.KeyKind.WordLeft -> return move_word_left(st)
        term.KeyKind.WordRight -> return move_word_right(st)
        term.KeyKind.ShiftWordLeft -> return extend_selection(st, st.row, eu.prev_word_col(buffer.buffer_line_at(st.buf, st.row), st.col))
        term.KeyKind.ShiftWordRight -> return extend_selection(st, st.row, eu.next_word_col(buffer.buffer_line_at(st.buf, st.row), st.col))
        term.KeyKind.DeleteWordPrev -> return handle_delete_word_prev(st)
        term.KeyKind.DeleteWordNext -> return handle_delete_word_next(st)
        term.KeyKind.DeleteLine -> return handle_delete_line_key(st)
        term.KeyKind.SelectLine -> return handle_select_line(st)
        term.KeyKind.MoveLineUp -> return handle_move_line(st, -1)
        term.KeyKind.MoveLineDown -> return handle_move_line(st, 1)
        term.KeyKind.NewFile -> return handle_new_file(st)
        term.KeyKind.Home -> return handle_smart_home(st)
        term.KeyKind.End -> return move_cursor(st, st.row, buffer.buffer_line_len(st.buf, st.row))
        term.KeyKind.PageUp -> return move_cursor(st, st.row - vrows, st.col)
        term.KeyKind.PageDown -> return move_cursor(st, st.row + vrows, st.col)
        term.KeyKind.ScrollUp -> return handle_mouse_scroll(st, ev.code, -3)
        term.KeyKind.ScrollDown -> return handle_mouse_scroll(st, ev.code, 3)
        term.KeyKind.MouseClick -> return handle_mouse_click(st, ev.code)
        term.KeyKind.MouseDrag -> return handle_mouse_drag(st, ev.code)
        term.KeyKind.PrevTab -> return switch_tab(st, -1)
        term.KeyKind.NextTab -> return switch_tab(st, 1)
        term.KeyKind.GotoDef -> return handle_goto_def(st)
        term.KeyKind.FindRefs -> return handle_find_refs(st)
        term.KeyKind.RenameSym -> return handle_start_rename(st)
        term.KeyKind.QuickInfo -> return handle_quick_info(st)
        term.KeyKind.Help -> return open_help_cmd(st)
        term.KeyKind.NextDiag -> return handle_step_diag(st, 1)
        term.KeyKind.PrevDiag -> return handle_step_diag(st, -1)
        term.KeyKind.JumpBack -> return handle_jump_back(st)
        term.KeyKind.CtrlO -> return open_outline(st)
        term.KeyKind.CtrlE -> return toggle_explorer(st)
        term.KeyKind.SidebarShrink -> return adjust_sidebar_width(st, -2)
        term.KeyKind.SidebarWiden -> return adjust_sidebar_width(st, 2)
        term.KeyKind.CtrlSpace -> return open_autocomplete(st)
        term.KeyKind.RunF5 -> return handle_run_f5(st)
        term.KeyKind.RunF6 -> return handle_run_f6(st)
        term.KeyKind.ToggleDrawer -> return toggle_runner_drawer(st)
        term.KeyKind.Enter -> return handle_auto_indent_enter(st)
        term.KeyKind.Backspace -> return handle_backspace(st)
        term.KeyKind.Delete -> return handle_delete(st)
        term.KeyKind.Tab -> return handle_tab(st)
        term.KeyKind.Char -> return handle_char(st, ev.ch)
        term.KeyKind.Esc -> return move_cursor(st, st.row, st.col)

# Ctrl+L : Selects the current line (VS Code style).
task handle_select_line(st: EditorState) -> EditorState:
    imm line_len = buffer.buffer_line_len(st.buf, st.row)
    imm e = st.ext
    imm next_sel = selmod.Selection(active: true, anchor_row: st.row, anchor_col: 0, end_row: st.row, end_col: line_len)
    imm next_ext = EditorExtras(
        sel: next_sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return with_ext(st, next_ext, "Selected line")

# Ctrl+K : Deletes the current line (undoable via Ctrl+Z).
task handle_delete_line_key(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    return apply_edit(st, buffer.buffer_delete_line(st.buf, st.row), "Deleted line")

# Alt+Up / Alt+Down : Swaps the current line with the line above or below (VS Code style).
task handle_move_line(st: EditorState, delta: NUMBER) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm total = buffer.buffer_line_count(b)
    imm target_row = st.row + delta
    if target_row < 0 or target_row >= total:
        return st
    imm cur_line = buffer.buffer_line_at(b, st.row)
    imm other_line = buffer.buffer_line_at(b, target_row)
    imm r1 = buffer.buffer_replace_line(b, st.row, other_line, st.col)
    imm r2 = buffer.buffer_replace_line(r1.buf, target_row, cur_line, st.col)
    return apply_edit(st, buffer.EditResult(buf: r2.buf, row: target_row, col: st.col), "")

# Ctrl+A : Selects the entire buffer.
task handle_select_all(st: EditorState) -> EditorState:
    imm b = st.buf
    imm total = buffer.buffer_line_count(b)
    imm last_row: NUMBER = if total > 0 then total - 1 else 0
    imm last_col = buffer.buffer_line_len(b, last_row)
    imm e = st.ext
    imm next_sel = selmod.Selection(active: true, anchor_row: 0, anchor_col: 0, end_row: last_row, end_col: last_col)
    imm next_ext = EditorExtras(
        sel: next_sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return with_ext(st, next_ext, "Selected all")

# Ctrl+Left : Jumps left to the previous word start (or previous line EOL).
task move_word_left(st: EditorState) -> EditorState:
    if st.col <= 0 and st.row > 0:
        return move_cursor(st, st.row - 1, buffer.buffer_line_len(st.buf, st.row - 1))
    imm line = buffer.buffer_line_at(st.buf, st.row)
    return move_cursor(st, st.row, eu.prev_word_col(line, st.col))

# Ctrl+Right : Jumps right to the next word end (or next line col 0).
task move_word_right(st: EditorState) -> EditorState:
    imm line = buffer.buffer_line_at(st.buf, st.row)
    if st.col >= buffer.text_len(line):
        imm total = buffer.buffer_line_count(st.buf)
        if st.row + 1 < total:
            return move_cursor(st, st.row + 1, 0)
        return move_cursor(st, st.row, st.col)
    return move_cursor(st, st.row, eu.next_word_col(line, st.col))

# Deletes active multi-line selection if one exists.
task delete_active_selection(st: EditorState) -> EditorState:
    imm e = st.ext
    imm norm = selmod.sel_normalize(e.sel)
    return apply_edit(st, buffer.buffer_delete_range(st.buf, norm.start_row, norm.start_col, norm.end_row, norm.end_col), "")

# Alt+Backspace : Deletes the previous word (or active selection).
task handle_delete_word_prev(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if selmod.sel_has_range(e.sel):
        return delete_active_selection(st)
    if st.col <= 0:
        return apply_edit(st, buffer.buffer_delete_char(st.buf, st.row, st.col), "")
    imm line = buffer.buffer_line_at(st.buf, st.row)
    imm target = eu.prev_word_col(line, st.col)
    return apply_edit(st, buffer.buffer_delete_range(st.buf, st.row, target, st.row, st.col), "")

# Ctrl+Delete / Alt+D : Deletes the next word (or active selection).
task handle_delete_word_next(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if selmod.sel_has_range(e.sel):
        return delete_active_selection(st)
    imm line = buffer.buffer_line_at(st.buf, st.row)
    if st.col >= buffer.text_len(line):
        return apply_edit(st, buffer.buffer_delete_forward(st.buf, st.row, st.col), "")
    imm target = eu.next_word_col(line, st.col)
    return apply_edit(st, buffer.buffer_delete_range(st.buf, st.row, st.col, st.row, target), "")

task handle_backspace(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if selmod.sel_has_range(e.sel):
        return delete_active_selection(st)
    return apply_edit(st, buffer.buffer_delete_char(st.buf, st.row, st.col), "")

task handle_delete(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if selmod.sel_has_range(e.sel):
        return delete_active_selection(st)
    return apply_edit(st, buffer.buffer_delete_forward(st.buf, st.row, st.col), "")

task handle_tab(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    if syntax.is_chs_file(b.path):
        imm line = buffer.buffer_line_at(b, st.row)
        imm prefix = cpmod.word_prefix_at(line, st.col)
        imm indent = eu.leading_indent(line)
        imm snip = cpmod.expand_snippet(prefix, indent)
        if snip != "":
            imm start_c = st.col - buffer.text_len(prefix)
            return apply_edit(st, buffer.buffer_replace_at(b, st.row, start_c, buffer.text_len(prefix), snip), f"Snippet: {prefix}")
    imm o = st.opts
    return apply_edit(st, buffer.buffer_insert_char(b, st.row, st.col, make_spaces(o.tab_width)), "")

# Formats the active document cleanly (tabs->4sp, trim trailing ws, POSIX EOF).
task handle_format_doc(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm formatted = apply_format_to_buf(b)
    return EditorState(
        buf: formatted,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "Formatted document",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Replaces `ide` cleanly without triggering move errors.
task with_ide(st: EditorState, next_ide: IdeState, msg: TEXT) -> EditorState:
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: next_ide,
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
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# F12 / Alt+. : Go to definition of symbol under cursor.
task handle_goto_def(st: EditorState) -> EditorState:
    imm b = st.buf
    imm line = buffer.buffer_line_at(b, st.row)
    imm word = cpmod.word_at_col(line, st.col)
    if word == "":
        return with_ide(st, st.ide, "No symbol under cursor")
    imm d = st.ide
    imm idx = ixmod.idx_reindex_file(d.symbols, b.path, buffer.buffer_to_text(b))
    imm hit = ixmod.idx_lookup(idx, word)
    if not hit.found:
        return with_ide(st, d, f"Definition not found: {word}")
    imm next_jumps = ixmod.jump_push(d.jumps, b.path, st.row, st.col)
    imm next_ide = IdeState(
        symbols: idx,
        jumps: next_jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return scroll_to_cursor(EditorState(
        buf: b,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: next_ide,
        row: buffer.clamp_num(hit.line - 1, 0, buffer.buffer_line_count(b) - 1),
        col: 0,
        row_offset: st.row_offset,
        col_offset: 0,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"-> {hit.kind} {hit.name}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Shift+F12 : Find all references of symbol under cursor across .chs files.
task handle_find_refs(st: EditorState) -> EditorState:
    imm b = st.buf
    imm line = buffer.buffer_line_at(b, st.row)
    imm word = cpmod.word_at_col(line, st.col)
    if word == "":
        return with_ide(st, st.ide, "No symbol under cursor")
    return run_grep_to_quickfix(st, word, "ref(s)")

# F2 : Start renaming the symbol under the cursor in the active buffer.
task handle_start_rename(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm line = buffer.buffer_line_at(b, st.row)
    imm word = cpmod.word_at_col(line, st.col)
    if word == "":
        return with_ide(st, st.ide, "No symbol under cursor")
    return EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: st.ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.RenameSymbol,
        prompt_input: word,
        last_query: word,
        pal_items: st.pal_items,
        pal_sel: 0,
    )

# Applies F2 symbol rename across the active buffer (recorded in Piece Table undo log).
task submit_rename_symbol(st: EditorState) -> EditorState:
    imm old_name = st.last_query
    imm new_name = st.prompt_input
    if old_name == "" or new_name == "" or old_name == new_name:
        return cancel_prompt(st)
    imm res = buffer.buffer_replace_all(st.buf, old_name, new_name)
    imm rb = res.buf
    imm d = st.ide
    imm next_idx = ixmod.idx_reindex_file(d.symbols, rb.path, buffer.buffer_to_text(rb))
    imm next_ide = IdeState(
        symbols: next_idx,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    imm updated = with_ide(st, next_ide, "")
    return apply_edit(updated, buffer.EditResult(buf: rb, row: st.row, col: st.col), f"Renamed '{old_name}' -> '{new_name}'")

# Alt+K : Show symbol signature & definition location in the status bar.
task handle_quick_info(st: EditorState) -> EditorState:
    imm b = st.buf
    imm line = buffer.buffer_line_at(b, st.row)
    imm word = cpmod.word_at_col(line, st.col)
    if word == "":
        return with_ide(st, st.ide, "No symbol under cursor")
    imm d = st.ide
    imm idx = ixmod.idx_reindex_file(d.symbols, b.path, buffer.buffer_to_text(b))
    imm hit = ixmod.idx_lookup(idx, word)
    if not hit.found:
        return with_ide(st, d, f"No info for: {word}")
    imm next_ide = IdeState(
        symbols: idx,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    imm detail: TEXT = if hit.sig != "" then f"{hit.kind} {hit.sig} ({hit.file}:{hit.line})" else f"{hit.kind} {hit.name} ({hit.file}:{hit.line})"
    return with_ide(st, next_ide, detail)

# F8 / Shift+F8 : Jump directly to the next or previous diagnostic in the quickfix list.
task handle_step_diag(st: EditorState, delta: NUMBER) -> EditorState:
    imm e = st.ext
    imm total = qfmod.qf_count(e.qf)
    if total <= 0:
        return with_ext(st, e, "No diagnostics")
    imm next_qf = qfmod.qf_step(e.qf, delta)
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: next_qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    imm ln = qfmod.qf_num_at(next_qf.lines, next_qf.selected)
    imm cl = qfmod.qf_num_at(next_qf.cols, next_qf.selected)
    imm msg = qfmod.qf_text_at(next_qf.msgs, next_qf.selected)
    return move_cursor_with_msg(with_ext(st, next_ext, msg), ln - 1, cl - 1, msg)

# Alt+, : Jump back to previous location.
task handle_jump_back(st: EditorState) -> EditorState:
    imm d = st.ide
    imm loc = ixmod.jump_peek(d.jumps)
    if not loc.found:
        return with_ide(st, d, "Jump stack empty")
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: ixmod.jump_pop(d.jumps),
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: next_ide,
        row: loc.row,
        col: loc.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "Jumped back",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Ctrl+O : Open Document Outline popup for the active .chs file.
task open_outline(st: EditorState) -> EditorState:
    imm b = st.buf
    imm d = st.ide
    imm idx = ixmod.idx_reindex_file(d.symbols, b.path, buffer.buffer_to_text(b))
    imm labels = ixmod.idx_outline_labels(idx, b.path)
    imm lines = ixmod.idx_outline_lines(idx, b.path)
    imm next_ide = IdeState(
        symbols: idx,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return EditorState(
        buf: b,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: next_ide,
        row: st.row,
        col: st.col,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: "",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.Outline,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: labels,
        pal_sel: 0,
    )

task submit_outline(st: EditorState) -> EditorState:
    imm d = st.ide
    imm ln = qfmod.qf_num_at(d.outline_lines, st.pal_sel)
    if ln <= 0:
        return cancel_prompt(st)
    imm dest = buffer.clamp_num(ln - 1, 0, buffer.buffer_line_count(st.buf) - 1)
    return scroll_to_cursor(EditorState(
        buf: st.buf,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: st.ext,
        ide: d,
        row: dest,
        col: 0,
        row_offset: st.row_offset,
        col_offset: 0,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Outline Ln {ln}",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: st.last_query,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Ctrl+Space : Open lightweight autocomplete popup.
task open_autocomplete(st: EditorState) -> EditorState:
    imm b = st.buf
    imm d = st.ide
    imm line = buffer.buffer_line_at(b, st.row)
    imm prefix = cpmod.word_prefix_at(line, st.col)
    imm idx = ixmod.idx_reindex_file(d.symbols, b.path, buffer.buffer_to_text(b))
    imm cands = cpmod.complete_candidates(prefix, idx.names, 6)
    imm next_ide = IdeState(
        symbols: idx,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: cands,
        comp_sel: 0,
        comp_open: true,
    )
    return with_ide(st, next_ide, "Autocomplete (Enter/Esc)")

# Ctrl+E : Toggle minimalist collapsible project explorer sidebar.
# Alt+- / Alt+= : Shrinks or widens the right-edge Explorer sidebar (clamped 14..48 cols).
task adjust_sidebar_width(st: EditorState, delta: NUMBER) -> EditorState:
    imm o = st.opts
    imm next_w = buffer.clamp_num(o.sidebar_width + delta, 14, 48)
    imm next_opts = UiOpts(
        show_gutter: o.show_gutter,
        wrap_lines: o.wrap_lines,
        crlf_mode: o.crlf_mode,
        tab_width: o.tab_width,
        color_column: o.color_column,
        format_on_save: o.format_on_save,
        sidebar_width: next_w,
        auto_pair: o.auto_pair,
        auto_indent: o.auto_indent,
    )
    return with_opts_and_close(st, next_opts, f"Sidebar: {next_w} cols")

task toggle_explorer(st: EditorState) -> EditorState:
    imm d = st.ide
    imm next_ex = exmod.explorer_toggle(d.explorer)
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: d.jumps,
        explorer: next_ex,
        runner: d.runner,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    imm msg: TEXT = if next_ex.open then "Explorer (Up/Down/Enter/Esc)" else "Explorer closed"
    return with_ide(st, next_ide, msg)

# F5 : Run active .chs file in output drawer.
task handle_run_f5(st: EditorState) -> EditorState:
    imm b = st.buf
    imm d = st.ide
    imm next_rn = rnmod.runner_run_file(b.path)
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: next_rn,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return with_ide(st, next_ide, next_rn.title)

# F6 : Run full test suite in output drawer.
task handle_run_f6(st: EditorState) -> EditorState:
    imm d = st.ide
    imm next_rn = rnmod.runner_run_tests()
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: next_rn,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return with_ide(st, next_ide, next_rn.title)

# Ctrl+` : Toggle runner drawer.
task toggle_runner_drawer(st: EditorState) -> EditorState:
    imm d = st.ide
    imm next_rn = rnmod.runner_toggle(d.runner)
    imm next_ide = IdeState(
        symbols: d.symbols,
        jumps: d.jumps,
        explorer: d.explorer,
        runner: next_rn,
        outline_lines: d.outline_lines,
        comp_items: d.comp_items,
        comp_sel: 0,
        comp_open: false,
    )
    return with_ide(st, next_ide, "")

task handle_char(st: EditorState, ch: TEXT) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm o = st.opts
    if o.auto_pair:
        imm line = buffer.buffer_line_at(b, st.row)
        # Overtype closing delimiter if already right after the cursor.
        if eu.is_closing_delim(ch) and buffer.text_slice(line, st.col, st.col + 1) == ch:
            return move_cursor(st, st.row, st.col + 1)
        # Auto-pair / surround selection for opening delimiters.
        imm closer = eu.closing_pair_for(ch)
        if closer != "" and selmod.sel_has_range(e.sel):
            imm norm = selmod.sel_normalize(e.sel)
            imm inner = buffer.buffer_extract_range(b, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
            imm wrapped: TEXT = f"{ch}{inner}{closer}"
            imm del_res = buffer.buffer_delete_range(b, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
            return apply_edit(st, buffer.buffer_insert_char(del_res.buf, del_res.row, del_res.col, wrapped), "")
        if closer != "":
            imm pair_txt: TEXT = f"{ch}{closer}"
            imm res = buffer.buffer_insert_char(b, st.row, st.col, pair_txt)
            return apply_edit(st, buffer.EditResult(buf: res.buf, row: res.row, col: res.col - 1), "")
    if selmod.sel_has_range(e.sel):
        imm norm = selmod.sel_normalize(e.sel)
        imm del_res = buffer.buffer_delete_range(b, norm.start_row, norm.start_col, norm.end_row, norm.end_col)
        return apply_edit(st, buffer.buffer_insert_char(del_res.buf, del_res.row, del_res.col, ch), "")
    return apply_edit(st, buffer.buffer_insert_char(b, st.row, st.col, ch), "")

# Shared helper to run project grep into the Quickfix panel.
task run_grep_to_quickfix(st: EditorState, q: TEXT, label: TEXT) -> EditorState:
    imm raw = grmod.grep_project_raw(q)
    imm qf_txt = grmod.grep_to_quickfix_text(raw)
    imm qf = qfmod.qf_parse_output(qf_txt)
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    imm hits = qfmod.qf_count(qf)
    imm msg: TEXT = if hits > 0 then f"{hits} {label}: {q}" else f"No {label}: {q}"
    return with_ext(st, next_ext, msg)

# Runs project-wide grep and populates the Quickfix panel.
task submit_project_grep(st: EditorState) -> EditorState:
    imm q = st.prompt_input
    if q == "":
        return cancel_prompt(st)
    return run_grep_to_quickfix(st, q, "grep match(es)")

# Ctrl+D : Selects word under cursor or jumps to its next occurrence.
task handle_ctrl_d(st: EditorState) -> EditorState:
    imm b = st.buf
    imm line = buffer.buffer_line_at(b, st.row)
    imm word = cpmod.word_at_col(line, st.col)
    if word == "":
        return st
    imm hit = buffer.buffer_find_forward(b, word, st.row, st.col + 1)
    if not hit.found:
        return move_cursor_with_msg(st, st.row, st.col, f"Selected '{word}'")
    imm e = st.ext
    imm wlen = buffer.text_len(word)
    imm next_sel = selmod.Selection(active: true, anchor_row: hit.row, anchor_col: hit.col, end_row: hit.row, end_col: hit.col + wlen)
    imm next_ext = EditorExtras(
        sel: next_sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: false,
    )
    return scroll_to_cursor(EditorState(
        buf: b,
        tabbar: st.tabbar,
        opts: st.opts,
        ext: next_ext,
        ide: st.ide,
        row: hit.row,
        col: hit.col + wlen,
        row_offset: st.row_offset,
        col_offset: st.col_offset,
        rows: st.rows,
        cols: st.cols,
        status_msg: f"Next '{word}'",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: word,
        pal_items: st.pal_items,
        pal_sel: 0,
    ))

# Ctrl+J : Joins current line with the next line cleanly.
task handle_join_lines(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm total = buffer.buffer_line_count(b)
    if st.row >= total - 1:
        return st
    imm cur = buffer.buffer_line_at(b, st.row)
    imm nxt = buffer.buffer_line_at(b, st.row + 1)
    imm joined = eu.join_lines_text(cur, nxt)
    imm full = buffer.buffer_to_text(b)
    imm offs = buffer.buffer_line_offsets(b)
    imm s_off = buffer.buffer_offset_for_row(offs, st.row)
    imm e_off = s_off + buffer.text_len(cur) + 1 + buffer.text_len(nxt)
    imm del_res = buffer.buffer_delete_range(b, st.row, 0, st.row + 1, buffer.text_len(nxt))
    imm ins_res = buffer.buffer_insert_char(del_res.buf, st.row, 0, joined)
    imm _unused = full
    imm _unused2 = e_off
    return apply_edit(st, ins_res, "Joined lines")

# Alt+M : Jumps to matching `( )`, `[ ]`, or `{ }` bracket.
task handle_match_bracket(st: EditorState) -> EditorState:
    imm b = st.buf
    imm full = buffer.buffer_to_text(b)
    imm offs = buffer.buffer_line_offsets(b)
    imm cur_off = buffer.buffer_offset_for_row(offs, st.row) + st.col
    imm match_off = eu.find_matching_bracket(full, cur_off)
    if match_off < 0:
        return move_cursor_with_msg(st, st.row, st.col, "No matching bracket")
    mut r: NUMBER = 0
    imm n_offs = count of offs
    while r + 1 < n_offs and buffer.buffer_offset_for_row(offs, r + 1) <= match_off:
        r += 1
    imm c = match_off - buffer.buffer_offset_for_row(offs, r)
    return move_cursor_with_msg(st, r, c, "Matched bracket")

task set_split_pending(st: EditorState) -> EditorState:
    imm e = st.ext
    imm next_ext = EditorExtras(
        sel: e.sel,
        clipboard: e.clipboard,
        qf: e.qf,
        read_only: e.read_only,
        loaded_mtime: e.loaded_mtime,
        mtime_warned: e.mtime_warned,
        split_mode: e.split_mode,
        active_pane: e.active_pane,
        split_pending: true,
    )
    return with_ext(st, next_ext, "Split: v=vert s=horiz w=switch q=close")

task handle_undo(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if not buffer.buffer_can_undo(st.buf):
        return st
    return apply_edit(st, buffer.buffer_undo(st.buf, st.row, st.col), "Undo")

task handle_redo(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    if not buffer.buffer_can_redo(st.buf):
        return st
    return apply_edit(st, buffer.buffer_redo(st.buf, st.row, st.col), "Redo")

task handle_auto_indent_enter(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm o = st.opts
    if not o.auto_indent:
        return apply_edit(st, buffer.buffer_insert_newline(st.buf, st.row, st.col), "")
    imm cur_line = buffer.buffer_line_at(st.buf, st.row)
    imm indent = eu.leading_indent(cur_line)
    imm payload: TEXT = f"\n{indent}"
    return apply_edit(st, buffer.buffer_insert_char(st.buf, st.row, st.col, payload), "")

task handle_smart_home(st: EditorState) -> EditorState:
    imm cur_line = buffer.buffer_line_at(st.buf, st.row)
    imm target = eu.smart_home_col(cur_line, st.col)
    return move_cursor(st, st.row, target)

task handle_toggle_comment(st: EditorState) -> EditorState:
    imm e = st.ext
    if e.read_only:
        return ro_blocked(st)
    imm b = st.buf
    imm cur_line = buffer.buffer_line_at(b, st.row)
    imm prefix = eu.comment_prefix_for(b.path)
    imm updated = eu.toggle_comment_line(cur_line, prefix)
    if updated == cur_line:
        return st
    imm next_col = eu.adjust_comment_col(cur_line, updated, st.col)
    return apply_edit(st, buffer.buffer_replace_line(b, st.row, updated, next_col), "")

# Saves current open tabs and cursor coordinates atomically to ~/.local/state/clef/session.
pub task save_workspace_session(st: EditorState):
    imm b = st.buf
    imm synced = tabs.tabs_store_active(
        st.tabbar,
        b.path,
        buffer.buffer_to_text(b),
        b.dirty,
        st.row,
        st.col,
        st.row_offset,
        st.col_offset,
    )
    imm cwd = ses.session_cwd()
    if cwd == "":
        return
    imm payload = ses.session_format(cwd, synced.active, synced.paths, synced.rows, synced.cols, synced.row_offs)
    imm _ok = ses.session_write_file(ses.session_path(), ses.session_dir(), payload)

# Restores workspace session for the current working directory when `--resume` is passed.
pub task open_resumed_session_ro(read_only: FLAG) -> EditorState:
    imm sz = term.term_size()
    imm cwd = ses.session_cwd()
    imm data = ses.session_load_file(ses.session_path(), cwd)
    if not data.found:
        return state_new_with_tabs_ro(buffer.buffer_empty(), tabs.tabs_single("", ""), sz.rows, sz.cols, read_only)
    imm ps = data.paths
    imm total = count of ps
    imm active = buffer.clamp_num(data.active, 0, total - 1)
    imm first_p = tabs.tabs_text_at(ps, 0)
    imm first_b = buffer.buffer_load(first_p)
    mut tb = tabs.tabs_single(first_b.path, buffer.buffer_to_text(first_b))
    mut i: NUMBER = 1
    while i < total:
        imm p = tabs.tabs_text_at(ps, i)
        imm b = buffer.buffer_load(p)
        tb = tabs.tabs_add(tb, b.path, buffer.buffer_to_text(b))
        i += 1
    tb = tabs.tabs_set_active(tb, active)
    imm ap = tabs.tabs_text_at(ps, active)
    imm ab = buffer.buffer_load(ap)
    imm ar = tabs.tabs_num_at(data.rows, active)
    imm ac = tabs.tabs_num_at(data.cols, active)
    imm aro = tabs.tabs_num_at(data.row_offs, active)
    imm empty_items: LIST<TEXT> = []
    return scroll_to_cursor(EditorState(
        buf: ab,
        tabbar: tb,
        opts: load_ui_opts(),
        ext: default_extras(ap, read_only),
        ide: default_ide(ab),
        row: ar,
        col: ac,
        row_offset: aro,
        col_offset: 0,
        rows: sz.rows,
        cols: sz.cols,
        status_msg: "Resumed session",
        quit_warned: false,
        should_quit: false,
        prompt_mode: PromptMode.None,
        prompt_input: "",
        last_query: "",
        pal_items: empty_items,
        pal_sel: 0,
    ))

# Loads one or more paths (or opens a directory with interactive sidebar explorer focused).
pub task open_initial_files_ro(paths: LIST<TEXT>, read_only: FLAG) -> EditorState:
    imm sz = term.term_size()
    if paths is empty:
        return state_new_with_tabs_ro(buffer.buffer_empty(), tabs.tabs_single("", ""), sz.rows, sz.cols, read_only)
    imm first_path = tabs.tabs_text_at(paths, 0)
    if fs_is_dir(first_path):
        imm empty_buf = buffer.buffer_empty()
        imm ex = exmod.ExplorerState(open: true, selected: 0, entries: exmod.explorer_scan_dir(first_path), root_dir: first_path, scroll_off: 0)
        imm base = state_new_with_tabs_ro(empty_buf, tabs.tabs_single("", ""), sz.rows, sz.cols, read_only)
        imm d = base.ide
        imm next_ide = IdeState(
            symbols: d.symbols,
            jumps: d.jumps,
            explorer: ex,
            runner: d.runner,
            outline_lines: d.outline_lines,
            comp_items: d.comp_items,
            comp_sel: 0,
            comp_open: false,
        )
        return with_ide(base, next_ide, f"Folder: {first_path} (Up/Down/Enter/Esc)")
    imm first_buf = buffer.buffer_load(first_path)
    mut tb = tabs.tabs_single(first_buf.path, buffer.buffer_to_text(first_buf))
    imm total = count of paths
    mut i: NUMBER = 1
    while i < total:
        imm p = tabs.tabs_text_at(paths, i)
        imm b = buffer.buffer_load(p)
        tb = tabs.tabs_add(tb, b.path, buffer.buffer_to_text(b))
        i += 1
    return state_new_with_tabs_ro(first_buf, tb, sz.rows, sz.cols, read_only)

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

# Starts a non-blocking async `chant check <path>` subprocess.
#[must_close]
pub task start_async_check(path: TEXT) -> asmod.AsyncState:
    return asmod.async_start_check(path)

# Polls an active async check job (0 running, 1 done, -1 idle).
pub task poll_async_check(job: asmod.AsyncState) -> NUMBER:
    return asmod.async_poll(job)

# Deterministically closes and reaps an async check job.
pub task close_async_check(job: asmod.AsyncState):
    asmod.async_close(job)

# Writes one complete ANSI frame buffer in a single write() loop.
pub task flush_frame(frame: TEXT) -> INT:
    return term.term_write(frame)
