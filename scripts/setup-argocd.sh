#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="argocd"
ROOT_APP="kubernetes/argo-cd/root/pki-root.yaml"
REPO_SECRET="kubernetes/argo-cd/repo-secret-local.yaml"

echo "======================================"
echo " Argo CD Setup"
echo "======================================"

# 1. Namespace controleren
if kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; then
    echo "[OK] Namespace '$NAMESPACE' bestaat al."
else
    echo "[INFO] Namespace '$NAMESPACE' bestaat niet. Aanmaken..."
    kubectl create namespace "$NAMESPACE"
fi

# 2. Argo CD controleren
if kubectl get deployment argocd-server -n "$NAMESPACE" >/dev/null 2>&1; then
    echo "[OK] Argo CD is al geïnstalleerd."
else
    echo "[INFO] Argo CD wordt geïnstalleerd..."
    kubectl apply --server-side -n "$NAMESPACE" \
      -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
fi

# 3. Wachten tot argocd-server klaar is
echo "[INFO] Wachten tot Argo CD volledig gestart is..."
kubectl rollout status deployment/argocd-server -n "$NAMESPACE" --timeout=600s

# 4. Repository secret toepassen indien aanwezig
if [ -f "$REPO_SECRET" ]; then
    echo "[INFO] Repository secret toepassen..."
    kubectl apply -f "$REPO_SECRET"
else
    echo "[WARNING] $REPO_SECRET niet gevonden. Overslaan."
fi

# 5. Root Application toepassen
if [ -f "$ROOT_APP" ]; then
    echo "[INFO] Root Application toepassen..."
    kubectl apply -f "$ROOT_APP"
else
    echo "[ERROR] $ROOT_APP niet gevonden."
    exit 1
fi

# 6. Applications tonen
echo
echo "Geconfigureerde Argo CD Applications:"
kubectl get applications -n "$NAMESPACE"

# 7. Admin password tonen
echo
echo "Argo CD admin credentials:"
echo "Username: admin"
echo -n "Password: "
kubectl -n "$NAMESPACE" get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
echo

# 8. UI-instructies
echo
echo "Open de webinterface met:"
echo "kubectl port-forward service/argocd-server -n argocd 8080:443"
echo "https://localhost:8080"