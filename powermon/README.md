# powermon

Notifies by SMS and/or e-mail when the XE300 loses or regains external power.

It polls `ubus call mcu status` (the MCU refreshes it about every 15 seconds; no ubus event is sent):
`charging_status` is `1` with external power (even with the battery full) and `0` on battery.

| Event | Notification |
|---|---|
| Service start without external power | "Power lost" |
| External power lost | "Power lost", with battery % |
| External power restored | "Power restored", with outage duration and battery % |
| On battery, below `low_battery` % | "Low battery", once until power comes back |
| `ubus call mcu status` fails or answers unexpectedly | "powermon error", once until the service restarts |

Every change is notified, short outages included. Nothing is written to flash.

## Configuration

`/etc/config/powermon` (see [powermon.uci](./powermon.uci)):

- `enabled`: `1` to run the service
- `poll_seconds`: seconds between two reads of `mcu status` (default 5)
- `low_battery`: battery % for the "low battery" notification (default 20)
- `sms`, `email`: channels, used for every event
- `list phone_numbers`, `list emails`: recipients; when a list is missing the one of the GUI
  "SMS Forwarding" settings (`glforward`) is used. The `glforward` enable switches are ignored.

### Recipients

Recipients are read at every notification: no restart is needed after changing them.

**Option A: own lists.** These are used by powermon only, and don't change the SMS forwarding:

    uci add_list powermon.main.phone_numbers='+39XXXXXXXXXX'
    uci add_list powermon.main.emails='me@example.com'
    uci commit powermon

Remove one with `uci del_list powermon.main.phone_numbers='+39XXXXXXXXXX'`, or all of them with
`uci delete powermon.main.phone_numbers` (then `uci commit powermon`).

**Option B: the GUI "SMS Forwarding" lists.** Enter the phone numbers and e-mail addresses there.
powermon uses them when its own list of the same kind is missing, even with forwarding disabled
(`glforward.phone.enable` / `glforward.email.enable` are ignored).

Check what is configured:

    uci -q show powermon; uci -q show glforward

### SMS

SMS go through the stock `sendsms`, which queues them for smstools (`/etc/spool/sms/outgoing/`).
They need a SIM able to send SMS.

- Write numbers in international format (`+39...`): numbers without `+` are sent as `National`.
- Numbers matching the router's own SIM number, and too short ones (as in the stock `/etc/forward`), are skipped.
- `sms queued` in the log only means queued: delivery problems show up in `/etc/spool/sms/failed/`
  and in `logread -e smsd`.

To disable SMS: `uci set powermon.main.sms=0 && uci commit powermon && reload_config`.

### E-mail

E-mails go through `ssmtp`, using the SMTP account of `/etc/ssmtp/ssmtp.conf`. Configure that account
in the e-mail section of the GUI "SMS Forwarding" settings (SMTP server, port, user, password).
The sender address is the `AuthUser` of that file. Each e-mail is tried up to 10 times, one minute apart: at boot powermon can start before the Internet connection is up.

Check the account:

    grep -E '^(mailhub|AuthUser|UseTLS|UseSTARTTLS)' /etc/ssmtp/ssmtp.conf

To disable e-mail: `uci set powermon.main.email=0 && uci commit powermon && reload_config`.

## Installation

    BASE=https://raw.githubusercontent.com/davidedg/openwrt-gl-inet-customisations/main/powermon
    wget -O /etc/config/powermon          $BASE/powermon.uci
    wget -O /etc/config/powermon.sh       $BASE/powermon.sh
    wget -O /etc/config/powermon-notify.sh $BASE/powermon-notify.sh
    wget -O /etc/config/powermon.init     $BASE/powermon.init
    chmod +x /etc/config/powermon.sh /etc/config/powermon-notify.sh /etc/config/powermon.init
    cp /etc/config/powermon.init /etc/init.d/powermon
    /etc/init.d/powermon enable
    /etc/init.d/powermon start

Edit `/etc/config/powermon`, then `uci commit powermon && reload_config` (or `/etc/init.d/powermon restart`).

All the files live in `/etc/config`, kept across firmware upgrades; [reinit-after-upgrade](../reinit-after-upgrade/)
reinstalls `/etc/init.d/powermon` from `/etc/config/powermon.init`.

## Testing

Send a notification without waiting for an outage (one channel at a time, to tell them apart):

    /etc/config/powermon-notify.sh sms "Test" "powermon sms test"
    /etc/config/powermon-notify.sh email "Test" "powermon e-mail test"

`sms: no recipients` / `email: no recipients` in the log means that neither the powermon list nor
the "SMS Forwarding" one has any entry (see [Recipients](#recipients)).

Log:

    logread -e powermon
