# K8s config
provider "kubernetes" {
 config_path = "./kubeconfig.yaml"
}

# K8s namespace
resource "kubernetes_namespace" "pki" {
 metadata {
  name = "pki-system"
 }
}
