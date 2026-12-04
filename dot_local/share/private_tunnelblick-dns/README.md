# Tunnelblick per-domain resolvers from pushed OpenVPN options

These are Tunnelblick "suffix" hooks that keep a split-horizon DNS name
resolving through the VPN's own DNS server even when another VPN client
(for example NetBird) installs a catch-all resolver.

- `up-suffix.sh` runs as root from `client.up.tunnelblick.sh` **after**
  Tunnelblick applies the VPN DNS. It reads OpenVPN's `foreign_option_N`
  variables, extracts `dhcp-option DNS/DNS6` and
  `dhcp-option DOMAIN/DOMAIN-SEARCH/DOMAIN-ROUTE`, and writes
  `/etc/resolver/<domain>` with `search_order 1`.
- `down-suffix.sh` runs as root from `client.down.tunnelblick.sh` and removes
  exactly the files listed in its manifest.

They do not replace Tunnelblick's standard DNS scripts, so Tunnelblick keeps
handling its own DNS/SMB state.

## How chezmoi installs this

The canonical scripts live here in the chezmoi source:

```
dot_local/share/private_tunnelblick-dns/private_executable_up-suffix.sh
dot_local/share/private_tunnelblick-dns/private_executable_down-suffix.sh
```

which become:

```
~/.local/share/tunnelblick-dns/up-suffix.sh
~/.local/share/tunnelblick-dns/down-suffix.sh
```

`run_after_install-tunnelblick-dns-hooks.sh.tmpl` copies them into:

```
~/Library/Application Support/Tunnelblick/Configurations/Home.tblk/Contents/Resources/
```

on every `chezmoi apply`, if that configuration exists. It installs them as
`0700` but deliberately does not manage the Tunnelblick directories, so their
existing `0750` permissions are untouched.

When Tunnelblick next connects it re-shadows the configuration and secures
the `.sh` files as `root:wheel` with mode `0700` before running them.

Set `TUNNELBLICK_CONFIG_NAME` to use a different configuration, for example:

```bash
TUNNELBLICK_CONFIG_NAME=Work chezmoi apply
```

## Manual install / refresh

```bash
RES="$HOME/Library/Application Support/Tunnelblick/Configurations/Home.tblk/Contents/Resources"

install -m 700 ~/.local/share/tunnelblick-dns/up-suffix.sh   "$RES/up-suffix.sh"
install -m 700 ~/.local/share/tunnelblick-dns/down-suffix.sh "$RES/down-suffix.sh"
```

Then reconnect the VPN so the shadow copy is regenerated.

## Test the parser without touching DNS

```bash
DRY_RUN=1 \
TUNNELBLICK_CONFIG_FOLDER="$RES" \
foreign_option_1='dhcp-option DNS 172.20.16.1' \
foreign_option_2='dhcp-option DOMAIN mamux.org' \
foreign_option_3='dhcp-option DOMAIN-SEARCH mamux.org' \
foreign_option_4='dhcp-option DOMAIN-ROUTE mamux.org' \
~/.local/share/tunnelblick-dns/up-suffix.sh
```

Expected:

```
tunnelblick-dns: nameservers = 172.20.16.1
tunnelblick-dns: domains     = mamux.org
```

## Verify after reconnecting

```bash
cat /etc/resolver/mamux.org
scutil --dns | grep -A6 mamux.org
dscacheutil -q host -a name nas.mamux.org
```

The VPN's OpenVPN log also records the hook output. Look for:

```
Start of output from up-suffix.sh
tunnelblick-dns: mamux.org -> 172.20.16.1
```

## Caveats

- The hooks only run when the configuration uses "Set nameserver". If you
  switch to "Do not set nameserver", Tunnelblick will not call them.
- `DOMAIN-ROUTE` is ignored by Tunnelblick's own DNS logic, but these scripts
  parse it too, so the result is the same.
- If the server pushes a DNS server but no domain, nothing is created. Set
  `TUNNELBLICK_RESOLVER_DOMAINS="mamux.org ..."` to restrict which pushed
  domains get pinned.
- On an unclean shutdown the down script may not run; the next `up-suffix.sh`
  cleans up the old manifest and recreates the files.
- If you previously created a static `/etc/resolver/mamux.org`, remove it
  before using these hooks, otherwise the hook takes it over and removes it
  on disconnect.
