# ACL directory

## hagezi_pro.domains

Ad, tracker, telemetry and malware blocking uses [HaGeZi's Multi PRO++](https://github.com/hagezi/dns-blocklists)
list (`wildcard/pro.plus-onlydomains.txt`, ~260 000 domains, updated upstream several times a day).
`scripts/update-squid-ads.sh` prefixes each entry with `.` (subdomains included) and drops subdomains already
covered by a parent; Squid uses it through `acl ads_block dstdomain "/etc/squid/acl/hagezi_pro.domains"`.

The list itself is generated and is **not** versioned.

---

## Automated update via systemd (recommended)

| File | Role |
|------|------|
| `scripts/update-squid-ads.sh` → `/usr/local/bin/` | download, checks, atomic swap, `squid -k reconfigure` |
| `systemd-units/update-squid-ads.service` | oneshot — **timer-only**, no `[Install]` section (not started at boot) |
| `systemd-units/update-squid-ads.timer` | weekly + up to 1 h random delay, `Persistent=true` |
| `systemd-units/update-squid-ads.service.d/` | `ordre-dns.conf` (after name resolution), `override.conf` (restart on failure), `limite-relances.conf` (start limits) |

The script never rewrites the list in place:
1. the download is checked against the `# Number of entries` header — refused if the header is missing (force with
   `HAGEZI_SANS_ENTETE=1`) or if fewer entries were read than announced;
2. the new list is written to `hagezi_pro.domains.new`, then swapped atomically (previous list kept as `.prev`);
3. `squid -k parse` validates the configuration **before** `squid -k reconfigure`; on failure the previous list is
   put back and Squid is not touched.

### Deploy

```bash
sudo install -m 0755 scripts/update-squid-ads.sh /usr/local/bin/update-squid-ads.sh
sudo cp systemd-units/update-squid-ads.service systemd-units/update-squid-ads.timer /etc/systemd/system/
sudo mkdir -p /etc/systemd/system/update-squid-ads.service.d
sudo cp systemd-units/update-squid-ads.service.d/*.conf /etc/systemd/system/update-squid-ads.service.d/
sudo restorecon -Rv /usr/local/bin/update-squid-ads.sh /etc/systemd/system/update-squid-ads.*
sudo systemctl daemon-reload
sudo systemctl enable --now update-squid-ads.timer      # the timer only — never the service

# Run once to populate the list on first install
sudo systemctl start update-squid-ads.service
```

### Verify

```bash
systemctl list-timers update-squid-ads.timer
systemctl is-enabled update-squid-ads.service           # expected: static
journalctl -u update-squid-ads -n 20 --no-pager | grep -E 'HaGeZi PRO :|refusée'
# expected (French log line): "HaGeZi PRO : N annoncées · N lues · D déployées · +X / −Y vs liste précédente"
wc -l /etc/squid/acl/hagezi_pro.domains
```

---

## File permissions

The list is created by the update service as `root:root`, mode `0644`, SELinux type `squid_conf_t` (`restorecon`
runs after each swap). Squid only needs to read it.

---

## Expected warnings

`squid -k parse` and `squid -k reconfigure` report `WARNING: HTTP requires the use of Via` because `via off` is set
on purpose (privacy): harmless.
