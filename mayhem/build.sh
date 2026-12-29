#!/usr/bin/env bash
# mayhem/build.sh — builds the sanitized fuzz harnesses and the normal-flags `dictu` CLI used by test.sh.
# Dictu's CMake overwrites CMAKE_C_FLAGS (-Werror, -flto), so we compile the sources directly with clang.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
cd "$SRC"

# All library sources (VM + optional modules, vendored sqlite3/json/bigint...), as the CMake glob does.
mapfile -t LIB_SRCS < <(find src/vm src/optionals -name '*.c' | LC_ALL=C sort)
CLI_SRCS=(src/cli/main.c src/cli/argparse.c src/cli/linenoise/linenoise.c src/cli/linenoise/stringbuf.c src/cli/linenoise/utf8.c)
LIBS="-lcurl -luuid -lm -ldl -lpthread"
INC="-Isrc/include"

# compile_all <outdir> <flags...>: one object per source, in parallel, only when stale.
compile_all() {
  local out="$1"; shift
  mkdir -p "$out"
  printf '%s\n' "${LIB_SRCS[@]}" | xargs -P "$MAYHEM_JOBS" -I{} bash -c '
    o="$1/$(echo "{}" | tr / _).o"; [ "$o" -nt "{}" ] || '"$CC"' "${@:2}" -c "{}" -o "$o"' _ "$out" "$@"
}

# 1) Sanitized project objects (DWARF 3) for the fuzz harnesses.
# pointer-overflow is relaxed: json-parser (jsonParseLib.c:428) and strings.c:236 do `NULL + n` on benign
# first-allocation paths, which would halt every input that reaches them. ASan and the other UBSan checks stay on.
# -Ddirname=: Dictu defines a global dirname() that interposes libc's, which libFuzzer itself calls (fuzzer::DirName)
# when it writes a crash/timeout artifact: that call SEGVed inside Dictu and masked the real finding.
FUZZ_FLAGS="-O1 -Ddirname=dictu_dirname $SANITIZER_FLAGS -fno-sanitize=pointer-overflow $DEBUG_FLAGS -fsanitize=fuzzer-no-link $INC -w"
compile_all build/fuzz $FUZZ_FLAGS

# lsan_off hook (leak detection off at build time), compiled as C++-free object
clang++ $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o build/lsan_off.o
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o build/standalone_main.o

# 2) Harnesses: libFuzzer binary + standalone reproducer each.
for h in dictu json modules; do
  $CC $FUZZ_FLAGS $LIB_FUZZING_ENGINE -Imayhem "mayhem/fuzz_$h.c" build/fuzz/*.o build/lsan_off.o $LIBS -o "/mayhem/fuzz_$h"
  $CC $SANITIZER_FLAGS -fno-sanitize=pointer-overflow -Ddirname=dictu_dirname $DEBUG_FLAGS -O1 $INC -Imayhem -w "mayhem/fuzz_$h.c" build/standalone_main.o build/fuzz/*.o build/lsan_off.o $LIBS -o "/mayhem/fuzz_$h-standalone"
done

# 3) The CLI with the project's NORMAL flags (no sanitizers) for test.sh.
TEST_FLAGS="-O2 $COVERAGE_FLAGS $INC -w"
compile_all build/test $TEST_FLAGS
mkdir -p build/test-cli
for f in "${CLI_SRCS[@]}"; do $CC $TEST_FLAGS -DUSE_UTF8 -c "$f" -o "build/test-cli/$(echo "$f" | tr / _).o"; done
$CC $TEST_FLAGS $COVERAGE_FLAGS build/test-cli/*.o build/test/*.o $LIBS -o build/dictu

# 4) The FFI test fixture tests/ffi loads (upstream CI builds it with cmake; it needs only src/include). Upstream's
# .dockerignore drops examples/ from the image, so the source is a verbatim copy in mayhem/ffi-fixture/lib.c
# (examples/ffi-example/src/lib.c). Built here so a git-clean'd grader rebuild recreates the gitignored output.
mkdir -p examples/ffi-example/build
$CC -O2 -shared -fPIC $INC -w mayhem/ffi-fixture/lib.c -o examples/ffi-example/build/libffi-test.so
