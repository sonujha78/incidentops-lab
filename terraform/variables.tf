variable "project" {
  description = "Prefix used for all resource names"
  type        = string
  default     = "incidentops-tf"
}

variable "app_version" {
  description = "Version tag for the application image"
  type        = string
  default     = "0.1.0"
}

variable "postgres_user" {
  type    = string
  default = "app"
}

variable "postgres_db" {
  type    = string
  default = "app"
}

variable "postgres_password" {
  description = "Database password (set in terraform.tfvars, never commit it)"
  type        = string
  sensitive   = true
}

variable "nginx_port" {
  description = "Host port for the Nginx entrypoint"
  type        = number
  default     = 8081
}

variable "chaos_enabled" {
  type    = bool
  default = false
}
