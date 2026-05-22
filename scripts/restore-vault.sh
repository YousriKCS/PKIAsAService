#!/usr/bin/env bash
set -euo pipefail

BACKUP_FILE="${1:-}"

if [[ -z "$BACKUP_FILE" ]]; then
  echo "Usage: ./restore-vault.sh <backup-file>"
  exit 1
fi

NAMESPACE="vault"
POD="vault-0"

ROOT_TOKEN=$(jq -r '.root_token' ../vault/vault-init.json)

kubectl cp "$BACKUP_FILE" "$NAMESPACE/$POD:/tmp/restore.snap"

kubectl exec -n "$NAMESPACE" "$POD" -- sh -c \
"export VAULT_ADDR=http://127.0.0.1:8200; export VAULT_TOKEN='$ROOT_TOKEN'; vault operator raft snapshot restore -force /tmp/restore.snap"

echo "Restore completed from: $BACKUP_FILE"