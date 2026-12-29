// Fuzz data-parsing builtins reachable from script: Base64, Hashlib, Datetime.strptime/strftime and string
// methods (not replace/count: an empty needle hangs utf8str in them, see mayhem/known-findings/). byte 0 picks the call; the rest is split in two string arguments.
#include "harness_util.h"

static const char *const calls[] = {
    "import Base64;\nBase64.decode(\"%A\");\n",
    "import Base64;\nBase64.encode(\"%A\");\n",
    "import Hashlib;\nHashlib.sha256(\"%A\");\n",
    "import Hashlib;\nHashlib.hmac(\"%A\", \"%B\");\n",
    "import Datetime;\nDatetime.strptime(\"%A\", \"%B\");\n",
    "import Datetime;\nDatetime.strftime(\"%A\", 86400);\n",
    "\"%A\".format(\"%B\");\n",
    "\"%A\".split(\"%B\");\n",
    "\"%A\".find(\"%B\");\n",
    "\"%A\".toNumber();\n",
    "\"%A\".wrap(10);\n",
    "\"%A\".title().strip().find(\"%B\");\n",
};

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    (void)argc; (void)argv;
    harness_setup();
    return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (size < 1) return -1;
    const char *t = calls[data[0] % (sizeof calls / sizeof *calls)];
    data++; size--;
    size_t half = size / 2;
    char *src = malloc(strlen(t) + 4 * size + 1), *o = src;
    for (; *t; t++) {
        if (t[0] == '%' && t[1] == 'A') { o = append_escaped(o, data, half); t++; }
        else if (t[0] == '%' && t[1] == 'B') { o = append_escaped(o, data + half, size - half); t++; }
        else *o++ = *t;
    }
    *o = '\0';
    run_script(src);
    free(src);
    return 0;
}
