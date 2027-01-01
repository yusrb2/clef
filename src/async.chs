# src/async.chs — Non-blocking async subprocess wrapper for `chant check` and background jobs.
# Pairs with the POSIX pipe/fork helpers in `src/term_posix.c`.

extern "C" task clef_async_start_check(path_ptr: PTR) -> INT
extern "C" task clef_async_poll() -> INT
extern "C" task clef_async_close()

# Tracks an optional in-flight background check job.
pub record AsyncState:
    running: FLAG
    target_path: TEXT

# Returns an idle AsyncState.
pub task async_idle() -> AsyncState:
    return AsyncState(running: false, target_path: "")

# Starts a non-blocking `chant check <path>` subprocess.
#[must_close]
pub task async_start_check(path: TEXT) -> AsyncState:
    if path == "":
        return async_idle()
    imm rc: INT = clef_async_start_check(c_str(path))
    imm zero: INT = 0
    if rc != zero:
        return async_idle()
    return AsyncState(running: true, target_path: path)

# Polls active job: returns 0 (running), 1 (finished), or -1 (idle).
pub task async_poll(st: AsyncState) -> NUMBER:
    if not st.running:
        return -1
    imm rc: INT = clef_async_poll()
    imm one: INT = 1
    if rc == one:
        return 1
    imm zero: INT = 0
    if rc == zero:
        return 0
    return -1

# Deterministically closes pipe fd and reaps child process.
pub task async_close(st: AsyncState):
    if st.running:
        clef_async_close()
