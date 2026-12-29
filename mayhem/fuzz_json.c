// Fuzz the JSON module's parser (vendored json-parser + conversion to Dictu values) via JSON.parse().
#include "harness_util.h"

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    (void)argc; (void)argv;
    harness_setup();
    return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    static const char pre[] = "import JSON;\nJSON.parse(\"", post[] = "\");\n";
    char *src = malloc(sizeof pre + 4 * size + sizeof post);
    char *o = src;
    memcpy(o, pre, sizeof pre - 1); o += sizeof pre - 1;
    o = append_escaped(o, data, size);
    memcpy(o, post, sizeof post); // includes NUL
    run_script(src);
    free(src);
    return 0;
}
