# src/selection.chs — Multi-line selection range normalization and OSC 52 clipboard encoding.
# Standalone module (zero imports).

# Represents an active or inactive text selection anchored at (anchor_row, anchor_col).
pub record Selection:
    active: FLAG
    anchor_row: NUMBER
    anchor_col: NUMBER
    end_row: NUMBER
    end_col: NUMBER

# Ordered selection endpoints (start <= end).
pub record NormSelection:
    active: FLAG
    start_row: NUMBER
    start_col: NUMBER
    end_row: NUMBER
    end_col: NUMBER

# Returns an inactive Selection.
pub task sel_none() -> Selection:
    return Selection(active: false, anchor_row: 0, anchor_col: 0, end_row: 0, end_col: 0)

# Starts or extends a selection to (`next_row`, `next_col`).
pub task sel_extend(sel: Selection, cur_row: NUMBER, cur_col: NUMBER, next_row: NUMBER, next_col: NUMBER) -> Selection:
    if not sel.active:
        return Selection(active: true, anchor_row: cur_row, anchor_col: cur_col, end_row: next_row, end_col: next_col)
    return Selection(active: true, anchor_row: sel.anchor_row, anchor_col: sel.anchor_col, end_row: next_row, end_col: next_col)

# Returns true if `sel` covers at least one character.
pub task sel_has_range(sel: Selection) -> FLAG:
    if not sel.active:
        return false
    imm same_r = (sel.anchor_row - sel.end_row) < 0.0001 and (sel.end_row - sel.anchor_row) < 0.0001
    imm same_c = (sel.anchor_col - sel.end_col) < 0.0001 and (sel.end_col - sel.anchor_col) < 0.0001
    return not (same_r and same_c)

# Normalizes selection endpoints so (start_row, start_col) <= (end_row, end_col).
pub task sel_normalize(sel: Selection) -> NormSelection:
    if not sel.active:
        return NormSelection(active: false, start_row: 0, start_col: 0, end_row: 0, end_col: 0)
    imm swap_by_row = sel.end_row < sel.anchor_row
    imm same_row = (sel.end_row - sel.anchor_row) < 0.0001 and (sel.anchor_row - sel.end_row) < 0.0001
    imm swap_by_col = same_row and sel.end_col < sel.anchor_col
    if swap_by_row or swap_by_col:
        return NormSelection(
            active: true,
            start_row: sel.end_row,
            start_col: sel.end_col,
            end_row: sel.anchor_row,
            end_col: sel.anchor_col,
        )
    return NormSelection(
        active: true,
        start_row: sel.anchor_row,
        start_col: sel.anchor_col,
        end_row: sel.end_row,
        end_col: sel.end_col,
    )

# Computes column span selected on `file_row` (returns -1 start when line is unselected).
pub task sel_line_start(norm: NormSelection, file_row: NUMBER, line_len: NUMBER) -> NUMBER:
    if not norm.active or file_row < norm.start_row or file_row > norm.end_row:
        return -1
    if (file_row - norm.start_row) < 0.0001 and (norm.start_row - file_row) < 0.0001:
        if norm.start_col > line_len:
            return line_len
        return norm.start_col
    return 0

pub task sel_line_end(norm: NormSelection, file_row: NUMBER, line_len: NUMBER) -> NUMBER:
    if not norm.active or file_row < norm.start_row or file_row > norm.end_row:
        return -1
    if (file_row - norm.end_row) < 0.0001 and (norm.end_row - file_row) < 0.0001:
        if norm.end_col > line_len:
            return line_len
        return norm.end_col
    return line_len

# Minimal OSC 52 escape wrapper for system clipboard integration (base64 payload).
pub task osc52_sequence(b64_payload: TEXT) -> TEXT:
    return f"\x1b]52;c;{b64_payload}\x07"
