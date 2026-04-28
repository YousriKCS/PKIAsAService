#!/usr/bin/env bash
set -euo pipefail

VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"
PKI_MOUNT="${PKI_MOUNT:-pki_int}"
THRESHOLD_DAYS="${THRESHOLD_DAYS:-5}"
VAULT_INIT_FILE="${VAULT_INIT_FILE:-vault/vault-init.json}"

echo "Fetching ACTIVE certificates from Vault..."
echo

if [[ ! -f "$VAULT_INIT_FILE" ]]; then
  echo "ERROR: Vault init file not found: $VAULT_INIT_FILE"
  exit 1
fi

ROOT_TOKEN=$(jq -r '.root_token' "$VAULT_INIT_FILE")

if [[ -z "$ROOT_TOKEN" || "$ROOT_TOKEN" == "null" ]]; then
  echo "ERROR: root_token not found in $VAULT_INIT_FILE"
  exit 1
fi

vault_exec() {
  local command="$1"

  kubectl exec -n "$VAULT_NAMESPACE" "$VAULT_POD" -- sh -c "
    export VAULT_ADDR='http://127.0.0.1:8200'
    export VAULT_TOKEN='$ROOT_TOKEN'
    $command
  "
}

date_to_seconds() {
  local input_date="$1"

  # macOS / BSD date
  if date -j -f "%b %e %T %Y %Z" "$input_date" "+%s" >/dev/null 2>&1; then
    date -j -f "%b %e %T %Y %Z" "$input_date" "+%s"
  # Linux / GNU date
  else
    date -d "$input_date" "+%s"
  fi
}

CERT_SERIALS=$(vault_exec "vault list -format=json ${PKI_MOUNT}/certs" | jq -r '.[]')

REVOKED_SERIALS=$(
  vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" 2>/dev/null \
  | jq -r '.[]?' 2>/dev/null || true
)

ACTIVE_COUNT=0

for serial in $CERT_SERIALS; do
  if echo "$REVOKED_SERIALS" | grep -Fxq "$serial"; then
    continue
  fi

  CERT_JSON=$(vault_exec "vault read -format=json ${PKI_MOUNT}/cert/${serial}")
  CERT_PEM=$(echo "$CERT_JSON" | jq -r '.data.certificate // empty')

  if [[ -z "$CERT_PEM" ]]; then
    continue
  fi

  CN=$(echo "$CERT_PEM" | openssl x509 -noout -subject | sed -n 's/.*CN[[:space:]]*=[[:space:]]*//p' | sed 's#/$##')
  EXPIRY_DATE=$(echo "$CERT_PEM" | openssl x509 -noout -enddate | cut -d= -f2)

  EXPIRY_SECONDS=$(date_to_seconds "$EXPIRY_DATE")
  NOW_SECONDS=$(date +%s)
  DIFF_DAYS=$(( (EXPIRY_SECONDS - NOW_SECONDS) / 86400 ))

  ACTIVE_COUNT=$((ACTIVE_COUNT + 1))

  echo "-----------------------------------"
  echo "Serial: $serial"
  echo "CN: ${CN:-unknown}"
  echo "Expires: $EXPIRY_DATE"
  echo "Days left: $DIFF_DAYS"
  echo "Status: active"

  if [[ "$DIFF_DAYS" -lt "$THRESHOLD_DAYS" ]]; then
    echo "ALERT: Certificate expires soon"
  else
    echo "OK: Certificate is still valid"
  fi

  echo
done

echo "Total active certificates: $ACTIVE_COUNT"