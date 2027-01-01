# src/session.chs — Flat workspace session persistence (~/.local/state/clef/session) with atomic save.
# Standalone module (zero imports), zero JSON/regex dependencies.

# Parsed workspace session data matching the current working directory.
pub record SessionData:
    found: FLAG
    active: NUMBER
    paths: LIST<TEXT>
    rows: LIST<NUMBER>
    cols: LIST<NUMBER>
    row_offs: LIST<NUMBER>

# Compares two integer-valued NUMBERs without triggering [W014] float equality warnings.
task ses_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

# Returns byte length of `s`.
task ses_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns s[start..end].
task ses_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = ses_len(s)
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

task ses_num_at(xs: LIST<NUMBER>, target: NUMBER) -> NUMBER:
    mut idx: NUMBER = 0
    for item in xs:
        if ses_eq(idx, target):
            return item
        idx += 1
    return 0

task ses_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if ses_eq(idx, target):
            return item
        idx += 1
    return ""

# Returns the state directory path (~/.local/state/clef).
pub task session_dir() -> TEXT:
    env "HOME" or "" = home
    if home == "":
        return "/tmp/clef_state"
    return f"{home}/.local/state/clef"

# Returns the default session file path (~/.local/state/clef/session).
pub task session_path() -> TEXT:
    return f"{session_dir()}/session"

# Returns the current working directory via shell-free `pwd`.
pub task session_cwd() -> TEXT:
    capture exec ["pwd"] = out or:
        return ""
    return trim out

# Serializes open tabs and cursor positions into a flat line-based format.
pub task session_format(
    cwd: TEXT,
    active: NUMBER,
    paths: LIST<TEXT>,
    rows: LIST<NUMBER>,
    cols: LIST<NUMBER>,
    row_offs: LIST<NUMBER>,
) -> TEXT:
    mut out: TEXT = f"cwd={cwd}\nactive={active}\n"
    imm n = count of paths
    mut i: NUMBER = 0
    while i < n:
        imm p = ses_text_at(paths, i)
        if p != "":
            imm r = ses_num_at(rows, i)
            imm c = ses_num_at(cols, i)
            imm ro = ses_num_at(row_offs, i)
            out = f"{out}tab={p}\t{r}\t{c}\t{ro}\n"
        i += 1
    return out

# Atomically writes session data to `<path>.tmp` and renames it into place.
pub task session_write_file(path: TEXT, dir: TEXT, payload: TEXT) -> FLAG:
    if dir != "":
        imm _mk = fs_mkdir_all(dir)
    imm tmp: TEXT = f"{path}.tmp"
    write payload to tmp or:
        return false
    imm ok = fs_rename(tmp, path)
    return ok.is_ok()

# Splits `raw` on '\n' into a LIST<TEXT>.
task split_nl(raw: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    imm n = ses_len(raw)
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        if ses_slice(raw, i, i + 1) == "\n":
            add ses_slice(raw, start, i) to out
            start = i + 1
        i += 1
    return out

# Parses a flat session string, returning `found: true` only when `cwd` matches `expected_cwd`.
pub task session_parse(raw: TEXT, expected_cwd: TEXT) -> SessionData:
    mut paths: LIST<TEXT> = []
    mut rows: LIST<NUMBER> = []
    mut cols: LIST<NUMBER> = []
    mut row_offs: LIST<NUMBER> = []
    mut file_cwd: TEXT = ""
    mut active: NUMBER = 0
    imm lines = split_nl(raw)
    for line in lines:
        if line starts with "cwd=":
            file_cwd = ses_slice(line, 4, ses_len(line))
        if line starts with "active=":
            active = parse_num_safe(ses_slice(line, 7, ses_len(line)))
        if line starts with "tab=":
            imm entry = ses_slice(line, 4, ses_len(line))
            paths = push_tab_path(paths, entry)
            rows = push_tab_num(rows, entry, 1)
            cols = push_tab_num(cols, entry, 2)
            row_offs = push_tab_num(row_offs, entry, 3)
    imm matched = file_cwd == expected_cwd and not (paths is empty)
    return SessionData(found: matched, active: active, paths: paths, rows: rows, cols: cols, row_offs: row_offs)

task push_tab_path(xs: LIST<TEXT>, entry: TEXT) -> LIST<TEXT>:
    imm tp = tab_field(entry, 0)
    if tp == "":
        return xs
    mut out: LIST<TEXT> = []
    for item in xs:
        add item to out
    add tp to out
    return out

task push_tab_num(xs: LIST<NUMBER>, entry: TEXT, field_idx: NUMBER) -> LIST<NUMBER>:
    if tab_field(entry, 0) == "":
        return xs
    mut out: LIST<NUMBER> = []
    for item in xs:
        add item to out
    add parse_num_safe(tab_field(entry, field_idx)) to out
    return out

# Safe string-to-number parser (returns 0 on invalid input).
task parse_num_safe(s: TEXT) -> NUMBER:
    to number s = v or:
        return 0
    return v

# Returns the 0-based tab-separated field from `line`.
task tab_field(line: TEXT, target: NUMBER) -> TEXT:
    imm n = ses_len(line)
    mut field_idx: NUMBER = 0
    mut start: NUMBER = 0
    mut i: NUMBER = 0
    while i < n:
        imm ch = ses_slice(line, i, i + 1)
        if ch == "\t" and ses_eq(field_idx, target):
            return ses_slice(line, start, i)
        if ch == "\t":
            field_idx += 1
            start = i + 1
        i += 1
    if ses_eq(field_idx, target):
        return ses_slice(line, start, n)
    return ""

# Loads the persisted session for `expected_cwd` from disk.
pub task session_load_file(path: TEXT, expected_cwd: TEXT) -> SessionData:
    imm empty_p: LIST<TEXT> = []
    imm empty_r: LIST<NUMBER> = []
    imm empty_c: LIST<NUMBER> = []
    imm empty_ro: LIST<NUMBER> = []
    if path == "" or path does not exist:
        return SessionData(found: false, active: 0, paths: empty_p, rows: empty_r, cols: empty_c, row_offs: empty_ro)
    mut raw: TEXT = ""
    for line in file path or stop "Failed to read session file":
        raw = f"{raw}{line}\n"
    return session_parse(raw, expected_cwd)
