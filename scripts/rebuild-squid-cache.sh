#!/bin/bash
# rebuild-squid-cache.sh — recreate a corrupted Squid cache directory (Tumbleweed / SELinux).
#
# Symptom this fixes: Squid workers crash-loop on start (signal 6 / assertion in
#   Store::Controller::peekAtLocal during RebuildState) because swap.state or cached
#   objects are corrupted. The proxy port (:10000) then hangs / times out while direct
#   networking and DNS are fine. Disk I/O is healthy (no hardware error).
#   Observed 2026-07-24: 863 aborts accumulated since 2026-06-20, amplified by the daily
#   `squid -k rotate` from logrotate hitting the corrupted diskd store.
#
# What it does: stops Squid, PRESERVES the corrupted cache as evidence (mv, never rm),
#   recreates the dir identical to the package, rebuilds the cache structure, fixes owner
#   and — critically on SELinux — restores the squid_cache_t context, then restarts and
#   verifies. The evidence dir is left in place for post-mortem; delete it yourself once done.
#
# Usage:  sudo bash scripts/rebuild-squid-cache.sh
# Rollback (re-instates the corrupted cache — the crash loop WILL resume, evidence only):
#   sudo systemctl stop squid && sudo rm -rf /var/cache/squid \
#     && sudo mv /var/cache/squid.corrupt-YYYYMMDD /var/cache/squid \
#     && sudo systemctl start squid
set -euo pipefail

CACHE=/var/cache/squid
EVIDENCE="${CACHE}.corrupt-$(date +%Y%m%d)"

if [[ $EUID -ne 0 ]]; then
  echo "Must run as root (sudo)." >&2
  exit 1
fi

if [[ -e "$EVIDENCE" ]]; then
  echo "Evidence dir $EVIDENCE already exists — resolve it first (rename or delete)." >&2
  exit 1
fi

echo "This will WIPE the Squid cache (kept as $EVIDENCE for post-mortem). Ctrl-C to abort."
read -r -p "Proceed? [y/N] " ans
[[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "Aborted."; exit 1; }

# 1. Stop Squid
systemctl stop squid

# 2. Preserve the corrupted cache as evidence (NEVER rm — analyse then delete manually)
mv "$CACHE" "$EVIDENCE"

# 3. Recreate the dir strictly identical to the package (mode 750, squid:root)
install -d -m 750 -o squid -g root "$CACHE"

# 4. Rebuild the cache structure (run as root here; step 5 fixes ownership)
squid -z

# 5. squid -z run as root leaves root-owned files -> hand them back to squid
chown -R squid:squid "$CACHE"

# 6. ⚠ MANDATORY on Tumbleweed SELinux: a hand-recreated dir gets var_t instead of
#    squid_cache_t -> "UFSSwapDir::openLog: (13) Permission denied" even as root
#    (MAC denial ignores the UID) -> misleading FATAL crash loop.
restorecon -Rv "$CACHE"

# 7. Start and verify
systemctl start squid
sleep 2
echo "--- verification ---"
crashes=$(journalctl -u squid --since '-2 min' --no-pager | grep -cE 'exited|FATAL' || true)
echo "squid crashes/FATAL in last 2 min (expect 0): $crashes"
ss -tln | grep ':10000' && echo "listener :10000 OK" || echo "WARNING: :10000 not listening"
echo -n "proxy HTTPS test (expect 200): "
curl -x http://127.0.0.1:10000 -sI -o /dev/null -w '%{http_code}\n' https://example.com || true
echo "Done. Evidence kept at $EVIDENCE — analyse, then remove it manually."
