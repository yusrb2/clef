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

task rn_split_lines(raw: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    imm n = rn_len(raw)
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if rn_slice(raw, i, i + 1) == "\n":
            add rn_slice(raw, start, i) to out
            start = i + 1
        i += 1
    if start < n:
        add rn_slice(raw, start, n) to out
    if out is empty:
        add "(no output)" to out
    return out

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
    return 6

# Runs `chant run <path>` (F5) via shell-free `capture exec`.
pub task runner_run_file(path: TEXT) -> RunnerDrawer:
    if path == "":
        return RunnerDrawer(open: true, title: "Run", lines: rn_split_lines("Save file first."), scroll: 0)
    capture exec ["chant", "run", path] = out or:
        return RunnerDrawer(open: true, title: f"Run FAILED: {path}", lines: rn_split_lines(cmd_last_stderr()), scroll: 0)
    return RunnerDrawer(open: true, title: f"Run OK: {path}", lines: rn_split_lines(out), scroll: 0)

# Runs `make test` (F6) via shell-free `capture exec`.
pub task runner_run_tests() -> RunnerDrawer:
    capture exec ["make", "test"] = out or:
        return RunnerDrawer(open: true, title: "Tests FAILED", lines: rn_split_lines(cmd_last_stderr()), scroll: 0)
    return RunnerDrawer(open: true, title: "Tests PASSED", lines: rn_split_lines(out), scroll: 0)

task rn_spaces(n: NUMBER) -> TEXT:
    mut out: TEXT = ""
    mut rem: NUMBER = n
    while rem > 0:
        out = f"{out} "
        rem -= 1
    return out

# Renders the bottom runner drawer (1 header row + 5 output rows).
pub task render_runner_drawer(rd: RunnerDrawer, max_cols: NUMBER) -> TEXT:
    if not rd.open:
        return ""
    mut hdr: TEXT = f" {rd.title} (Esc close) "
    if rn_len(hdr) > max_cols:
        hdr = rn_slice(hdr, 0, max_cols)
    imm hsp = rn_spaces(max_cols - rn_len(hdr))
    mut out: TEXT = f"\x1b[7m{hdr}{hsp}\x1b[0m\x1b[K\r\n"
    imm ls = rd.lines
    imm total = count of ls
    mut i: NUMBER = 0
    while i < 5:
        imm idx = rd.scroll + i
        mut body: TEXT = if idx < total then rn_text_at(ls, idx) else ""
        if rn_len(body) > max_cols:
            body = rn_slice(body, 0, max_cols)
        imm sp = rn_spaces(max_cols - rn_len(body))
        out = f"{out}\x1b[48;5;235m{body}{sp}\x1b[0m\x1b[K\r\n"
        i += 1
    return out
