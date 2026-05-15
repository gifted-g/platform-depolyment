#!/bin/bash
set -e

ENVIRONMENT=${1:-production}
TAG=${2:-$(git rev-parse --short HEAD)}

echo "🚀 Deploying Hoop Platform - Environment: $ENVIRONMENT, Tag: $TAG"

# Export environment variables
export ENVIRONMENT=$ENVIRONMENT
export TAG=$TAG
export DOMAIN=$(terraform output -raw domain_name)
export POSTGRES_PASSWORD=$(terraform output -raw postgres_password)
export REDIS_PASSWORD=$(terraform output -raw redis_password)

# Deploy to Docker Swarm
docker stack deploy -c docker-compose.prod.yml hoop --prune

# Wait for services to be ready
sleep 30

# Run health checks
echo "Running health checks..."
for service in auth-user-service wallet-payment-service group-community-service chat-notification-service; do
  if docker service ps hoop_$service --filter "desired-state=running" | grep -q "Running"; then
    echo "✅ $service is running"
  else
    echo "❌ $service failed to start"
    exit 1
  fi
done

echo "✅ Deployment completed successfully!"
