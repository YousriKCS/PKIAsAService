#!/usr/bin/env bash
set -euo pipefail

APP_NS="pki-system"

echo "1) Apply Kubernetes manifests..."
kubectl apply -f kubernetes/testing/kv/test-pki.yaml
kubectl apply -f kubernetes/testing/pki/client/nginx-config.yaml
kubectl apply -f kubernetes/testing/pki/client/test-pki-dynamic.yaml
kubectl apply -f kubernetes/testing/pki-test-service.yaml
kubectl apply -f kubernetes/testing/pki/server/client-pod.yaml

echo "1.1) Force deployment to 1 replica..."
kubectl patch deployment pki-test-app-dynamic \
  -n "$APP_NS" \
  --type='merge' \
  -p '{"spec":{"replicas":1}}'

echo "2) Wait for pods..."
kubectl wait --for=condition=Ready pod/pki-test -n "$APP_NS" --timeout=120s
kubectl wait --for=condition=Ready pod/pki-test-client -n "$APP_NS" --timeout=120s
kubectl rollout status deployment/pki-test-app-dynamic -n "$APP_NS" --timeout=120s

echo "3) Show resources..."
kubectl get pods -n "$APP_NS"
kubectl get svc -n "$APP_NS"

SERVER_POD=$(kubectl get pods -n "$APP_NS" --no-headers | awk '/pki-test-app-dynamic/ && $3=="Running" {print $1; exit}')

if [ -z "$SERVER_POD" ]; then
  echo "ERROR: No running pki-test-app-dynamic pod found"
  exit 1
fi

echo "Using server pod: $SERVER_POD"

echo "4) Secret injection test..."
kubectl exec -n "$APP_NS" pki-test -- cat /vault/secrets/config.txt

echo "5) Certificate files in server pod..."
kubectl exec -n "$APP_NS" "$SERVER_POD" -- ls /vault/secrets/

echo "6) Certificate issuer/subject..."
kubectl exec -n "$APP_NS" "$SERVER_POD" -- \
  openssl x509 -in /vault/secrets/tls.crt -text -noout | grep -E "Issuer:|Subject:"

echo "7) mTLS negative test without client certificate..."
kubectl exec -n "$APP_NS" pki-test-client -- \
  curl -vk https://test-app.pki-system.svc || true

echo "Expected result: 400 No required SSL certificate was sent"

echo "8) mTLS success test with client certificate..."
kubectl exec -n "$APP_NS" pki-test-client -- \
  curl -v \
  --cacert /vault/secrets/ca.crt \
  --cert /vault/secrets/tls.crt \
  --key /vault/secrets/tls.key \
  https://test-app.pki-system.svc

echo "Expected result: HTTP/1.1 200 OK"

echo "9) Pod restart / automatic reinjection test..."
echo "9) Pod restart / automatic reinjection test..."

kubectl patch deployment pki-test-app-dynamic \
  -n "$APP_NS" \
  --type='merge' \
  -p '{"spec":{"replicas":1}}'

kubectl rollout restart deployment/pki-test-app-dynamic -n "$APP_NS"
kubectl rollout status deployment/pki-test-app-dynamic -n "$APP_NS" --timeout=120s

sleep 5

NEW_SERVER_POD=$(kubectl get pods -n "$APP_NS" --no-headers | awk '/pki-test-app-dynamic/ && $3=="Running" {print $1; exit}')

if [ -z "$NEW_SERVER_POD" ]; then
  echo "ERROR: No running pod found after restart"
  exit 1
fi

echo "Using new server pod: $NEW_SERVER_POD"
kubectl exec -n "$APP_NS" "$NEW_SERVER_POD" -- ls /vault/secrets/

echo "DONE - All PKI/Vault/mTLS tests completed"