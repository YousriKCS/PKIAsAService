#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="pki-system"
APP_LABEL="app=pki-auto-renew-test"
AUTO_RENEW_DIR="kubernetes/auto-renew"

echo "======================================"
echo "PKI-AAS In-Place Certificate Renewal Demo"
echo "======================================"

echo
echo "1) Apply auto-renew test files..."
kubectl apply -f "$AUTO_RENEW_DIR/"

echo
echo "2) Disable rollout auto-renew CronJob"
echo "This is needed because we want to test same-pod renewal, not pod restart."
kubectl patch cronjob cert-monitor-auto-renew -n "$NAMESPACE" -p '{"spec":{"suspend":true}}' || true

echo
echo "3) Wait until test deployment is ready..."
kubectl rollout status deployment/pki-auto-renew-test -n "$NAMESPACE" --timeout=120s

echo
echo "4) Get current test pod..."
POD=$(kubectl get pods -n "$NAMESPACE" -l "$APP_LABEL" -o jsonpath='{.items[0].metadata.name}')
echo "POD=$POD"

echo
echo "5) Show pod status before renewal..."
kubectl get pod "$POD" -n "$NAMESPACE"

echo
echo "6) Show current certificate..."
kubectl exec -n "$NAMESPACE" "$POD" -- \
openssl x509 -in /vault/secrets/tls.crt -noout -serial -dates

echo
echo "======================================"
echo "Now wait until Vault Agent renews the certificate."
echo "With ttl=10m, renewal usually happens close to expiry."
echo "Run the next command every 1-2 minutes:"
echo
echo "kubectl exec -n $NAMESPACE $POD -- openssl x509 -in /vault/secrets/tls.crt -noout -serial -dates"
echo
echo "Also check that the pod did not restart:"
echo
echo "kubectl get pod $POD -n $NAMESPACE"
echo
echo "Proof is:"
echo "- same pod name"
echo "- RESTARTS stays 0"
echo "- serial changes"
echo "- notAfter becomes later"
echo "======================================"
