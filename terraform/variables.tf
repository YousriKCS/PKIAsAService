# api keys
variable "ovh_application_key" {
  type      = string
  sensitive = true
}

variable "ovh_application_secret" {
  type      = string
  sensitive = true
}

variable "ovh_consumer_key" {
  type      = string
  sensitive = true
}

variable "ovh_endpoint" {
  type = string
}

# project variable name
variable "service_name" {
  type        = string
  description = "OVH Public Cloud Project ID"
}
