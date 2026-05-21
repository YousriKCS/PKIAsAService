# terraform version & providers 
terraform {
  required_version = ">= 1.0.0"

  required_providers {
    ovh = {
      source  = "ovh/ovh"
      version = "~> 2.12"
    }
    kubernetes = {
      source = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
  }
}

# provider api keys
provider "ovh" {
  endpoint           = var.ovh_endpoint
  application_key    = var.ovh_application_key
  application_secret = var.ovh_application_secret
  consumer_key       = var.ovh_consumer_key
}

# project Id
data "ovh_cloud_project" "project" {
  service_name = var.service_name
}

# private network
resource "ovh_cloud_project_network_private" "pki_net" {
  service_name = var.service_name
  vlan_id      = 0
  name         = "pki-private-network"
  regions      = ["GRA9"]
}

# subnet of the private network
resource "ovh_cloud_project_network_private_subnet" "pki_subnet" {
  service_name = var.service_name
  network_id   = ovh_cloud_project_network_private.pki_net.id
  region       = "GRA9"
  network      = "10.0.0.0/24"
  start        = "10.0.0.2"
  end          = "10.0.0.254"
  dhcp         = true
  no_gateway   = false
}

# gateway for outbound internet access from the private network
resource "ovh_cloud_project_gateway" "pki_gateway" {
  service_name = var.service_name
  name         = "pki-gateway"
  model        = "s"
  region       = ovh_cloud_project_network_private_subnet.pki_subnet.region

  network_id = tolist(ovh_cloud_project_network_private.pki_net.regions_attributes[*].openstackid)[0]
  subnet_id  = ovh_cloud_project_network_private_subnet.pki_subnet.id
}

# cluster K8s
resource "ovh_cloud_project_kube" "cluster" {
  service_name = var.service_name
  name         = "pki_kubernetes-cluster"
  region       = "GRA9"

  private_network_id = tolist(ovh_cloud_project_network_private.pki_net.regions_attributes[*].openstackid)[0]
  depends_on = [
    ovh_cloud_project_network_private_subnet.pki_subnet,
    #ovh_cloud_project_gateway.pki_gateway
  ]
}


# nodepool
resource "ovh_cloud_project_kube_nodepool" "pki-pool1" {
  service_name  = var.service_name
  kube_id       = ovh_cloud_project_kube.cluster.id
  name          = "pool1"
  flavor_name   = "b3-8"
  desired_nodes = 3
  min_nodes     = 3
  max_nodes     = 3
}

