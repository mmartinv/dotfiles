#!/bin/bash
#
# up-suffix.sh -- create macOS per-domain resolvers from OpenVPN pushed options.
#
# Tunnelblick's client.up.tunnelblick.sh automatically runs this (if present) from
# the active config's Contents/Resources directory, as root, after it has applied
# the VPN's DNS settings.  It inherits OpenVPN's environment, including
# foreign_option_N="dhcp-option TYPE VALUE" for everything the server pushed.
#
# Install (see README.md):
#   sudo install -o root -g wheel -m 700 up-suffix.sh "$CFG/up-suffix.sh"
#
set -u

RESOLVER_DIR="/etc/resolver"
STATE_DIR="/Library/Application Support/Tunnelblick/tunnelblick-dns"
DRY_RUN="${DRY_RUN:-0}"

# Optional space-separated allowlist. Empty = create a resolver for every
# domain the server pushes. e.g. ALLOW_DOMAINS="mamux.org corp.example.com"
ALLOW_DOMAINS="${TUNNELBLICK_RESOLVER_DOMAINS:-}"

# Never create resolvers for these (local is handled by mDNS).
SKIP_DOMAINS="local"

# --- collect pushed DNS servers and domains -------------------------------

dns_raw=""
domains_raw=""

for name in $(printenv | sed -n 's/^\(foreign_option_[0-9][0-9]*\)=.*/\1/p'); do
    val=$(printenv "$name")
    case "$val" in
        "dhcp-option DNS "*)  dns_raw="$dns_raw ${val#dhcp-option DNS }" ;;
        "dhcp-option DNS6 "*) dns_raw="$dns_raw ${val#dhcp-option DNS6 }" ;;
        "dhcp-option DOMAIN "*|"dhcp-option DOMAIN-SEARCH "*|"dhcp-option DOMAIN-ROUTE "*)
            domains_raw="$domains_raw ${val##* }" ;;
    esac
done

# De-duplicate the nameservers, preserving order.
dns_list=$(printf '%s\n' $dns_raw | tr -d '\r' | awk 'NF && !seen[$0]++')

# Normalize/filter/de-duplicate domains.
domain_list=""
for d in $domains_raw; do
    d=$(printf '%s' "$d" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
    d=${d%.}

    [ -z "$d" ] && continue
    case " $SKIP_DOMAINS " in *" $d "*) continue ;; esac
    # Security: the domain becomes a filename, so reject anything unsafe.
    case "$d" in .*|-*|*[!a-z0-9._-]*) continue ;; esac

    if [ -n "$ALLOW_DOMAINS" ]; then
        case " $ALLOW_DOMAINS " in *" $d "*) ;; *) continue ;; esac
    fi

    case " $domain_list " in *" $d "*) ;; *) domain_list="$domain_list $d" ;; esac
done

if [ -z "$dns_list" ] || [ -z "$domain_list" ]; then
    echo "tunnelblick-dns: no usable pushed DNS/domain pair, nothing to do"
    exit 0
fi

if [ "$DRY_RUN" = "1" ]; then
    echo "tunnelblick-dns: nameservers = $(printf '%s ' $dns_list)"
    echo "tunnelblick-dns: domains     = $domain_list"
    exit 0
fi

# --- state (so down-suffix.sh removes exactly what we created) -------------

mkdir -p "$STATE_DIR" 2>/dev/null || true
KEY=$(printf '%s' "${TUNNELBLICK_CONFIG_FOLDER:-unknown}" | shasum -a 256 | cut -c1-32)
MANIFEST="$STATE_DIR/$KEY.list"

# Remove resolvers created by a previous connection of this configuration.
if [ -f "$MANIFEST" ]; then
    while IFS= read -r d; do
        [ -n "$d" ] && rm -f "$RESOLVER_DIR/$d"
    done < "$MANIFEST"
    rm -f "$MANIFEST"
fi

# --- write resolver files --------------------------------------------------

mkdir -p "$RESOLVER_DIR" || exit 0

for d in $domain_list; do
    {
        printf '%s\n' "$dns_list" | head -n 3 | sed 's/^/nameserver /'
        printf 'search_order 1\n'
    } > "$RESOLVER_DIR/$d" || continue

    chmod 644 "$RESOLVER_DIR/$d" 2>/dev/null || true
    chown root:wheel "$RESOLVER_DIR/$d" 2>/dev/null || true
    printf '%s\n' "$d" >> "$MANIFEST"
    echo "tunnelblick-dns: $d -> $(printf '%s ' $dns_list)"
done

dscacheutil -flushcache 2>/dev/null || true
killall -HUP mDNSResponder 2>/dev/null || true
exit 0
