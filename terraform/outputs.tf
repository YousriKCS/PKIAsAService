output "project_id" {
  value = data.ovh_cloud_project.project.service_name
}

output "kubeconfig" {
  value     = ovh_cloud_project_kube.cluster.kubeconfig
  sensitive = true
}