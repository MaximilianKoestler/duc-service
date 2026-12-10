#!/usr/bin/env bash
# Tests for the scan lock in app/scan.sh, app/manual_scan.sh and app/manual_scan.cgi, with a stub duc.
# Needs bash and util-linux flock and setsid (e.g. ubuntu:24.04). Run: bash tests/test_scan_lock.sh
set -u
APP=$(cd "$(dirname "$0")/../app" && pwd)
T=$(mktemp -d)

STUB=$T/duc; printf '#!/bin/sh\necho "$@" >> %s/args\nsleep "${STUB_SLEEP:-0}"\n' "$T" > "$STUB"; chmod +x "$STUB"
for f in scan.sh manual_scan.sh manual_scan.cgi; do sed "s|/usr/local/bin/duc|$STUB|" "$APP/$f" > "$T/$f"; chmod +x "$T/$f"; done
export DUC_LOCK_FILE=$T/lock DUC_LOG_FILE=$T/log DUC_REQUEST_DIR=$T/requested DUC_SCAN_CMD=$T/scan.sh
pass=0; fail=0
check() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
runs() { [ -f "$T/args" ] && wc -l < "$T/args" | tr -d ' ' || echo 0; }

"$T/scan.sh" >/dev/null; rc=$?
check "scan exits 0" '[ $rc -eq 0 ]'
check "log has start and end" 'grep -q "Start of scan" "$T/log" && grep -q "End of scan:.*exit code: 0" "$T/log"'

STUB_SLEEP=3 "$T/scan.sh" >/dev/null & first=$!; sleep 1
"$T/scan.sh" >/dev/null; rc=$?
check "second scan while one runs exits 75" '[ $rc -eq 75 ]'
check "second scan logs the skip" 'grep -q "already running; skipping" "$T/log"'
check "cgi reports the running scan" '"$T/manual_scan.cgi" | grep -q "already in progress"'
mkdir -p "$T/requested"; before=$(runs)
"$T/manual_scan.sh"
check "manual request kept while a scan runs" '[ -d "$T/requested" ] && [ "$(runs)" = "$before" ]'
wait $first

"$T/manual_scan.sh"; after=$(runs)
check "kept request runs once the scan is done" '[ ! -d "$T/requested" ] && [ "$after" -gt "$before" ]'

# Kill the whole scan, duc included (an OOM kill of the container, or a restart). While any process
# of the scan is alive the lock is held, which is right: duc may still be writing the index.
STUB_SLEEP=30 setsid "$T/scan.sh" >/dev/null & victim=$!; sleep 1
kill -9 -- -"$victim" 2>/dev/null; wait $victim 2>/dev/null; sleep 1
n=$(runs); "$T/scan.sh" >/dev/null; rc=$?
check "a killed scan does not block the next" '[ $rc -eq 0 ] && [ "$(runs)" -gt "$n" ]'
check "cgi accepts a request when idle" '"$T/manual_scan.cgi" | grep -q "will be started within one minute"'

echo "passed=$pass failed=$fail"
[ $fail -eq 0 ]
