# src/runner.chs — Integrated Build/Run/Test output drawer (F5, F6, Ctrl+`).
# Standalone module (zero imports).

pub record RunnerDrawer:
    open: FLAG
    title: TEXT
    lines: LIST<TEXT>
    scroll: NUMBER

task rn_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task rn_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = rn_len(s)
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

task rn_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

task rn_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if rn_eq(idx, target):
            return item
        idx += 1
    return ""

# Splits stdout/stderr text cleanly, stripping '\r' and blank leading lines.
task rn_split_lines(raw: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    imm n = rn_len(raw)
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm ch = rn_slice(raw, i, i + 1)
        if ch == "\n":
            imm line = rn_slice(raw, start, i)
            out = rn_push_line(out, line)
            start = i + 1
        i += 1
    if start < n:
        out = rn_push_line(out, rn_slice(raw, start, n))
    if out is empty:
        add "(no output)" to out
    return out

task rn_push_line(out: LIST<TEXT>, line: TEXT) -> LIST<TEXT>:
    mut acc = out
    if line != "" or (count of acc) > 0:
        add line to acc
    return acc

pub task runner_empty() -> RunnerDrawer:
    imm ls: LIST<TEXT> = []
    return RunnerDrawer(open: false, title: "Output", lines: ls, scroll: 0)

pub task runner_toggle(rd: RunnerDrawer) -> RunnerDrawer:
    return RunnerDrawer(open: not rd.open, title: rd.title, lines: rd.lines, scroll: rd.scroll)

pub task runner_close(rd: RunnerDrawer) -> RunnerDrawer:
    return RunnerDrawer(open: false, title: rd.title, lines: rd.lines, scroll: rd.scroll)

pub task runner_height(rd: RunnerDrawer) -> NUMBER:
    if not rd.open:
        return 0
    return 8

# Runs `chant run <path>` (F5), capturing both stdout and stderr even on non-zero exit.
pub task runner_run_file(path: TEXT) -> RunnerDrawer:
    if path == "":
        return RunnerDrawer(open: true, title: "Run", lines: rn_split_lines("Save file first."), scroll: 0)
    capture exec ["sh", "-c", "chant run \"$1\" 2>&1 || printf \"\\n__CLEF_FAIL__\\n\"", "--", path] = out or:
        return RunnerDrawer(open: true, title: f"Run FAILED: {path}", lines: rn_split_lines("Run failed."), scroll: 0)
    imm failed = rn_contains(out, "__CLEF_FAIL__")
    imm cleaned = rn_strip_marker(out, "__CLEF_FAIL__")
    imm title: TEXT = if failed then f"Run FAILED: {path}" else f"Run OK: {path}"
    return RunnerDrawer(open: true, title: title, lines: rn_split_lines(cleaned), scroll: 0)

# Runs `make test` (F6), capturing both stdout and stderr even on non-zero exit.
pub task runner_run_tests() -> RunnerDrawer:
    capture exec ["sh", "-c", "make test 2>&1 || printf \"\\n__CLEF_FAIL__\\n\""] = out or:
        return RunnerDrawer(open: true, title: "Tests FAILED", lines: rn_split_lines("Tests failed."), scroll: 0)
    imm failed = rn_contains(out, "__CLEF_FAIL__")
    imm cleaned = rn_strip_marker(out, "__CLEF_FAIL__")
    imm title: TEXT = if failed then "Tests FAILED" else "Tests PASSED"
    return RunnerDrawer(open: true, title: title, lines: rn_split_lines(cleaned), scroll: 0)

task rn_strip_marker(raw: TEXT, marker: TEXT) -> TEXT:
    imm hn = rn_len(raw)
    imm mn = rn_len(marker)
    mut i: NUMBER = 0
    while i + mn <= hn:
        if rn_slice(raw, i, i + mn) == marker:
            return rn_slice(raw, 0, i)
        i += 1
    return raw

task rn_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

task rn_contains(hay: TEXT, needle: TEXT) -> FLAG:
    imm hn = rn_len(hay)
    imm nn = rn_len(needle)
    if nn <= 0 or nn > hn:
        return false
    mut i: NUMBER = 0
    while i + nn <= hn:
        if rn_slice(hay, i, i + nn) == needle:
            return true
        i += 1
    return false

# Renders the bottom runner drawer (1 calm header row + 7 padded output rows).
pub task render_runner_drawer(rd: RunnerDrawer, max_cols: NUMBER) -> TEXT:
    if not rd.open:
        return ""
    imm is_fail = rn_contains(rd.title, "FAILED")
    imm hdr_clr: TEXT = if is_fail then "\x1b[48;5;52;1;38;5;224m" else "\x1b[48;5;24;1;38;5;153m"
    imm accent_bar: TEXT = if is_fail then "\x1b[38;5;167m│\x1b[0m" else "\x1b[38;5;75m│\x1b[0m"
    mut hdr: TEXT = f"  {rd.title}  ·  Esc close "
    if rn_len(hdr) > max_cols:
        hdr = rn_slice(hdr, 0, max_cols)
    imm hsp = rn_spaces(max_cols - rn_len(hdr))
    mut out: TEXT = f"{hdr_clr}{hdr}{hsp}\x1b[0m\x1b[K\r\n"
    imm ls = rd.lines
    imm total = count of ls
    imm inner_w: NUMBER = if max_cols > 3 then max_cols - 3 else 1
    mut i: NUMBER = 0
    while i < 7:
        imm idx = rd.scroll + i
        mut body: TEXT = if idx < total then rn_text_at(ls, idx) else ""
        if rn_len(body) > inner_w:
            body = rn_slice(body, 0, inner_w)
        imm sp = rn_spaces(inner_w - rn_len(body))
        imm txt_clr: TEXT = if is_fail and rn_contains(body, "Reason:") then "\x1b[48;5;235;38;5;224m" else "\x1b[48;5;235;38;5;252m"
        out = f"{out}{accent_bar}\x1b[48;5;235m {txt_clr}{body}{sp} \x1b[0m\x1b[K\r\n"
        i += 1
    return out
