# src/complete.chs — Lightweight autocomplete candidates and 4-space .chs code snippets.
# Standalone module (zero imports).

task cp_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task cp_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = cp_len(s)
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

task cp_is_word_char(ch: TEXT) -> FLAG:
    if cp_len(ch) != 1:
        return false
    imm alpha = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"
    imm n = cp_len(alpha)
    mut i: NUMBER = 0
    while i < n:
        if cp_slice(alpha, i, i + 1) == ch:
            return true
        i += 1
    return false

# Extracts the identifier prefix immediately before `col` on `line`.
pub task word_prefix_at(line: TEXT, col: NUMBER) -> TEXT:
    mut end: NUMBER = col
    imm n = cp_len(line)
    if end > n:
        end = n
    mut start: NUMBER = end
    while start > 0 and cp_is_word_char(cp_slice(line, start - 1, start)):
        start -= 1
    return cp_slice(line, start, end)

# Extracts the full identifier token spanning `col` on `line` (used by Go-to-Definition).
pub task word_at_col(line: TEXT, col: NUMBER) -> TEXT:
    imm n = cp_len(line)
    if n <= 0:
        return ""
    mut mid: NUMBER = col
    if mid >= n:
        mid = n - 1
    if mid < 0:
        mid = 0
    if not cp_is_word_char(cp_slice(line, mid, mid + 1)) and mid > 0:
        mid -= 1
    if not cp_is_word_char(cp_slice(line, mid, mid + 1)):
        return ""
    mut lo: NUMBER = mid
    mut hi: NUMBER = mid + 1
    while lo > 0 and cp_is_word_char(cp_slice(line, lo - 1, lo)):
        lo -= 1
    while hi < n and cp_is_word_char(cp_slice(line, hi, hi + 1)):
        hi += 1
    return cp_slice(line, lo, hi)

# Built-in Chant keywords and types offered by autocomplete.
pub task chant_builtins() -> LIST<TEXT>:
    mut out: LIST<TEXT> = []
    add "imm" to out
    add "mut" to out
    add "const" to out
    add "task" to out
    add "record" to out
    add "enum" to out
    add "contract" to out
    add "impl" to out
    add "match" to out
    add "defer" to out
    add "return" to out
    add "for" to out
    add "while" to out
    add "continue" to out
    add "break" to out
    add "import" to out
    add "extern" to out
    add "INT" to out
    add "BYTE" to out
    add "NUMBER" to out
    add "TEXT" to out
    add "FLAG" to out
    add "PTR" to out
    add "LIST" to out
    add "MAP" to out
    add "SLICE" to out
    add "Arena" to out
    return out

# Filters candidates starting with `prefix` (case-insensitive) up to `limit` items.
pub task complete_candidates(prefix: TEXT, sym_names: LIST<TEXT>, limit: NUMBER) -> LIST<TEXT>:
    imm p_low = prefix |> lower
    mut out: LIST<TEXT> = []
    imm builtins = chant_builtins()
    for item in builtins:
        if (count of out) >= limit:
            return out
        imm i_low = item |> lower
        if p_low == "" or i_low starts with p_low:
            add item to out
    for sym in sym_names:
        if (count of out) >= limit:
            return out
        imm s_low = sym |> lower
        if p_low == "" or s_low starts with p_low:
            add sym to out
    return out

# Expands a short Chant snippet trigger on Tab (returns "" when no snippet matches).
pub task expand_snippet(trigger: TEXT, indent: TEXT) -> TEXT:
    match trigger:
        "func" -> return f"task name():\n{indent}    return"
        "task" -> return f"task name():\n{indent}    return"
        "rec" -> return f"record Name:\n{indent}    field: TEXT"
        "impl" -> return f"impl Name:\n{indent}    task method(self):\n{indent}        return"
        "match" -> return f"match value:\n{indent}    _ -> return"
        "for" -> return f"for item in items:\n{indent}    continue"
        _ -> return ""

# Extracts the enclosing function name when cursor is inside `name(|)` for Live Signature Help.
pub task enclosing_call_name(line: TEXT, col: NUMBER) -> TEXT:
    imm n = cp_len(line)
    mut i: NUMBER = col - 1
    if i >= n:
        i = n - 1
    mut depth: NUMBER = 0
    while i >= 0:
        imm ch = cp_slice(line, i, i + 1)
        if ch == "(" and depth <= 0:
            return word_prefix_at(line, i)
        if ch == "(" and depth > 0:
            depth -= 1
        if ch == ")":
            depth += 1
        i -= 1
    return ""
