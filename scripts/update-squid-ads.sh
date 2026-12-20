#!/bin/bash
set -euo pipefail

DEST="${HAGEZI_DEST:-/etc/squid/acl/hagezi_pro.domains}"   # HAGEZI_DEST : banc uniquement
NEW="$DEST.new"       # squid.conf ne cite que hagezi_pro.domains → .new et .prev ne sont jamais chargés
PREV="$DEST.prev"     # liste précédente (lien dur), pour retour arrière
URL="${HAGEZI_URL:-https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/pro.plus-onlydomains.txt}"
TMP=$(mktemp)
trap 'rm -f "$TMP" "$NEW"' EXIT

curl -fsSo "$TMP" "$URL"

# R048 (2026-12-20) : écrit dans $NEW, jamais dans $DEST (l'ancienne version réécrivait la liste en place) ;
#   GARDE-FOU 1 (intégrité) : les entrées lues doivent couvrir le compte « # Number of entries: N » de l'en-tête
#   HaGeZi ; en-tête absent = format inconnu = refus (forçage : HAGEZI_SANS_ENTETE=1).
#   Retrait des sous-domaines déjà couverts par un domaine parent : inchangé.
python3 - "$TMP" "$NEW" "$DEST" << 'PYEOF'
import os
import re
import sys

src, dst, actuel = sys.argv[1], sys.argv[2], sys.argv[3]
annonce = None
lues = 0
domains = set()
with open(src) as f:
    for line in f:
        line = line.strip()
        if annonce is None:
            m = re.match(r'#\s*Number of entries:\s*(\d+)', line)
            if m:
                annonce = int(m.group(1))
        if not line or line.startswith("#"):
            continue
        lues += 1
        domains.add(line)

result = []
for domain in domains:
    parts = domain.split(".")
    redundant = False
    for i in range(1, len(parts) - 1):
        if ".".join(parts[i:]) in domains:
            redundant = True
            break
    if not redundant:
        result.append("." + domain)

result.sort()
avant = set()
if os.path.exists(actuel):
    with open(actuel) as f:
        avant = {l.strip() for l in f if l.strip()}
apres = set(result)
print(f"HaGeZi PRO : {annonce if annonce is not None else '?'} annoncées · {lues} lues · {len(result)} déployées"
      f" · +{len(apres - avant)} / −{len(avant - apres)} vs liste précédente")
if annonce is None and os.environ.get("HAGEZI_SANS_ENTETE") != "1":
    sys.exit("liste HaGeZi refusée : en-tête « # Number of entries » absent (format inconnu)"
             " — forçage : HAGEZI_SANS_ENTETE=1")
if annonce is not None and lues < annonce:
    sys.exit(f"liste HaGeZi refusée : incomplète, {lues} entrées pour {annonce} annoncées")
if not result:
    sys.exit("liste HaGeZi refusée : aucun domaine")
with open(dst, "w") as f:
    f.write("\n".join(result) + "\n")
PYEOF

# Bascule atomique (rename) ; squid relit sa config AVANT tout rechargement ; en échec, l'ancienne liste revient
[ -e "$DEST" ] && ln -f "$DEST" "$PREV"
mv -f "$NEW" "$DEST"
restorecon -v "$DEST"
if ! squid -k parse > /dev/null 2>&1; then
    if [ -e "$PREV" ]; then
        mv -f "$PREV" "$DEST"
        restorecon -v "$DEST"
    fi
    echo "liste HaGeZi refusée par squid -k parse : ancienne liste remise" >&2
    exit 1
fi

if systemctl is-active --quiet squid.service; then
    squid -k reconfigure
else
    echo "squid arrêté : nouvelle liste chargée à son prochain démarrage"
fi
