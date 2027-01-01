#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

static struct termios g_orig_termios;
static int g_raw_active = 0;
static volatile sig_atomic_t g_resized = 0;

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
    /* Ensure cursor is visible and leave alternate screen if active. */
    const char *seq = "\x1b[?25h\x1b[?1049l\x1b[0m";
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
    raw.c_cc[VTIME] = 1; /* 100ms timeout so SIGWINCH is observed promptly. */

    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == -1) {
        return -1;
    }

    g_raw_active = 1;
    atexit(clef_term_restore);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = clef_handle_sigwinch;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0;
    sigaction(SIGWINCH, &sa, NULL);

    /* Switch to alternate screen buffer and hide cursor. */
    const char *seq = "\x1b[?1049h\x1b[?25l";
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
    if (g_resized) {
        g_resized = 0;
        return 1;
    }
    return 0;
}

int64_t clef_term_read_byte(void) {
    unsigned char ch = 0;
    ssize_t n = read(STDIN_FILENO, &ch, 1);
    if (n == 1) {
        return (int64_t)ch;
    }
    if (n == 0) {
        return -1; /* timeout */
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
