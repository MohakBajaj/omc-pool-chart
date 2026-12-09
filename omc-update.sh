#!/bin/bash
# Installs the newest omc-pool-chart release on the VM: verify, back up, swap, health-check, roll back on failure.
# Runs from omc-update.timer. Manual run: sudo /usr/local/bin/omc-update
set -euo pipefail

REPO=MohakBajaj/omc-pool-chart
DIR=/opt/oh-my-cpa
STATE=$DIR/.pool-release
HEALTH=http://127.0.0.1:8080/omc/api/healthz
KEEP_BACKUPS=1  # ponytail: 1 backup; a 7G disk can't hold more (a DB copy is ~300M+)

release=$(curl -fsS "https://api.github.com/repos/$REPO/releases/latest" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')
current=$(cat "$STATE" 2>/dev/null || true)
if [ "$release" = "$current" ]; then echo "up to date ($current)"; exit 0; fi
echo "updating ${current:-unknown} -> $release"

tmp=$(mktemp -d)
# Whatever fails below, never leave OMC stopped.
trap 'rm -rf "$tmp"; systemctl is-active -q oh-my-cpa || systemctl start oh-my-cpa' EXIT
base="https://github.com/$REPO/releases/download/$release"
curl -fsSL -o "$tmp/oh-my-cpa_linux_arm64.tar.gz" "$base/oh-my-cpa_linux_arm64.tar.gz"
curl -fsSL -o "$tmp/checksums.txt" "$base/checksums.txt"
(cd "$tmp" && sha256sum -c checksums.txt)
tar xzf "$tmp/oh-my-cpa_linux_arm64.tar.gz" -C "$tmp" oh-my-cpa

# Data is backed up with the binary: migrations are forward-only, so a rollback needs both.
# Prune before copying so old backups never fill the disk. data/backups (OMC's own) is skipped.
ls -1dt "$DIR"/backup-* 2>/dev/null | tail -n +$KEEP_BACKUPS | xargs -r rm -rf
need=$(( $(du -sk --exclude=backups "$DIR/data" | cut -f1) + 300000 ))
avail=$(df -k --output=avail "$DIR" | tail -1)
if [ "$avail" -lt "$need" ]; then echo "not enough disk: ${avail}K free, ${need}K needed" >&2; exit 1; fi
backup="$DIR/backup-$(date +%Y%m%d-%H%M%S)"
systemctl stop oh-my-cpa
mkdir -p "$backup/data"
cp -a "$DIR/oh-my-cpa" "$DIR/.env" "$backup/"
find "$DIR/data" -mindepth 1 -maxdepth 1 ! -name backups -exec cp -a {} "$backup/data/" \;
install -m 755 -o omc -g omc "$tmp/oh-my-cpa" "$DIR/oh-my-cpa"
systemctl start oh-my-cpa

for _ in $(seq 1 30); do
  if curl -fsS "$HEALTH" 2>/dev/null | grep -q '"status":"ok"'; then
    echo "$release" > "$STATE"
    echo "updated to $release"
    ls -1dt "$DIR"/backup-* | tail -n +$((KEEP_BACKUPS + 1)) | xargs -r rm -rf
    exit 0
  fi
  sleep 2
done

echo "health check failed, rolling back to $backup" >&2
systemctl stop oh-my-cpa
find "$DIR/data" -mindepth 1 -maxdepth 1 ! -name backups -exec rm -rf {} +
cp -a "$backup/oh-my-cpa" "$DIR/"
cp -a "$backup/data/." "$DIR/data/"
systemctl start oh-my-cpa
exit 1
