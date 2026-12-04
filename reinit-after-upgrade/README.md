Reinstallation/FW Updates:
-------------

Upon firmware updates, configuration might be lost.
\
You might want to set up a cron job to [reinstall](../reinit-after-upgrade/reinit-after-upgrade.sh) it at the subsequent boot:

    * * * * * [ -f /tmp/reinit_complete ] || /etc/config/reinit-after-upgrade.sh

The script runs once per boot until every step succeeds (the marker lives in `/tmp`, so it never survives an upgrade).
Progress and errors go to the system log: `logread -e reinit-after-upgrade`.

Check that everything the script needs is kept across upgrades with `sysupgrade -l`:
`/etc/config/reinit-after-upgrade.sh`, `/etc/config/sshtunnel`, `/etc/config/sshtunnel_known_hosts`,
`/etc/config/blink_triggerhappy.conf`, the `/etc/config/powermon*` files and `/etc/crontabs/root` (add any missing one to `/etc/sysupgrade.conf`).
