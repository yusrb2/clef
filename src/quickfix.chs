# src/quickfix.chs — Integrated `chant check` runner, diagnostic parser, and bottom quickfix panel.
# Standalone module (zero imports, zero regex).

# Compares two integer-valued NUMBERs without triggering [W014] float equality warnings.
task qf_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

task qf_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task qf_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = qf_len(s)
    mut lo: NUMBER = start
    mut hi: NUMBER = end
    if lo < 0:
        lo = 0
    if hi > n:
        hi = n
    if hi <= lo:
        return ""
    imm out: TEXT = f"{s[lo..hi]}"
    return out

task qf_find_char(s: TEXT, target: TEXT, start: NUMBER) -> NUMBER:
    imm n = qf_len(s)
    mut i: NUMBER = start
    while i < n:
        if qf_slice(s, i, i + 1) == target:
            return i
        i += 1
    return -1

task qf_parse_num(s: TEXT) -> NUMBER:
    to number s = v or:
        return 0
    return v

task qf_is_digit_str(s: TEXT) -> FLAG:
    imm n = qf_len(s)
    if n <= 0:
        return false
    mut i: NUMBER = 0
    while i < n:
        imm ch = qf_slice(s, i, i + 1)
        if ch != "0" and ch != "1" and ch != "2" and ch != "3" and ch != "4" and ch != "5" and ch != "6" and ch != "7" and ch != "8" and ch != "9":
            return false
        i += 1
    return true

# Flat SoA storage for parsed quickfix diagnostics.
pub record QuickfixList:
    open: FLAG
    selected: NUMBER
    files: LIST<TEXT>
    lines: LIST<NUMBER>
    cols: LIST<NUMBER>
    msgs: LIST<TEXT>

# Creates an empty closed QuickfixList.
pub task qf_empty() -> QuickfixList:
    imm fs: LIST<TEXT> = []
    imm ls: LIST<NUMBER> = []
    imm cs: LIST<NUMBER> = []
    imm ms: LIST<TEXT> = []
    return QuickfixList(open: false, selected: 0, files: fs, lines: ls, cols: cs, msgs: ms)

pub task qf_count(qf: QuickfixList) -> NUMBER:
    imm fs = qf.files
    return count of fs

pub task qf_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if qf_eq(idx, target):
            return item
        idx += 1
    return ""

pub task qf_num_at(xs: LIST<NUMBER>, target: NUMBER) -> NUMBER:
    mut idx: NUMBER = 0
    for item in xs:
        if qf_eq(idx, target):
            return item
        idx += 1
    return 0

task qf_push_text(xs: LIST<TEXT>, val: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    for item in xs:
        add item to out
    add val to out
    return out

task qf_push_num(xs: LIST<NUMBER>, val: NUMBER) -> LIST<NUMBER>:
    mut out: LIST<NUMBER> = []
    for item in xs:
        add item to out
    add val to out
    return out

# Parses a single diagnostic line containing `file:line:col` (e.g. `  --> src/main.chs:12:5`).
pub task qf_parse_line(qf: QuickfixList, raw_line: TEXT) -> QuickfixList:
    mut line: TEXT = trim raw_line
    if line starts with "--> ":
        line = qf_slice(line, 4, qf_len(line))
    imm c1 = qf_find_char(line, ":", 0)
    if c1 <= 0:
        return qf
    imm c2 = qf_find_char(line, ":", c1 + 1)
    if c2 <= c1 + 1:
        return qf
    imm ln_str = qf_slice(line, c1 + 1, c2)
    if not qf_is_digit_str(ln_str):
        return qf
    imm c3 = qf_find_char(line, ":", c2 + 1)
    imm col_str = if c3 > c2 + 1 then qf_slice(line, c2 + 1, c3) else qf_slice(line, c2 + 1, qf_len(line))
    if not qf_is_digit_str(col_str):
        return qf
    imm fpath = qf_slice(line, 0, c1)
    imm ln = qf_parse_num(ln_str)
    imm col = qf_parse_num(col_str)
    imm msg = if c3 > 0 then trim qf_slice(line, c3 + 1, qf_len(line)) else "diagnostic"
    return QuickfixList(
        open: true,
        selected: qf.selected,
        files: qf_push_text(qf.files, fpath),
        lines: qf_push_num(qf.lines, ln),
        cols: qf_push_num(qf.cols, col),
        msgs: qf_push_text(qf.msgs, msg),
    )

# Parses multi-line `chant check` output into a QuickfixList.
pub task qf_parse_output(output: TEXT) -> QuickfixList:
    mut qf = qf_empty()
    imm n = qf_len(output)
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if qf_slice(output, i, i + 1) == "\n":
            qf = qf_parse_line(qf, qf_slice(output, start, i))
            start = i + 1
        i += 1
    if start < n:
        qf = qf_parse_line(qf, qf_slice(output, start, n))
    return qf

# Runs `chant check <path>`, capturing both stdout and stderr even when errors are found.
pub task qf_run_chant_check(path: TEXT) -> QuickfixList:
    if path == "":
        return qf_empty()
    capture exec ["sh", "-c", "chant check \"$1\" 2>&1 || true", "--", path] = out or:
        return qf_parse_output(cmd_last_stderr())
    return qf_parse_output(out)

# Moves the selected quickfix index by `delta` with wrap-around.
pub task qf_step(qf: QuickfixList, delta: NUMBER) -> QuickfixList:
    imm n = qf_count(qf)
    if n <= 0:
        return qf
    mut sel: NUMBER = qf.selected + delta
    if sel < 0:
        sel = n - 1
    if sel >= n:
        sel = 0
    return QuickfixList(open: qf.open, selected: sel, files: qf.files, lines: qf.lines, cols: qf.cols, msgs: qf.msgs)

# Returns diagnostic message on 1-based `line_no`, or "" if none.
pub task qf_msg_for_line(qf: QuickfixList, line_no: NUMBER) -> TEXT:
    imm n = qf_count(qf)
    mut i: NUMBER = 0
    while i < n:
        if qf_eq(qf_num_at(qf.lines, i), line_no):
            return qf_text_at(qf.msgs, i)
        i += 1
    return ""

# Returns "E" (red) or "W" (yellow) if a diagnostic exists on 1-based `line_no`, else "".
pub task qf_marker_for_line(qf: QuickfixList, line_no: NUMBER) -> TEXT:
    imm msg = qf_msg_for_line(qf, line_no)
    if msg == "":
        return ""
    if msg starts with "[W" or msg starts with "warning":
        return "W"
    return "E"

# Closes the quickfix panel.
pub task qf_close(qf: QuickfixList) -> QuickfixList:
    return QuickfixList(open: false, selected: qf.selected, files: qf.files, lines: qf.lines, cols: qf.cols, msgs: qf.msgs)

# Returns how many terminal rows the open quickfix panel occupies (2..=5, or 0 when closed).
pub task qf_panel_height(qf: QuickfixList) -> NUMBER:
    if not qf.open:
        return 0
    imm n = qf_count(qf)
    if n <= 0:
        return 0
    if n < 2:
        return 2
    if n > 5:
        return 5
    return n

task qf_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Renders the compact bottom quickfix panel.
pub task render_quickfix_panel(qf: QuickfixList, max_cols: NUMBER) -> TEXT:
    imm h = qf_panel_height(qf)
    if h <= 0:
        return ""
    imm n = qf_count(qf)
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < h and i < n:
        imm fp = qf_text_at(qf.files, i)
        imm ln = qf_num_at(qf.lines, i)
        imm cl = qf_num_at(qf.cols, i)
        imm msg = qf_text_at(qf.msgs, i)
        imm is_sel = qf_eq(i, qf.selected)
        imm prefix: TEXT = if is_sel then " > " else "   "
        mut raw: TEXT = f"{prefix}{fp}:{ln}:{cl} {msg}"
        if qf_len(raw) > max_cols:
            raw = qf_slice(raw, 0, max_cols)
        imm sp = qf_spaces(max_cols - qf_len(raw))
        if is_sel:
            out = f"{out}\x1b[7m{raw}{sp}\x1b[0m\x1b[K\r\n"
        else:
            out = f"{out}\x1b[31m{raw}{sp}\x1b[0m\x1b[K\r\n"
        i += 1
    return out
