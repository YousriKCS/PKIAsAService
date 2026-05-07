#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${NAMESPACE:-pki-system}"
CRONJOB_NAME="${CRONJOB_NAME:-cert-monitor}"
JOB_NAME="${JOB_NAME:-cert-monitor-demo}"

echo "======================================"
echo "Certificate Monitoring Logs Demo"
echo "======================================"
echo

echo "1) Apply monitoring ConfigMap and CronJob..."
kubectl apply -f kubernetes/monitor/cert-monitor-configmap.yaml
kubectl apply -f kubernetes/monitor/cert-monitor-cronjob.yaml
kubectl apply -f kubernetes/monitor/cert-monitor-rbac.yaml


echo
echo "2) Show CronJob..."
kubectl get cronjob "$CRONJOB_NAME" -n "$NAMESPACE"

echo
echo "3) Create manual monitoring job..."
kubectl delete job "$JOB_NAME" -n "$NAMESPACE" --ignore-not-found
kubectl create job --from=cronjob/"$CRONJOB_NAME" "$JOB_NAME" -n "$NAMESPACE"

echo
echo "4) Wait for monitoring job to complete..."
kubectl wait --for=condition=complete job/"$JOB_NAME" -n "$NAMESPACE" --timeout=180s || {
  echo "Job did not complete in time. Showing pod status:"
  kubectl get pods -n "$NAMESPACE" -l job-name="$JOB_NAME"
  exit 1
}

echo
echo "5) Show monitoring pod..."
kubectl get pods -n "$NAMESPACE" -l job-name="$JOB_NAME"

echo
echo "6) Show monitoring logs..."
echo "--------------------------------------"
kubectl logs -n "$NAMESPACE" job/"$JOB_NAME" -c monitor

echo
echo "7) Show jobs AFTER (CronJob proof)..."
kubectl get jobs -n "$NAMESPACE"

echo
echo "======================================"
echo "Monitoring logs demo completed"
echo "======================================"