#!/bin/sh
# Reinstalls the packages and reapplies the customisations lost after a firmware upgrade.
# Meant to be run by cron every minute until it succeeds (see README.md).
# Every step is idempotent: running the script again is always safe.

export PATH=/usr/sbin:/usr/bin:/sbin:/bin

SSHTUNNELPROFILE="cloudserver"
FORWARD_URL="https://raw.githubusercontent.com/davidedg/openwrt-gl-inet-customisations/main/sms-actions/forward"
MARKER=/tmp/reinit_complete   # /tmp is emptied at every boot: the marker can never survive an upgrade
LOCK=/tmp/reinit.lock

[ -f "$MARKER" ] && exit 0
mkdir "$LOCK" 2>/dev/null || exit 0   # a previous run (started by cron) is still going
trap 'rmdir "$LOCK"' EXIT

ERRORS=0
log() { logger -t reinit-after-upgrade "$*"; echo "$*"; }
err() { log "ERROR: $*"; ERRORS=$((ERRORS + 1)); }

is_installed() {
  # Matches "Status: install user installed", not "... not-installed" nor "deinstall ..."
  opkg status "$1" | grep -q '^Status:.* installed$'
}

UPDATED=false
# ensure_installed PKG...: installs whichever of PKG... is missing.
# Sets NEWLY=true when it had something to install.
ensure_installed() {
  missing=""
  for pkg in "$@"; do
    is_installed "$pkg" || missing="$missing $pkg"
  done
  NEWLY=false
  [ -z "$missing" ] && return 0
  NEWLY=true
  if ! $UPDATED; then
    opkg update || log "opkg update reported errors"
    UPDATED=true
  fi
  log "installing:$missing"
  opkg install $missing
}

# known_hosts lines whose host field (comma separated list) contains / does not contain $1
kh_with()    { awk -v k="$1" '{ n = split($1, a, ","); for (i = 1; i <= n; i++) if (a[i] == k) { print; next } }' "$2"; }
kh_without() { awk -v k="$1" '{ n = split($1, a, ","); for (i = 1; i <= n; i++) if (a[i] == k) next; print }' "$2"; }

setup_sshtunnel() {
  ensure_installed sshtunnel || return 1
  restart=$NEWLY

  h=$(uci -q get "sshtunnel.$SSHTUNNELPROFILE.hostname") || { log "no hostname in sshtunnel.$SSHTUNNELPROFILE"; return 1; }
  p=$(uci -q get "sshtunnel.$SSHTUNNELPROFILE.port") || p=22
  if [ "$p" = 22 ]; then key="$h"; else key="[$h]:$p"; fi

  new=$(kh_with "$key" /etc/config/sshtunnel_known_hosts)
  [ -n "$new" ] || { log "no host key for $key in /etc/config/sshtunnel_known_hosts"; return 1; }

  kh=/root/.ssh/known_hosts
  mkdir -p /root/.ssh && chmod 700 /root/.ssh
  touch "$kh"
  { kh_without "$key" "$kh"; echo "$new"; } > "$kh.new" || return 1
  if cmp -s "$kh" "$kh.new"; then
    rm -f "$kh.new"
  else
    mv -f "$kh.new" "$kh" || return 1
    restart=true
  fi

  if $restart; then
    /etc/init.d/sshtunnel enable
    /etc/init.d/sshtunnel restart
  fi
}

setup_f2fs() {
  ensure_installed kmod-fs-f2fs f2fs-tools || return 1
  $NEWLY || return 0
  modprobe f2fs 2>/dev/null
  block detect | uci import fstab || return 1
  uci set fstab.@mount[-1].enabled='1' || return 1
  uci commit fstab || return 1
  /etc/init.d/fstab boot
}

setup_smsforward() {
  [ -f /etc/forward-original ] && return 0
  [ -f /etc/forward ] || { log "/etc/forward not found"; return 1; }
  if ! wget -q -O /etc/forward.new "$FORWARD_URL" || [ ! -s /etc/forward.new ]; then
    log "download failed: $FORWARD_URL"
    rm -f /etc/forward.new
    return 1
  fi
  chmod +x /etc/forward.new || return 1
  cp /etc/forward /etc/forward-original || { log "cannot back up /etc/forward"; return 1; }
  mv -f /etc/forward.new /etc/forward
}

setup_triggerhappy() {
  ensure_installed kmod-usb-hid triggerhappy coreutils-od coreutils-paste || return 1
  src=/etc/config/blink_triggerhappy.conf
  dst=/etc/triggerhappy/triggers.d/blink_triggerhappy.conf
  cmp -s "$src" "$dst" && return 0
  mkdir -p /etc/triggerhappy/triggers.d
  cp -f "$src" "$dst" || return 1
  /etc/init.d/triggerhappy restart
}

setup_powermon() {
  src=/etc/config/powermon.init
  dst=/etc/init.d/powermon
  [ -f "$src" ] || { log "$src not found"; return 1; }
  if ! cmp -s "$src" "$dst"; then
    cp -f "$src" "$dst" && chmod +x "$dst" || return 1
    /etc/init.d/powermon enable
    /etc/init.d/powermon restart
  fi
}

# Remote access first: if anything else fails, the device is still reachable.
setup_sshtunnel        || err "sshtunnel"
ensure_installed htop mc || err "htop/mc"
setup_f2fs             || err "f2fs"
setup_smsforward       || err "sms forward"
setup_triggerhappy     || err "triggerhappy"
setup_powermon         || err "powermon"

if [ "$ERRORS" -eq 0 ]; then
  touch "$MARKER"
  log "reinit complete"
else
  log "$ERRORS step(s) failed, retrying at the next run"
  exit 1
fi
