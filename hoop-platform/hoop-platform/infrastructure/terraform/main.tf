locals {
  provider_type = var.cloud_provider
  common_tags = {
    Environment = var.environment
    Project     = "hoop-platform"
    ManagedBy   = "terraform"
  }
}

module "compute" {
  source = "./modules/compute"
  
  provider_type   = local.provider_type
  environment     = var.environment
  instance_count  = var.instance_count
  instance_type   = var.instance_type
  
  hetzner_config = {
    location = var.hetzner_location
    image    = "ubuntu-22.04"
  }
  
  tags = local.common_tags
}

module "docker_host" {
  source = "./modules/docker-host"
  
  instance_ips    = module.compute.public_ips
  ssh_private_key = var.ssh_private_key
  docker_version  = "24.0.7"
  enable_swarm    = true
  swarm_manager_ip = module.compute.public_ips[0]
}

module "networking" {
  source = "./modules/networking"
  
  provider_type   = local.provider_type
  environment     = var.environment
  allowed_ports   = [
    { port = 22, protocol = "tcp", cidr = ["0.0.0.0/0"] },
    { port = 80, protocol = "tcp", cidr = ["0.0.0.0/0"] },
    { port = 443, protocol = "tcp", cidr = ["0.0.0.0/0"] },
    { port = 2377, protocol = "tcp", cidr = ["10.0.0.0/16"] }
  ]
}

module "security" {
  source = "./modules/security"
  instance_ips = module.compute.public_ips
  enable_fail2ban = true
  disable_password_auth = true
  ssh_port = 2222
}

resource "random_password" "postgres_password" {
  length  = 24
  special = false
}

resource "random_password" "redis_password" {
  length  = 24
  special = false
}

resource "random_password" "grafana_admin" {
  length  = 16
  special = true
}
