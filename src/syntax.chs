# src/syntax.chs — Lightweight linear-time syntax highlighter for Chant (.chs) files.
# Zero regex, zero imports, single-pass scan over the full line with viewport window clipping.

# Token category produced by the .chs line scanner.
pub enum TokenKind:
    Plain
    Keyword
    Type
    String
    Comment
    Number

# Returns true if `path` refers to a Chant source file (.chs).
pub task is_chs_file(path: TEXT) -> FLAG:
    return path ends with ".chs"

# Returns the byte length of a TEXT string.
task syn_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Safely returns substring s[start..end] with clamped bounds.
task syn_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = syn_len(s)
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

# Fast ASCII byte classifiers (O(1), zero allocation, zero strlen inside loops).
task is_digit_byte(b: NUMBER) -> FLAG:
    return b > 47.5 and b < 57.5

task is_ident_start_byte(b: NUMBER) -> FLAG:
    if b > 64.5 and b < 90.5:
        return true
    if b > 96.5 and b < 122.5:
        return true
    return b > 94.5 and b < 95.5

task is_ident_cont_byte(b: NUMBER) -> FLAG:
    return is_ident_start_byte(b) or is_digit_byte(b)

# Returns true if single-byte string `ch` is an ASCII digit.
task is_digit(ch: TEXT) -> FLAG:
    if syn_len(ch) < 0.5:
        return false
    return is_digit_byte(byte_at(ch, 0))

# Returns true if single-byte string `ch` can start an identifier.
task is_ident_start(ch: TEXT) -> FLAG:
    if syn_len(ch) < 0.5:
        return false
    return is_ident_start_byte(byte_at(ch, 0))

# Returns true if single-byte string `ch` can continue an identifier.
task is_ident_cont(ch: TEXT) -> FLAG:
    return is_ident_start(ch) or is_digit(ch)

# Returns true if `word` is a Chant keyword.
pub task is_keyword(word: TEXT) -> FLAG:
    match word:
        "imm" -> return true
        "mut" -> return true
        "const" -> return true
        "task" -> return true
        "pub" -> return true
        "priv" -> return true
        "record" -> return true
        "enum" -> return true
        "impl" -> return true
        "extern" -> return true
        "import" -> return true
        "as" -> return true
        "return" -> return true
        "defer" -> return true
        "if" -> return true
        "else" -> return true
        "then" -> return true
        "match" -> return true
        "for" -> return true
        "while" -> return true
        "in" -> return true
        "break" -> return true
        "continue" -> return true
        "skip" -> return true
        "stop" -> return true
        "and" -> return true
        "or" -> return true
        "not" -> return true
        "true" -> return true
        "false" -> return true
        "test" -> return true
        "assert" -> return true
        "assert_eq" -> return true
        "show" -> return true
        "read" -> return true
        "write" -> return true
        "file" -> return true
        "add" -> return true
        "to" -> return true
        "from" -> return true
        "count" -> return true
        "of" -> return true
        _ -> return false

# Returns true if `word` is a built-in Chant type name.
pub task is_type_name(word: TEXT) -> FLAG:
    match word:
        "INT" -> return true
        "BYTE" -> return true
        "NUMBER" -> return true
        "TEXT" -> return true
        "FLAG" -> return true
        "PTR" -> return true
        "LIST" -> return true
        "MAP" -> return true
        "SLICE" -> return true
        "Self" -> return true
        "Result" -> return true
        "Option" -> return true
        _ -> return false

# Returns the ANSI color escape prefix for a TokenKind.
task color_for(kind: TokenKind) -> TEXT:
    match kind:
        TokenKind.Keyword -> return "\x1b[35m"
        TokenKind.Type -> return "\x1b[36m"
        TokenKind.String -> return "\x1b[32m"
        TokenKind.Comment -> return "\x1b[90m"
        TokenKind.Number -> return "\x1b[33m"
        TokenKind.Plain -> return ""

# Returns a short label for a TokenKind (used in unit tests).
pub task kind_label(kind: TokenKind) -> TEXT:
    match kind:
        TokenKind.Keyword -> return "keyword"
        TokenKind.Type -> return "type"
        TokenKind.String -> return "string"
        TokenKind.Comment -> return "comment"
        TokenKind.Number -> return "number"
        TokenKind.Plain -> return "plain"

# Classifies an identifier token.
task classify_ident(word: TEXT) -> TokenKind:
    if is_keyword(word):
        return TokenKind.Keyword
    if is_type_name(word):
        return TokenKind.Type
    return TokenKind.Plain

# Clips token span [t_start, t_end) against viewport [col_start, col_end) and appends colored text.
task emit_clipped(line: TEXT, t_start: NUMBER, t_end: NUMBER, kind: TokenKind, col_start: NUMBER, col_end: NUMBER) -> TEXT:
    mut lo: NUMBER = t_start
    mut hi: NUMBER = t_end
    if lo < col_start:
        lo = col_start
    if hi > col_end:
        hi = col_end
    if hi <= lo:
        return ""
    imm seg = syn_slice(line, lo, hi)
    imm clr = color_for(kind)
    if clr == "":
        return seg
    return f"{clr}{seg}\x1b[0m"

# Finds the end index (exclusive) of a double-quoted string starting at `quote_idx`.
task scan_string_end(line: TEXT, n: NUMBER, quote_idx: NUMBER) -> NUMBER:
    mut i: NUMBER = quote_idx + 1
    while i < n:
        imm ch = syn_slice(line, i, i + 1)
        if ch == "\\" and i + 1 < n:
            i += 2
            continue
        if ch == "\"":
            return i + 1
        i += 1
    return n

# Finds the end index (exclusive) of a numeric literal starting at `start`.
task scan_number_end(line: TEXT, n: NUMBER, start: NUMBER) -> NUMBER:
    mut i: NUMBER = start
    while i < n:
        imm ch = syn_slice(line, i, i + 1)
        if not is_digit(ch) and ch != ".":
            return i
        i += 1
    return n

# Finds the end index (exclusive) of an identifier starting at `start`.
task scan_ident_end(line: TEXT, n: NUMBER, start: NUMBER) -> NUMBER:
    mut i: NUMBER = start + 1
    while i < n:
        imm ch = syn_slice(line, i, i + 1)
        if not is_ident_cont(ch):
            return i
        i += 1
    return n

# Renders `line` with ANSI syntax colors, clipped strictly to viewport [col_start, col_end).
pub task highlight_line_window(line: TEXT, col_start: NUMBER, col_end: NUMBER) -> TEXT:
    imm n = syn_len(line)
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n and i < col_end:
        imm ch = syn_slice(line, i, i + 1)
        imm next_ch = syn_slice(line, i + 1, i + 2)
        if ch == "#":
            imm seg = emit_clipped(line, i, n, TokenKind.Comment, col_start, col_end)
            out = f"{out}{seg}"
            return out
        if ch == "\"" or ((ch == "f" or ch == "r") and next_ch == "\""):
            imm q_idx = if ch == "\"" then i else i + 1
            imm t_end = scan_string_end(line, n, q_idx)
            imm seg = emit_clipped(line, i, t_end, TokenKind.String, col_start, col_end)
            out = f"{out}{seg}"
            i = t_end
            continue
        if is_digit(ch):
            imm t_end = scan_number_end(line, n, i)
            imm seg = emit_clipped(line, i, t_end, TokenKind.Number, col_start, col_end)
            out = f"{out}{seg}"
            i = t_end
            continue
        if is_ident_start(ch):
            imm t_end = scan_ident_end(line, n, i)
            imm word = syn_slice(line, i, t_end)
            imm seg = emit_clipped(line, i, t_end, classify_ident(word), col_start, col_end)
            out = f"{out}{seg}"
            i = t_end
            continue
        imm seg = emit_clipped(line, i, i + 1, TokenKind.Plain, col_start, col_end)
        out = f"{out}{seg}"
        i += 1
    return out

# Returns non-whitespace token kind labels found in `line` (for unit testing).
pub task tokenize_kinds(line: TEXT) -> LIST<TEXT>:
    imm n = syn_len(line)
    mut out: LIST<TEXT> = []
    mut i: NUMBER = 0
    while i < n:
        imm ch = syn_slice(line, i, i + 1)
        imm next_ch = syn_slice(line, i + 1, i + 2)
        if ch == "#":
            add kind_label(TokenKind.Comment) to out
            return out
        if ch == "\"" or ((ch == "f" or ch == "r") and next_ch == "\""):
            imm q_idx = if ch == "\"" then i else i + 1
            imm t_end = scan_string_end(line, n, q_idx)
            add kind_label(TokenKind.String) to out
            i = t_end
            continue
        if is_digit(ch):
            imm t_end = scan_number_end(line, n, i)
            add kind_label(TokenKind.Number) to out
            i = t_end
            continue
        if is_ident_start(ch):
            imm t_end = scan_ident_end(line, n, i)
            imm word = syn_slice(line, i, t_end)
            add kind_label(classify_ident(word)) to out
            i = t_end
            continue
        i += 1
    return out
