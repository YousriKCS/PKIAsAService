#!/usr/bin/env bash
set -euo pipefail

# =========================
# Config
# =========================
KUBECONFIG_PATH="${KUBECONFIG_PATH:-../terraform/kubeconfig.yaml}"

VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
APP_NAMESPACE="${APP_NAMESPACE:-pki-system}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"
VAULT_INIT_FILE="${VAULT_INIT_FILE:-../vault/vault-init.json}"

KV_TEST_YAML="${KV_TEST_YAML:-../kubernetes/testing/kv/test-pki.yaml}"
PKI_TEST_YAML="${PKI_TEST_YAML:-../kubernetes/testing/pki/client/test-pki-dynamic.yaml}"
NGINX_CONFIGMAP_YAML="${NGINX_CONFIGMAP_YAML:-../kubernetes/testing/pki/client/nginx-config.yaml}"

SKIP_KV_TEST="${SKIP_KV_TEST:-false}"
SKIP_PKI_TEST="${SKIP_PKI_TEST:-false}"

KV_DEPLOYMENT_NAME="${KV_DEPLOYMENT_NAME:-pki-test-app}"
PKI_DEPLOYMENT_NAME="${PKI_DEPLOYMENT_NAME:-pki-test-app-dynamic}"

INTERMEDIATE_PKI_PATH="${INTERMEDIATE_PKI_PATH:-pki_int}"
INTERMEDIATE_COMMON_NAME="${INTERMEDIATE_COMMON_NAME:-pki-intermediate.local}"
INTERMEDIATE_TTL="${INTERMEDIATE_TTL:-43800h}"

# =========================
# Helpers
# =========================
write_step() {
  echo
  echo "==== $1 ===="
}

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Command '$1' is niet gevonden."
}

test_k8s_resource_exists() {
  local resource_type="$1"
  local resource_name="$2"
  local namespace="${3:-}"

  if [[ -n "$namespace" ]]; then
    kubectl get "$resource_type" "$resource_name" -n "$namespace" >/dev/null 2>&1
  else
    kubectl get "$resource_type" "$resource_name" >/dev/null 2>&1
  fi
}

wait_for_pod_ready() {
  local namespace="$1"
  local pod_name="$2"
  local timeout_seconds="${3:-300}"

  kubectl wait --for=condition=Ready "pod/$pod_name" -n "$namespace" --timeout="${timeout_seconds}s"
}

get_vault_status() {
  kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
    "export VAULT_ADDR='http://127.0.0.1:8200'; vault status -format=json" 2>/dev/null || true
}

get_vault_init_data() {
  [[ -f "$VAULT_INIT_FILE" ]] || fail "Vault init file niet gevonden: $VAULT_INIT_FILE"

  jq -e '.root_token and .unseal_keys_b64 and (.unseal_keys_b64 | length >= 3)' "$VAULT_INIT_FILE" >/dev/null 2>&1 \
    || fail "Vault init file is ongeldig of corrupt: $VAULT_INIT_FILE"
}

invoke_vault() {
  local vault_cmd="$1"
  get_vault_init_data

  local root_token
  root_token="$(jq -r '.root_token' "$VAULT_INIT_FILE")"

  kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
    "export VAULT_ADDR='http://127.0.0.1:8200'; export VAULT_TOKEN='$root_token'; $vault_cmd"
}

get_pod_for_deployment() {
  local namespace="$1"
  local deployment_name="$2"

  local selector
  selector="$(
    kubectl get deployment "$deployment_name" -n "$namespace" -o json \
      | jq -r '.spec.selector.matchLabels | to_entries | map("\(.key)=\(.value)") | join(",")'
  )"

  [[ -n "$selector" && "$selector" != "null" ]] || return 1

  kubectl get pods -n "$namespace" -l "$selector" --field-selector=status.phase=Running -o jsonpath="{.items[0].metadata.name}"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --skip-kv-test)
        SKIP_KV_TEST="true"
        shift
        ;;
      --skip-pki-test)
        SKIP_PKI_TEST="true"
        shift
        ;;
      --kubeconfig)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --kubeconfig"
        KUBECONFIG_PATH="$2"
        shift 2
        ;;
      --vault-namespace)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --vault-namespace"
        VAULT_NAMESPACE="$2"
        shift 2
        ;;
      --app-namespace)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --app-namespace"
        APP_NAMESPACE="$2"
        shift 2
        ;;
      --vault-release)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --vault-release"
        VAULT_RELEASE="$2"
        shift 2
        ;;
      --vault-pod)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --vault-pod"
        VAULT_POD="$2"
        shift 2
        ;;
      --vault-init-file)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --vault-init-file"
        VAULT_INIT_FILE="$2"
        shift 2
        ;;
      --kv-test-yaml)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --kv-test-yaml"
        KV_TEST_YAML="$2"
        shift 2
        ;;
      --pki-test-yaml)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --pki-test-yaml"
        PKI_TEST_YAML="$2"
        shift 2
        ;;
      --nginx-configmap-yaml)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --nginx-configmap-yaml"
        NGINX_CONFIGMAP_YAML="$2"
        shift 2
        ;;
      --kv-deployment-name)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --kv-deployment-name"
        KV_DEPLOYMENT_NAME="$2"
        shift 2
        ;;
      --pki-deployment-name)
        [[ $# -ge 2 ]] || fail "Waarde ontbreekt voor --pki-deployment-name"
        PKI_DEPLOYMENT_NAME="$2"
        shift 2
        ;;
      *)
        fail "Onbekende parameter: $1"
        ;;
    esac
  done
}

# =========================
# Start
# =========================
parse_args "$@"

write_step "Prerequisites controleren"
require_command kubectl
require_command helm
require_command jq
require_command realpath
require_command mktemp

[[ -f "$KUBECONFIG_PATH" ]] || fail "Kubeconfig niet gevonden: $KUBECONFIG_PATH"
export KUBECONFIG="$(realpath "$KUBECONFIG_PATH")"

write_step "Cluster connectiviteit testen"
kubectl get nodes >/dev/null
kubectl get nodes

# =========================
# FASE 1 - Namespaces
# =========================
write_step "Namespaces aanmaken indien nodig"
if ! test_k8s_resource_exists namespace "$VAULT_NAMESPACE"; then
  kubectl create namespace "$VAULT_NAMESPACE"
else
  echo "Namespace '$VAULT_NAMESPACE' bestaat al."
fi

if ! test_k8s_resource_exists namespace "$APP_NAMESPACE"; then
  kubectl create namespace "$APP_NAMESPACE"
else
  echo "Namespace '$APP_NAMESPACE' bestaat al."
fi

# =========================
# FASE 2 - Helm + Vault install
# =========================
write_step "Helm repo instellen"
if ! helm repo list 2>/dev/null | grep -q '^hashicorp'; then
  helm repo add hashicorp https://helm.releases.hashicorp.com
else
  echo "Helm repo 'hashicorp' bestaat al."
fi
helm repo update

write_step "Vault installeren of upgraden"
helm upgrade --install "$VAULT_RELEASE" hashicorp/vault \
  -n "$VAULT_NAMESPACE" \
  --create-namespace \
  --set "server.ha.enabled=true" \
  --set "server.ha.replicas=3" \
  --set "server.ha.raft.enabled=true" \
  --set "server.ha.raft.setNodeId=true"

write_step "Wachten tot Vault pod draait"
kubectl wait --for=jsonpath='{.status.phase}'=Running pod/vault-0 -n "$VAULT_NAMESPACE" --timeout=300s
kubectl wait --for=jsonpath='{.status.phase}'=Running pod/vault-1 -n "$VAULT_NAMESPACE" --timeout=300s
kubectl wait --for=jsonpath='{.status.phase}'=Running pod/vault-2 -n "$VAULT_NAMESPACE" --timeout=300s

write_step "Wachten tot Vault injector draait"
kubectl rollout status deployment/vault-agent-injector -n "$VAULT_NAMESPACE" --timeout=300s

# =========================
# FASE 3 - Init + Unseal
# =========================
write_step "Vault status controleren"
status_json="$(get_vault_status)"
[[ -n "$status_json" ]] || fail "Vault status kon niet opgehaald worden."

initialized="$(echo "$status_json" | jq -r '.initialized')"

if [[ "$initialized" != "true" ]]; then
  write_step "Vault initialiseren"

  init_json="$(
    kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
      "export VAULT_ADDR='http://127.0.0.1:8200'; vault operator init -format=json"
  )"

  mkdir -p "$(dirname "$VAULT_INIT_FILE")"
  echo "$init_json" > "$VAULT_INIT_FILE"

  echo "Vault init opgeslagen in $VAULT_INIT_FILE"
  echo "Bewaar dit veilig. Hierin staan unseal keys en root token."
else
  echo "Vault is al geïnitialiseerd."
  [[ -f "$VAULT_INIT_FILE" ]] || fail "Vault is al geïnitialiseerd, maar $VAULT_INIT_FILE ontbreekt."
fi

status_json="$(get_vault_status)"
sealed="$(echo "$status_json" | jq -r '.sealed')"

if [[ "$sealed" == "true" ]]; then
  write_step "Vault unsealen"

  get_vault_init_data

  key1="$(jq -r '.unseal_keys_b64[0]' "$VAULT_INIT_FILE")"
  key2="$(jq -r '.unseal_keys_b64[1]' "$VAULT_INIT_FILE")"
  key3="$(jq -r '.unseal_keys_b64[2]' "$VAULT_INIT_FILE")"

  kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
    "export VAULT_ADDR='http://127.0.0.1:8200'; vault operator unseal '$key1'"

  kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
    "export VAULT_ADDR='http://127.0.0.1:8200'; vault operator unseal '$key2'"

  kubectl exec "$VAULT_POD" -n "$VAULT_NAMESPACE" -- sh -c \
    "export VAULT_ADDR='http://127.0.0.1:8200'; vault operator unseal '$key3'"
else
  echo "Vault is al unsealed."
fi

status_json="$(get_vault_status)"
[[ -n "$status_json" ]] || fail "Vault status kon niet opnieuw opgehaald worden na unseal."
[[ "$(echo "$status_json" | jq -r '.sealed')" == "false" ]] || fail "Vault is nog steeds sealed na unseal poging."

write_step "Controleren of Vault nu Ready is"
wait_for_pod_ready "$VAULT_NAMESPACE" "$VAULT_POD" 300

# =========================
# FASE 4 - Kubernetes auth
# =========================
write_step "ClusterRoleBinding aanmaken indien nodig"
if ! test_k8s_resource_exists clusterrolebinding vault-server-binding; then
  kubectl create clusterrolebinding vault-server-binding \
    --clusterrole=system:auth-delegator \
    --serviceaccount="$VAULT_NAMESPACE:vault"
else
  echo "ClusterRoleBinding 'vault-server-binding' bestaat al."
fi

write_step "Kubernetes auth activeren indien nodig"
auth_list="$(invoke_vault "vault auth list -format=json")"
if ! echo "$auth_list" | grep -q '"kubernetes/"'; then
  invoke_vault "vault auth enable kubernetes"
else
  echo "Kubernetes auth is al geactiveerd."
fi

write_step "OVH Kubernetes auth config zetten"
invoke_vault "vault write auth/kubernetes/config kubernetes_host='https://kubernetes.default.svc:443' disable_iss_validation=true"

# =========================
# FASE 5 - Engines + CA + Roles
# =========================
write_step "Secrets engines activeren"
secrets_list="$(invoke_vault "vault secrets list -format=json")"

if ! echo "$secrets_list" | grep -q '"pki/"'; then
  invoke_vault "vault secrets enable pki"
else
  echo "PKI engine bestaat al."
fi

if ! echo "$secrets_list" | grep -q "\"${INTERMEDIATE_PKI_PATH}/\""; then
  invoke_vault "vault secrets enable -path=${INTERMEDIATE_PKI_PATH} pki"
else
  echo "Intermediate PKI engine '${INTERMEDIATE_PKI_PATH}/' bestaat al."
fi

if ! echo "$secrets_list" | grep -q '"secret/"'; then
  invoke_vault "vault secrets enable -path=secret kv-v2"
else
  echo "KV engine op secret/ bestaat al."
fi

write_step "PKI max TTL zetten"
invoke_vault "vault secrets tune -max-lease-ttl=87600h pki"

write_step "Intermediate PKI max TTL zetten"
invoke_vault "vault secrets tune -max-lease-ttl='${INTERMEDIATE_TTL}' ${INTERMEDIATE_PKI_PATH}"

write_step "Root CA controleren"
if invoke_vault "vault read -field=certificate pki/cert/ca" >/dev/null 2>&1; then
  echo "Root CA bestaat al."
else
  write_step "Root CA genereren"
  invoke_vault "vault write -field=certificate pki/root/generate/internal common_name='pki-service.internal' ttl='87600h'"
fi

write_step "PKI URLs configureren"
invoke_vault "vault write pki/config/urls issuing_certificates='http://vault.vault.svc:8200/v1/pki/ca' crl_distribution_points='http://vault.vault.svc:8200/v1/pki/crl'"

write_step "Intermediate CA controleren"
if invoke_vault "vault read -field=certificate ${INTERMEDIATE_PKI_PATH}/cert/ca" >/dev/null 2>&1; then
  echo "Intermediate CA bestaat al."
else
  write_step "Intermediate CSR genereren"
  tmp_csr_file="$(mktemp)"
  tmp_intermediate_cert_file="$(mktemp)"

  invoke_vault "vault write -field=csr ${INTERMEDIATE_PKI_PATH}/intermediate/generate/internal common_name='${INTERMEDIATE_COMMON_NAME}'" > "$tmp_csr_file"

  kubectl cp "$tmp_csr_file" "${VAULT_NAMESPACE}/${VAULT_POD}:/tmp/pki_intermediate.csr"
  rm -f "$tmp_csr_file"

  write_step "Intermediate laten signen door root CA"
  invoke_vault "vault write -field=certificate pki/root/sign-intermediate csr=@/tmp/pki_intermediate.csr format=pem_bundle ttl='${INTERMEDIATE_TTL}'" > "$tmp_intermediate_cert_file"

  kubectl cp "$tmp_intermediate_cert_file" "${VAULT_NAMESPACE}/${VAULT_POD}:/tmp/intermediate.cert.pem"
  rm -f "$tmp_intermediate_cert_file"

  write_step "Signed intermediate certificate importeren"
  invoke_vault "vault write ${INTERMEDIATE_PKI_PATH}/intermediate/set-signed certificate=@/tmp/intermediate.cert.pem"
fi

write_step "Intermediate PKI URLs configureren"
invoke_vault "vault write ${INTERMEDIATE_PKI_PATH}/config/urls issuing_certificates='http://vault.vault.svc:8200/v1/${INTERMEDIATE_PKI_PATH}/ca' crl_distribution_points='http://vault.vault.svc:8200/v1/${INTERMEDIATE_PKI_PATH}/crl'"

write_step "Intermediate PKI role configureren"
invoke_vault "vault write ${INTERMEDIATE_PKI_PATH}/roles/internal-dot-local allowed_domains='pki-system.svc' allow_subdomains=true max_ttl='72h'"

write_step "Policy maken"
tmp_policy_file="$(mktemp)"
cat > "$tmp_policy_file" <<EOF
path "${INTERMEDIATE_PKI_PATH}/issue/internal-dot-local" {
  capabilities = ["read", "create", "update"]
}

path "secret/data/pki-test" {
  capabilities = ["read"]
}
EOF

kubectl cp "$tmp_policy_file" "${VAULT_NAMESPACE}/${VAULT_POD}:/tmp/pki-policy.hcl"
rm -f "$tmp_policy_file"

invoke_vault "vault policy write pki-policy /tmp/pki-policy.hcl"

write_step "Kubernetes role maken/updaten"
invoke_vault "vault write auth/kubernetes/role/internal-dot-local bound_service_account_names='default' bound_service_account_namespaces='$APP_NAMESPACE' policies='pki-policy' ttl='24h'"

write_step "Test secret zetten"
invoke_vault "vault kv put secret/pki-test message='hello from vault'"

write_step "PKI testen"
invoke_vault "vault read -field=certificate pki/cert/ca" >/dev/null
invoke_vault "vault read -field=certificate ${INTERMEDIATE_PKI_PATH}/cert/ca" >/dev/null
invoke_vault "vault write ${INTERMEDIATE_PKI_PATH}/issue/internal-dot-local common_name='test-server.$APP_NAMESPACE.svc'" >/dev/null
echo "Root CA, intermediate CA en testcertificaat succesvol gevalideerd."

# =========================
# FASE 6A - KV/manual secret test
# =========================
if [[ "$SKIP_KV_TEST" != "true" ]]; then
  write_step "KV test app deployen"
  [[ -f "$KV_TEST_YAML" ]] || fail "Bestand niet gevonden: $KV_TEST_YAML"

  kubectl apply -f "$KV_TEST_YAML"

  write_step "Wachten tot KV pod klaar is"
  kubectl wait --for=condition=Ready pod/pki-test -n "$APP_NAMESPACE" --timeout=300s

  write_step "KV pods tonen"
  kubectl get pods -n "$APP_NAMESPACE"

  write_step "KV secret injectie controleren"
  kubectl exec -n "$APP_NAMESPACE" pki-test -- cat /vault/secrets/config.txt
fi

# =========================
# FASE 6B - PKI/dynamic cert test
# =========================
if [[ "$SKIP_PKI_TEST" != "true" ]]; then
  write_step "Controleren of nginx configmap bestaat"
  if ! kubectl get configmap nginx-config -n "$APP_NAMESPACE" >/dev/null 2>&1; then
    [[ -f "$NGINX_CONFIGMAP_YAML" ]] || fail "ConfigMap nginx-config ontbreekt en bestand niet gevonden: $NGINX_CONFIGMAP_YAML"
    kubectl apply -f "$NGINX_CONFIGMAP_YAML"
  else
    echo "ConfigMap 'nginx-config' bestaat al."
  fi

  write_step "PKI test app deployen"
  [[ -f "$PKI_TEST_YAML" ]] || fail "Bestand niet gevonden: $PKI_TEST_YAML"

  kubectl apply -f "$PKI_TEST_YAML"

  write_step "Wachten tot PKI deployment klaar is"
  kubectl rollout restart deployment/"$PKI_DEPLOYMENT_NAME" -n "$APP_NAMESPACE" >/dev/null 2>&1 || true
  kubectl rollout status deployment/"$PKI_DEPLOYMENT_NAME" -n "$APP_NAMESPACE" --timeout=300s

  write_step "PKI pods tonen"
  kubectl get pods -n "$APP_NAMESPACE"

  pki_pod_name="$(get_pod_for_deployment "$APP_NAMESPACE" "$PKI_DEPLOYMENT_NAME")"
  [[ -n "$pki_pod_name" ]] || fail "Geen running pod gevonden voor deployment $PKI_DEPLOYMENT_NAME in namespace $APP_NAMESPACE"

  write_step "PKI secrets map tonen"
  kubectl exec -n "$APP_NAMESPACE" "$pki_pod_name" -- ls /vault/secrets/

  write_step "PKI certificaat inspecteren"
  kubectl exec -n "$APP_NAMESPACE" "$pki_pod_name" -- openssl x509 -in /vault/secrets/tls.crt -text -noout || true

  #write_step "TLS verbinding testen"
  #kubectl exec -n "$APP_NAMESPACE" "$pki_pod_name" -- \
   # curl -v --cacert /vault/secrets/ca.crt \
    #--resolve test-app.pki-system.svc:443:127.0.0.1 \
   # https://test-app.pki-system.svc || true
#fi



write_step "TLS verbinding testen (CA chain)"

kubectl exec -n "$APP_NAMESPACE" "$pki_pod_name" -c nginx -- sh -c '
curl -s "http://vault.vault.svc:8200/v1/pki_int/ca/pem" -o /tmp/intermediate-ca.crt
curl -s "http://vault.vault.svc:8200/v1/pki/ca/pem" -o /tmp/root-ca.crt

cat /tmp/intermediate-ca.crt > /tmp/ca-chain.crt
echo >> /tmp/ca-chain.crt
cat /tmp/root-ca.crt >> /tmp/ca-chain.crt

echo "Testing TLS without client certificate..."
curl -v --cacert /tmp/ca-chain.crt \
  --resolve test-app.pki-system.svc:443:127.0.0.1 \
  https://test-app.pki-system.svc || true

echo
echo "Testing mTLS with client certificate..."
curl -v --cacert /tmp/ca-chain.crt \
  --cert /vault/secrets/tls.crt \
  --key /vault/secrets/tls.key \
  --resolve test-app.pki-system.svc:443:127.0.0.1 \
  https://test-app.pki-system.svc
'
fi




write_step "Klaar"
echo "Vault configuratie met root CA, intermediate CA en TLS-validatie op bestaand cluster is succesvol uitgevoerd."