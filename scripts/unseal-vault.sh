
#!/usr/bin/env bash

KEY1=$(jq -r '.unseal_keys_b64[0]' ../vault/vault-init.json)
KEY2=$(jq -r '.unseal_keys_b64[1]' ../vault/vault-init.json)
KEY3=$(jq -r '.unseal_keys_b64[2]' ../vault/vault-init.json)

kubectl exec -n vault vault-0 -- vault operator unseal "$KEY1"
kubectl exec -n vault vault-0 -- vault operator unseal "$KEY2"
kubectl exec -n vault vault-0 -- vault operator unseal "$KEY3"

kubectl exec -n vault vault-1 -- vault operator unseal "$KEY1"
kubectl exec -n vault vault-1 -- vault operator unseal "$KEY2"
kubectl exec -n vault vault-1 -- vault operator unseal "$KEY3"

kubectl exec -n vault vault-2 -- vault operator unseal "$KEY1"
kubectl exec -n vault vault-2 -- vault operator unseal "$KEY2"
kubectl exec -n vault vault-2 -- vault operator unseal "$KEY3"