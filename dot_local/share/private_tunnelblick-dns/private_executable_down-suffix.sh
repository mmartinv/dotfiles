#!/bin/bash
#
# down-suffix.sh -- remove the /etc/resolver files created by up-suffix.sh.
#
# Tunnelblick's client.down.tunnelblick.sh runs this (if present) during
# teardown, as root, in both the normal path and the "no saved DNS" path.
#
set -u

RESOLVER_DIR="/etc/resolver"
STATE_DIR="/Library/Application Support/Tunnelblick/tunnelblick-dns"
DRY_RUN="${DRY_RUN:-0}"

KEY=$(printf '%s' "${TUNNELBLICK_CONFIG_FOLDER:-unknown}" | shasum -a 256 | cut -c1-32)
MANIFEST="$STATE_DIR/$KEY.list"

if [ "$DRY_RUN" = "1" ]; then
    echo "tunnelblick-dns: would remove entries from $MANIFEST"
    exit 0
fi

if [ -f "$MANIFEST" ]; then
    while IFS= read -r d; do
        [ -n "$d" ] && rm -f "$RESOLVER_DIR/$d"
    done < "$MANIFEST"
    rm -f "$MANIFEST"
fi

dscacheutil -flushcache 2>/dev/null || true
killall -HUP mDNSResponder 2>/dev/null || true
exit 0
