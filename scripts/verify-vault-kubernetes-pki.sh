#!/usr/bin/env bash
set -euo pipefail

# ========= Config =========
VAULT_ADDR="${VAULT_ADDR:-http://$(kubectl get svc vault-external -n vault -o jsonpath='{.status.loadBalancer.ingress[0].ip}'):8200}"
VAULT_TOKEN=$(jq -r '.root_token' ../vault/vault-init.json)

if [ -z "$VAULT_TOKEN" ] || [ "$VAULT_TOKEN" = "null" ]; then
  echo "Failed to retrieve Vault token from ../vault/vault-init.json"
  exit 1
fi

export VAULT_TOKEN

NAMESPACE="${NAMESPACE:-pki-system}"
SERVICE_ACCOUNT="${SERVICE_ACCOUNT:-pki-cert-requester}"
VAULT_ROLE="${VAULT_ROLE:-internal-dot-local}"
VAULT_POLICY="${VAULT_POLICY:-pki-policy}"

DEPLOYMENT_NAME="${DEPLOYMENT_NAME:-pki-test-app}"
SERVICEACCOUNT_YAML="${SERVICEACCOUNT_YAML:-../kubernetes/backend/serviceaccount.yaml}"
DEPLOYMENT_YAML="${DEPLOYMENT_YAML:-../kubernetes/backend/deployment.yaml}"

COMMON_NAME="${COMMON_NAME:-pki-test-app.pki-system.svc}"

# ========= Helpers =========
step() {
  echo
  echo "==== $1 ===="
}

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

require() {
  command -v "$1" >/dev/null 2>&1 || fail "Command '$1' not found"
}

get_pod() {
  kubectl get pods -n "$NAMESPACE" -l app="$DEPLOYMENT_NAME" -o jsonpath='{.items[0].metadata.name}'
}

# ========= Checks =========
step "Checking prerequisites"
require kubectl
require vault
require jq

step "Checking Vault connectivity"
export VAULT_ADDR VAULT_TOKEN
vault status >/dev/null

step "Checking Kubernetes connectivity"
kubectl get nodes >/dev/null

# ==================
step "Enable Kubernetes auth if needed"
if ! vault auth list -format=json | jq -e 'has("kubernetes/")' >/dev/null; then
  vault auth enable kubernetes
else
  echo "Kubernetes auth already enabled."
fi

step "Configure Kubernetes auth"
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443" \
  disable_iss_validation=true

# ==================
step "Write policy"
cat > /tmp/pki-policy.hcl <<'EOF'
path "pki/issue/internal-dot-local" {
  capabilities = ["read", "create", "update"]
}

path "pki/cert/ca" {
  capabilities = ["read"]
}
EOF

vault policy write "$VAULT_POLICY" /tmp/pki-policy.hcl

step "Create or update Vault role"
vault write "auth/kubernetes/role/$VAULT_ROLE" \
  bound_service_account_names="$SERVICE_ACCOUNT" \
  bound_service_account_namespaces="$NAMESPACE" \
  policies="$VAULT_POLICY" \
  ttl="24h"

# ==================
step "Create ServiceAccount"
kubectl apply -f "$SERVICEACCOUNT_YAML"

# ==================
step "Apply deployment"
kubectl apply -f "$DEPLOYMENT_YAML"

step "Restart deployment"
kubectl rollout restart deployment/"$DEPLOYMENT_NAME" -n "$NAMESPACE"

step "Wait for rollout"
kubectl rollout status deployment/"$DEPLOYMENT_NAME" -n "$NAMESPACE" --timeout=300s

step "Get pod"
POD_NAME="$(get_pod)"
[[ -n "$POD_NAME" ]] || fail "No pod found"
echo "Using pod: $POD_NAME"

step "Check pod service account"
kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.spec.serviceAccountName}{"\n"}'

step "Check injection status"
kubectl describe pod "$POD_NAME" -n "$NAMESPACE" | grep 'vault.hashicorp.com/agent-inject-status: injected' \
  || fail "Vault injection not detected"

step "Check injected files"
kubectl exec -n "$NAMESPACE" "$POD_NAME" -- ls /vault/secrets

step "Show certificate subject"
kubectl exec -n "$NAMESPACE" "$POD_NAME" -- openssl x509 -in /vault/secrets/tls.crt -noout -subject -issuer -dates

step "Done"
echo "Vault <-> Kubernetes certificate flow is working."