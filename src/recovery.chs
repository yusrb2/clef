# src/recovery.chs — Crash recovery / auto-swap backup (~/.local/state/clef/recovery/).
# Standalone module (zero imports), uses atomic `.tmp` + `fs_rename`.

task rv_len(s: TEXT) -> NUMBER:
    imm sl = s[0..]
    return count of sl

task rv_slice(s: TEXT, start: NUMBER, end: NUMBER) -> TEXT:
    imm n = rv_len(s)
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

# Sanitizes a file path into a safe flat filename for the recovery directory.
pub task recovery_key(path: TEXT) -> TEXT:
    imm n = rv_len(path)
    mut out: TEXT = ""
    mut i: NUMBER = 0
    while i < n:
        imm ch = rv_slice(path, i, i + 1)
        if ch == "/" or ch == "\\" or ch == ":" or ch == " ":
            out = f"{out}_"
        else:
            out = f"{out}{ch}"
        i += 1
    if out == "":
        return "untitled.swp"
    return f"{out}.swp"

pub task recovery_dir() -> TEXT:
    env "HOME" or "" = home
    if home == "":
        return "/tmp/clef_recovery"
    return f"{home}/.local/state/clef/recovery"

pub task recovery_path_for(file_path: TEXT) -> TEXT:
    return f"{recovery_dir()}/{recovery_key(file_path)}"

# Atomically saves a dirty buffer snapshot to its swap recovery file.
pub task recovery_save(dir: TEXT, swp_path: TEXT, content: TEXT) -> FLAG:
    if dir != "":
        imm _mk = fs_mkdir_all(dir)
    imm tmp: TEXT = f"{swp_path}.tmp"
    write content to tmp or:
        return false
    imm ok = fs_rename(tmp, swp_path)
    return ok.is_ok()

# Returns true if a recovery swap file exists for `swp_path`.
pub task recovery_exists(swp_path: TEXT) -> FLAG:
    if swp_path == "":
        return false
    return swp_path exists

# Removes the recovery swap file after a clean Ctrl+S save.
pub task recovery_clear(swp_path: TEXT):
    if swp_path != "" and swp_path exists:
        imm _rm = fs_remove(swp_path)
