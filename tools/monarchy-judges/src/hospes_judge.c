/* tools/monarchy-judges/src/hospes_judge.c
 * Minimal portable C11 host for pure-Exsecutor Monarchy config judges.
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Implements only the stdin/stdout/abortus ABI emitted by `exsc --emitte c`.
 * Uses buffered read(2) and write(2) on fd 0 and fd 1, with zero external
 * dependencies beyond POSIX <unistd.h> and C11 standard headers.
 */

#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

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
_Static_assert(sizeof(ExsScriptor) == 16, "ExsScriptor must be 16 bytes");
_Static_assert(offsetof(ExsScriptor, descriptor) == 8, "descriptor at 8");

typedef struct { unsigned char *ptr; uint64_t len; } ExsTextus;
_Static_assert(sizeof(ExsTextus) == 16, "ExsTextus must be 16 bytes");

extern uint64_t exs_initium(unsigned char *christus);

static ExsAmbitus g_ambitus;
static unsigned char g_in[65536];
static size_t g_in_pos = 0;
static size_t g_in_len = 0;
static unsigned char g_out[8192];
static size_t g_out_len = 0;

static void write_all(int fd, const unsigned char *p, size_t n) {
    while (n > 0) {
        ssize_t r = write(fd, p, n);
        if (r < 0) {
            if (errno == EINTR) continue;
            return;
        }
        if (r == 0) return;
        p += (size_t)r;
        n -= (size_t)r;
    }
}

static void flush_out(void) {
    if (g_out_len > 0) {
        write_all(1, g_out, g_out_len);
        g_out_len = 0;
    }
}

_Noreturn void exsrt_abortus(unsigned kind);
_Noreturn void exsrt_abortus(unsigned kind) {
    flush_out();
    const char msg[] = "exsecutor: abortus\n";
    (void)kind;
    write_all(2, (const unsigned char *)msg, sizeof(msg) - 1);
    _exit(127);
}

unsigned char *exsrt_christus_ambitus(unsigned char *p0);
unsigned char *exsrt_christus_ambitus(unsigned char *p0) {
    (void)p0;
    return (unsigned char *)&g_ambitus;
}

void exsrt_scriptor_ad_exitum(unsigned char *out, unsigned char *amb);
void exsrt_scriptor_ad_exitum(unsigned char *out, unsigned char *amb) {
    ExsScriptor s;
    s.a = amb;
    s.descriptor = 1;
    s.pad = 0;
    memcpy(out, &s, sizeof(s));
}

void exsrt_lector_ab_introitu(unsigned char *out, unsigned char *amb);
void exsrt_lector_ab_introitu(unsigned char *out, unsigned char *amb) {
    ExsLector l;
    l.a = amb;
    l.descriptor = 0;
    l.pad = 0;
    memcpy(out, &l, sizeof(l));
}

uint64_t exsrt_scriptor_scribe_octeto(unsigned char *scr, uint64_t b);
uint64_t exsrt_scriptor_scribe_octeto(unsigned char *scr, uint64_t b) {
    (void)scr;
    if (g_out_len >= sizeof(g_out)) flush_out();
    g_out[g_out_len++] = (unsigned char)(b & 0xffu);
    return 1;
}

uint64_t exsrt_scriptor_scribe(unsigned char *scr, unsigned char *txt);
uint64_t exsrt_scriptor_scribe(unsigned char *scr, unsigned char *txt) {
    ExsTextus t;
    (void)scr;
    memcpy(&t, txt, sizeof(t));
    if (t.len == 0) return 0;
    if (t.len >= sizeof(g_out)) {
        flush_out();
        write_all(1, t.ptr, (size_t)t.len);
        return t.len;
    }
    if (g_out_len + (size_t)t.len > sizeof(g_out)) flush_out();
    memcpy(g_out + g_out_len, t.ptr, (size_t)t.len);
    g_out_len += (size_t)t.len;
    return t.len;
}

uint64_t exsrt_lector_lege_octeto(unsigned char *lec);
uint64_t exsrt_lector_lege_octeto(unsigned char *lec) {
    (void)lec;
    if (g_in_pos >= g_in_len) {
        for (;;) {
            ssize_t r = read(0, g_in, sizeof(g_in));
            if (r < 0) {
                if (errno == EINTR) continue;
                return 256;
            }
            if (r == 0) return 256;
            g_in_pos = 0;
            g_in_len = (size_t)r;
            break;
        }
    }
    return (uint64_t)g_in[g_in_pos++];
}

int main(int argc, char **argv, char **envp) {
    g_ambitus.in = 0;
    g_ambitus.out = 1;
    g_ambitus.err = 2;
    g_ambitus.pad = 0;
    g_ambitus.argc = (uint64_t)(argc > 0 ? argc : 0);
    g_ambitus.argv = argv;
    g_ambitus.envp = envp;
    unsigned char christus[8] = {0};
    uint64_t rc = exs_initium(christus);
    flush_out();
    return (int)(rc & 0xffu);
}
