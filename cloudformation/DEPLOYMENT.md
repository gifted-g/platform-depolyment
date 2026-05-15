# Hoop Production Infrastructure - CloudFormation Deployment Guide

## Overview

This CloudFormation infrastructure provides a production-grade AWS setup for the Hoop microservices platform with:

- **6 Microservices** running on ECS Fargate
- **VPC** with public/private subnets and NAT gateways
- **Application Load Balancer** with path-based routing
- **Data Services**: RDS PostgreSQL, DocumentDB (MongoDB), ElastiCache Redis
- **Coturn Server** on EC2 with auto-recovery
- **Uptime Kuma** monitoring service
- **Auto Scaling** (min 2, max 6 tasks per service)
- **CloudWatch Logs** for all containers

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    Application Load Balancer                │
│                    (Public Subnets)                          │
└──────────────────────┬──────────────────────────────────────┘
                       │
        ┌──────────────┼──────────────┐
        │              │              │
   ┌────▼────┐   ┌────▼────┐   ┌────▼────┐
   │ Service │   │ Service │   │ Service │
   │   ECS   │   │   ECS   │   │   ECS   │
   └────┬────┘   └────┬────┘   └────┬────┘
        │              │              │
        └──────────────┼──────────────┘
                       │
        ┌──────────────┼──────────────┐
        │              │              │
   ┌────▼────┐   ┌────▼────┐   ┌────▼────┐
   │   RDS   │   │DocumentDB│  │  Redis  │
   │Postgres │   │  MongoDB │  │ElastiCache│
   └─────────┘   └─────────┘   └─────────┘
```

## Prerequisites

1. **AWS CLI** configured with appropriate credentials
2. **ECR Repositories** created with images:
   - `hoop/wallet-payment-service:latest`
   - `hoop/backoffice-service:latest`
   - `hoop/auth-user-service:latest`
   - `hoop/group-community-service:latest`
   - `hoop/chat-notification-service:latest`
3. **EC2 Key Pair** for Coturn server SSH access
4. **ACM Certificate** (optional, for HTTPS)

## Deployment Steps

### Step 1: Deploy Master Stack

The master stack creates the foundational infrastructure:

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-master \
  --template-body file://master.yaml \
  --parameters \
    ParameterKey=Environment,ParameterValue=prod \
    ParameterKey=ECRAccountId,ParameterValue=434909725294 \
    ParameterKey=AWSRegion,ParameterValue=us-east-1 \
    ParameterKey=DBUsername,ParameterValue=postgres \
    ParameterKey=DBPassword,ParameterValue=YOUR_DB_PASSWORD \
    ParameterKey=DocumentDBUsername,ParameterValue=admin \
    ParameterKey=DocumentDBPassword,ParameterValue=YOUR_DOCDB_PASSWORD \
    ParameterKey=EC2KeyPairName,ParameterValue=your-key-pair-name \
    ParameterKey=SSLCertificateArn,ParameterValue=arn:aws:acm:us-east-1:ACCOUNT:certificate/CERT_ID \
  --capabilities CAPABILITY_NAMED_IAM \
  --region us-east-1
```

**Note**: If you don't have an SSL certificate, leave `SSLCertificateArn` empty. The stack will use HTTP only.

### Step 2: Wait for Master Stack to Complete

```bash
aws cloudformation wait stack-create-complete \
  --stack-name hoop-prod-master \
  --region us-east-1
```

### Step 3: Get Stack Outputs

```bash
aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs' \
  --region us-east-1
```

Save these outputs - you'll need them for service deployments.

### Step 4: Deploy Individual Services

Deploy each service stack using the outputs from the master stack:

#### Wallet Payment Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-wallet-payment \
  --template-body file://ecs-services/wallet-payment.yaml \
  --parameters \
    ParameterKey=Environment,ParameterValue=prod \
    ParameterKey=ClusterArn,ParameterValue=<from-master-output> \
    ParameterKey=ClusterName,ParameterValue=<from-master-output> \
    ParameterKey=ExecutionRoleArn,ParameterValue=<from-master-output> \
    ParameterKey=TaskRoleArn,ParameterValue=<from-master-output> \
    ParameterKey=AutoScalingRoleArn,ParameterValue=<from-master-output> \
    ParameterKey=LogGroupName,ParameterValue=/ecs/prod \
    ParameterKey=VpcId,ParameterValue=<from-master-output> \
    ParameterKey=PrivateSubnets,ParameterValue=<subnet1,subnet2> \
    ParameterKey=ECSServiceSecurityGroupId,ParameterValue=<from-master-output> \
    ParameterKey=LoadBalancerArn,ParameterValue=<from-master-output> \
    ParameterKey=MainListenerArn,ParameterValue=<from-master-output> \
    ParameterKey=RDSSecretArn,ParameterValue=<from-master-output> \
    ParameterKey=RedisEndpoint,ParameterValue=<from-master-output> \
  --region us-east-1
```

#### Backoffice Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-backoffice \
  --template-body file://ecs-services/backoffice.yaml \
  --parameters <same-as-above>
```

#### Auth User Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-auth-user \
  --template-body file://ecs-services/auth-user.yaml \
  --parameters <same-as-above>
```

#### Group Community Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-group-community \
  --template-body file://ecs-services/group-community.yaml \
  --parameters \
    <same-as-above> \
    ParameterKey=LoadBalancerDNS,ParameterValue=<from-master-output>
```

#### Chat Notification Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-chat-notification \
  --template-body file://ecs-services/chat-notification.yaml \
  --parameters \
    <same-as-above> \
    ParameterKey=DocumentDBSecretArn,ParameterValue=<from-master-output> \
    ParameterKey=DocumentDBEndpoint,ParameterValue=<from-master-output> \
    ParameterKey=LoadBalancerDNS,ParameterValue=<from-master-output>
```

#### Uptime Kuma Service

```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-uptime-kuma \
  --template-body file://ecs-services/uptime-kuma.yaml \
  --parameters <same-as-above>
```

## Service Endpoints

After deployment, services will be accessible via the ALB at:

- **Wallet Payment**: `http://<ALB-DNS>/wallet/*`
- **Backoffice**: `http://<ALB-DNS>/backoffice/*`
- **Auth User**: `http://<ALB-DNS>/auth/*`
- **Group Community**: `http://<ALB-DNS>/group/*`
- **Chat Notification**: `http://<ALB-DNS>/chat/*`
- **Uptime Kuma**: `http://<ALB-DNS>/monitoring/*`

## Configuration

### Environment Variables

Services are configured with:
- Database credentials from AWS Secrets Manager
- Redis endpoint from ElastiCache
- DocumentDB endpoint for chat-notification service
- Service URLs for inter-service communication

### Secrets Manager

Database credentials are stored in AWS Secrets Manager:
- `prod/rds/postgres` - RDS PostgreSQL credentials
- `prod/documentdb` - DocumentDB credentials

Access these secrets in your application code using the AWS SDK.

### Auto Scaling

All services are configured with:
- **Min Capacity**: 2 tasks
- **Max Capacity**: 6 tasks
- **CPU Target**: 70%
- **Memory Target**: 80%

Scaling policies automatically adjust task count based on CPU and memory utilization.

## Monitoring

### CloudWatch Logs

All container logs are sent to CloudWatch Logs:
- Log Group: `/ecs/prod`
- Log Streams: `<service-name>/<task-id>`

### Uptime Kuma

Access Uptime Kuma dashboard at:
- `http://<ALB-DNS>/monitoring/`

Configure monitors for:
- Service health endpoints
- ALB health checks
- Database connectivity

### CloudWatch Alarms

Auto-recovery alarm is configured for the Coturn EC2 instance. If the system status check fails, the instance will automatically recover.

## Security

### Security Groups

- **ALB Security Group**: Allows HTTP (80) and HTTPS (443) from internet
- **ECS Service Security Group**: Allows outbound traffic only
- **RDS Security Group**: Allows PostgreSQL (5432) from ECS tasks only
- **DocumentDB Security Group**: Allows MongoDB (27017) from ECS tasks only
- **Redis Security Group**: Allows Redis (6379) from ECS tasks only
- **Coturn Security Group**: Allows STUN/TURN ports (3478, 5349, 49152-65535)

### IAM Roles

- **ECS Execution Role**: Pulls images from ECR, writes to CloudWatch Logs, reads from Secrets Manager
- **ECS Task Role**: Application-level permissions (minimal by default)
- **Auto Scaling Role**: Manages ECS service scaling
- **Coturn Instance Role**: CloudWatch logging and EC2 describe permissions

## Cost Optimization

### Free Tier Eligible

- **RDS PostgreSQL**: `db.t3.micro` instance
- **DocumentDB**: `db.t4g.medium` instance (check current free tier eligibility)
- **Redis**: `cache.t3.micro` instance

### Cost Considerations

- **NAT Gateways**: ~$32/month each (2 gateways = ~$64/month)
- **ALB**: ~$16/month + data transfer
- **ECS Fargate**: Pay per vCPU and memory used
- **EC2 Coturn**: `t3.medium` instance (~$30/month)

## Troubleshooting

### Service Not Starting

1. Check CloudWatch Logs: `/ecs/prod/<service-name>`
2. Verify ECR image exists and is accessible
3. Check Secrets Manager permissions
4. Verify security group rules

### Database Connection Issues

1. Verify security groups allow traffic from ECS tasks
2. Check Secrets Manager secret ARN is correct
3. Verify database endpoint is correct

### ALB Health Check Failures

1. Verify health check path is correct (`/actuator/health` for Spring Boot, `/health` for Node.js)
2. Check container logs for application errors
3. Verify target group is registered with healthy targets

## Updates

### Updating Service Images

1. Push new image to ECR: `docker push <account>.dkr.ecr.us-east-1.amazonaws.com/hoop/<service>:latest`
2. Force new deployment:
   ```bash
   aws ecs update-service \
     --cluster prod-hoop-cluster \
     --service prod-<service-name> \
     --force-new-deployment \
     --region us-east-1
   ```

### Scaling Services

Update the `DesiredCount` in the service stack or use the AWS Console to adjust auto-scaling limits.

## Cleanup

To delete all resources:

```bash
# Delete service stacks first
aws cloudformation delete-stack --stack-name hoop-prod-uptime-kuma
aws cloudformation delete-stack --stack-name hoop-prod-chat-notification
aws cloudformation delete-stack --stack-name hoop-prod-group-community
aws cloudformation delete-stack --stack-name hoop-prod-auth-user
aws cloudformation delete-stack --stack-name hoop-prod-backoffice
aws cloudformation delete-stack --stack-name hoop-prod-wallet-payment

# Wait for service stacks to delete
# Then delete master stack
aws cloudformation delete-stack --stack-name hoop-prod-master
```

**Warning**: This will delete all data in RDS, DocumentDB, and Redis. Backup first if needed!

## Support

For issues or questions:
1. Check CloudWatch Logs
2. Review CloudFormation stack events
3. Verify IAM permissions
4. Check security group rules

