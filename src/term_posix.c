#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <conio.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <windows.h>

#define CLEF_FRAME_CAP (256u * 1024u)
static char g_frame_buf[CLEF_FRAME_CAP];
static size_t g_frame_len = 0;
static char g_prev_frame[CLEF_FRAME_CAP];
static size_t g_prev_frame_len = 0;
static DWORD g_orig_out_mode = 0;
static DWORD g_orig_in_mode = 0;
static int g_win_raw_active = 0;
static int64_t g_win_last_rows = 0;
static int64_t g_win_last_cols = 0;

void clef_frame_reset(void) { g_frame_len = 0; }

int64_t clef_frame_append_cstr(void *ptr) {
    if (ptr == NULL) return 0;
    const char *s = (const char *)ptr;
    size_t n = strlen(s);
    if (n > CLEF_FRAME_CAP - g_frame_len) n = CLEF_FRAME_CAP - g_frame_len;
    if (n > 0) { memcpy(g_frame_buf + g_frame_len, s, n); g_frame_len += n; }
    return (int64_t)n;
}

int64_t clef_frame_flush(void) {
    if (g_frame_len == g_prev_frame_len && g_frame_len > 0 &&
        memcmp(g_frame_buf, g_prev_frame, g_frame_len) == 0) {
        g_frame_len = 0;
        return 0;
    }
    HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
    DWORD written = 0;
    if (!WriteFile(h, g_frame_buf, (DWORD)g_frame_len, &written, NULL)) {
        g_frame_len = 0;
        g_prev_frame_len = 0;
        return -1;
    }
    if (g_frame_len <= CLEF_FRAME_CAP) {
        memcpy(g_prev_frame, g_frame_buf, g_frame_len);
        g_prev_frame_len = g_frame_len;
    }
    g_frame_len = 0;
    return (int64_t)written;
}

void clef_term_restore(void) {
    if (!g_win_raw_active) return;
    HANDLE hout = GetStdHandle(STD_OUTPUT_HANDLE);
    DWORD written = 0;
    const char *seq = "\x1b[?25h\x1b[?1006l\x1b[?1002l\x1b[?1000l\x1b[?1049l\x1b[0m";
    WriteFile(hout, seq, (DWORD)strlen(seq), &written, NULL);
    SetConsoleMode(hout, g_orig_out_mode);
    SetConsoleMode(GetStdHandle(STD_INPUT_HANDLE), g_orig_in_mode);
    g_win_raw_active = 0;
    g_prev_frame_len = 0;
}

int64_t clef_term_enter_raw(void) {
    HANDLE hout = GetStdHandle(STD_OUTPUT_HANDLE);
    HANDLE hin = GetStdHandle(STD_INPUT_HANDLE);
    if (!GetConsoleMode(hout, &g_orig_out_mode) || !GetConsoleMode(hin, &g_orig_in_mode)) return -1;
    SetConsoleMode(hout, g_orig_out_mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING);
    SetConsoleMode(
        hin,
        (g_orig_in_mode & ~(ENABLE_LINE_INPUT | ENABLE_ECHO_INPUT | ENABLE_PROCESSED_INPUT)) |
            ENABLE_VIRTUAL_TERMINAL_INPUT);
    SetConsoleOutputCP(CP_UTF8);
    g_win_raw_active = 1;
    g_prev_frame_len = 0;
    atexit(clef_term_restore);
    const char *seq = "\x1b[?1049h\x1b[?1000h\x1b[?1002h\x1b[?1006h\x1b[?25l";
    DWORD written = 0;
    WriteFile(hout, seq, (DWORD)strlen(seq), &written, NULL);
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (GetConsoleScreenBufferInfo(hout, &info)) {
        g_win_last_rows = (int64_t)(info.srWindow.Bottom - info.srWindow.Top + 1);
        g_win_last_cols = (int64_t)(info.srWindow.Right - info.srWindow.Left + 1);
    }
    return 0;
}

int64_t clef_term_rows(void) {
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &info)) return 24;
    return (int64_t)(info.srWindow.Bottom - info.srWindow.Top + 1);
}

int64_t clef_term_cols(void) {
    CONSOLE_SCREEN_BUFFER_INFO info;
    if (!GetConsoleScreenBufferInfo(GetStdHandle(STD_OUTPUT_HANDLE), &info)) return 80;
    return (int64_t)(info.srWindow.Right - info.srWindow.Left + 1);
}

int64_t clef_term_poll_resize(void) {
    int64_t r = clef_term_rows();
    int64_t c = clef_term_cols();
    if (r != g_win_last_rows || c != g_win_last_cols) {
        g_win_last_rows = r;
        g_win_last_cols = c;
        g_prev_frame_len = 0;
        return 1;
    }
    return 0;
}

int64_t clef_term_read_byte(void) {
    if (!_kbhit()) { Sleep(10); return -1; }
    return (int64_t)(unsigned char)_getch();
}

int64_t clef_term_write_cstr(void *ptr) {
    clef_frame_reset();
    clef_frame_append_cstr(ptr);
    return clef_frame_flush();
}

void clef_async_close(void) {}
int64_t clef_async_start_check(void *path_ptr) { (void)path_ptr; return -1; }
int64_t clef_async_poll(void) { return -1; }

#else /* POSIX (Linux / macOS / BSD) */

#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE
#endif
#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

/* Per-frame scratch arena (256 KiB static, zero malloc/free per render). */
#define CLEF_FRAME_CAP (256u * 1024u)
static char g_frame_buf[CLEF_FRAME_CAP];
static size_t g_frame_len = 0;
static char g_prev_frame[CLEF_FRAME_CAP];
static size_t g_prev_frame_len = 0;

/* Non-blocking async subprocess state (single active chant check job). */
static int g_async_fd = -1;
static pid_t g_async_pid = -1;
static char g_async_buf[65536];
static size_t g_async_len = 0;

void clef_frame_reset(void) {
    g_frame_len = 0;
}

int64_t clef_frame_append_cstr(void *ptr) {
    if (ptr == NULL) {
        return 0;
    }
    const char *s = (const char *)ptr;
    size_t n = strlen(s);
    if (n > CLEF_FRAME_CAP - g_frame_len) {
        n = CLEF_FRAME_CAP - g_frame_len;
    }
    if (n > 0) {
        memcpy(g_frame_buf + g_frame_len, s, n);
        g_frame_len += n;
    }
    return (int64_t)n;
}

int64_t clef_frame_flush(void) {
    /* Skip identical frames completely (zero syscalls / zero terminal flicker). */
    if (g_frame_len == g_prev_frame_len && g_frame_len > 0 &&
        memcmp(g_frame_buf, g_prev_frame, g_frame_len) == 0) {
        g_frame_len = 0;
        return 0;
    }
    size_t sent = 0;
    while (sent < g_frame_len) {
        ssize_t n = write(STDOUT_FILENO, g_frame_buf + sent, g_frame_len - sent);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n == -1 && errno == EINTR) {
            continue;
        } else {
            g_frame_len = 0;
            g_prev_frame_len = 0;
            return -1;
        }
    }
    if (g_frame_len <= CLEF_FRAME_CAP) {
        memcpy(g_prev_frame, g_frame_buf, g_frame_len);
        g_prev_frame_len = g_frame_len;
    }
    g_frame_len = 0;
    return (int64_t)sent;
}

void clef_async_close(void) {
    if (g_async_fd >= 0) {
        close(g_async_fd);
        g_async_fd = -1;
    }
    if (g_async_pid > 0) {
        int status = 0;
        waitpid(g_async_pid, &status, WNOHANG);
        g_async_pid = -1;
    }
}

int64_t clef_async_start_check(void *path_ptr) {
    if (path_ptr == NULL) {
        return -1;
    }
    clef_async_close();
    g_async_len = 0;
    g_async_buf[0] = '\0';

    int pfd[2];
    if (pipe(pfd) == -1) {
        return -1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        /* Child: redirect stdout/stderr to pipe write end and exec chant check. */
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        dup2(pfd[1], STDERR_FILENO);
        close(pfd[1]);
        const char *path = (const char *)path_ptr;
        execlp("chant", "chant", "check", path, (char *)NULL);
        _exit(127);
    }
    close(pfd[1]);
    int flags = fcntl(pfd[0], F_GETFL, 0);
    if (flags >= 0) {
        fcntl(pfd[0], F_SETFL, flags | O_NONBLOCK);
    }
    g_async_fd = pfd[0];
    g_async_pid = pid;
    return 0;
}

/* Returns: 0 = still running, 1 = finished (output ready), -1 = no active job. */
int64_t clef_async_poll(void) {
    if (g_async_fd < 0) {
        return -1;
    }
    for (;;) {
        size_t avail = sizeof(g_async_buf) - 1u - g_async_len;
        if (avail == 0) {
            break;
        }
        ssize_t n = read(g_async_fd, g_async_buf + g_async_len, avail);
        if (n > 0) {
            g_async_len += (size_t)n;
            g_async_buf[g_async_len] = '\0';
        } else if (n == 0) {
            clef_async_close();
            return 1;
        } else if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) {
            return 0;
        } else {
            clef_async_close();
            return 1;
        }
    }
    clef_async_close();
    return 1;
}

static struct termios g_orig_termios;
static int g_raw_active = 0;
static volatile sig_atomic_t g_resized = 0;
static int64_t g_last_rows = 0;
static int64_t g_last_cols = 0;
static uint32_t g_resize_poll_tick = 0;

int64_t clef_term_rows(void);
int64_t clef_term_cols(void);

static void clef_handle_sigwinch(int sig) {
    (void)sig;
    g_resized = 1;
}

void clef_term_restore(void) {
    if (!g_raw_active) {
        return;
    }
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &g_orig_termios);
    g_raw_active = 0;
    g_prev_frame_len = 0;
    /* Ensure cursor is visible, disable mouse tracking, and leave alternate screen. */
    const char *seq = "\x1b[?25h\x1b[?1006l\x1b[?1002l\x1b[?1000l\x1b[?1049l\x1b[0m";
    size_t len = strlen(seq);
    ssize_t ignored = write(STDOUT_FILENO, seq, len);
    (void)ignored;
}

int64_t clef_term_enter_raw(void) {
    if (g_raw_active) {
        return 0;
    }
    if (!isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) {
        return -1;
    }
    if (tcgetattr(STDIN_FILENO, &g_orig_termios) == -1) {
        return -1;
    }

    struct termios raw = g_orig_termios;
    raw.c_iflag &= (tcflag_t)~(BRKINT | ICRNL | INPCK | ISTRIP | IXON);
    raw.c_oflag &= (tcflag_t)~(OPOST);
    raw.c_cflag |= (tcflag_t)(CS8);
    raw.c_lflag &= (tcflag_t)~(ECHO | ICANON | IEXTEN | ISIG);
    raw.c_cc[VMIN] = 0;
    raw.c_cc[VTIME] = 0; /* Non-blocking reads; poll() handles snappy 20ms timeout. */

    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == -1) {
        return -1;
    }

    g_raw_active = 1;
    g_prev_frame_len = 0;
    g_last_rows = clef_term_rows();
    g_last_cols = clef_term_cols();
    atexit(clef_term_restore);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = clef_handle_sigwinch;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0;
    sigaction(SIGWINCH, &sa, NULL);

    /* Switch to alternate screen buffer, enable SGR mouse tracking, and hide cursor. */
    const char *seq = "\x1b[?1049h\x1b[?1000h\x1b[?1002h\x1b[?1006h\x1b[?25l";
    size_t len = strlen(seq);
    ssize_t ignored = write(STDOUT_FILENO, seq, len);
    (void)ignored;
    return 0;
}

int64_t clef_term_rows(void) {
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == -1 || ws.ws_row == 0) {
        return 24;
    }
    return (int64_t)ws.ws_row;
}

int64_t clef_term_cols(void) {
    struct winsize ws;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == -1 || ws.ws_col == 0) {
        return 80;
    }
    return (int64_t)ws.ws_col;
}

int64_t clef_term_poll_resize(void) {
    /* Always check ioctl immediately on SIGWINCH; otherwise throttle fallback polling. */
    if (!g_resized && (++g_resize_poll_tick % 10u) != 0u) {
        return 0;
    }
    struct winsize ws;
    int64_t cur_r = g_last_rows;
    int64_t cur_c = g_last_cols;
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) != -1 && ws.ws_row > 0 && ws.ws_col > 0) {
        cur_r = (int64_t)ws.ws_row;
        cur_c = (int64_t)ws.ws_col;
    }
    if (g_resized || cur_r != g_last_rows || cur_c != g_last_cols) {
        g_resized = 0;
        g_last_rows = cur_r;
        g_last_cols = cur_c;
        g_prev_frame_len = 0;
        const char *clr = "\x1b[2J";
        ssize_t ignored = write(STDOUT_FILENO, clr, 4);
        (void)ignored;
        return 1;
    }
    return 0;
}

int64_t clef_term_read_byte(void) {
    struct pollfd pfd;
    pfd.fd = STDIN_FILENO;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, 10);
    if (pr < 0) {
        if (errno == EINTR) {
            return -1;
        }
        return -2;
    }
    if (pr == 0) {
        return -1; /* timeout */
    }
    if (pfd.revents & (POLLERR | POLLNVAL)) {
        return -2;
    }
    unsigned char ch = 0;
    ssize_t n = read(STDIN_FILENO, &ch, 1);
    if (n == 1) {
        return (int64_t)ch;
    }
    if (n == 0) {
        return (pfd.revents & POLLHUP) ? -2 : -1;
    }
    if (errno == EAGAIN || errno == EINTR) {
        return -1;
    }
    return -2; /* EOF or hard read error */
}

int64_t clef_term_write_cstr(void *ptr) {
    if (ptr == NULL) {
        return -1;
    }
    const char *buf = (const char *)ptr;
    size_t total = strlen(buf);
    size_t sent = 0;
    while (sent < total) {
        ssize_t n = write(STDOUT_FILENO, buf + sent, total - sent);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n == -1 && errno == EINTR) {
            continue;
        } else {
            return -1;
        }
    }
    return (int64_t)sent;
}

#endif /* _WIN32 */
