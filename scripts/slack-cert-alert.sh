#!/usr/bin/env bash
set -euo pipefail

source ../client-vpn/.env

CERT_NAME="test-app.pki-system.svc"
DAYS_LEFT="$1"

if [[ "$DAYS_LEFT" -le "$ALERT_DAYS" ]]; then
  MESSAGE="🚨 ALERT: Certificate $CERT_NAME expires in $DAYS_LEFT day(s)."
elif [[ "$DAYS_LEFT" -le "$WARNING_DAYS" ]]; then
  MESSAGE="⚠️ WARNING: Certificate $CERT_NAME expires in $DAYS_LEFT day(s)."
else
  echo "Certificate is still valid. No Slack alert needed."
  exit 0
fi

curl -X POST -H 'Content-type: application/json' \
  --data "{\"text\":\"$MESSAGE\"}" \
  "$SLACK_WEBHOOK_URL"