#!/usr/bin/env bash
set -euo pipefail

set -a
source "$(dirname "$0")/.env"
set +a


fail() {
  echo "ERROR: $1" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Command '$1' not found."
}

require_command vault
require_command jq

[[ -f "$VAULT_INIT_FILE" ]] || fail "Vault init file not found: $VAULT_INIT_FILE"

ROOT_TOKEN="$(jq -r '.root_token' "$VAULT_INIT_FILE")"
[[ -n "$ROOT_TOKEN" && "$ROOT_TOKEN" != "null" ]] || fail "root_token not found"

export VAULT_ADDR
export VAULT_TOKEN="$ROOT_TOKEN"

echo
echo "==== Checking Vault status ===="
vault status

echo
read -rp "Enter OTP code from your authenticator app: " OTP_CODE

echo
echo "==== Verifying OTP ===="

vault write totp/code/${OTP_NAME} code="${OTP_CODE}"

echo
echo "OTP verification complete."