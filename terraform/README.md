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


## Terraform State File (terraform.tfstate)

Although not manually written, Terraform automatically generates a **state file** called:

# terraform.tfstate


This file stores the current state of the infrastructure that Terraform manages.

It contains information such as:

- resource IDs
- infrastructure metadata
- current configuration state

Terraform uses this file to compare the **desired state** (defined in `.tf` files) with the **actual state** of the infrastructure.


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
```
