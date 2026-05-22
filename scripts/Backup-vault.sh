#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="vault"
POD="vault-0"
DATE=$(date +"%Y-%m-%d-%H-%M")
BACKUP_NAME="vault-backup-$DATE.snap"

ROOT_TOKEN=$(jq -r '.root_token' ../vault/vault-init.json)

kubectl exec -n "$NAMESPACE" "$POD" -- sh -c \
"export VAULT_ADDR=http://127.0.0.1:8200; export VAULT_TOKEN='$ROOT_TOKEN'; vault operator raft snapshot save /tmp/$BACKUP_NAME"

kubectl cp "$NAMESPACE/$POD:/tmp/$BACKUP_NAME" "../vault/backups/$BACKUP_NAME"

echo "Backup created: ../vault/backups/$BACKUP_NAME"