#!/bin/bash
set -euo pipefail

echo "=== Step 1: Deploy OVH infrastructure ==="
cd ../terraform
terraform init
terraform apply -auto-approve \
  -target=ovh_cloud_project_network_private.pki_net \
  -target=ovh_cloud_project_network_private_subnet.pki_subnet \
  -target=ovh_cloud_project_gateway.pki_gateway \
  -target=ovh_cloud_project_kube.cluster \
  -target=ovh_cloud_project_kube_nodepool.pki-pool1

echo "=== Step 2: Export kubeconfig ==="
terraform output -raw kubeconfig > kubeconfig.yaml
export KUBECONFIG="../terraform/kubeconfig.yaml"

echo "=== Step 3: Wait for cluster to be ready ==="
kubectl get nodes
kubectl get pods -A

echo "=== Step 4: Apply Kubernetes resources ==="
terraform apply -auto-approve -target=kubernetes_namespace.pki

echo "=== Step 5: Verify namespace ==="
kubectl get namespace pki-system

echo "=== Done ==="