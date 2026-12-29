// Shared helpers for the Dictu harnesses.
#ifndef MAYHEM_HARNESS_UTIL_H
#define MAYHEM_HARNESS_UTIL_H
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "dictu_include.h"

// Run each input in a throwaway scratch directory, with script output (stdout/stderr streams) silenced.
static inline void harness_setup(void) {
    const char *tmp = getenv("TMPDIR");
    char tpl[4096];
    snprintf(tpl, sizeof tpl, "%s/dictu-fuzz-XXXXXX", tmp && *tmp ? tmp : "/tmp");
    if (mkdtemp(tpl) && chdir(tpl) != 0) abort();
    // Point the C streams (not fds 1/2) at /dev/null: sanitizer and libFuzzer reports use fd 2 directly.
    stdout = fopen("/dev/null", "w");
    stderr = fopen("/dev/null", "w");
    if (!stdout || !stderr) abort();
}

// Append `n` bytes as a Dictu string literal body using \xHH escapes (the scanner decodes them).
static inline char *append_escaped(char *out, const uint8_t *d, size_t n) {
    static const char hex[] = "0123456789abcdef";
    for (size_t i = 0; i < n; i++) {
        *out++ = '\\'; *out++ = 'x';
        *out++ = hex[d[i] >> 4]; *out++ = hex[d[i] & 15];
    }
    return out;
}

// Interpret `src` (NUL-terminated, mutable) in a fresh VM, as the CLI's runFile does.
static inline void run_script(char *src) {
    char *argv[] = {(char *)"dictu", NULL};
    DictuVM *vm = dictuInitVM(false, 1, argv);
    dictuInterpret(vm, "fuzz", src);
    dictuFreeVM(vm);
}
#endif
