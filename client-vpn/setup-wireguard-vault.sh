#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="vpn"
WG_PORT="51820"
WG_SERVER_IP="10.13.13.1"
WG_CLIENT_IP="10.13.13.2"
WG_SUBNET="10.13.13.0/24"

VAULT_HOST="vault.vault.svc.cluster.local"
VAULT_PORT="8200"

CLIENT_CONFIG="./vpn.conf"

echo "==== Checking requirements ===="
command -v kubectl >/dev/null || { echo "kubectl not found"; exit 1; }
command -v wg >/dev/null || { echo "wg not found. Run: brew install wireguard-tools"; exit 1; }

echo "==== Generating WireGuard keys ===="
SERVER_PRIVATE_KEY="$(wg genkey)"
SERVER_PUBLIC_KEY="$(echo "$SERVER_PRIVATE_KEY" | wg pubkey)"

CLIENT_PRIVATE_KEY="$(wg genkey)"
CLIENT_PUBLIC_KEY="$(echo "$CLIENT_PRIVATE_KEY" | wg pubkey)"

PRESHARED_KEY="$(wg genpsk)"

echo "==== Resetting VPN namespace ===="
kubectl delete namespace "$NAMESPACE" --ignore-not-found

echo "Waiting for namespace cleanup..."
while kubectl get namespace "$NAMESPACE" >/dev/null 2>&1; do
  sleep 2
done

kubectl create namespace "$NAMESPACE"

echo "==== Creating WireGuard server config ===="
cat > /tmp/wg0.conf <<EOF
[Interface]
Address = ${WG_SERVER_IP}/24
ListenPort = ${WG_PORT}
PrivateKey = ${SERVER_PRIVATE_KEY}

[Peer]
PublicKey = ${CLIENT_PUBLIC_KEY}
PresharedKey = ${PRESHARED_KEY}
AllowedIPs = ${WG_CLIENT_IP}/32
EOF

kubectl create secret generic wireguard-config \
  -n "$NAMESPACE" \
  --from-file=wg0.conf=/tmp/wg0.conf

echo "==== Deploying WireGuard + Vault proxy ===="
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: wireguard
  namespace: ${NAMESPACE}
spec:
  replicas: 2
  selector:
    matchLabels:
      app: wireguard
  template:
    metadata:
      labels:
        app: wireguard
    spec:
      affinity:
        podAntiAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            - labelSelector:
                matchLabels:
                  app: wireguard
              topologyKey: kubernetes.io/hostname

      initContainers:
        - name: copy-config
          image: busybox:latest
          command:
            - sh
            - -c
            - |
              mkdir -p /config/wg_confs
              cp /secret/wg0.conf /config/wg_confs/wg0.conf
              chmod 600 /config/wg_confs/wg0.conf
          volumeMounts:
            - name: wireguard-config
              mountPath: /secret
            - name: config
              mountPath: /config

      containers:
        - name: wireguard
          image: lscr.io/linuxserver/wireguard:latest
          securityContext:
            privileged: true
            capabilities:
              add:
                - NET_ADMIN
                - SYS_MODULE
          env:
            - name: PUID
              value: "1000"
            - name: PGID
              value: "1000"
            - name: TZ
              value: "Europe/Brussels"
          ports:
            - name: wireguard
              containerPort: 51820
              protocol: UDP
          volumeMounts:
            - name: config
              mountPath: /config

        - name: vault-proxy
          image: alpine/socat:latest
          args:
            - TCP-LISTEN:8200,fork,reuseaddr
            - TCP:vault.vault.svc.cluster.local:8200
          ports:
            - name: vault-proxy
              containerPort: 8200
              protocol: TCP

      volumes:
        - name: wireguard-config
          secret:
            secretName: wireguard-config
        - name: config
          emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: wireguard
  namespace: ${NAMESPACE}
spec:
  type: LoadBalancer
  selector:
    app: wireguard
  ports:
    - name: wireguard
      port: 51820
      targetPort: 51820
      protocol: UDP
EOF

echo "==== Waiting for WireGuard pod ===="
kubectl rollout status deployment/wireguard -n "$NAMESPACE"

echo "==== Waiting for external VPN IP ===="
EXTERNAL_IP=""

for i in {1..60}; do
  EXTERNAL_IP="$(kubectl get svc wireguard -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"

  if [[ -n "$EXTERNAL_IP" ]]; then
    break
  fi

  echo "Waiting for LoadBalancer IP..."
  sleep 5
done

if [[ -z "$EXTERNAL_IP" ]]; then
  echo "ERROR: No external IP assigned yet."
  echo "Check with: kubectl get svc -n vpn"
  exit 1
fi

echo "External VPN IP: $EXTERNAL_IP"

echo "==== Creating client VPN config ===="
cat > "$CLIENT_CONFIG" <<EOF
[Interface]
Address = ${WG_CLIENT_IP}/32
PrivateKey = ${CLIENT_PRIVATE_KEY}
DNS = 1.1.1.1

[Peer]
PublicKey = ${SERVER_PUBLIC_KEY}
PresharedKey = ${PRESHARED_KEY}
Endpoint = ${EXTERNAL_IP}:${WG_PORT}
AllowedIPs = ${WG_SERVER_IP}/32
PersistentKeepalive = 25
EOF

chmod 600 "$CLIENT_CONFIG"

echo
echo "==== Done ===="
echo "Client config created: $CLIENT_CONFIG"
echo
echo "Import vpn.conf into the WireGuard app."
echo
echo "After connecting, test:"
echo "ping ${WG_SERVER_IP}"
echo
echo "Then access Vault through VPN:"
echo "export VAULT_ADDR=http://${WG_SERVER_IP}:${VAULT_PORT}"
echo "vault status"
echo
echo "Demo checks:"
echo "kubectl get svc -n vault"
echo "kubectl get pods -n vpn"