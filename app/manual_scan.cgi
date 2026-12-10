#!/usr/bin/env bash

set -euo pipefail

LOG_FILE="${DUC_LOG_FILE:-/var/log/duc.log}"
LOCK_FILE="${DUC_LOCK_FILE:-/tmp/scan.lock}"
REQUEST_DIR="${DUC_REQUEST_DIR:-/tmp/scan_requested}"

echo "Content-type: text/plain"; echo
# The lock is an flock that scan.sh holds while it runs; if we can't take it, a scan is running.
if ! flock -n "$LOCK_FILE" true 2>/dev/null; then
    echo "A scan is already in progress:"; echo
    cat "$LOG_FILE"
elif [ -d "$REQUEST_DIR" ]; then
    echo "A manual scan has already been requested and will start within one minute"
else
    mkdir -p "$REQUEST_DIR"
    echo "A scan will be started within one minute"
fi