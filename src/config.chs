# src/config.chs — Flat key=value configuration loader (~/.config/clef/config).
# Standalone module (zero imports, zero JSON/TOML dependencies).

# Parsed editor configuration defaults.
pub record ClefConfig:
    tab_width: NUMBER
    show_gutter: FLAG
    soft_wrap: FLAG
    color_column: NUMBER
    format_on_save: FLAG
    sidebar_width: NUMBER
    auto_pair: FLAG
    auto_indent: FLAG

# Default configuration values.
pub task config_default() -> ClefConfig:
    return ClefConfig(tab_width: 4, show_gutter: true, soft_wrap: false, color_column: 80, format_on_save: false, sidebar_width: 22, auto_pair: true, auto_indent: true)

task cfg_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task cfg_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = cfg_len(s)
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

task cfg_parse_num(s: TEXT, fallback: NUMBER) -> NUMBER:
    to number s = v or:
        return fallback
    return v

task cfg_parse_bool(s: TEXT, fallback: FLAG) -> FLAG:
    imm low = s |> lower
    if low == "true" or low == "1" or low == "yes" or low == "on":
        return true
    if low == "false" or low == "0" or low == "no" or low == "off":
        return false
    return fallback

# Applies a single `key=value` line to `cfg`.
pub task config_apply_line(cfg: ClefConfig, raw_line: TEXT) -> ClefConfig:
    imm line = trim raw_line
    if line == "" or line starts with "#":
        return cfg
    if line starts with "tab_width=":
        imm val = cfg_parse_num(trim cfg_slice(line, 10, cfg_len(line)), cfg.tab_width)
        return ClefConfig(tab_width: val, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "line_numbers=":
        imm val = cfg_parse_bool(trim cfg_slice(line, 13, cfg_len(line)), cfg.show_gutter)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: val, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "soft_wrap=":
        imm val = cfg_parse_bool(trim cfg_slice(line, 10, cfg_len(line)), cfg.soft_wrap)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: val, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "color_column=":
        imm val = cfg_parse_num(trim cfg_slice(line, 13, cfg_len(line)), cfg.color_column)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: val, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "format_on_save=":
        imm val = cfg_parse_bool(trim cfg_slice(line, 15, cfg_len(line)), cfg.format_on_save)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: val, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "sidebar_width=":
        mut val = cfg_parse_num(trim cfg_slice(line, 14, cfg_len(line)), cfg.sidebar_width)
        if val < 12:
            val = 12
        if val > 40:
            val = 40
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: val, auto_pair: cfg.auto_pair, auto_indent: cfg.auto_indent)
    if line starts with "auto_pair=":
        imm val = cfg_parse_bool(trim cfg_slice(line, 10, cfg_len(line)), cfg.auto_pair)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: val, auto_indent: cfg.auto_indent)
    if line starts with "auto_indent=":
        imm val = cfg_parse_bool(trim cfg_slice(line, 12, cfg_len(line)), cfg.auto_indent)
        return ClefConfig(tab_width: cfg.tab_width, show_gutter: cfg.show_gutter, soft_wrap: cfg.soft_wrap, color_column: cfg.color_column, format_on_save: cfg.format_on_save, sidebar_width: cfg.sidebar_width, auto_pair: cfg.auto_pair, auto_indent: val)
    return cfg

# Loads `~/.config/clef/config` if present, otherwise returns defaults.
pub task config_load() -> ClefConfig:
    mut cfg = config_default()
    env "HOME" or "" = home
    if home == "":
        return cfg
    imm path: TEXT = f"{home}/.config/clef/config"
    if path does not exist:
        return cfg
    for line in file path or stop "Failed to read config":
        cfg = config_apply_line(cfg, line)
    return cfg
