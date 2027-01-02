# src/chs_index.chs — Native flat SoA symbol indexer and jump-back stack for Chant (.chs) files.
# Zero regex, zero imports, zero external LSP dependencies.

# Flat SoA symbol index storing definitions across workspace files.
pub record SymbolIndex:
    names: LIST<TEXT>
    kinds: LIST<TEXT>
    files: LIST<TEXT>
    lines: LIST<NUMBER>
    sigs: LIST<TEXT>

# Single resolved symbol match.
pub record SymbolHit:
    found: FLAG
    name: TEXT
    kind: TEXT
    file: TEXT
    line: NUMBER
    sig: TEXT

# Flat SoA jump-back location stack for Alt+, navigation.
pub record JumpStack:
    files: LIST<TEXT>
    rows: LIST<NUMBER>
    cols: LIST<NUMBER>

pub record JumpLoc:
    found: FLAG
    file: TEXT
    row: NUMBER
    col: NUMBER

task ix_eq(a: NUMBER, b: NUMBER) -> FLAG:
    return (a - b) < 0.0001 and (b - a) < 0.0001

task ix_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task ix_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = ix_len(s)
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

task ix_text_at(xs: LIST<TEXT>, target: NUMBER) -> TEXT:
    mut idx: NUMBER = 0
    for item in xs:
        if ix_eq(idx, target):
            return item
        idx += 1
    return ""

task ix_num_at(xs: LIST<NUMBER>, target: NUMBER) -> NUMBER:
    mut idx: NUMBER = 0
    for item in xs:
        if ix_eq(idx, target):
            return item
        idx += 1
    return 0

task ix_push_text(xs: LIST<TEXT>, val: TEXT) -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    for item in xs:
        add item to out
    add val to out
    return out

task ix_push_num(xs: LIST<NUMBER>, val: NUMBER) -> LIST<NUMBER>:
    mut out: LIST<NUMBER> = []
    for item in xs:
        add item to out
    add val to out
    return out

task ix_pop_text(xs: LIST<TEXT>) -> LIST<TEXT>:
    imm n = count of xs
    mut out: LIST<TEXT> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx < n - 1:
            add item to out
        idx += 1
    return out

task ix_pop_num(xs: LIST<NUMBER>) -> LIST<NUMBER>:
    imm n = count of xs
    mut out: LIST<NUMBER> = []
    mut idx: NUMBER = 0
    for item in xs:
        if idx < n - 1:
            add item to out
        idx += 1
    return out

# Creates an empty SymbolIndex.
pub task idx_empty() -> SymbolIndex:
    imm ns: LIST<TEXT> = []
    imm ks: LIST<TEXT> = []
    imm fs: LIST<TEXT> = []
    imm ls: LIST<NUMBER> = []
    imm ss: LIST<TEXT> = []
    return SymbolIndex(names: ns, kinds: ks, files: fs, lines: ls, sigs: ss)

pub task idx_count(idx: SymbolIndex) -> NUMBER:
    imm ns = idx.names
    return count of ns

# Extracts leading identifier name up to first delimiter (`:`, `(`, ` `, `<`, `=`).
task extract_sym_name(s: TEXT) -> TEXT:
    imm n = ix_len(s)
    mut i: NUMBER = 0
    while i < n:
        imm ch = ix_slice(s, i, i + 1)
        if ch == ":" or ch == "(" or ch == " " or ch == "<" or ch == "=" or ch == "\t":
            return ix_slice(s, 0, i)
        i += 1
    return s

# Appends one symbol entry to `idx`.
task idx_add(idx: SymbolIndex, name: TEXT, kind: TEXT, file: TEXT, line: NUMBER, sig: TEXT) -> SymbolIndex:
    if name == "":
        return idx
    return SymbolIndex(
        names: ix_push_text(idx.names, name),
        kinds: ix_push_text(idx.kinds, kind),
        files: ix_push_text(idx.files, file),
        lines: ix_push_num(idx.lines, line),
        sigs: ix_push_text(idx.sigs, sig),
    )

# Scans one line of a .chs file and adds matching top-level symbol definitions.
task idx_scan_line(idx: SymbolIndex, path: TEXT, line_no: NUMBER, raw_line: TEXT) -> SymbolIndex:
    mut line = trim raw_line
    if line == "" or line starts with "#":
        return idx
    if line starts with "pub ":
        line = ix_slice(line, 4, ix_len(line))
    if line starts with "extern \"C\" ":
        line = ix_slice(line, 11, ix_len(line))
    if line starts with "task ":
        imm rest = ix_slice(line, 5, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Func", path, line_no, line)
    if line starts with "func ":
        imm rest = ix_slice(line, 5, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Func", path, line_no, line)
    if line starts with "record ":
        imm rest = ix_slice(line, 7, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Record", path, line_no, line)
    if line starts with "enum ":
        imm rest = ix_slice(line, 5, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Enum", path, line_no, line)
    if line starts with "contract ":
        imm rest = ix_slice(line, 9, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Contract", path, line_no, line)
    if line starts with "impl ":
        imm rest = ix_slice(line, 5, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Impl", path, line_no, line)
    if line starts with "const ":
        imm rest = ix_slice(line, 6, ix_len(line))
        return idx_add(idx, extract_sym_name(rest), "Const", path, line_no, line)
    return idx

# Indexes all symbol definitions in `content` for `path` (O(N) using byte_at).
pub task idx_index_text(idx: SymbolIndex, path: TEXT, content: TEXT) -> SymbolIndex:
    mut cur = idx
    imm n = ix_len(content)
    imm sl = content[0..]
    mut start: NUMBER = 0
    mut line_no: NUMBER = 1
    mut i: NUMBER = 0
    while i < n:
        imm b = byte_at(sl, i)
        imm is_nl = b > 9.5 and b < 10.5
        if is_nl and i > start:
            cur = idx_scan_line(cur, path, line_no, f"{sl[start..i]}")
        if is_nl:
            start = i + 1
            line_no += 1
        i += 1
    if start < n:
        cur = idx_scan_line(cur, path, line_no, f"{sl[start..n]}")
    return cur

# Drops all existing entries belonging to `path` and re-indexes `content`.
pub task idx_reindex_file(idx: SymbolIndex, path: TEXT, content: TEXT) -> SymbolIndex:
    imm ns = idx.names
    imm total = count of ns
    mut out = idx_empty()
    mut i: NUMBER = 0
    while i < total:
        imm fp = ix_text_at(idx.files, i)
        if fp != path:
            out = idx_add(out, ix_text_at(idx.names, i), ix_text_at(idx.kinds, i), fp, ix_num_at(idx.lines, i), ix_text_at(idx.sigs, i))
        i += 1
    return idx_index_text(out, path, content)

# Finds the first symbol matching `target_name`.
pub task idx_lookup(idx: SymbolIndex, target_name: TEXT) -> SymbolHit:
    if target_name == "":
        return SymbolHit(found: false, name: "", kind: "", file: "", line: 1, sig: "")
    imm ns = idx.names
    imm total = count of ns
    mut i: NUMBER = 0
    while i < total:
        imm nm = ix_text_at(ns, i)
        if nm == target_name:
            return SymbolHit(
                found: true,
                name: nm,
                kind: ix_text_at(idx.kinds, i),
                file: ix_text_at(idx.files, i),
                line: ix_num_at(idx.lines, i),
                sig: ix_text_at(idx.sigs, i),
            )
        i += 1
    return SymbolHit(found: false, name: "", kind: "", file: "", line: 1, sig: "")

# Returns formatted outline lines (`Kind name (Ln X)`) for a single file.
pub task idx_outline_labels(idx: SymbolIndex, path: TEXT) -> LIST<TEXT>:
    imm ns = idx.names
    imm total = count of ns
    mut out: LIST<TEXT> = []
    mut i: NUMBER = 0
    while i < total:
        if ix_text_at(idx.files, i) == path:
            imm k = ix_text_at(idx.kinds, i)
            imm nm = ix_text_at(idx.names, i)
            imm ln = ix_num_at(idx.lines, i)
            add f"{k} {nm} (Ln {ln})" to out
        i += 1
    return out

# Returns 1-based line numbers matching `idx_outline_labels`.
pub task idx_outline_lines(idx: SymbolIndex, path: TEXT) -> LIST<NUMBER>:
    imm ns = idx.names
    imm total = count of ns
    mut out: LIST<NUMBER> = []
    mut i: NUMBER = 0
    while i < total:
        if ix_text_at(idx.files, i) == path:
            add ix_num_at(idx.lines, i) to out
        i += 1
    return out

# Returns the name of the closest symbol defined at or before `row_1based` in `path`.
pub task idx_enclosing_symbol(idx: SymbolIndex, path: TEXT, row_1based: NUMBER) -> TEXT:
    imm ns = idx.names
    imm fs = idx.files
    imm ls = idx.lines
    imm total = count of ns
    mut best_line: NUMBER = 0
    mut best_name: TEXT = ""
    mut i: NUMBER = 0
    while i < total:
        imm ln = ix_num_at(ls, i)
        if ix_text_at(fs, i) == path and ln <= row_1based and ln >= best_line:
            best_line = ln
            best_name = ix_text_at(ns, i)
        i += 1
    return best_name

# JumpStack helpers for Alt+, Jump Back navigation.
pub task jump_empty() -> JumpStack:
    imm fs: LIST<TEXT> = []
    imm rs: LIST<NUMBER> = []
    imm cs: LIST<NUMBER> = []
    return JumpStack(files: fs, rows: rs, cols: cs)

pub task jump_push(js: JumpStack, file: TEXT, row: NUMBER, col: NUMBER) -> JumpStack:
    return JumpStack(
        files: ix_push_text(js.files, file),
        rows: ix_push_num(js.rows, row),
        cols: ix_push_num(js.cols, col),
    )

pub task jump_has(js: JumpStack) -> FLAG:
    imm fs = js.files
    return (count of fs) > 0

pub task jump_peek(js: JumpStack) -> JumpLoc:
    imm fs = js.files
    imm n = count of fs
    if n <= 0:
        return JumpLoc(found: false, file: "", row: 0, col: 0)
    imm last = n - 1
    return JumpLoc(
        found: true,
        file: ix_text_at(fs, last),
        row: ix_num_at(js.rows, last),
        col: ix_num_at(js.cols, last),
    )

pub task jump_pop(js: JumpStack) -> JumpStack:
    if not jump_has(js):
        return js
    return JumpStack(
        files: ix_pop_text(js.files),
        rows: ix_pop_num(js.rows),
        cols: ix_pop_num(js.cols),
    )
