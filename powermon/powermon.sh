#!/bin/sh
# powermon: polls "ubus call mcu status" and notifies (SMS / e-mail) when
# external power is lost or restored, and once when the battery goes below a threshold.
# Started by /etc/init.d/powermon (procd). Configuration: /etc/config/powermon

export PATH=/usr/sbin:/usr/bin:/sbin:/bin
. /usr/share/libubox/jshn.sh
. "${0%/*}/powermon-notify.sh"

log() { logger -t powermon "$*"; }

POLL=$(uci -q get powermon.main.poll_seconds)
case "$POLL" in ''|*[!0-9]*|0) POLL=5 ;; esac
LOW=$(uci -q get powermon.main.low_battery)
case "$LOW" in ''|*[!0-9]*) LOW=20 ;; esac
CHANNELS=""
[ "$(uci -q get powermon.main.sms)" = 1 ] && CHANNELS="sms"
[ "$(uci -q get powermon.main.email)" = 1 ] && CHANNELS="$CHANNELS email"
[ -n "$CHANNELS" ] || log "no channel enabled: events are only logged"

# notify TITLE MESSAGE: in background, e-mail retries must not stop the polling
notify() {
	log "$1: $2"
	[ -n "$CHANNELS" ] && powermon_notify "$CHANNELS" "$1" "$2" &
}

uptime_s() { local up rest; read up rest < /proc/uptime; echo "${up%.*}"; }

duration() {
	local s=$1
	if [ $s -ge 3600 ]; then echo "$((s / 3600))h$((s % 3600 / 60))m"
	elif [ $s -ge 60 ]; then echo "$((s / 60))m$((s % 60))s"
	else echo "${s}s"
	fi
}

# Sets POWER (1 external power, 0 battery) and PERCENT; on failure sets ERR and returns 1
read_mcu() {
	local out
	out=$(ubus -t 10 call mcu status 2>&1) || { ERR="ubus call mcu status: ${out:-no output}"; return 1; }
	json_cleanup
	json_load "$out" 2>/dev/null || { ERR="invalid JSON: $out"; return 1; }
	POWER=""; PERCENT=""
	json_get_var POWER charging_status
	json_get_var PERCENT charge_percent
	case "$POWER" in 0|1) ;; *) ERR="unexpected charging_status: $out"; return 1 ;; esac
	case "$PERCENT" in ''|*[!0-9]*) ERR="unexpected charge_percent: $out"; return 1 ;; esac
}

state=""      # last power state: "" (not read yet), 1 or 0
since=0       # uptime when power was lost
since_exact=0 # 0 when power was already missing at start: the outage lasted longer
low_sent=0
err_sent=0

log "started (poll ${POLL}s, low battery ${LOW}%, channels:${CHANNELS:- none})"

while :; do
	if read_mcu; then
		if [ "$POWER" != "$state" ]; then
			if [ "$POWER" = 0 ]; then
				since=$(uptime_s)
				if [ -z "$state" ]; then
					since_exact=0
					notify "Power lost" "No external power at powermon start. Battery ${PERCENT}%."
				else
					since_exact=1
					notify "Power lost" "External power lost. Battery ${PERCENT}%."
				fi
			elif [ -n "$state" ]; then
				d=$(duration $(( $(uptime_s) - since )))
				[ $since_exact = 1 ] || d="at least $d"
				notify "Power restored" "External power restored after $d. Battery ${PERCENT}%."
				low_sent=0
			else
				log "power present at start, battery ${PERCENT}%"
			fi
			state=$POWER
		fi
		if [ "$POWER" = 0 ] && [ $low_sent = 0 ] && [ "$PERCENT" -lt "$LOW" ]; then
			notify "Low battery" "Battery at ${PERCENT}%, below the ${LOW}% threshold: the router will shut down soon."
			low_sent=1
		fi
	elif [ $err_sent = 0 ]; then
		notify "powermon error" "Cannot read the power status: $ERR"
		err_sent=1
	fi
	sleep "$POLL"
done
