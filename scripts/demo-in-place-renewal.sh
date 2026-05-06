#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="pki-system"
DEPLOYMENT="pki-auto-renew-test"
APP_LABEL="app=pki-auto-renew-test"
YAML_FILE="kubernetes/auto-renew/auto-renew-test-app.yaml"

echo "======================================"
echo "PKI-AAS In-Place Certificate Renewal Demo"
echo "======================================"

echo
echo "1) Apply test deployment..."
kubectl apply -f "$YAML_FILE"

echo
echo "2) Wait until deployment is ready..."
kubectl rollout status deployment/"$DEPLOYMENT" -n "$NAMESPACE" --timeout=120s

echo
echo "3) Get current test pod..."
POD=$(kubectl get pods -n "$NAMESPACE" -l "$APP_LABEL" -o jsonpath='{.items[0].metadata.name}')
echo "POD=$POD"

echo
echo "4) Show pod status..."
kubectl get pod "$POD" -n "$NAMESPACE"

echo
echo "5) Show current certificate..."
kubectl exec -n "$NAMESPACE" "$POD" -- \
openssl x509 -in /vault/secrets/tls.crt -noout -serial -dates

echo
echo "======================================"
echo "Wait a few minutes and run this again:"
echo
echo "kubectl exec -n $NAMESPACE $POD -- openssl x509 -in /vault/secrets/tls.crt -noout -serial -dates"
echo
echo "Also check pod did not restart:"
echo
echo "kubectl get pod $POD -n $NAMESPACE"
echo
echo "Proof:"
echo "- same pod name"
echo "- RESTARTS stays 0"
echo "- serial changes"
echo "- notAfter becomes later"
echo "======================================"