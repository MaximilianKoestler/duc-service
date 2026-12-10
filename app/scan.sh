#!/usr/bin/env bash
#
# Lock: an flock on /tmp/scan.lock. The kernel releases it when the scan's process exits, however
# it exits (an OOM kill included), so a dead scan never blocks the next one. A scan that finds the
# lock held exits 75 (EX_TEMPFAIL) without scanning, so a caller can tell "skipped" from "done".

set -euo pipefail

LOG_FILE="${DUC_LOG_FILE:-/var/log/duc.log}"
LOCK_FILE="${DUC_LOCK_FILE:-/tmp/scan.lock}"

exec 9>>"$LOCK_FILE"
if ! flock -n 9; then
    echo "$(date): scan already running; skipping" >> "$LOG_FILE"
    exit 75
fi

{
    echo "Start of scan: $(date)"
    status=0
    /usr/local/bin/duc index --progress /scan || status=$?
    echo "End of scan: $(date) (exit code: $status)"
    exit "$status"
} 2>&1 | tee -a "$LOG_FILE"
exit "${PIPESTATUS[0]}"
