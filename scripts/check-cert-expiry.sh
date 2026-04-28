#!/bin/sh

CERT_PATH="/vault/secrets/tls.crt"
THRESHOLD_DAYS="${THRESHOLD_DAYS:-5}"

EXPIRY_DATE=$(openssl x509 -in "$CERT_PATH" -noout -enddate | cut -d= -f2)
EXPIRY_SECONDS=$(date -d "$EXPIRY_DATE" +%s)
NOW_SECONDS=$(date +%s)

DIFF_DAYS=$(( (EXPIRY_SECONDS - NOW_SECONDS) / 86400 ))

echo "Certificate expiry date: $EXPIRY_DATE"
echo "Certificate days left: $DIFF_DAYS"

if [ "$DIFF_DAYS" -lt "$THRESHOLD_DAYS" ]; then
  echo "ALERT: Certificate expires soon"
else
  echo "OK: Certificate is still valid"
fi
