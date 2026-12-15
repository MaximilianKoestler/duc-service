#!/usr/bin/env bash

set -euo pipefail

LOG_FILE="${DUC_LOG_FILE:-/var/log/duc.log}"
touch "$LOG_FILE"

# In the background, so the web UI serves the existing index at once; scan.sh's lock keeps it
# from overlapping a scheduled or manual scan.
echo "Starting initial recursive scan in the background (now: $(date))"
/scan.sh &

# Basic validation for SCHEDULE (5 fields). If invalid, fallback to midnight.
# awk exits 0 whether or not a line matched, so the exit status comes from the END block.
if ! echo "$SCHEDULE" | awk 'NF==5 {ok=1} END {exit !ok}'; then
	echo "Invalid SCHEDULE '$SCHEDULE' - falling back to '0 0 * * *'" | tee -a "$LOG_FILE"
	SCHEDULE="0 0 * * *"
fi

echo "Creating cron schedule: $SCHEDULE"
CRON_FILE=/etc/cron.d/duc-index
{
	echo "# Auto-generated Duc cron tasks"
	echo "# Manual scan request poller"
	echo "* * * * * root /manual_scan.sh"
	echo "# Scheduled full scan"
	echo "$SCHEDULE root /scan.sh"
} > "$CRON_FILE"
chmod 0644 "$CRON_FILE"
cron

echo "Launching webserver"
rm -f /var/run/fcgiwrap.socket
# Four workers, so a slow treemap.cgi call doesn't hold up the other pages.
nohup fcgiwrap -c 4 -s unix:/var/run/fcgiwrap.socket &
while ! [ -S /var/run/fcgiwrap.socket ]; do sleep .2; done
chmod 777 /var/run/fcgiwrap.socket
test -f nohup.out && rm -f ./nohup.out

nginx