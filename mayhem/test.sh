#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

DICTU="$SRC/build/dictu"
[ -x "$DICTU" ] || { echo "missing $DICTU: mayhem/build.sh should have built it" >&2; exit 2; }
passed=0; failed=0

check() {  # check <name> <expected stdout> <dictu args...>
  local name="$1" want="$2"; shift 2
  local got; got=$("$DICTU" "$@" 2>&1)
  if [ "$got" == "$want" ]; then passed=$((passed+1)); else failed=$((failed+1)); echo "FAIL $name: want [$want] got [$got]" >&2; fi
}

# Known-answer tests through the real CLI.
check base64-encode  'aGVsbG8='  -c 'import Base64; print(Base64.encode("hello"));'
check base64-decode  'hello'     -c 'import Base64; print(Base64.decode("aGVsbG8="));'
check sha256         '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824' -c 'import Hashlib; print(Hashlib.sha256("hello"));'
check json-parse     '[1, {"a": true}, nil]' -c 'import JSON; print(JSON.parse("[1, {\"a\": true}, null]").unwrap());'
check string-split   '["a", "b", "c"]' -c 'print("a,b,c".split(","));'
check arithmetic     '42'        -c 'print(6 * 7);'
check closure        '3'         -c 'def f(a) { return def(b) => a + b; } print(f(1)(2));'

# Upstream's own suites (tests/runTests.du), run one suite at a time so each gets its own counts. A suite is
# tests/<name>/import.du; the wrapper imports exactly its files (by absolute path), minus EXCLUDED_FILES.
# Suites left out, and why (everything else in tests/runTests.du is run; each was run in the image with
# --network none and the failing assertion is named):
#   http     get.du testHttpsGet: unwrap() on error Result 'Could not resolve hostname' (needs the public internet)
# Files left out of an otherwise-run suite:
#   term/isatty.du            line 22 "false is not Truthy" (Term.isatty is false without a controlling tty);
#                             term/getSize.du does run
#   system/constants.du       line 19 argv[1] "<wrapper>" is not "tests/runTests.du" (true only when run as upstream does)
# strings/isLower.du and wordCount.du need the en_US.UTF-8 locale, which the Dockerfile now generates.
# net, sockets (bind.du binds 127.0.0.1:8080, so it needs that port free), process and system/process.du all pass
# offline in the image and are run.
SUITES="argparse base64 bigint bool buffer builtins classes datetime dicts enum env fiber files functions ffi hashlib imports inspect io json lists log loops maths modules net nil number object operators path process queue random result sets sockets sqlite stack strings switch system term unittest uuid variables vm"
EXCLUDED_FILES=" system/constants.du term/isatty.du "
work=$(mktemp -d "${TMPDIR:-/tmp}/dictu-tests.XXXXXX"); trap 'rm -rf "$work"' EXIT
for s in $SUITES; do
  wrap="$work/$s.du"
  # Suites with no excluded file import their own import.du, as upstream's runner does (inspect/getFrameCount.du
  # asserts the import depth). Only suites that lose a file get an import list.
  { echo 'from UnitTest import UnitTest;'
    case "$EXCLUDED_FILES" in
      *" $s/"*)
        sed -n 's/^import "\(.*\)";.*/\1/p' "tests/$s/import.du" | while read -r f || [ -n "$f" ]; do
          case "$EXCLUDED_FILES" in *" $s/$f "*) continue;; esac
          echo "import \"$SRC/tests/$s/$f\";"
        done;;
      *) echo "import \"$SRC/tests/$s/import.du\";";;
    esac; } > "$wrap"
  out=$("$DICTU" "$wrap" </dev/null 2>&1); rc=$?
  ok=$(printf "%s\n" "$out" | sed -n 's/^ *- \([0-9]*\) assertion(s) were successful.*/\1/p' | awk '{n+=$1} END{print n+0}')
  bad=$(printf "%s\n" "$out" | sed -n 's/^ *- \([0-9]*\) assertion(s) were failures.*/\1/p' | awk '{n+=$1} END{print n+0}')
  ok=${ok:-0}; bad=${bad:-0}
  # A suite that exits non-zero or reports no assertions at all is a failure even if no failure line was printed.
  if [ "$rc" -ne 0 ] && [ "$bad" -eq 0 ]; then bad=1; fi
  if [ "$ok" -eq 0 ] && [ "$bad" -eq 0 ]; then bad=1; fi
  [ "$bad" -gt 0 ] && { echo "FAIL suite $s (rc=$rc):" >&2; printf "%s\n" "$out" | tail -25 >&2; }
  echo "suite $s: passed=$ok failed=$bad"
  passed=$((passed+ok)); failed=$((failed+bad))
done

emit_ctrf "dictu-unittest" "$passed" "$failed" 0
