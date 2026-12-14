#!/usr/bin/env bash
# scripts/backup.sh: Raft snapshots of vault-s and the cluster, a pg_dump of
# marigold, plus .secrets, into backups/<timestamp>/ (0700). Scoped tokens only: ansible-seal and
# ansible-platform hold sys/storage/raft/snapshot read (bootstrap policies).
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"

dest="backups/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$dest"
chmod 700 backups "$dest"
vault_node vault-s
vault_token ansible-seal
vault operator raft snapshot save "$dest/vault-s.snap"
unset VAULT_TOKEN
vault_active
vault_token ansible-platform
vault operator raft snapshot save "$dest/cluster.snap"
unset VAULT_TOKEN
# Marigold's database: a logical dump as the postgres OS user over the local
# socket (peer auth, no password on that path).
if [ "$(vhs_container_state vhs-postgres)" = running ]; then
  podman exec -u postgres vhs-postgres pg_dump -d marigold >"$dest/marigold.sql"
  chmod 600 "$dest/marigold.sql"
fi
# Not .secrets/legacy (credentials of a cluster clean-slate removed) and not
# Terraform's provider cache (a re-downloadable binary).
tar -C "$VHS_ROOT" --exclude '.secrets/legacy' --exclude '*/.terraform' -czf "$dest/secrets.tgz" .secrets
echo "backup: $dest (vault-s.snap, cluster.snap, marigold.sql, secrets.tgz)"
du -sh "$dest" | awk '{print "backup: " $1}'
