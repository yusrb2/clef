# src/split.chs — Horizontal and vertical 2-pane split view geometry.
# Standalone module (zero imports).

# Split layout mode for the editor work area.
pub enum SplitMode:
    Single
    Vertical
    Horizontal

# Rectangular screen region (1-based terminal origin, width & height in cells).
pub record ViewRect:
    x: NUMBER
    y: NUMBER
    w: NUMBER
    h: NUMBER

# Computes the viewport rect for pane `idx` (0 or 1) inside (total_x, total_y, total_w, total_h).
pub task split_pane_rect(mode: SplitMode, idx: NUMBER, total_x: NUMBER, total_y: NUMBER, total_w: NUMBER, total_h: NUMBER) -> ViewRect:
    match mode:
        SplitMode.Single -> return ViewRect(x: total_x, y: total_y, w: total_w, h: total_h)
        SplitMode.Vertical -> return vertical_rect(idx, total_x, total_y, total_w, total_h)
        SplitMode.Horizontal -> return horizontal_rect(idx, total_x, total_y, total_w, total_h)

task vertical_rect(idx: NUMBER, tx: NUMBER, ty: NUMBER, tw: NUMBER, th: NUMBER) -> ViewRect:
    mut left_w: NUMBER = tw / 2
    if left_w < 1:
        left_w = 1
    mut right_w: NUMBER = tw - left_w - 1
    if right_w < 1:
        right_w = 1
    if idx < 0.5:
        return ViewRect(x: tx, y: ty, w: left_w, h: th)
    return ViewRect(x: tx + left_w + 1, y: ty, w: right_w, h: th)

task horizontal_rect(idx: NUMBER, tx: NUMBER, ty: NUMBER, tw: NUMBER, th: NUMBER) -> ViewRect:
    mut top_h: NUMBER = th / 2
    if top_h < 1:
        top_h = 1
    mut bot_h: NUMBER = th - top_h - 1
    if bot_h < 1:
        bot_h = 1
    if idx < 0.5:
        return ViewRect(x: tx, y: ty, w: tw, h: top_h)
    return ViewRect(x: tx, y: ty + top_h + 1, w: tw, h: bot_h)
