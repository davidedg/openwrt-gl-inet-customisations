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

E-mails go through `ssmtp` (configured by the GUI e-mail forwarding, sender taken from `AuthUser`
in `/etc/ssmtp/ssmtp.conf`), 3 tries one minute apart. SMS go through `sendsms` (queued by smstools).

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

Send a notification without waiting for an outage:

    /etc/config/powermon-notify.sh "sms email" "Test" "powermon test"

Log:

    logread -e powermon
