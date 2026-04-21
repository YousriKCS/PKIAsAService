#!/usr/bin/env bash
set -euo pipefail

# =========================
# Config
# =========================
KUBECONFIG_PATH="${KUBECONFIG_PATH:-../terraform/kubeconfig.yaml}"

VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
APP_NAMESPACE="${APP_NAMESPACE:-pki-system}"

VAULT_LB_YAML="${VAULT_LB_YAML:-../kubernetes/backend/vault-lb.yaml}"
VAULT_LB_SERVICE="${VAULT_LB_SERVICE:-vault-external}"

PKI_DEPLOYMENT_NAME="${PKI_DEPLOYMENT_NAME:-pki-test-app-dynamic}"
LOCAL_FORWARD_PORT="${LOCAL_FORWARD_PORT:-8443}"
REMOTE_FORWARD_PORT="${REMOTE_FORWARD_PORT:-443}"

WAIT_TIMEOUT_SECONDS="${WAIT_TIMEOUT_SECONDS:-300}"
PORT_FORWARD_PID_FILE="${PORT_FORWARD_PID_FILE:-/tmp/pki-test-app-dynamic-portforward.pid}"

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
  command -v "$1" >/dev/null 2>&1 || fail "Command '$1' not found."
}

cleanup_existing_port_forward() {
  if [[ -f "$PORT_FORWARD_PID_FILE" ]]; then
    old_pid="$(cat "$PORT_FORWARD_PID_FILE" 2>/dev/null || true)"
    if [[ -n "${old_pid:-}" ]] && kill -0 "$old_pid" 2>/dev/null; then
      write_step "Stopping existing port-forward (PID $old_pid)"
      kill "$old_pid" || true
      sleep 1
    fi
    rm -f "$PORT_FORWARD_PID_FILE"
  fi
}

get_loadbalancer_ip() {
  kubectl get svc "$VAULT_LB_SERVICE" -n "$VAULT_NAMESPACE" \
    -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true
}

wait_for_loadbalancer_ip() {
  local waited=0
  local ip=""

  while [[ "$waited" -lt "$WAIT_TIMEOUT_SECONDS" ]]; do
    ip="$(get_loadbalancer_ip)"
    if [[ -n "$ip" ]]; then
      echo "$ip"
      return 0
    fi
    sleep 5
    waited=$((waited + 5))
  done

  return 1
}

# =========================
# Start
# =========================
write_step "Checking prerequisites"
require_command kubectl
require_command curl
require_command realpath

[[ -f "$KUBECONFIG_PATH" ]] || fail "Kubeconfig not found: $KUBECONFIG_PATH"
[[ -f "$VAULT_LB_YAML" ]] || fail "Vault LoadBalancer YAML not found: $VAULT_LB_YAML"

export KUBECONFIG
KUBECONFIG="$(realpath "$KUBECONFIG_PATH")"

write_step "Checking cluster connectivity"
kubectl get nodes >/dev/null
kubectl get nodes

write_step "Applying Vault LoadBalancer service"
kubectl apply -f "$VAULT_LB_YAML"

write_step "Waiting for external IP on service '$VAULT_LB_SERVICE'"
VAULT_EXTERNAL_IP="$(wait_for_loadbalancer_ip)" || fail "Timed out waiting for LoadBalancer external IP."
echo "Vault external IP: $VAULT_EXTERNAL_IP"

write_step "Showing Vault service"
kubectl get svc "$VAULT_LB_SERVICE" -n "$VAULT_NAMESPACE"

write_step "Testing external Vault health endpoint over HTTP"
curl -sf "http://${VAULT_EXTERNAL_IP}:8200/v1/sys/health" || fail "Vault health endpoint is not reachable externally."
echo
echo "Vault external HTTP access works."

cleanup_existing_port_forward

write_step "Starting port-forward for deployment/$PKI_DEPLOYMENT_NAME"
kubectl port-forward "deployment/${PKI_DEPLOYMENT_NAME}" \
  "${LOCAL_FORWARD_PORT}:${REMOTE_FORWARD_PORT}" \
  -n "$APP_NAMESPACE" >/tmp/pki-test-app-dynamic-portforward.log 2>&1 &

PORT_FORWARD_PID=$!
echo "$PORT_FORWARD_PID" > "$PORT_FORWARD_PID_FILE"

sleep 3

if ! kill -0 "$PORT_FORWARD_PID" 2>/dev/null; then
  cat /tmp/pki-test-app-dynamic-portforward.log >&2 || true
  fail "Port-forward failed to start."
fi

write_step "Done"
echo "Vault external URL: http://${VAULT_EXTERNAL_IP}:8200"
echo "Local forwarded app URL: https://localhost:${LOCAL_FORWARD_PORT}"
echo "Port-forward PID: $PORT_FORWARD_PID"
echo "Port-forward log: /tmp/pki-test-app-dynamic-portforward.log"
echo "To stop it later: kill $PORT_FORWARD_PID"