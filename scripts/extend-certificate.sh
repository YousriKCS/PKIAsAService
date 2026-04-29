#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG_PATH="${KUBECONFIG_PATH:-../terraform/kubeconfig.yaml}"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"
VAULT_INIT_FILE="${VAULT_INIT_FILE:-../vault/vault-init.json}"

PKI_MOUNT="${PKI_MOUNT:-pki_int}"
PKI_ROLE="${PKI_ROLE:-internal-dot-local}"
NEW_TTL="${NEW_TTL:-3d}"
LOCAL_TZ="${LOCAL_TZ:-Europe/Brussels}"

SELECTED_INDEX="${1:-}"

write_step() { echo; echo "==== $1 ===="; }
fail() { echo "ERROR: $1" >&2; exit 1; }
require_command() { command -v "$1" >/dev/null 2>&1 || fail "Command '$1' not found."; }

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

extract_cn_from_pem() {
  local pem="$1"
  printf "%s\n" "$pem" | openssl x509 -noout -subject 2>/dev/null \
    | sed -n 's/.*CN[[:space:]]*=[[:space:]]*//p' \
    | sed 's#/$##' \
    | head -n 1
}

convert_to_local_time() {
  local date_value="$1"

  if date -j -f "%b %d %T %Y %Z" "$date_value" "+%Y-%m-%d %H:%M:%S %Z" >/dev/null 2>&1; then
    TZ="$LOCAL_TZ" date -j -f "%b %d %T %Y %Z" "$date_value" "+%Y-%m-%d %H:%M:%S %Z"
  else
    TZ="$LOCAL_TZ" date -d "$date_value" "+%Y-%m-%d %H:%M:%S %Z"
  fi
}

get_cert_dates_from_pem() {
  local pem="$1"

  printf "%s\n" "$pem" \
    | openssl x509 -noout -startdate -enddate 2>/dev/null \
    | while IFS= read -r line; do
        date_value="$(echo "$line" | cut -d= -f2-)"
        local_date="$(convert_to_local_time "$date_value" 2>/dev/null || echo "$date_value")"

        if [[ "$line" == notBefore* ]]; then
          echo "Created: $local_date"
        else
          echo "Expires: $local_date"
        fi
      done
}

write_step "Checking prerequisites"
require_command kubectl
require_command jq
require_command realpath
require_command openssl
require_command date

[[ -f "$KUBECONFIG_PATH" ]] || fail "Kubeconfig not found: $KUBECONFIG_PATH"
export KUBECONFIG
KUBECONFIG="$(realpath "$KUBECONFIG_PATH")"

write_step "Checking Kubernetes connectivity"
kubectl get nodes >/dev/null
kubectl get nodes

write_step "Checking Vault pod"
kubectl get pod "$VAULT_POD" -n "$VAULT_NAMESPACE" >/dev/null \
  || fail "Vault pod '$VAULT_POD' not found in namespace '$VAULT_NAMESPACE'"

write_step "Fetching issued certificate serial numbers"
CERT_SERIALS=()
while IFS= read -r line; do
  [[ -n "$line" ]] && CERT_SERIALS+=("$line")
done < <(vault_exec "vault list -format=json ${PKI_MOUNT}/certs" | jq -r '.[]')

[[ ${#CERT_SERIALS[@]} -gt 0 ]] || fail "No certificates found in mount '${PKI_MOUNT}'"

write_step "Fetching revoked certificate serial numbers"
REVOKED_SERIALS_TEXT="$(
  vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" 2>/dev/null \
  | jq -r '.[]?' 2>/dev/null || true
)"

AVAILABLE_CERTS=()

for cert in "${CERT_SERIALS[@]}"; do
  if echo "$REVOKED_SERIALS_TEXT" | grep -Fxq "$cert"; then
    continue
  fi
  AVAILABLE_CERTS+=("$cert")
done

[[ ${#AVAILABLE_CERTS[@]} -gt 0 ]] || fail "No non-revoked certificates available in mount '${PKI_MOUNT}'"

echo
echo "Available non-revoked certificates:"
echo

for i in "${!AVAILABLE_CERTS[@]}"; do
  serial="${AVAILABLE_CERTS[$i]}"
  cert_json="$(vault_exec "vault read -format=json ${PKI_MOUNT}/cert/${serial}" 2>/dev/null || true)"
  cert_pem="$(echo "$cert_json" | jq -r '.data.certificate // empty')"

  cn="$(extract_cn_from_pem "$cert_pem")"
  [[ -z "$cn" ]] && cn="unknown"

  DATES="$(get_cert_dates_from_pem "$cert_pem" || true)"
  CREATED="$(echo "$DATES" | grep "Created:" | sed 's/Created: //')"
  EXPIRES="$(echo "$DATES" | grep "Expires:" | sed 's/Expires: //')"

  [[ -z "$CREATED" ]] && CREATED="unknown"
  [[ -z "$EXPIRES" ]] && EXPIRES="unknown"

  printf "%d) %s\n" "$((i + 1))" "$serial"
  printf "   CN:      %s\n" "$cn"
  printf "   Created: %s\n" "$CREATED"
  printf "   Expires: %s\n" "$EXPIRES"
  echo
done

if [[ -z "$SELECTED_INDEX" ]]; then
  read -rp "Enter the number of the certificate to reissue with the configured TTL (${NEW_TTL}): " SELECTED_INDEX
fi

[[ "$SELECTED_INDEX" =~ ^[0-9]+$ ]] || fail "Please provide a valid number."
(( SELECTED_INDEX >= 1 && SELECTED_INDEX <= ${#AVAILABLE_CERTS[@]} )) || fail "Selection out of range."

OLD_SERIAL="${AVAILABLE_CERTS[$((SELECTED_INDEX - 1))]}"

write_step "Reading selected certificate"
CERT_DETAILS="$(vault_exec "vault read -format=json ${PKI_MOUNT}/cert/${OLD_SERIAL}")" \
  || fail "Could not read certificate details for '$OLD_SERIAL'"

REVOCATION_TIME="$(echo "$CERT_DETAILS" | jq -r '.data.revocation_time // 0')"
[[ "$REVOCATION_TIME" == "0" ]] || fail "Certificate '$OLD_SERIAL' is already revoked."

OLD_CERT_PEM="$(echo "$CERT_DETAILS" | jq -r '.data.certificate // empty')"
[[ -n "$OLD_CERT_PEM" ]] || fail "Could not extract certificate PEM."

COMMON_NAME="$(extract_cn_from_pem "$OLD_CERT_PEM")"
[[ -n "$COMMON_NAME" ]] || fail "Could not determine Common Name from certificate."

OLD_DATES="$(get_cert_dates_from_pem "$OLD_CERT_PEM" || true)"

echo "Selected certificate:"
echo "Old serial : $OLD_SERIAL"
echo "Common Name: $COMMON_NAME"
echo "$OLD_DATES"
echo "New TTL    : $NEW_TTL"

echo
read -rp "Do you want to revoke the old certificate after reissuing the new one? [y/N]: " REVOKE_OLD
REVOKE_OLD="${REVOKE_OLD:-N}"

read -rp "Proceed with reissuing certificate for CN '$COMMON_NAME' with TTL '$NEW_TTL'? [y/N]: " CONFIRM
case "$CONFIRM" in
  y|Y|yes|YES) ;;
  *) echo "Aborted."; exit 0 ;;
esac

write_step "Issuing replacement certificate"
ISSUE_JSON="$(
  vault_exec "vault write -format=json ${PKI_MOUNT}/issue/${PKI_ROLE} common_name='${COMMON_NAME}' ttl='${NEW_TTL}'"
)"

NEW_SERIAL="$(echo "$ISSUE_JSON" | jq -r '.data.serial_number // empty')"
NEW_CERT="$(echo "$ISSUE_JSON" | jq -r '.data.certificate // empty')"
NEW_KEY="$(echo "$ISSUE_JSON" | jq -r '.data.private_key // empty')"
NEW_CA="$(echo "$ISSUE_JSON" | jq -r '.data.issuing_ca // empty')"

[[ -n "$NEW_SERIAL" ]] || fail "Failed to extract new serial number."

NEW_DATES="$(get_cert_dates_from_pem "$NEW_CERT" || true)"

write_step "New certificate issued"
echo "Old serial : $OLD_SERIAL"
echo "New serial : $NEW_SERIAL"
echo "Common Name: $COMMON_NAME"
echo "TTL        : $NEW_TTL"
echo "$NEW_DATES"

OUTPUT_DIR="./reissued-certs/${COMMON_NAME//\*/wildcard}_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUTPUT_DIR"

printf "%s\n" "$NEW_CERT" > "${OUTPUT_DIR}/tls.crt"
printf "%s\n" "$NEW_KEY"  > "${OUTPUT_DIR}/tls.key"
printf "%s\n" "$NEW_CA"   > "${OUTPUT_DIR}/ca.crt"

echo
echo "Saved new certificate files to:"
echo "  ${OUTPUT_DIR}/tls.crt"
echo "  ${OUTPUT_DIR}/tls.key"
echo "  ${OUTPUT_DIR}/ca.crt"

if [[ "$REVOKE_OLD" =~ ^(y|Y|yes|YES)$ ]]; then
  write_step "Revoking old certificate"
  vault_exec "vault write ${PKI_MOUNT}/revoke serial_number='${OLD_SERIAL}'"

  write_step "Verifying old certificate is revoked"
  REVOKED_LIST="$(
    vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" 2>/dev/null \
    | jq -r '.[]?' 2>/dev/null || true
  )"

  echo "$REVOKED_LIST" | grep -Fxq "$OLD_SERIAL" || fail "Old serial '$OLD_SERIAL' not found in revoked list"

  echo "Old certificate revoked."
else
  echo
  echo "Old certificate was NOT revoked."
fi

write_step "Done"
echo "Replacement certificate successfully created."
echo "Use the new certificate files from: ${OUTPUT_DIR}"