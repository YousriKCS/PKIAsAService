#!/usr/bin/env bash
set -euo pipefail

# =========================
# Config
# =========================
KUBECONFIG_PATH="${KUBECONFIG_PATH:-../terraform/kubeconfig.yaml}"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"
VAULT_INIT_FILE="${VAULT_INIT_FILE:-../vault/vault-init.json}"
PKI_MOUNT="${PKI_MOUNT:-pki_int}"

# Optional: allow passing number directly
SELECTED_INDEX="${1:-}"

# =========================
# Helpers
# =========================
write_step() {
  echo
  echo "==== $1 ===="
}

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Command '$1' not found."
}

get_root_token() {
  [[ -f "$VAULT_INIT_FILE" ]] || fail "Vault init file not found: $VAULT_INIT_FILE"

  local token
  token="$(jq -r '.root_token' "$VAULT_INIT_FILE")"

  [[ -n "$token" && "$token" != "null" ]] || fail "root_token not found in $VAULT_INIT_FILE"
  echo "$token"
}

vault_exec() {
  local vault_cmd="$1"
  local root_token
  root_token="$(get_root_token)"

  kubectl exec -n "$VAULT_NAMESPACE" "$VAULT_POD" -- sh -c "
    export VAULT_ADDR='http://127.0.0.1:8200'
    export VAULT_TOKEN='$root_token'
    $vault_cmd
  "
}

# =========================
# Start
# =========================
write_step "Checking prerequisites"
require_command kubectl
require_command jq
require_command realpath

[[ -f "$KUBECONFIG_PATH" ]] || fail "Kubeconfig not found: $KUBECONFIG_PATH"
export KUBECONFIG
KUBECONFIG="$(realpath "$KUBECONFIG_PATH")"

write_step "Checking Kubernetes connectivity"
kubectl get nodes >/dev/null
kubectl get nodes

write_step "Checking Vault pod"
kubectl get pod "$VAULT_POD" -n "$VAULT_NAMESPACE" >/dev/null || fail "Vault pod '$VAULT_POD' not found in namespace '$VAULT_NAMESPACE'"

write_step "Fetching issued certificate serial numbers"
CERT_SERIALS=()
while IFS= read -r line; do
  [[ -n "$line" ]] && CERT_SERIALS+=("$line")
done < <(vault_exec "vault list -format=json ${PKI_MOUNT}/certs" | jq -r '.[]')

[[ ${#CERT_SERIALS[@]} -gt 0 ]] || fail "No certificates found in mount '${PKI_MOUNT}'"

write_step "Fetching revoked certificate serial numbers"
REVOKED_SERIALS_JSON="$(vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" || true)"

REVOKED_SERIALS=()
if [[ -n "$REVOKED_SERIALS_JSON" ]]; then
  while IFS= read -r line; do
    [[ -n "$line" ]] && REVOKED_SERIALS+=("$line")
  done < <(echo "$REVOKED_SERIALS_JSON" | jq -r '.[]?' 2>/dev/null || true)
fi

AVAILABLE_CERTS=()
for cert in "${CERT_SERIALS[@]}"; do
  is_revoked=false

  for revoked in "${REVOKED_SERIALS[@]}"; do
    if [[ "$cert" == "$revoked" ]]; then
      is_revoked=true
      break
    fi
  done

  if [[ "$is_revoked" == false ]]; then
    AVAILABLE_CERTS+=("$cert")
  fi
done

[[ ${#AVAILABLE_CERTS[@]} -gt 0 ]] || fail "No non-revoked certificates available in mount '${PKI_MOUNT}'"

echo "Available non-revoked certificates:"
for i in "${!AVAILABLE_CERTS[@]}"; do
  printf "%d) %s\n" "$((i + 1))" "${AVAILABLE_CERTS[$i]}"
done

if [[ -z "$SELECTED_INDEX" ]]; then
  echo
  read -rp "Enter the number of the certificate to revoke: " SELECTED_INDEX
fi

[[ "$SELECTED_INDEX" =~ ^[0-9]+$ ]] || fail "Please provide a valid number."
(( SELECTED_INDEX >= 1 && SELECTED_INDEX <= ${#AVAILABLE_CERTS[@]} )) || fail "Selection out of range."

SERIAL_NUMBER="${AVAILABLE_CERTS[$((SELECTED_INDEX - 1))]}"

echo
echo "Selected certificate:"
echo "Serial Number: $SERIAL_NUMBER"

write_step "Reading certificate details"
CERT_DETAILS="$(vault_exec "vault read -format=json ${PKI_MOUNT}/cert/${SERIAL_NUMBER}")" || fail "Could not read certificate details for '$SERIAL_NUMBER'"

REVOCATION_TIME="$(echo "$CERT_DETAILS" | jq -r '.data.revocation_time // 0')"
if [[ "$REVOCATION_TIME" != "0" ]]; then
  fail "Certificate '$SERIAL_NUMBER' is already revoked."
fi

echo "$CERT_DETAILS" | jq -r '
  .data |
  "serial_number: \(.serial_number // "n/a")",
  "revocation_time: \(.revocation_time // "n/a")",
  "revocation_time_rfc3339: \(.revocation_time_rfc3339 // "n/a")",
  "",
  "certificate:",
  (.certificate // "")
'

echo
read -rp "Are you sure you want to revoke this certificate? [y/N]: " CONFIRM
case "$CONFIRM" in
  y|Y|yes|YES) ;;
  *) echo "Aborted."; exit 0 ;;
esac

write_step "Revoking certificate"
vault_exec "vault write ${PKI_MOUNT}/revoke serial_number='${SERIAL_NUMBER}'"

write_step "Verifying revoked certificate list"
REVOKED_LIST="$(vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" || true)"

echo "$REVOKED_LIST" | jq -r '.[]?' 2>/dev/null || true

echo "$REVOKED_LIST" | grep -Fq "$SERIAL_NUMBER" || fail "Serial number '$SERIAL_NUMBER' not found in revoked certificate list"

write_step "Done"
echo "Certificate successfully revoked."
echo "Serial Number: $SERIAL_NUMBER"