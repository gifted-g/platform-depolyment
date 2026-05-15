#!/bin/bash
set -e

BACKUP_DIR="/backups/hoop-$(date +%Y%m%d-%H%M%S)"
mkdir -p $BACKUP_DIR

echo "📦 Creating backup at $BACKUP_DIR"

# Backup PostgreSQL
docker exec $(docker ps -qf "name=postgres") pg_dump -U hoop_user > $BACKUP_DIR/postgres.sql

# Backup Redis
docker exec $(docker ps -qf "name=redis") redis-cli --rdb $BACKUP_DIR/dump.rdb

# Backup configurations
cp -r /etc/traefik $BACKUP_DIR/
cp docker-compose.prod.yml $BACKUP_DIR/

# Compress backup
tar -czf $BACKUP_DIR.tar.gz $BACKUP_DIR/

# Upload to S3 (optional)
if [ -n "$AWS_ACCESS_KEY_ID" ]; then
  aws s3 cp $BACKUP_DIR.tar.gz s3://hoop-backups/
fi

echo "✅ Backup completed: $BACKUP_DIR.tar.gz"
