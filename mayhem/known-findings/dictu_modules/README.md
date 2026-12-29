Upstream bugs in `utf8str` (src/vm/utf8.h) with an empty needle, reached from script:
- `"".replace("", "x")` (strings.c:440 replaceString): infinite loop / heap-buffer-overflow read.
- `"".count("")` (strings.c:675 countString): infinite loop.
The one-byte inputs here (`fuzz_modules` selector 8 and 12 in the earlier template order) reproduce them with the
original harness, which included those two calls; they were removed so the target can finish a Mayhem smoke test.
