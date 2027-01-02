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

# Returns true if `path` uses lightweight syntax highlighting.
pub task has_highlighting(path: TEXT) -> FLAG:
    if path ends with ".chs" or path ends with ".c" or path ends with ".h":
        return true
    if path ends with ".py" or path ends with ".rs" or path ends with ".sh":
        return true
    if path ends with ".js" or path ends with ".ts" or path ends with ".json":
        return true
    return path ends with ".md"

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
        "fn" -> return true
        "func" -> return true
        "function" -> return true
        "def" -> return true
        "let" -> return true
        "var" -> return true
        "static" -> return true
        "struct" -> return true
        "class" -> return true
        "switch" -> return true
        "case" -> return true
        "try" -> return true
        "catch" -> return true
        "async" -> return true
        "await" -> return true
        "export" -> return true
        "sizeof" -> return true
        "null" -> return true
        "None" -> return true
        "self" -> return true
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
        "int" -> return true
        "char" -> return true
        "void" -> return true
        "bool" -> return true
        "float" -> return true
        "double" -> return true
        "str" -> return true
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

# Finds the end index (exclusive) of a double-quoted string starting at `quote_idx` (O(L), byte_at).
task scan_string_end(sl: SLICE, n: NUMBER, quote_idx: NUMBER) -> NUMBER:
    mut i: NUMBER = quote_idx + 1
    while i < n:
        imm b = byte_at(sl, i)
        if b > 91.5 and b < 92.5 and i + 1 < n:
            i += 2
            continue
        if b > 33.5 and b < 34.5:
            return i + 1
        i += 1
    return n

# Finds the end index (exclusive) of a numeric literal starting at `start` (O(L), byte_at).
task scan_number_end(sl: SLICE, n: NUMBER, start: NUMBER) -> NUMBER:
    mut i: NUMBER = start
    while i < n:
        imm b = byte_at(sl, i)
        imm is_dot = b > 45.5 and b < 46.5
        if not is_digit_byte(b) and not is_dot:
            return i
        i += 1
    return n

# Finds the end index (exclusive) of an identifier starting at `start` (O(L), byte_at).
task scan_ident_end(sl: SLICE, n: NUMBER, start: NUMBER) -> NUMBER:
    mut i: NUMBER = start + 1
    while i < n:
        if not is_ident_cont_byte(byte_at(sl, i)):
            return i
        i += 1
    return n

# Renders `line` with ANSI syntax colors, clipped strictly to viewport [col_start, col_end).
# Fast O(visible_len) single-pass byte scanner (zero strlen inside loop).
pub task highlight_line_window(line: TEXT, col_start: NUMBER, col_end: NUMBER) -> TEXT:
    imm n = syn_len(line)
    imm sl = line[0..]
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n and i < col_end:
        imm b = byte_at(sl, i)
        imm nb: NUMBER = if i + 1 < n then byte_at(sl, i + 1) else 0
        imm is_hash = b > 34.5 and b < 35.5
        imm is_slash_cmt = b > 46.5 and b < 47.5 and nb > 46.5 and nb < 47.5
        if is_hash or is_slash_cmt:
            imm seg = emit_clipped(line, i, n, TokenKind.Comment, col_start, col_end)
            out = f"{out}{seg}"
            return out
        imm is_quote = b > 33.5 and b < 34.5
        imm is_fr = ((b > 101.5 and b < 102.5) or (b > 113.5 and b < 114.5)) and (nb > 33.5 and nb < 34.5)
        if is_quote or is_fr:
            imm q_idx = if is_quote then i else i + 1
            imm t_end = scan_string_end(sl, n, q_idx)
            imm seg = emit_clipped(line, i, t_end, TokenKind.String, col_start, col_end)
            out = f"{out}{seg}"
            i = t_end
            continue
        if is_digit_byte(b):
            imm t_end = scan_number_end(sl, n, i)
            imm seg = emit_clipped(line, i, t_end, TokenKind.Number, col_start, col_end)
            out = f"{out}{seg}"
            i = t_end
            continue
        if is_ident_start_byte(b):
            imm t_end = scan_ident_end(sl, n, i)
            imm word: TEXT = f"{sl[i..t_end]}"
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
    imm sl = line[0..]
    mut out: LIST<TEXT> = []
    mut i: NUMBER = 0
    while i < n:
        imm b = byte_at(sl, i)
        imm nb: NUMBER = if i + 1 < n then byte_at(sl, i + 1) else 0
        if b > 34.5 and b < 35.5:
            add kind_label(TokenKind.Comment) to out
            return out
        imm is_quote = b > 33.5 and b < 34.5
        imm is_fr = ((b > 101.5 and b < 102.5) or (b > 113.5 and b < 114.5)) and (nb > 33.5 and nb < 34.5)
        if is_quote or is_fr:
            imm q_idx = if is_quote then i else i + 1
            imm t_end = scan_string_end(sl, n, q_idx)
            add kind_label(TokenKind.String) to out
            i = t_end
            continue
        if is_digit_byte(b):
            imm t_end = scan_number_end(sl, n, i)
            add kind_label(TokenKind.Number) to out
            i = t_end
            continue
        if is_ident_start_byte(b):
            imm t_end = scan_ident_end(sl, n, i)
            imm word: TEXT = f"{sl[i..t_end]}"
            add kind_label(classify_ident(word)) to out
            i = t_end
            continue
        i += 1
    return out
