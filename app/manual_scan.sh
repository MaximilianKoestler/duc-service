#!/usr/bin/env bash

set -euo pipefail

LOG_FILE="${DUC_LOG_FILE:-/var/log/duc.log}"
REQUEST_DIR="${DUC_REQUEST_DIR:-/tmp/scan_requested}"
SCAN_CMD="${DUC_SCAN_CMD:-/scan.sh}"

if [ -d "$REQUEST_DIR" ]; then
    rm -rf "$REQUEST_DIR"
    status=0
    "$SCAN_CMD" || status=$?
    if [ "$status" -eq 75 ]; then
        # Another scan was running, so this request's changes may not be in the index: keep the
        # request, and the next minute's poll runs it.
        mkdir -p "$REQUEST_DIR"
    elif [ "$status" -ne 0 ]; then
        echo "Manual scan failed (exit $status)" >> "$LOG_FILE"
    fi
fi
