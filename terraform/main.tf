terraform {
  required_version = ">= 1.0.0"

  required_providers {
    ovh = {
      source  = "ovh/ovh"
      version = "~> 2.0"
    }
    kubernetes = {
      source = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
  }
}

provider "ovh" {
  endpoint           = var.ovh_endpoint
  application_key    = var.ovh_application_key
  application_secret = var.ovh_application_secret
  consumer_key       = var.ovh_consumer_key
}

data "ovh_cloud_project" "project" {
  service_name = var.service_name
}

resource "ovh_cloud_project_kube" "cluster" {
  service_name = var.service_name
  name         = "pki_kubernetes-cluster"
  region       = "GRA9"
}

provider "kubernetes" {
  config_path = "~/.kube/config"
}

resource "kubernetes_namespace" "pki" {
  metadata {
    name = "pki-system"
  }
}

resource "ovh_cloud_project_kube_nodepool" "pki-pool1" {
  service_name  = var.service_name
  kube_id       = ovh_cloud_project_kube.cluster.id
  name          = "pool1"
  flavor_name   = "b3-8"
  desired_nodes = 1
  min_nodes     = 1
  max_nodes     = 2
}
