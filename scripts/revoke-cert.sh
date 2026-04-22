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
PKI_ROLE="${PKI_ROLE:-internal-dot-local}"
COMMON_NAME="${COMMON_NAME:-test-revoke.pki-system.svc}"
CERT_TTL="${CERT_TTL:-1h}"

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

write_step "Checking PKI role"
vault_exec "vault list ${PKI_MOUNT}/roles" | grep -qx "$PKI_ROLE" || fail "PKI role '$PKI_ROLE' not found on mount '${PKI_MOUNT}'"

write_step "Issuing test certificate"
ISSUE_JSON="$(
  vault_exec "vault write -format=json ${PKI_MOUNT}/issue/${PKI_ROLE} common_name='${COMMON_NAME}' ttl='${CERT_TTL}'"
)"

SERIAL_NUMBER="$(echo "$ISSUE_JSON" | jq -r '.data.serial_number')"
CERTIFICATE="$(echo "$ISSUE_JSON" | jq -r '.data.certificate')"

[[ -n "$SERIAL_NUMBER" && "$SERIAL_NUMBER" != "null" ]] || fail "Could not extract serial number from issued certificate"

echo "Issued certificate serial: $SERIAL_NUMBER"

write_step "Revoking certificate"
vault_exec "vault write ${PKI_MOUNT}/revoke serial_number='${SERIAL_NUMBER}'"

write_step "Verifying revoked certificate list"
REVOKED_LIST="$(vault_exec "vault list ${PKI_MOUNT}/certs/revoked" || true)"

echo "$REVOKED_LIST"

echo "$REVOKED_LIST" | grep -q "$SERIAL_NUMBER" || fail "Serial number '$SERIAL_NUMBER' not found in revoked certificate list"

write_step "Done"
echo "Certificate successfully issued and revoked."
echo "Common Name: $COMMON_NAME"
echo "Serial Number: $SERIAL_NUMBER"