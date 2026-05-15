variable "cloud_provider" {
  description = "Cloud provider (hetzner, aws, digitalocean)"
  type        = string
  default     = "hetzner"
}

variable "environment" {
  description = "Environment (dev, staging, production)"
  type        = string
}

variable "instance_type" {
  description = "VPS instance type"
  type        = string
  default     = "cx21"
}

variable "instance_count" {
  description = "Number of instances"
  type        = number
  default     = 1
}

variable "hetzner_api_token" {
  description = "Hetzner API token"
  type        = string
  sensitive   = true
}

variable "hetzner_location" {
  description = "Hetzner location"
  type        = string
  default     = "ash"
}

variable "ssh_public_key" {
  description = "SSH public key"
  type        = string
  sensitive   = true
}

variable "ssh_private_key" {
  description = "SSH private key"
  type        = string
  sensitive   = true
}

variable "cloudflare_email" {
  description = "Cloudflare email"
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token"
  type        = string
  sensitive   = true
}

variable "domain_name" {
  description = "Domain name"
  type        = string
}

variable "do_api_token" {
  description = "DigitalOcean token"
  type        = string
  sensitive   = true
  default     = ""
}
