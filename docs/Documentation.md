# Terraform + Kubernetes on OVHcloud – Command Documentation

## Overview

This document contains the main commands used to:

- initialize a Terraform project
- configure Terraform for OVHcloud
- provision a Kubernetes cluster
- connect to the cluster with `kubectl`
- create Kubernetes resources with Terraform
- test pods inside the cluster
- destroy infrastructure again

---

# Terraform project setup

```bash

terraform init

# Preview infrastructure changes
terraform plan

# Apply infrastructure changes
terraform apply

# Destroy infrastructure
terraform destroy

# Kubernetes (kubectl) Commands
# Check cluster connection
kubectl cluster-info

# Show cluster nodes
kubectl get nodes

# Show pods in all namespaces
kubectl get pods -A

# Show all namespaces
kubectl get ns

# Show all resources in a namespace
kubectl get all -n pki-system

# Show pods with additional information
kubectl get pods -o wide -n pki-system

# Show detailed node information
kubectl describe node <node-name>

# Typical Kubernetes Debug Commands
kubectl cluster-info
kubectl get nodes
kubectl get pods -A
kubectl get ns
kubectl get all -n pki-system

# Pod Management
# Create a pod
kubectl run pod1 --image=nginx -n pki-system
# Create another pod
kubectl run pod2 --image=nginx -n pki-system
# Delete pods
kubectl delete pod pod1 -n pki-system
kubectl delete pod pod2 -n pki-system

#Pod Management
# Create a pod
kubectl run pod1 --image=nginx -n pki-system
# Create another pod
kubectl run pod2 --image=nginx -n pki-system
# Delete pods
kubectl delete pod pod1 -n pki-system
kubectl delete pod pod2 -n pki-system

# Service Management
# Expose deployment with NodePort
kubectl expose deployment nginx --type=NodePort --port=80 -n pki-system
# Show services
kubectl get svc -n pki-system
# Delete service
kubectl delete service nginx -n pki-system

# Cleanup Commands
# Delete all resources in namespace
kubectl delete all --all -n pki-system
# Delete namespace
kubectl delete namespace pki-system

# Terraform File Structure and Purpose

During this project several Terraform configuration files were used. Each file has a specific role in organizing the infrastructure configuration.

## main.tf

The `main.tf` file contains the **main infrastructure configuration**.

It defines the actual resources that Terraform should create or manage.  
Examples of resources include:

- Kubernetes clusters
- Node pools
- Namespaces
- Cloud infrastructure components

In this project `main.tf` was used to define:

- the OVHcloud Kubernetes cluster
- the Kubernetes node pool
- the `pki-system` namespace inside the cluster

Terraform reads this file to determine **what infrastructure should exist**.


## variables.tf

The `variables.tf` file defines **input variables** used by the Terraform configuration.

Variables allow the configuration to be reusable and flexible instead of hardcoding values.

Typical variables defined in this file include:

- OVH application key
- OVH application secret
- OVH consumer key
- OVH API endpoint
- OVH project ID (`service_name`)

Declaring variables separately makes the configuration easier to maintain and safer to share.

## terraform.tfvars

The `terraform.tfvars` file contains the **actual values for the variables** defined in `variables.tf`.

Instead of hardcoding sensitive values in the configuration, they are stored here.

Example values stored in this file:

- OVH API credentials
- Project identifiers
- Environment-specific configuration

This file is typically **excluded from Git repositories** because it may contain sensitive information.


## outputs.tf

The `outputs.tf` file defines **output values that Terraform prints after applying a configuration**.

Outputs help display useful information about the deployed infrastructure.

Examples include:

- the OVH project ID
- cluster endpoints
- resource identifiers

These outputs are also stored in the Terraform state and can be referenced by other modules or scripts.

## Typical Terraform Project Structure

terraform/
│
├── main.tf
├── variables.tf
├── terraform.tfvars
├── outputs.tf
└── terraform.tfstate


This structure helps organize the infrastructure configuration and separates:

- infrastructure definitions
- variable declarations
- variable values
- output information



#Show details of a specific Terraform resource

#Private network:
terraform state show ovh_cloud_project_network_private.pki_net

#Private subnet:
terraform state show ovh_cloud_project_network_private_subnet.pki_subnet

#Kubernetes cluster:
terraform state show ovh_cloud_project_kube.cluster

#Node pool:
terraform state show ovh_cloud_project_kube_nodepool.pki-pool1


#Kubernetes Verification Commands
##Check cluster connection
kubectl cluster-info
##Show nodes in the cluster
kubectl get nodes
##Show pods in all namespaces
kubectl get pods -A
##Show namespaces
kubectl get ns
##Show resources inside the PKI namespace
kubectl get all -n pki-system
#Network Verification Commands
##Show node networking information
kubectl get nodes -o wide
##Show node details
kubectl describe node <node-name>

#Example:
kubectl describe node pool1-node-xxxx

#Terraform Infrastructure Lifecycle
##Typical workflow used during deployment:

terraform init
terraform plan
terraform apply
terraform destroy

# show private network
terraform state show ovh_cloud_project_kube.cluster
terraform state show ovh_cloud_project_network_private.pki_net
terraform state show ovh_cloud_project_network_private_subnet.pki_subnet

# output config file
terraform output -raw kubeconfig > kubeconfig.yaml
export KUBECONFIG=./kubeconfig.yaml
kubectl get nodes
kubectl get pods -A

# testing pods for internal communication in a private network
kubectl run pod-a --image=busybox --restart=Never -- sleep 3600
kubectl run pod-b --image=busybox --restart=Never -- sleep 3600
kubectl get pods
kubectl get pods -o wide


kubectl exec -it pod-a -- sh
# now ping pod b
ping 10.2.0.7
# we get:
PING 10.2.0.7 (10.2.0.7): 56 data bytes
64 bytes from 10.2.0.7: seq=0 ttl=63 time=0.409 ms
64 bytes from 10.2.0.7: seq=1 ttl=63 time=0.154 ms

nslookup kubernetes.default
Server:		10.3.0.10
Address:	10.3.0.10:53

terraform state list

# now we can start a test application 

kubectl apply -f ../kubernetes/test-pki.yaml

kubectl get pods -n pki-system

# install all the required CLI tools
kubectl version --client
helm version
jq --version
realpath --version

# verify 
kubectl version --client
helm version
jq --version
realpath --version

# port forward
kubectl port-forward deployment/pki-test-app-dynamic 8443:443 -n pki-system
https://localhost:8443/

# loadbalancer aanmaken
kubectl apply -f vault-lb.yaml
kubectl get svc -n vault
EXTERNAL-IP: 51.xxx.xxx.xxx
https://<external-ip>:8200

cat ../vault/vault-init.json
token = ...
http://<external-ip>:8200/v1/sys/health


pki-test-app-67cd58b67-6mz7f
export KUBECONFIG=../terraform/kubeconfig.yaml

kubectl get certificates -A
kubectl get orders -A
kubectl get challenges -A

kubectl get svc -n ingress-nginx


SERIAL="0b:de:7e:2a:a9:33:b7:f8:cd:15:cf:f7:bd:12:92:88:8c:ee:12:ad"

kubectl exec -n vault vault-0 -- sh -c "
export VAULT_ADDR='http://127.0.0.1:8200'
export VAULT_TOKEN='$ROOT_TOKEN'
vault read pki_int/cert/$SERIAL
"


VPN

ping 10.13.13.1
kubectl get svc -n vault
kubectl get pods -n vpn
kubectl exec -n vpn deploy/wireguard -- curl -s http://10.3.212.111:8200/v1/sys/health

export VAULT_ADDR=http://10.13.13.1:8200
export VAULT_TOKEN=$(jq -r '.root_token' ../vault/vault-init.json)

vault status
vault read totp/code/admin
vault write totp/code/admin code=<CODE_FROM_PHONE>

kubectl get pods -A -o wide | grep -E 'vault|vpn|pki-system'

kubectl exec -n vault vault-0 -- vault status     
kubectl exec -n vault vault-1 -- vault status
kubectl exec -n vault vault-2 -- vault status

terraform output -raw kubeconfig > kubeconfig.yaml
export KUBECONFIG="$(pwd)/kubeconfig.yaml"  

kubectl exec -it -n pki-system pki-test-app-dynamic-55ddcdd57c-n4wgg -- sh
openssl x509 -in tls.crt -noout -enddate
kubectl exec -n pki-system pki-test-app-dynamic-55ddcdd57c-n4wgg -- \
openssl x509 -in /vault/secrets/tls.crt -noout -serial -dates
```
