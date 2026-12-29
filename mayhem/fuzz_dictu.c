// Fuzz the whole Dictu front end + VM: the input is script source, exactly what `dictu file.du` runs.
#include "harness_util.h"

// A script can reach host side effects (processes, files, sockets, env, terminal) only through a module it
// imports (`import X;` / `from X import ...`, then `X.call()`) or a few builtins (`open(...)`, `input(...)`).
// Inputs that import or call those are rejected so the fuzzer stays inside the interpreter; the interpreter itself is
// otherwise unfiltered, and the same words inside a string literal or as a plain identifier are kept.
// (UnitTest calls System.exit() on a failed assertion.) Each input also runs in a fresh VM inside a scratch cwd.
static const char *const side_effect_modules[] = {"System", "Process", "Socket", "HTTP", "Net", "Sqlite", "FFI",
                                                  "Env", "IO", "Path", "Term", "Log", "UnitTest", NULL};
static const char *const side_effect_builtins[] = {"open", "input", "exit", NULL};

static int is_ident(int c) { return c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static const char *skip_ws(const char *p) { while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++; return p; }

// Return the first whole-word occurrence of `w` in `s` (or NULL).
static const char *find_word(const char *s, const char *w) {
    size_t n = strlen(w);
    for (const char *p = s; (p = strstr(p, w)); p++)
        if ((p == s || !is_ident((unsigned char)p[-1])) && !is_ident((unsigned char)p[n])) return p;
    return NULL;
}

// True if the word before `p` (skipping whitespace) in `s` is `import` or `from`.
static int after_import_keyword(const char *s, const char *p) {
    while (p > s && (p[-1] == ' ' || p[-1] == '\t' || p[-1] == '\n' || p[-1] == '\r')) p--;
    return (p - s >= 6 && !strncmp(p - 6, "import", 6) && (p - s == 6 || !is_ident((unsigned char)p[-7]))) ||
           (p - s >= 4 && !strncmp(p - 4, "from", 4) && (p - s == 4 || !is_ident((unsigned char)p[-5])));
}

static int has_side_effects(const char *src) {
    for (const char *const *m = side_effect_modules; *m; m++)
        for (const char *p = src; (p = find_word(p, *m)); p++) {
            if (*skip_ws(p + strlen(*m)) == '.' || after_import_keyword(src, p)) return 1;
        }
    for (const char *const *b = side_effect_builtins; *b; b++)
        for (const char *p = src; (p = find_word(p, *b)); p++)
            if (*skip_ws(p + strlen(*b)) == '(') return 1;
    return 0;
}

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    (void)argc; (void)argv;
    harness_setup();
    return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    // dictuInterpret takes a NUL-terminated C string: an embedded NUL is outside its contract.
    if (memchr(data, 0, size)) return -1;
    char *src = malloc(size + 1);
    memcpy(src, data, size);
    src[size] = '\0';
    if (has_side_effects(src)) { free(src); return -1; }
    run_script(src);
    free(src);
    return 0;
}
