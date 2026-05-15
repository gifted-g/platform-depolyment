# Hoop Platform - Cloud-Agnostic Microservices Infrastructure

## Quick Start

### Prerequisites
- Docker and Docker Compose
- Terraform >= 1.5.0
- Make

### Deployment Steps

1. **Initialize infrastructure**
```bash
make init
make plan
make apply
cd c:/Users/A1/Downloads/hoop && echo "Reviewed cloudformation + compose + setup script"

make deploy
# Scale services
docker service scale hoop_auth-user-service=5

# View logs
make logs SERVICE=auth-user-service

# Create backup
make backup

# Clean up
make clean

# Set your provider credentials
export HETZNER_API_TOKEN="your-token"
export CLOUDFLARE_API_TOKEN="your-token"

# Deploy infrastructure
make init
make plan
make apply

# Deploy applications
make deploy







# Navigate to a clean location (outside the existing hoop directory)
cd ~/Downloads

# Create a fresh directory for the new Terraform-based infrastructure
mkdir -p hoop-terraform-platform
cd hoop-terraform-platform

# Now run the complete generation script
cat > generate.sh << 'GENERATOR_EOF'
#!/bin/bash
# Hoop Platform - Complete Infrastructure Generator

set -e

PROJECT_ROOT="hoop-platform"
echo "🚀 Generating Hoop Platform infrastructure at: $PROJECT_ROOT"

# Create root directory
mkdir -p $PROJECT_ROOT
cd $PROJECT_ROOT

# Create directory structure
echo "📁 Creating directory structure..."
mkdir -p services/{auth-user-service,wallet-payment-service,group-community-service,chat-notification-service,backoffice-service,uptime-kuma}
mkdir -p infrastructure/{terraform/{environments/{dev,staging,production},modules/{networking,compute,docker-host,monitoring,security,backups},providers,scripts,templates},docker/{compose,images,scripts},nginx/{conf.d,ssl,rate-limit},traefik/{dynamic,static},monitoring/{prometheus,grafana,loki,uptime-kuma},ansible}
mkdir -p scripts/{deploy,backup,restore,migration}
mkdir -p .github/workflows
mkdir -p docs/{architecture,deployment,scaling,security,operations}
mkdir -p backups

# Create Terraform files
echo "🏗️  Generating Terraform configurations..."
cat > infrastructure/terraform/main.tf << 'TFEOF'
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    hetzner = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.45"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

variable "cloud_provider" {
  default = "hetzner"
}

variable "environment" {
  default = "production"
}

variable "hetzner_api_token" {
  sensitive = true
}

variable "cloudflare_api_token" {
  sensitive = true
}

resource "random_password" "postgres_password" {
  length  = 24
  special = false
}

resource "random_password" "redis_password" {
  length  = 24
  special = false
}

output "postgres_password" {
  value     = random_password.postgres_password.result
  sensitive = true
}

output "redis_password" {
  value     = random_password.redis_password.result
  sensitive = true
}
TFEOF

# Create docker-compose files
echo "🐳 Generating Docker Compose configurations..."
cat > docker-compose.prod.yml << 'DOCKEREOF'
version: '3.8'

services:
  postgres:
    image: postgres:15-alpine
    environment:
      POSTGRES_DB: hoop_production
      POSTGRES_USER: hoop_user
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:-changeme}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    networks:
      - database
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U hoop_user"]
      interval: 10s
      timeout: 5s
      retries: 5
    restart: unless-stopped

  redis:
    image: redis:7-alpine
    command: redis-server --requirepass ${REDIS_PASSWORD:-changeme}
    volumes:
      - redis_data:/data
    networks:
      - backend
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 10s
      timeout: 5s
      retries: 5
    restart: unless-stopped

  auth-user-service:
    image: ghcr.io/hoop/auth-user:latest
    environment:
      DB_HOST: postgres
      DB_PASSWORD: ${POSTGRES_PASSWORD}
      REDIS_PASSWORD: ${REDIS_PASSWORD}
    networks:
      - backend
      - database
    depends_on:
      - postgres
      - redis
    restart: unless-stopped
    ports:
      - "8081:8080"

volumes:
  postgres_data:
  redis_data:

networks:
  frontend:
    driver: bridge
  backend:
    driver: bridge
    internal: true
  database:
    driver: bridge
    internal: true
DOCKEREOF

cat > docker-compose.dev.yml << 'DEVEOF'
version: '3.8'

services:
  postgres:
    image: postgres:15-alpine
    environment:
      POSTGRES_DB: hoop_dev
      POSTGRES_USER: hoop_user
      POSTGRES_PASSWORD: dev_password
    ports:
      - "5432:5432"
    volumes:
      - postgres_dev_data:/var/lib/postgresql/data

  redis:
    image: redis:7-alpine
    command: redis-server --requirepass dev_password
    ports:
      - "6379:6379"
    volumes:
      - redis_dev_data:/data

volumes:
  postgres_dev_data:
  redis_dev_data:
DEVEOF

# Create Makefile
echo "🔧 Creating Makefile..."
cat > Makefile << 'MAKEFILE'
.PHONY: help up down logs clean

help:
	@echo "Available commands:"
	@echo "  make dev         - Start development environment"
	@echo "  make prod        - Start production environment"
	@echo "  make down        - Stop all services"
	@echo "  make logs        - View logs"
	@echo "  make clean       - Clean up volumes"

dev:
	docker-compose -f docker-compose.dev.yml up -d
	@echo "Development environment started"
	@echo "PostgreSQL: localhost:5432"
	@echo "Redis: localhost:6379"

prod:
	docker-compose -f docker-compose.prod.yml up -d
	@echo "Production environment started"

down:
	docker-compose -f docker-compose.dev.yml down
	docker-compose -f docker-compose.prod.yml down

logs:
	docker-compose -f docker-compose.$(ENV).yml logs -f

clean:
	docker-compose -f docker-compose.dev.yml down -v
	docker-compose -f docker-compose.prod.yml down -v
MAKEFILE

# Create deployment script
echo "📜 Creating deployment scripts..."
cat > scripts/deploy/deploy.sh << 'DEPLOYEOF'
#!/bin/bash
set -e

ENV=${1:-production}

echo "🚀 Deploying Hoop Platform - $ENV environment"

# Check if Docker is running
if ! docker info > /dev/null 2>&1; then
    echo "❌ Docker is not running. Please start Docker first."
    exit 1
fi

# Create .env file if it doesn't exist
if [ ! -f .env ]; then
    echo "Creating .env file with default values..."
    cat > .env << EOF
POSTGRES_PASSWORD=$(openssl rand -base64 24)
REDIS_PASSWORD=$(openssl rand -base64 24)
DOMAIN=localhost
ENVIRONMENT=$ENV
