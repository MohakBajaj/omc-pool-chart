#!/bin/bash
# Installs the newest omc-pool-chart release on the VM: verify, back up, swap, health-check, roll back on failure.
# Runs from omc-update.timer. Manual run: sudo /usr/local/bin/omc-update
set -euo pipefail

REPO=MohakBajaj/omc-pool-chart
DIR=/opt/oh-my-cpa
STATE=$DIR/.pool-release
HEALTH=http://127.0.0.1:8080/omc/api/healthz
KEEP_BACKUPS=3

release=$(curl -fsS "https://api.github.com/repos/$REPO/releases/latest" | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')
current=$(cat "$STATE" 2>/dev/null || true)
if [ "$release" = "$current" ]; then echo "up to date ($current)"; exit 0; fi
echo "updating ${current:-unknown} -> $release"

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
base="https://github.com/$REPO/releases/download/$release"
curl -fsSL -o "$tmp/oh-my-cpa_linux_arm64.tar.gz" "$base/oh-my-cpa_linux_arm64.tar.gz"
curl -fsSL -o "$tmp/checksums.txt" "$base/checksums.txt"
(cd "$tmp" && sha256sum -c checksums.txt)
tar xzf "$tmp/oh-my-cpa_linux_arm64.tar.gz" -C "$tmp" oh-my-cpa

# Data is backed up with the binary: migrations are forward-only, so a rollback needs both.
backup="$DIR/backup-$(date +%Y%m%d-%H%M%S)"
systemctl stop oh-my-cpa
mkdir -p "$backup"
cp -a "$DIR/oh-my-cpa" "$DIR/.env" "$DIR/data" "$backup/"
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
rm -rf "$DIR/data"
cp -a "$backup/oh-my-cpa" "$backup/data" "$DIR/"
systemctl start oh-my-cpa
exit 1
