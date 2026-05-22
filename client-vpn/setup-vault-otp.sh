#!/usr/bin/env bash
set -euo pipefail

VAULT_INIT_FILE="${VAULT_INIT_FILE:-../vault/vault-init.json}"
VAULT_ADDR="${VAULT_ADDR:-http://10.13.13.1:8200}"
TOTP_MOUNT="${TOTP_MOUNT:-totp}"
OTP_NAME="${OTP_NAME:-admin}"
ISSUER="${ISSUER:-PKI-as-a-Service}"
ACCOUNT_NAME="${ACCOUNT_NAME:-admin@pki.local}"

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

export VAULT_ADDR=http://10.13.13.1:8200
export VAULT_TOKEN="$ROOT_TOKEN"

echo "==== Checking Vault connection ===="
vault status >/dev/null
vault status

echo
echo "==== Enabling TOTP secrets engine ===="
if vault secrets list -format=json | jq -e --arg mount "${TOTP_MOUNT}/" 'has($mount)' >/dev/null; then
  echo "TOTP already enabled at ${TOTP_MOUNT}/"
else
  vault secrets enable -path="$TOTP_MOUNT" totp
fi

echo
echo "==== Creating OTP key ===="
vault write "${TOTP_MOUNT}/keys/${OTP_NAME}" \
  generate=true \
  exported=true \
  issuer="$ISSUER" \
  account_name="$ACCOUNT_NAME"

echo
echo "==== Test current OTP code ===="
vault read "${TOTP_MOUNT}/code/${OTP_NAME}"

echo
echo "==== Done ===="
echo "Scan the otpauth:// URL or QR barcode from the output above in Google Authenticator / Microsoft Authenticator."
echo
echo "To generate a code later:"
echo "vault read ${TOTP_MOUNT}/code/${OTP_NAME}"