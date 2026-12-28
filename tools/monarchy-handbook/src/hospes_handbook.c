/* tools/monarchy-handbook/src/hospes_handbook.c
 * Portable POSIX C11 host for the Exsecutor monarchy-handbook core.
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Exsecutor (`exsc --emitte c`) emits a portable C11 library translation unit
 * containing the entire Markdown parser, layout engine, TOC, search, state
 * machine, and 24-bit ANSI/plain renderer. This tiny host provides:
 *   1. The `exsrt_*` I/O contract (buffered stdout for single-write frames).
 *   2. CLI flag parsing and handbook file loading.
 *   3. POSIX termios raw mode, alternate screen, TIOCGWINSZ/SIGWINCH, and
 *      guaranteed terminal restoration on normal exit, signals, or abort.
 *   4. `--raw-protocol` mode for byte-identical parity tests against the
 *      freestanding x86-64 fasmg binary (`monarchy-handbook.ref`).
 *
 * No architecture-specific code: compiles cleanly on x86-64, riscv64, mips64,
 * aarch64, or any POSIX/Linux target with a C11 compiler.
 */

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <termios.h>
#include <unistd.h>

#define HB_VERSION "0.1.0"
#define HB_MAX_DOC 65536u
#define HB_OUT_BUF 65536u

/* ---- Exsecutor C-backend ABI records (docs/design/c-backend.md) -------- */

typedef struct {
    int32_t  in;
    int32_t  out;
    int32_t  err;
    int32_t  pad;
    uint64_t argc;
    char   **argv;
    char   **envp;
} ExsAmbitus;
_Static_assert(sizeof(ExsAmbitus) == 40, "ExsAmbitus must be 40 bytes");
_Static_assert(offsetof(ExsAmbitus, argc) == 16, "ExsAmbitus.argc at 16");

typedef struct { void *a; int32_t descriptor; int32_t pad; } ExsScriptor;
typedef struct { void *a; int32_t descriptor; int32_t pad; } ExsLector;
_Static_assert(sizeof(ExsScriptor) == 16, "Scriptor must be 16 bytes");
_Static_assert(offsetof(ExsScriptor, descriptor) == 8, "descriptor at 8");

typedef struct { unsigned char *ptr; uint64_t len; } ExsTextus;
_Static_assert(sizeof(ExsTextus) == 16, "textus must be 16 bytes");

uint64_t exs_initium(unsigned char *p0);

/* ---- Output buffer (single write(2) per frame, zero flicker) ----------- */

static unsigned char g_out[HB_OUT_BUF];
static size_t g_out_n = 0;
static int g_out_fd = 1;

static void hb_write_all(int fd, const unsigned char *p, size_t n)
{
    size_t done = 0;
    while (done < n) {
        ssize_t w = write(fd, p + done, n - done);
        if (w < 0) {
            if (errno == EINTR) continue;
            break;
        }
        done += (size_t)w;
    }
}

static size_t hb_flush(void)
{
    if (g_out_n == 0) return 0;
    size_t done = 0;
    while (done < g_out_n) {
        ssize_t w = write(g_out_fd, g_out + done, g_out_n - done);
        if (w < 0) {
            if (errno == EINTR) continue;
            break;
        }
        done += (size_t)w;
    }
    size_t left = g_out_n - done;
    g_out_n = 0;
    return left;
}

/* ---- Terminal raw mode & guaranteed restoration ------------------------ */

static struct termios g_orig_termios;
static volatile sig_atomic_t g_raw_active = 0;
static volatile sig_atomic_t g_resized = 0;
static volatile sig_atomic_t g_sig_quit = 0;

static void hb_restore_terminal(void)
{
    if (g_raw_active) {
        static const unsigned char seq[] = "\033[0m\033[?25h\033[?1049l";
        hb_flush();
        hb_write_all(STDOUT_FILENO, seq, sizeof(seq) - 1);
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &g_orig_termios);
        g_raw_active = 0;
    }
}

static void hb_on_signal(int sig)
{
    if (sig == SIGWINCH) {
        g_resized = 1;
        return;
    }
    g_sig_quit = sig;
    hb_restore_terminal();
    _exit(128 + sig);
}

static int hb_enter_raw(void)
{
    if (!isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) return -1;
    if (tcgetattr(STDIN_FILENO, &g_orig_termios) < 0) return -1;

    struct termios raw = g_orig_termios;
    raw.c_iflag &= (tcflag_t)~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
    raw.c_lflag &= (tcflag_t)~(ECHO | ECHONL | ICANON | ISIG | IEXTEN);
    raw.c_cflag &= (tcflag_t)~(CSIZE | PARENB);
    raw.c_cflag |= CS8;
    raw.c_cc[VMIN] = 1;
    raw.c_cc[VTIME] = 0;

    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) < 0) return -1;
    g_raw_active = 1;
    atexit(hb_restore_terminal);

    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = hb_on_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);
    sigaction(SIGQUIT, &sa, NULL);
    sigaction(SIGWINCH, &sa, NULL);

    static const unsigned char enter_seq[] = "\033[?1049h\033[?25l\033[2J";
    hb_write_all(STDOUT_FILENO, enter_seq, sizeof(enter_seq) - 1);
    return 0;
}

static void hb_query_winsize(int *cols, int *rows)
{
    struct winsize ws;
    memset(&ws, 0, sizeof ws);
    if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0 && ws.ws_row > 0) {
        *cols = (int)ws.ws_col;
        *rows = (int)ws.ws_row;
        return;
    }
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0 && ws.ws_row > 0) {
        *cols = (int)ws.ws_col;
        *rows = (int)ws.ws_row;
        return;
    }
    const char *ec = getenv("COLUMNS");
    const char *er = getenv("LINES");
    if (ec && atoi(ec) > 0) *cols = atoi(ec);
    if (er && atoi(er) > 0) *rows = atoi(er);
}

/* ---- MHBR synthetic input stream for Exsecutor ------------------------- */

static int g_raw_proto = 0;
static int g_interactive = 0;
static unsigned char g_hdr[13];
static size_t g_hdr_pos = 0;
static unsigned char g_doc[HB_MAX_DOC];
static size_t g_doc_len = 0;
static size_t g_doc_pos = 0;
static unsigned char g_ev[5];
static size_t g_ev_pos = 5;

static unsigned char g_raw_in[65536];
static size_t g_raw_in_pos = 0, g_raw_in_n = 0;

static int hb_read_byte_timeout(int fd, unsigned char *out, int timeout_ms)
{
    fd_set rfds;
    struct timeval tv;
    FD_ZERO(&rfds);
    FD_SET(fd, &rfds);
    tv.tv_sec = timeout_ms / 1000;
    tv.tv_usec = (timeout_ms % 1000) * 1000;
    int r = select(fd + 1, &rfds, NULL, NULL, &tv);
    if (r <= 0) return 0;
    ssize_t n = read(fd, out, 1);
    return (n == 1) ? 1 : 0;
}

static void hb_fill_next_event(void)
{
    /* Always flush the rendered frame before blocking on input */
    hb_flush();

    for (;;) {
        if (g_resized) {
            g_resized = 0;
            int c = 80, r = 24;
            hb_query_winsize(&c, &r);
            g_ev[0] = 2;
            g_ev[1] = (unsigned char)(c & 0xFF);
            g_ev[2] = (unsigned char)((c >> 8) & 0xFF);
            g_ev[3] = (unsigned char)(r & 0xFF);
            g_ev[4] = (unsigned char)((r >> 8) & 0xFF);
            g_ev_pos = 0;
            return;
        }
        unsigned char ch = 0;
        ssize_t n = read(STDIN_FILENO, &ch, 1);
        if (n < 0) {
            if (errno == EINTR) continue;
            g_ev[0] = 3; g_ev[1] = 0; g_ev[2] = 0; g_ev[3] = 0; g_ev[4] = 0;
            g_ev_pos = 0;
            return;
        }
        if (n == 0) {
            g_ev[0] = 3; g_ev[1] = 0; g_ev[2] = 0; g_ev[3] = 0; g_ev[4] = 0;
            g_ev_pos = 0;
            return;
        }

        unsigned char key = ch;
        if (ch == 27) {
            unsigned char s1 = 0;
            if (hb_read_byte_timeout(STDIN_FILENO, &s1, 30)) {
                if (s1 == '[' || s1 == 'O') {
                    unsigned char s2 = 0;
                    if (hb_read_byte_timeout(STDIN_FILENO, &s2, 30)) {
                        if (s2 == 'A') key = 128;
                        else if (s2 == 'B') key = 129;
                        else if (s2 == 'D') key = 130;
                        else if (s2 == 'C') key = 131;
                        else if (s2 == 'H') key = 134;
                        else if (s2 == 'F') key = 135;
                        else if (s2 >= '1' && s2 <= '6') {
                            unsigned char s3 = 0;
                            (void)hb_read_byte_timeout(STDIN_FILENO, &s3, 30);
                            if (s2 == '5') key = 132;
                            else if (s2 == '6') key = 133;
                            else if (s2 == '1') key = 134;
                            else if (s2 == '4') key = 135;
                        }
                    }
                }
            }
        }
        g_ev[0] = 1;
        g_ev[1] = key;
        g_ev[2] = 0;
        g_ev[3] = 0;
        g_ev[4] = 0;
        g_ev_pos = 0;
        return;
    }
}

/* ---- exsrt_* runtime hooks --------------------------------------------- */

_Noreturn void exsrt_abortus(unsigned kind);
_Noreturn void exsrt_abortus(unsigned kind)
{
    hb_restore_terminal();
    char buf[64];
    int n = snprintf(buf, sizeof buf, "exsecutor: abortus %u\n", kind);
    if (n > 0) hb_write_all(STDERR_FILENO, (const unsigned char *)buf, (size_t)n);
    __builtin_trap();
}

static ExsAmbitus g_ambitus;
static char *g_argv[1] = { NULL };
static char *g_envp[1] = { NULL };

unsigned char *exsrt_christus_ambitus(unsigned char *m)
{
    (void)m;
    g_ambitus.in = 0;
    g_ambitus.out = 1;
    g_ambitus.err = 2;
    g_ambitus.argc = 0;
    g_ambitus.argv = g_argv;
    g_ambitus.envp = g_envp;
    return (unsigned char *)&g_ambitus;
}

void exsrt_scriptor_ad_exitum(unsigned char *ret, unsigned char *a)
{
    ExsScriptor s;
    s.a = a;
    s.descriptor = ((ExsAmbitus *)a)->out;
    s.pad = 0;
    g_out_fd = s.descriptor;
    memcpy(ret, &s, sizeof s);
}

void exsrt_lector_ab_introitu(unsigned char *ret, unsigned char *a)
{
    ExsLector l;
    l.a = a;
    l.descriptor = ((ExsAmbitus *)a)->in;
    l.pad = 0;
    memcpy(ret, &l, sizeof l);
}

uint64_t exsrt_scriptor_scribe_octetos(unsigned char *sp, unsigned char *b, uint64_t n)
{
    (void)sp;
    uint64_t done = 0;
    while (done < n) {
        size_t room = HB_OUT_BUF - g_out_n;
        size_t take = (n - done) < room ? (size_t)(n - done) : room;
        memcpy(g_out + g_out_n, b + done, take);
        g_out_n += take;
        done += take;
        if (g_out_n == HB_OUT_BUF) {
            if (hb_flush() != 0) return done;
        }
    }
    return done;
}

uint64_t exsrt_scriptor_scribe(unsigned char *sp, unsigned char *tp)
{
    ExsTextus t;
    memcpy(&t, tp, sizeof t);
    return exsrt_scriptor_scribe_octetos(sp, t.ptr, t.len);
}

uint64_t exsrt_scriptor_scribe_octeto(unsigned char *sp, uint64_t b)
{
    (void)sp;
    g_out[g_out_n++] = (unsigned char)(b & 0xFFu);
    if (g_out_n == HB_OUT_BUF) {
        if (hb_flush() != 0) return 0;
    }
    return 1;
}

uint64_t exsrt_lector_lege_octeto(unsigned char *lp)
{
    if (g_raw_proto) {
        ExsLector l;
        memcpy(&l, lp, sizeof l);
        if (g_raw_in_pos == g_raw_in_n) {
            hb_flush();
            for (;;) {
                ssize_t r = read(l.descriptor, g_raw_in, sizeof g_raw_in);
                if (r > 0) { g_raw_in_pos = 0; g_raw_in_n = (size_t)r; break; }
                if (r < 0 && errno == EINTR) continue;
                return 256;
            }
        }
        return g_raw_in[g_raw_in_pos++];
    }

    if (g_hdr_pos < sizeof g_hdr) return g_hdr[g_hdr_pos++];
    if (g_doc_pos < g_doc_len) return g_doc[g_doc_pos++];
    if (!g_interactive) return 256;
    if (g_ev_pos >= sizeof g_ev) hb_fill_next_event();
    return g_ev[g_ev_pos++];
}

uint64_t exsrt_lector_lege_octetos(unsigned char *lp, unsigned char *b, uint64_t n)
{
    uint64_t done = 0;
    while (done < n) {
        uint64_t ch = exsrt_lector_lege_octeto(lp);
        if (ch >= 256) break;
        b[done++] = (unsigned char)ch;
    }
    return done;
}

/* ---- CLI & main -------------------------------------------------------- */

static void hb_usage(FILE *fp)
{
    fprintf(fp,
        "Usage: monarchy-handbook [OPTIONS] [FILE]\n"
        "\n"
        "Exsecutor-based handbook reader for MonarchyOS.\n"
        "Defaults to /usr/share/monarchy/docs/HANDBOOK.md (or ./docs/HANDBOOK.md).\n"
        "\n"
        "Options:\n"
        "  --plain          Emit formatted plain text (auto when stdout is not a TTY)\n"
        "  --toc            Emit the Table of Contents and exit\n"
        "  --render         Emit one 24-bit ANSI frame and exit\n"
        "  --no-toc         Start with the TOC sidebar closed\n"
        "  --cols N         Override terminal width (40..240)\n"
        "  --rows N         Override terminal height (12..100)\n"
        "  --raw-protocol   Read raw MHBR stream from stdin (for parity tests)\n"
        "  -v, --version    Show version and exit\n"
        "  -h, --help       Show this help\n"
        "\n"
        "Keys (interactive): j/k/Arrows, Space/PgDn/PgUp, g/G, Tab/t (TOC),\n"
        "  Enter (jump), / (search), n/N (next/prev match or section), ? (help), q.\n"
    );
}

static const char *hb_find_default_file(void)
{
    static const char *const candidates[] = {
        "/usr/share/monarchy/docs/HANDBOOK.md",
        "docs/HANDBOOK.md",
        "../../docs/HANDBOOK.md",
        NULL
    };
    for (int i = 0; candidates[i] != NULL; ++i) {
        if (access(candidates[i], R_OK) == 0) return candidates[i];
    }
    return NULL;
}

static int hb_load_file(const char *path)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "monarchy-handbook: cannot open %s: %s\n", path, strerror(errno));
        return -1;
    }
    g_doc_len = 0;
    for (;;) {
        unsigned char tmp[4096];
        ssize_t r = read(fd, tmp, sizeof tmp);
        if (r < 0) {
            if (errno == EINTR) continue;
            fprintf(stderr, "monarchy-handbook: read error on %s: %s\n", path, strerror(errno));
            close(fd);
            return -1;
        }
        if (r == 0) break;
        if (g_doc_len + (size_t)r > HB_MAX_DOC) {
            fprintf(stderr, "monarchy-handbook: %s exceeds %u bytes\n", path, HB_MAX_DOC);
            close(fd);
            return -2;
        }
        memcpy(g_doc + g_doc_len, tmp, (size_t)r);
        g_doc_len += (size_t)r;
    }
    close(fd);
    return 0;
}

static unsigned char g_christus[64];

int main(int argc, char **argv)
{
    int mode = -1; /* -1=auto, 0=TUI, 1=plain, 2=toc, 3=render */
    int no_toc = 0;
    int cols = 0, rows = 0;
    const char *file = NULL;

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--plain") == 0) mode = 1;
        else if (strcmp(argv[i], "--toc") == 0) mode = 2;
        else if (strcmp(argv[i], "--render") == 0) mode = 3;
        else if (strcmp(argv[i], "--no-toc") == 0) no_toc = 1;
        else if (strcmp(argv[i], "--raw-protocol") == 0) g_raw_proto = 1;
        else if (strcmp(argv[i], "--cols") == 0 && i + 1 < argc) cols = atoi(argv[++i]);
        else if (strcmp(argv[i], "--rows") == 0 && i + 1 < argc) rows = atoi(argv[++i]);
        else if (strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--version") == 0) {
            printf("monarchy-handbook %s (Exsecutor core)\n", HB_VERSION);
            return 0;
        } else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            hb_usage(stdout);
            return 0;
        } else if (argv[i][0] == '-' && argv[i][1] != '\0') {
            fprintf(stderr, "monarchy-handbook: unknown option: %s\n", argv[i]);
            hb_usage(stderr);
            return 2;
        } else {
            file = argv[i];
        }
    }

    if (g_raw_proto) {
        uint64_t rc = exs_initium(g_christus);
        hb_flush();
        return (int)(rc & 0xFFu);
    }

    if (!file) {
        file = hb_find_default_file();
        if (!file) {
            fprintf(stderr, "monarchy-handbook: handbook not found (expected /usr/share/monarchy/docs/HANDBOOK.md)\n");
            return 1;
        }
    }

    int lrc = hb_load_file(file);
    if (lrc != 0) return (lrc == -2) ? 2 : 1;

    int tty_cols = 100, tty_rows = 30;
    hb_query_winsize(&tty_cols, &tty_rows);
    if (cols <= 0) cols = (mode == 1) ? 78 : tty_cols;
    if (rows <= 0) rows = tty_rows;
    if (cols < 40) cols = 40;
    if (cols > 240) cols = 240;
    if (rows < 12) rows = 12;
    if (rows > 100) rows = 100;

    if (mode < 0) {
        mode = (isatty(STDIN_FILENO) && isatty(STDOUT_FILENO)) ? 0 : 1;
    }

    unsigned char wire_mode = (unsigned char)mode;
    if (mode == 0 && no_toc) wire_mode = 5;
    if (mode == 3 && no_toc) wire_mode = 4;

    g_hdr[0] = 'M'; g_hdr[1] = 'H'; g_hdr[2] = 'B'; g_hdr[3] = 'R';
    g_hdr[4] = wire_mode;
    g_hdr[5] = (unsigned char)(cols & 0xFF);
    g_hdr[6] = (unsigned char)((cols >> 8) & 0xFF);
    g_hdr[7] = (unsigned char)(rows & 0xFF);
    g_hdr[8] = (unsigned char)((rows >> 8) & 0xFF);
    g_hdr[9]  = (unsigned char)(g_doc_len & 0xFF);
    g_hdr[10] = (unsigned char)((g_doc_len >> 8) & 0xFF);
    g_hdr[11] = (unsigned char)((g_doc_len >> 16) & 0xFF);
    g_hdr[12] = (unsigned char)((g_doc_len >> 24) & 0xFF);

    if (mode == 0) {
        g_interactive = 1;
        if (hb_enter_raw() < 0) {
            /* Fallback to plain if raw mode could not be entered */
            g_interactive = 0;
            g_hdr[4] = 1;
        }
    }

    uint64_t rc = exs_initium(g_christus);
    hb_flush();
    hb_restore_terminal();
    return (int)(rc & 0xFFu);
}
