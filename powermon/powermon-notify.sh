#!/bin/sh
# powermon_notify CHANNELS TITLE MESSAGE
#   CHANNELS: "sms", "email" or "sms email"
#   SMS text: "[hostname] TITLE: MESSAGE"; e-mail subject "[hostname] TITLE", body MESSAGE.
# Recipients: powermon.main.phone_numbers / powermon.main.emails,
# falling back to the glforward lists (GUI "SMS Forwarding") when missing.
# The glforward enable switches are ignored: the caller decides the channels.
#
# Sourced by powermon.sh; can also be run directly for testing:
#   /etc/config/powermon-notify.sh "sms email" "Test" "Hello"

EMAIL_TRIES=10
EMAIL_RETRY_SECONDS=60

pn_log() { logger -t powermon "$*"; }

# Phone numbers to text, one per line.
# Same filtering as the stock /etc/forward: the router's own SIM numbers and too short numbers are skipped.
pn_numbers() {
	local list bus iface own num
	list=$(uci -q get powermon.main.phone_numbers)
	[ -n "$list" ] || list=$(uci -q get glforward.phone.phone_numbers)
	[ -n "$list" ] || return 0

	. /lib/functions/modem.sh
	bus=$(get_modem_bus)
	case "$bus" in
		*:*) iface="modem_${bus%%:*}" ;;
		*)   iface="modem_$(echo "$bus" | tr '.-' '__')" ;;
	esac
	own="$(uci -q get "glmodem.${iface}_dual_sim1.phone_number") $(uci -q get "glmodem.${iface}_dual_sim2.phone_number")"
	case "$own" in
		*[0-9]*) ;;
		*) own=$(gl_modem -B "$bus" AT AT+CNUM 2>/dev/null) ;;
	esac

	for num in $list; do
		case "$own" in *"${num#+}"*) continue ;; esac
		case "$num" in
			+*) [ ${#num} -gt 7 ] || continue ;;
			*)  [ ${#num} -gt 4 ] || continue ;;
		esac
		echo "$num"
	done
}

pn_emails() {
	local list
	list=$(uci -q get powermon.main.emails)
	[ -n "$list" ] || list=$(uci -q get glforward.email.emails)
	echo $list
}

# pn_send_email "TO1 TO2..." SUBJECT BODY: retries, so it can block for a few minutes
pn_send_email() {
	local to="$1" subject="$2" body="$3" sender try=1
	sender=$(grep '^AuthUser' /etc/ssmtp/ssmtp.conf 2>/dev/null | grep -Eo '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+' | head -n 1)
	while :; do
		if printf 'From: %s\nTo: %s\nSubject: %s\nContent-Type: text/plain; charset=UTF-8\n\n%s\n' \
			"$sender" "$(echo $to | sed 's/ /, /g')" "$subject" "$body" | ssmtp $to; then
			pn_log "email sent to $to: $subject"
			return 0
		fi
		if [ $try -ge $EMAIL_TRIES ]; then
			pn_log "email to $to failed after $try tries: $subject"
			return 1
		fi
		pn_log "email to $to failed (try $try/$EMAIL_TRIES), retrying in ${EMAIL_RETRY_SECONDS}s"
		try=$((try + 1))
		sleep $EMAIL_RETRY_SECONDS
	done
}

powermon_notify() {
	local channels="$1" title="$2" msg="$3" host ch numbers emails rc=0
	host=$(uci -q get system.@system[0].hostname)
	title="${host:+[$host] }$title"
	for ch in $channels; do
		case "$ch" in
			sms)
				numbers=$(pn_numbers | tr '\n' ' ')
				numbers=${numbers% }
				if [ -z "$numbers" ]; then
					pn_log "sms: no recipients"; rc=1
				elif sendsms "$numbers" "$title: $msg" international; then
					pn_log "sms queued for $numbers: $title"
				else
					pn_log "sms to $numbers failed: $title"; rc=1
				fi
				;;
			email)
				emails=$(pn_emails)
				if [ -z "$emails" ]; then
					pn_log "email: no recipients"; rc=1
				else
					pn_send_email "$emails" "$title" "$msg" || rc=1
				fi
				;;
			*)
				pn_log "unknown channel: $ch"; rc=1
				;;
		esac
	done
	return $rc
}

if [ "${0##*/}" = powermon-notify.sh ]; then
	export PATH=/usr/sbin:/usr/bin:/sbin:/bin
	if [ $# -ne 3 ]; then
		echo "Usage: $0 \"sms|email|sms email\" TITLE MESSAGE" >&2
		exit 1
	fi
	powermon_notify "$@"
fi
