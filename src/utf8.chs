# src/utf8.chs — Lightweight UTF-8 byte-length decoder and display-width helpers.
# Standalone module (zero imports, zero regex/Unicode table bloat).

# Returns byte length of `s`.
task u8_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

# Returns true if byte `b` is a UTF-8 continuation byte (0x80..=0xBF).
pub task utf8_is_cont(b: NUMBER) -> FLAG:
    return b >= 128 and b <= 191

# Decodes expected UTF-8 sequence byte width (1..=4) from a leading byte.
# Falls back to 1 for invalid or continuation lead bytes.
pub task utf8_lead_width(b0: NUMBER) -> NUMBER:
    if b0 >= 0 and b0 <= 127:
        return 1
    if b0 >= 194 and b0 <= 223:
        return 2
    if b0 >= 224 and b0 <= 239:
        return 3
    if b0 >= 240 and b0 <= 244:
        return 4
    return 1

# Returns the byte width of the UTF-8 character starting at `byte_idx` inside `s`.
# Safely clamps to remaining bytes and falls back to 1 on truncated/invalid sequences.
pub task utf8_char_width_at(s: TEXT, byte_idx: NUMBER) -> NUMBER:
    imm n = u8_len(s)
    if byte_idx < 0 or byte_idx >= n:
        return 0
    imm b0 = byte_at(s, byte_idx)
    imm w = utf8_lead_width(b0)
    if byte_idx + w > n:
        return 1
    if w >= 2 and not utf8_is_cont(byte_at(s, byte_idx + 1)):
        return 1
    if w >= 3 and not utf8_is_cont(byte_at(s, byte_idx + 2)):
        return 1
    if w >= 4 and not utf8_is_cont(byte_at(s, byte_idx + 3)):
        return 1
    return w

# Advances `byte_idx` forward by one UTF-8 character boundary.
pub task utf8_next_col(s: TEXT, byte_idx: NUMBER) -> NUMBER:
    imm n = u8_len(s)
    if byte_idx >= n:
        return n
    mut idx: NUMBER = byte_idx
    if idx < 0:
        idx = 0
    imm step = utf8_char_width_at(s, idx)
    if step <= 0:
        return n
    imm next = idx + step
    if next > n:
        return n
    return next

# Moves `byte_idx` backward by one UTF-8 character boundary.
pub task utf8_prev_col(s: TEXT, byte_idx: NUMBER) -> NUMBER:
    if byte_idx <= 0:
        return 0
    imm n = u8_len(s)
    mut idx: NUMBER = byte_idx - 1
    if idx >= n:
        idx = n - 1
    mut back: NUMBER = 0
    while idx > 0 and back < 3 and utf8_is_cont(byte_at(s, idx)):
        idx -= 1
        back += 1
    return idx

# Counts visual character columns from byte 0 up to `byte_idx` (treats each codepoint as 1 cell).
pub task utf8_display_col(s: TEXT, byte_idx: NUMBER) -> NUMBER:
    imm n = u8_len(s)
    mut lim: NUMBER = byte_idx
    if lim > n:
        lim = n
    if lim <= 0:
        return 0
    mut i: NUMBER = 0
    mut cols: NUMBER = 0
    while i < lim:
        imm w = utf8_char_width_at(s, i)
        if w <= 0:
            break
        i += w
        cols += 1
    return cols
