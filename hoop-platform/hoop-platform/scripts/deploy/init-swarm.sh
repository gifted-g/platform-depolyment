#!/bin/bash
set -e

# Install Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh

# Initialize Swarm
sudo docker swarm init --advertise-addr $(curl -s ifconfig.me)

# Create networks
docker network create --driver overlay --attachable frontend
docker network create --driver overlay --internal backend
docker network create --driver overlay --internal database

echo "✅ Docker Swarm initialized successfully"
