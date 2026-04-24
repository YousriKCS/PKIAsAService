#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG_PATH="${KUBECONFIG_PATH:-../terraform/kubeconfig.yaml}"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"
VAULT_INIT_FILE="${VAULT_INIT_FILE:-../vault/vault-init.json}"
PKI_MOUNT="${PKI_MOUNT:-pki_int}"
LOCAL_TZ="${LOCAL_TZ:-Europe/Brussels}"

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

convert_to_local_time() {
  local date_value="$1"

  # macOS
  if date -j -f "%b %d %T %Y %Z" "$date_value" "+%Y-%m-%d %H:%M:%S %Z" >/dev/null 2>&1; then
    TZ="$LOCAL_TZ" date -j -f "%b %d %T %Y %Z" "$date_value" "+%Y-%m-%d %H:%M:%S %Z"
  # Linux
  else
    TZ="$LOCAL_TZ" date -d "$date_value" "+%Y-%m-%d %H:%M:%S %Z"
  fi
}

extract_cn_from_pem() {
  local pem="$1"

  printf "%s\n" "$pem" | openssl x509 -noout -subject 2>/dev/null \
    | sed -n 's/.*CN[[:space:]]*=[[:space:]]*//p' \
    | sed 's#/$##' \
    | head -n 1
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

require_command kubectl
require_command jq
require_command realpath
require_command openssl
require_command date

[[ -f "$KUBECONFIG_PATH" ]] || fail "Kubeconfig not found: $KUBECONFIG_PATH"

export KUBECONFIG
KUBECONFIG="$(realpath "$KUBECONFIG_PATH")"

kubectl get pod "$VAULT_POD" -n "$VAULT_NAMESPACE" >/dev/null || fail "Vault pod '$VAULT_POD' not found"

CERT_SERIALS=()
while IFS= read -r line; do
  [[ -n "$line" ]] && CERT_SERIALS+=("$line")
done < <(vault_exec "vault list -format=json ${PKI_MOUNT}/certs" | jq -r '.[]')

[[ ${#CERT_SERIALS[@]} -gt 0 ]] || fail "No certificates found in mount '${PKI_MOUNT}'"

REVOKED_SERIALS_TEXT="$(
  vault_exec "vault list -format=json ${PKI_MOUNT}/certs/revoked" 2>/dev/null \
  | jq -r '.[]?' 2>/dev/null || true
)"

echo
echo "All certificates in ${PKI_MOUNT}:"
echo

for i in "${!CERT_SERIALS[@]}"; do
  serial="${CERT_SERIALS[$i]}"

  cert_json="$(vault_exec "vault read -format=json ${PKI_MOUNT}/cert/${serial}" 2>/dev/null || true)"
  cert_pem="$(echo "$cert_json" | jq -r '.data.certificate // empty')"

  cn="$(extract_cn_from_pem "$cert_pem")"
  [[ -z "$cn" ]] && cn="unknown"

  dates="$(get_cert_dates_from_pem "$cert_pem" || true)"
  created="$(echo "$dates" | grep "Created:" | sed 's/Created: //')"
  expires="$(echo "$dates" | grep "Expires:" | sed 's/Expires: //')"

  [[ -z "$created" ]] && created="unknown"
  [[ -z "$expires" ]] && expires="unknown"

  status="active"
  if echo "$REVOKED_SERIALS_TEXT" | grep -Fxq "$serial"; then
    status="revoked"
  fi

  printf "%d) %s\n" "$((i + 1))" "$serial"
  printf "   CN:      %s\n" "$cn"
  printf "   Created: %s\n" "$created"
  printf "   Expires: %s\n" "$expires"
  printf "   Status:  %s\n" "$status"
  echo
done