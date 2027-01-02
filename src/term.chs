# src/term.chs — Raw POSIX terminal mode, SIGWINCH resize polling, keyboard parser, and ANSI batch writer.

extern "C" task clef_term_enter_raw() -> INT
extern "C" task clef_term_restore()
extern "C" task clef_term_rows() -> INT
extern "C" task clef_term_cols() -> INT
extern "C" task clef_term_poll_resize() -> INT
extern "C" task clef_term_read_byte() -> INT
extern "C" task clef_term_write_cstr(ptr: PTR) -> INT
extern "C" task clef_frame_reset()
extern "C" task clef_frame_append_cstr(ptr: PTR) -> INT
extern "C" task clef_frame_flush() -> INT

# Printable ASCII slices split around ' ' (32), '!' (33), '"' (34), and '\' (92)
# to avoid Chant const string trimming and escape-length drift.
const ASCII_35_91: TEXT = r"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ["
const ASCII_93_126: TEXT = r"]^_`abcdefghijklmnopqrstuvwxyz{|}~"

# Canonical keyboard event kinds parsed from raw terminal byte streams.
pub enum KeyKind:
    None
    Resize
    Char
    Enter
    Backspace
    Delete
    Tab
    Esc
    Up
    Down
    Left
    Right
    ShiftUp
    ShiftDown
    ShiftLeft
    ShiftRight
    WordLeft
    WordRight
    ShiftWordLeft
    ShiftWordRight
    DeleteWordPrev
    DeleteWordNext
    DeleteLine
    SelectLine
    MoveLineUp
    MoveLineDown
    NewFile
    CtrlA
    Home
    End
    PageUp
    PageDown
    MouseClick
    MouseDrag
    ScrollUp
    ScrollDown
    PrevTab
    NextTab
    GotoDef
    FindRefs
    RenameSym
    QuickInfo
    Help
    NextDiag
    PrevDiag
    JumpBack
    CtrlO
    CtrlE
    SidebarShrink
    SidebarWiden
    CtrlSpace
    RunF5
    RunF6
    ToggleDrawer
    CtrlS
    CtrlQ
    CtrlG
    CtrlF
    ProjectGrep
    CtrlH
    CtrlB
    CtrlD
    CtrlJ
    MatchBracket
    CtrlW
    CtrlX
    CtrlV
    CtrlP
    CmdPalette
    CtrlZ
    CtrlY
    CtrlSlash
    CtrlC
    Eof

# Parsed keyboard or mouse event with optional payload.
# For MouseClick, `code` packs `(row_1based * 10000) + col_1based`.
pub record KeyEvent:
    kind: KeyKind
    code: NUMBER
    ch: TEXT

# Terminal dimensions in character cells.
pub record TermSize:
    rows: NUMBER
    cols: NUMBER

# Owned raw-mode terminal guard handle. Always pair with `defer term_close(term)`.
pub record TermGuard:
    active: FLAG

# Converts a small signed INT from the POSIX FFI boundary into Chant NUMBER.
task int_to_num(val: INT) -> NUMBER:
    imm zero: INT = 0
    imm one: INT = 1
    mut step: INT = val
    mut acc: NUMBER = 0
    if step < zero:
        while step < zero:
            acc -= 1
            step += one
        return acc
    while step > zero:
        acc += 1
        step -= one
    return acc

# Converts a printable ASCII byte (32..=126) into a 1-byte TEXT string.
pub task ascii_char(code: NUMBER) -> TEXT:
    if code < 32 or code > 126:
        return ""
    if code < 33:
        return " "
    if code < 34:
        return "!"
    if code < 35:
        return "\""
    if code < 92:
        imm idx: NUMBER = code - 35
        return f"{ASCII_35_91[idx..idx + 1]}"
    if code < 93:
        return "\\"
    imm idx: NUMBER = code - 93
    return f"{ASCII_93_126[idx..idx + 1]}"

# Enters POSIX raw mode and switches to the alternate screen buffer.
#[must_close]
pub task term_open() -> TermGuard:
    imm rc: INT = clef_term_enter_raw()
    imm zero: INT = 0
    if rc != zero:
        return TermGuard(active: false)
    return TermGuard(active: true)

# Restores original terminal attributes, shows the cursor, and exits the alternate screen.
pub task term_close(term: TermGuard):
    if term.active:
        clef_term_restore()

# Queries the current terminal window size via ioctl(TIOCGWINSZ).
pub task term_size() -> TermSize:
    mut rows: NUMBER = int_to_num(clef_term_rows())
    mut cols: NUMBER = int_to_num(clef_term_cols())
    if rows < 2:
        rows = 2
    if cols < 10:
        cols = 10
    return TermSize(rows: rows, cols: cols)

# Returns true if SIGWINCH fired since the last check.
pub task term_poll_resize() -> FLAG:
    imm flag: INT = clef_term_poll_resize()
    imm zero: INT = 0
    return flag != zero

# Writes an entire ANSI frame buffer via the static zero-malloc Per-Frame Scratch Arena.
pub task term_write(frame: TEXT) -> INT:
    clef_frame_reset()
    imm appended: INT = clef_frame_append_cstr(c_str(frame))
    imm flushed: INT = clef_frame_flush()
    imm zero: INT = 0
    if appended < zero or flushed < zero:
        return zero
    return flushed

# Reads one byte from raw stdin: >=0 byte value, -1 timeout, -2 EOF/error.
task read_raw_byte() -> NUMBER:
    return int_to_num(clef_term_read_byte())

# Distinct `seq` argument prevents Chant IR CSE from deduplicating consecutive reads.
task read_raw_byte_seq(seq: NUMBER) -> NUMBER:
    if seq < -999999:
        return -1
    return int_to_num(clef_term_read_byte())

# Parses an escape sequence after consuming leading ESC (0x1B).
task parse_escape_seq() -> KeyEvent:
    imm b1 = read_raw_byte()
    if b1 < 0:
        return KeyEvent(kind: KeyKind.Esc, code: 27, ch: "")
    match b1:
        91 -> return parse_csi_seq()
        79 -> return parse_ss3_seq()
        44 -> return KeyEvent(kind: KeyKind.JumpBack, code: 44, ch: "")
        45 -> return KeyEvent(kind: KeyKind.SidebarShrink, code: 45, ch: "")
        46 -> return KeyEvent(kind: KeyKind.GotoDef, code: 46, ch: "")
        61 -> return KeyEvent(kind: KeyKind.SidebarWiden, code: 61, ch: "")
        63 -> return KeyEvent(kind: KeyKind.Help, code: 63, ch: "")
        70 -> return KeyEvent(kind: KeyKind.ProjectGrep, code: 70, ch: "")
        96 -> return KeyEvent(kind: KeyKind.ToggleDrawer, code: 96, ch: "")
        98 -> return KeyEvent(kind: KeyKind.PrevTab, code: 0, ch: "")
        100 -> return KeyEvent(kind: KeyKind.DeleteWordNext, code: 100, ch: "")
        102 -> return KeyEvent(kind: KeyKind.NextTab, code: 0, ch: "")
        107 -> return KeyEvent(kind: KeyKind.QuickInfo, code: 107, ch: "")
        109 -> return KeyEvent(kind: KeyKind.MatchBracket, code: 109, ch: "")
        112 -> return KeyEvent(kind: KeyKind.CmdPalette, code: 0, ch: "")
        127 -> return KeyEvent(kind: KeyKind.DeleteWordPrev, code: 127, ch: "")
        _ -> return KeyEvent(kind: KeyKind.Esc, code: 27, ch: "")

# Parses an SS3 sequence after consuming ESC 'O'.
task parse_ss3_seq() -> KeyEvent:
    imm b2 = read_raw_byte()
    match b2:
        72 -> return KeyEvent(kind: KeyKind.Home, code: 0, ch: "")
        70 -> return KeyEvent(kind: KeyKind.End, code: 0, ch: "")
        80 -> return KeyEvent(kind: KeyKind.Help, code: 0, ch: "")
        81 -> return KeyEvent(kind: KeyKind.RenameSym, code: 0, ch: "")
        _ -> return KeyEvent(kind: KeyKind.Esc, code: 27, ch: "")

# Drains remaining bytes of an unrecognized CSI sequence up to a final byte (0x40..=0x7E).
# Prevents stray digits, ';', or '~' from leaking into the text buffer.
task drain_csi_tail(first_byte: NUMBER) -> KeyEvent:
    if first_byte < 0 or (first_byte >= 64 and first_byte <= 126):
        return KeyEvent(kind: KeyKind.None, code: 0, ch: "")
    mut steps: NUMBER = 0
    while steps < 24:
        imm b = read_raw_byte_seq(steps + 10)
        if b < 0 or (b >= 64 and b <= 126):
            return KeyEvent(kind: KeyKind.None, code: 0, ch: "")
        steps += 1
    return KeyEvent(kind: KeyKind.None, code: 0, ch: "")

# Parses a CSI sequence after consuming ESC '['.
task parse_csi_seq() -> KeyEvent:
    imm b2 = read_raw_byte()
    if b2 < 0:
        return KeyEvent(kind: KeyKind.Esc, code: 27, ch: "")
    match b2:
        65 -> return KeyEvent(kind: KeyKind.Up, code: 0, ch: "")
        66 -> return KeyEvent(kind: KeyKind.Down, code: 0, ch: "")
        67 -> return KeyEvent(kind: KeyKind.Right, code: 0, ch: "")
        68 -> return KeyEvent(kind: KeyKind.Left, code: 0, ch: "")
        72 -> return KeyEvent(kind: KeyKind.Home, code: 0, ch: "")
        70 -> return KeyEvent(kind: KeyKind.End, code: 0, ch: "")
        49 -> return parse_csi_1()
        50 -> return parse_csi_2()
        51 -> return parse_csi_3()
        52 -> return parse_tilde_key(KeyKind.End)
        53 -> return parse_csi_5_or_6(KeyKind.PageUp, KeyKind.PrevTab)
        54 -> return parse_csi_5_or_6(KeyKind.PageDown, KeyKind.NextTab)
        55 -> return parse_tilde_key(KeyKind.Home)
        56 -> return parse_tilde_key(KeyKind.End)
        60 -> return parse_sgr_mouse()
        _ -> return drain_csi_tail(b2)

# Parses SGR 1006 mouse sequences: ESC '[' '<' btn ';' col ';' row ('M'|'m').
task parse_sgr_mouse() -> KeyEvent:
    mut btn: NUMBER = 0
    mut col: NUMBER = 0
    mut row: NUMBER = 0
    mut stage: NUMBER = 0
    mut steps: NUMBER = 0
    while steps < 32:
        imm b = read_raw_byte()
        if b < 0:
            return KeyEvent(kind: KeyKind.None, code: 0, ch: "")
        imm is_dig = b > 47.5 and b < 57.5
        if is_dig and stage < 0.5:
            btn = btn * 10 + (b - 48)
        if is_dig and stage > 0.5 and stage < 1.5:
            col = col * 10 + (b - 48)
        if is_dig and stage > 1.5:
            row = row * 10 + (b - 48)
        if b > 58.5 and b < 59.5:
            stage += 1
        if b > 76.5 and b < 77.5:
            return decode_mouse_press(btn, col, row)
        if b > 108.5 and b < 109.5:
            return KeyEvent(kind: KeyKind.None, code: 0, ch: "")
        steps += 1
    return KeyEvent(kind: KeyKind.None, code: 0, ch: "")

task decode_mouse_press(btn: NUMBER, col: NUMBER, row: NUMBER) -> KeyEvent:
    if btn > 63.5 and btn < 64.5:
        return KeyEvent(kind: KeyKind.ScrollUp, code: row * 10000 + col, ch: "")
    if btn > 64.5 and btn < 65.5:
        return KeyEvent(kind: KeyKind.ScrollDown, code: row * 10000 + col, ch: "")
    if btn > 31.5 and btn < 32.5:
        return KeyEvent(kind: KeyKind.MouseDrag, code: row * 10000 + col, ch: "")
    if btn < 0.5:
        return KeyEvent(kind: KeyKind.MouseClick, code: row * 10000 + col, ch: "")
    return KeyEvent(kind: KeyKind.None, code: 0, ch: "")

# Parses CSI '1~' (Home), '15~' (F5), '17~' (F6), '19~'/'19;2~' (F8/Shift+F8), '1;2A/B/C/D', or '1;3C/D'.
task parse_csi_1() -> KeyEvent:
    imm b3 = read_raw_byte()
    if b3 == 126:
        return KeyEvent(kind: KeyKind.Home, code: 0, ch: "")
    if b3 == 49:
        return parse_tilde_key(KeyKind.Help)
    if b3 == 53:
        return parse_tilde_key(KeyKind.RunF5)
    if b3 == 55:
        return parse_tilde_key(KeyKind.RunF6)
    if b3 == 57:
        return parse_f_key_mod(KeyKind.NextDiag, KeyKind.PrevDiag)
    if b3 == 59:
        imm m = read_raw_byte_seq(1)
        imm dir = read_raw_byte_seq(2)
        if m == 50:
            return parse_shift_arrow(dir)
        if m == 51 and dir == 68:
            return KeyEvent(kind: KeyKind.PrevTab, code: 0, ch: "")
        if m == 51 and dir == 67:
            return KeyEvent(kind: KeyKind.NextTab, code: 0, ch: "")
        if m == 51 and dir == 65:
            return KeyEvent(kind: KeyKind.MoveLineUp, code: 0, ch: "")
        if m == 51 and dir == 66:
            return KeyEvent(kind: KeyKind.MoveLineDown, code: 0, ch: "")
        if m == 53 and dir == 68:
            return KeyEvent(kind: KeyKind.WordLeft, code: 0, ch: "")
        if m == 53 and dir == 67:
            return KeyEvent(kind: KeyKind.WordRight, code: 0, ch: "")
        if m == 54 and dir == 68:
            return KeyEvent(kind: KeyKind.ShiftWordLeft, code: 0, ch: "")
        if m == 54 and dir == 67:
            return KeyEvent(kind: KeyKind.ShiftWordRight, code: 0, ch: "")
    return drain_csi_tail(b3)

# Parses CSI '3~' (Delete) or '3;5~' (Ctrl+Delete -> delete next word).
task parse_csi_3() -> KeyEvent:
    imm b3 = read_raw_byte()
    if b3 == 126:
        return KeyEvent(kind: KeyKind.Delete, code: 0, ch: "")
    if b3 == 59:
        imm m = read_raw_byte_seq(1)
        imm tail = read_raw_byte_seq(2)
        if m == 53 and tail == 126:
            return KeyEvent(kind: KeyKind.DeleteWordNext, code: 0, ch: "")
        return drain_csi_tail(tail)
    return drain_csi_tail(b3)

# Parses CSI '24~' (F12 -> Go-to-Definition) or '24;2~' (Shift+F12 -> Find References).
task parse_csi_2() -> KeyEvent:
    imm b3 = read_raw_byte()
    if b3 == 52:
        return parse_f_key_mod(KeyKind.GotoDef, KeyKind.FindRefs)
    return drain_csi_tail(b3)

# Parses trailing '~' or ';2~' for function keys supporting Shift modifier.
task parse_f_key_mod(plain_kind: KeyKind, shift_kind: KeyKind) -> KeyEvent:
    imm b = read_raw_byte()
    if b == 126:
        return KeyEvent(kind: plain_kind, code: 0, ch: "")
    if b == 59:
        imm m = read_raw_byte_seq(1)
        imm tail = read_raw_byte_seq(2)
        if m == 50 and tail == 126:
            return KeyEvent(kind: shift_kind, code: 0, ch: "")
        return drain_csi_tail(tail)
    return drain_csi_tail(b)

task parse_shift_arrow(dir: NUMBER) -> KeyEvent:
    match dir:
        65 -> return KeyEvent(kind: KeyKind.ShiftUp, code: 0, ch: "")
        66 -> return KeyEvent(kind: KeyKind.ShiftDown, code: 0, ch: "")
        67 -> return KeyEvent(kind: KeyKind.ShiftRight, code: 0, ch: "")
        68 -> return KeyEvent(kind: KeyKind.ShiftLeft, code: 0, ch: "")
        _ -> return KeyEvent(kind: KeyKind.None, code: 0, ch: "")

# Parses CSI '5~'/'6~' (PageUp/PageDown) or '5;5~'/'6;5~' (Ctrl+PageUp/Ctrl+PageDown).
task parse_csi_5_or_6(plain_kind: KeyKind, ctrl_kind: KeyKind) -> KeyEvent:
    imm b3 = read_raw_byte()
    if b3 == 126:
        return KeyEvent(kind: plain_kind, code: 0, ch: "")
    if b3 == 59:
        imm m = read_raw_byte_seq(1)
        imm tail = read_raw_byte_seq(2)
        if m == 53 and tail == 126:
            return KeyEvent(kind: ctrl_kind, code: 0, ch: "")
        return drain_csi_tail(tail)
    return drain_csi_tail(b3)

# Consumes trailing '~' for VT/xterm extended navigation keys.
task parse_tilde_key(kind: KeyKind) -> KeyEvent:
    imm tail = read_raw_byte()
    match tail:
        126 -> return KeyEvent(kind: kind, code: 0, ch: "")
        _ -> return drain_csi_tail(tail)

# Reads the next keyboard or resize event from the terminal.
pub task term_read_key() -> KeyEvent:
    if term_poll_resize():
        return KeyEvent(kind: KeyKind.Resize, code: 0, ch: "")
    imm b = read_raw_byte()
    if b < -1.5:
        return KeyEvent(kind: KeyKind.Eof, code: 0, ch: "")
    if b < 0:
        if term_poll_resize():
            return KeyEvent(kind: KeyKind.Resize, code: 0, ch: "")
        return KeyEvent(kind: KeyKind.None, code: 0, ch: "")
    match b:
        0 -> return KeyEvent(kind: KeyKind.CtrlSpace, code: 0, ch: "")
        1 -> return KeyEvent(kind: KeyKind.CtrlA, code: 1, ch: "")
        2 -> return KeyEvent(kind: KeyKind.CtrlB, code: 2, ch: "")
        3 -> return KeyEvent(kind: KeyKind.CtrlC, code: 3, ch: "")
        4 -> return KeyEvent(kind: KeyKind.CtrlD, code: 4, ch: "")
        5 -> return KeyEvent(kind: KeyKind.CtrlE, code: 5, ch: "")
        6 -> return KeyEvent(kind: KeyKind.CtrlF, code: 6, ch: "")
        7 -> return KeyEvent(kind: KeyKind.CtrlG, code: 7, ch: "")
        8 -> return KeyEvent(kind: KeyKind.DeleteWordPrev, code: 8, ch: "")
        9 -> return KeyEvent(kind: KeyKind.Tab, code: 9, ch: "")
        10 -> return KeyEvent(kind: KeyKind.CtrlJ, code: 10, ch: "")
        11 -> return KeyEvent(kind: KeyKind.DeleteLine, code: 11, ch: "")
        12 -> return KeyEvent(kind: KeyKind.SelectLine, code: 12, ch: "")
        13 -> return KeyEvent(kind: KeyKind.Enter, code: 13, ch: "")
        14 -> return KeyEvent(kind: KeyKind.NewFile, code: 14, ch: "")
        15 -> return KeyEvent(kind: KeyKind.CtrlO, code: 15, ch: "")
        16 -> return KeyEvent(kind: KeyKind.CtrlP, code: 16, ch: "")
        17 -> return KeyEvent(kind: KeyKind.CtrlQ, code: 17, ch: "")
        18 -> return KeyEvent(kind: KeyKind.CtrlH, code: 18, ch: "")
        19 -> return KeyEvent(kind: KeyKind.CtrlS, code: 19, ch: "")
        22 -> return KeyEvent(kind: KeyKind.CtrlV, code: 22, ch: "")
        23 -> return KeyEvent(kind: KeyKind.CtrlW, code: 23, ch: "")
        24 -> return KeyEvent(kind: KeyKind.CtrlX, code: 24, ch: "")
        25 -> return KeyEvent(kind: KeyKind.CtrlY, code: 25, ch: "")
        26 -> return KeyEvent(kind: KeyKind.CtrlZ, code: 26, ch: "")
        27 -> return parse_escape_seq()
        29 -> return KeyEvent(kind: KeyKind.MatchBracket, code: 29, ch: "")
        31 -> return KeyEvent(kind: KeyKind.CtrlSlash, code: 31, ch: "")
        127 -> return KeyEvent(kind: KeyKind.Backspace, code: 127, ch: "")
        _ -> return decode_printable_or_none(b)

# Maps printable ASCII byte codes to Char events and ignores other control bytes.
task decode_printable_or_none(b: NUMBER) -> KeyEvent:
    if b >= 32 and b <= 126:
        return KeyEvent(kind: KeyKind.Char, code: b, ch: ascii_char(b))
    return KeyEvent(kind: KeyKind.None, code: b, ch: "")
