# 🚀 Next Steps - Deployment Roadmap

## ✅ What's Done
- ✅ Master CloudFormation template created
- ✅ All 6 service templates created
- ✅ Infrastructure validated and fixed
- ✅ Documentation created

## 📋 Immediate Next Steps (In Order)

### **STEP 1: Prepare Prerequisites** (30 minutes)

#### 1.1 Verify ECR Repositories Exist
```bash
# Check if repositories exist
aws ecr describe-repositories --region us-east-1 | grep hoop

# If missing, create them:
aws ecr create-repository --repository-name hoop/wallet-payment-service --region us-east-1
aws ecr create-repository --repository-name hoop/backoffice-service --region us-east-1
aws ecr create-repository --repository-name hoop/auth-user-service --region us-east-1
aws ecr create-repository --repository-name hoop/group-community-service --region us-east-1
aws ecr create-repository --repository-name hoop/chat-notification-service --region us-east-1
```

#### 1.2 Ensure Docker Images Are Pushed
Your GitHub Actions workflows already handle this, but verify:
```bash
# Check if images exist with 'latest' tag
aws ecr describe-images \
  --repository-name hoop/wallet-payment-service \
  --image-ids imageTag=latest \
  --region us-east-1
```

**If images don't exist:**
- Trigger your CI/CD workflows to build and push images
- Or manually build and push:
  ```bash
  aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin 434909725294.dkr.ecr.us-east-1.amazonaws.com
  
  # For each service
  docker build -t hoop/wallet-payment-service:latest ./wallet-payment-service
  docker tag hoop/wallet-payment-service:latest 434909725294.dkr.ecr.us-east-1.amazonaws.com/hoop/wallet-payment-service:latest
  docker push 434909725294.dkr.ecr.us-east-1.amazonaws.com/hoop/wallet-payment-service:latest
  ```

#### 1.3 Create EC2 Key Pair (for Coturn server)
```bash
# Create key pair
aws ec2 create-key-pair \
  --key-name hoop-prod-keypair \
  --query 'KeyMaterial' \
  --output text > ~/.ssh/hoop-prod-keypair.pem

chmod 400 ~/.ssh/hoop-prod-keypair.pem

# Or use existing key pair name
```

#### 1.4 (Optional) Request SSL Certificate
```bash
# Request ACM certificate
aws acm request-certificate \
  --domain-name yourdomain.com \
  --validation-method DNS \
  --region us-east-1

# Note the CertificateArn for later use
```

### **STEP 2: Validate Templates** (5 minutes)

```bash
cd cloudformation

# Validate master template
aws cloudformation validate-template \
  --template-body file://master.yaml \
  --region us-east-1

# Validate service templates
for service in wallet-payment backoffice auth-user group-community chat-notification uptime-kuma; do
  echo "Validating $service..."
  aws cloudformation validate-template \
    --template-body file://ecs-services/${service}.yaml \
    --region us-east-1
done
```

### **STEP 3: Deploy Master Stack** (20-30 minutes)

Create a parameters file first:

```bash
# Create master-params.json
cat > master-params.json << EOF
[
  {
    "ParameterKey": "Environment",
    "ParameterValue": "prod"
  },
  {
    "ParameterKey": "ECRAccountId",
    "ParameterValue": "434909725294"
  },
  {
    "ParameterKey": "AWSRegion",
    "ParameterValue": "us-east-1"
  },
  {
    "ParameterKey": "DBUsername",
    "ParameterValue": "postgres"
  },
  {
    "ParameterKey": "DBPassword",
    "ParameterValue": "CHANGE_THIS_TO_SECURE_PASSWORD"
  },
  {
    "ParameterKey": "DocumentDBUsername",
    "ParameterValue": "admin"
  },
  {
    "ParameterKey": "DocumentDBPassword",
    "ParameterValue": "CHANGE_THIS_TO_SECURE_PASSWORD"
  },
  {
    "ParameterKey": "EC2KeyPairName",
    "ParameterValue": "hoop-prod-keypair"
  },
  {
    "ParameterKey": "SSLCertificateArn",
    "ParameterValue": ""
  }
]
EOF
```

**Deploy:**
```bash
aws cloudformation create-stack \
  --stack-name hoop-prod-master \
  --template-body file://master.yaml \
  --parameters file://master-params.json \
  --capabilities CAPABILITY_NAMED_IAM \
  --region us-east-1

# Monitor progress
aws cloudformation wait stack-create-complete \
  --stack-name hoop-prod-master \
  --region us-east-1

# Or watch in real-time
watch -n 5 'aws cloudformation describe-stack-events \
  --stack-name hoop-prod-master \
  --max-items 5 \
  --region us-east-1 \
  --query "StackEvents[*].[Timestamp,ResourceStatus,ResourceType,LogicalResourceId]" \
  --output table'
```

### **STEP 4: Get Master Stack Outputs** (2 minutes)

```bash
# Save all outputs
aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs' \
  --region us-east-1 > master-outputs.json

# Extract key values to environment variables
export CLUSTER_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSClusterArn`].OutputValue' \
  --output text \
  --region us-east-1)

export CLUSTER_NAME=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSClusterName`].OutputValue' \
  --output text \
  --region us-east-1)

export VPC_ID=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`VpcId`].OutputValue' \
  --output text \
  --region us-east-1)

export PRIVATE_SUBNETS=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`PrivateSubnets`].OutputValue' \
  --output text \
  --region us-east-1)

export EXECUTION_ROLE_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSExecutionRoleArn`].OutputValue' \
  --output text \
  --region us-east-1)

export TASK_ROLE_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSTaskRoleArn`].OutputValue' \
  --output text \
  --region us-east-1)

export AUTO_SCALING_ROLE_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSAutoScalingRoleArn`].OutputValue' \
  --output text \
  --region us-east-1)

export ECS_SG_ID=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`ECSServiceSecurityGroupId`].OutputValue' \
  --output text \
  --region us-east-1)

export ALB_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`LoadBalancerArn`].OutputValue' \
  --output text \
  --region us-east-1)

export MAIN_LISTENER_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`MainListenerArn`].OutputValue' \
  --output text \
  --region us-east-1)

export RDS_SECRET_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`RDSSecretArn`].OutputValue' \
  --output text \
  --region us-east-1)

export RDS_HOSTNAME=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`RDSHostname`].OutputValue' \
  --output text \
  --region us-east-1)

export REDIS_ENDPOINT=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`RedisEndpoint`].OutputValue' \
  --output text \
  --region us-east-1)

export DOCDB_SECRET_ARN=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`DocumentDBSecretArn`].OutputValue' \
  --output text \
  --region us-east-1)

export DOCDB_ENDPOINT=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`DocumentDBEndpoint`].OutputValue' \
  --output text \
  --region us-east-1)

export ALB_DNS=$(aws cloudformation describe-stacks \
  --stack-name hoop-prod-master \
  --query 'Stacks[0].Outputs[?OutputKey==`LoadBalancerDNS`].OutputValue' \
  --output text \
  --region us-east-1)

# Verify all variables are set
echo "Cluster: $CLUSTER_ARN"
echo "VPC: $VPC_ID"
echo "ALB DNS: $ALB_DNS"
```

### **STEP 5: Deploy Service Stacks** (15-20 minutes each)

Create a deployment script:

```bash
# deploy-services.sh
#!/bin/bash
set -e

# Source the environment variables from Step 4
# (or reload them)

SERVICES=(
  "wallet-payment:8090"
  "backoffice:8180"
  "auth-user:8080"
  "group-community:8081"
  "chat-notification:3105"
  "uptime-kuma:3001"
)

for service_info in "${SERVICES[@]}"; do
  IFS=':' read -r service port <<< "$service_info"
  echo "Deploying $service..."
  
  aws cloudformation create-stack \
    --stack-name hoop-prod-${service} \
    --template-body file://ecs-services/${service}.yaml \
    --parameters \
      ParameterKey=Environment,ParameterValue=prod \
      ParameterKey=ClusterArn,ParameterValue=${CLUSTER_ARN} \
      ParameterKey=ClusterName,ParameterValue=${CLUSTER_NAME} \
      ParameterKey=ExecutionRoleArn,ParameterValue=${EXECUTION_ROLE_ARN} \
      ParameterKey=TaskRoleArn,ParameterValue=${TASK_ROLE_ARN} \
      ParameterKey=AutoScalingRoleArn,ParameterValue=${AUTO_SCALING_ROLE_ARN} \
      ParameterKey=LogGroupName,ParameterValue=/ecs/prod \
      ParameterKey=VpcId,ParameterValue=${VPC_ID} \
      ParameterKey=PrivateSubnets,ParameterValue=${PRIVATE_SUBNETS} \
      ParameterKey=ECSServiceSecurityGroupId,ParameterValue=${ECS_SG_ID} \
      ParameterKey=LoadBalancerArn,ParameterValue=${ALB_ARN} \
      ParameterKey=MainListenerArn,ParameterValue=${MAIN_LISTENER_ARN} \
      ParameterKey=RDSSecretArn,ParameterValue=${RDS_SECRET_ARN} \
      ParameterKey=RDSHostname,ParameterValue=${RDS_HOSTNAME} \
      ParameterKey=RedisEndpoint,ParameterValue=${REDIS_ENDPOINT} \
      ParameterKey=DocumentDBSecretArn,ParameterValue=${DOCDB_SECRET_ARN} \
      ParameterKey=DocumentDBEndpoint,ParameterValue=${DOCDB_ENDPOINT} \
      ParameterKey=LoadBalancerDNS,ParameterValue=${ALB_DNS} \
    --region us-east-1
  
  echo "Waiting for $service to deploy..."
  aws cloudformation wait stack-create-complete \
    --stack-name hoop-prod-${service} \
    --region us-east-1
  
  echo "$service deployed successfully!"
done
```

**Or deploy individually:**

```bash
# Example: Deploy wallet-payment
aws cloudformation create-stack \
  --stack-name hoop-prod-wallet-payment \
  --template-body file://ecs-services/wallet-payment.yaml \
  --parameters \
    ParameterKey=Environment,ParameterValue=prod \
    ParameterKey=ClusterArn,ParameterValue=${CLUSTER_ARN} \
    ParameterKey=ClusterName,ParameterValue=${CLUSTER_NAME} \
    ParameterKey=ExecutionRoleArn,ParameterValue=${EXECUTION_ROLE_ARN} \
    ParameterKey=TaskRoleArn,ParameterValue=${TASK_ROLE_ARN} \
    ParameterKey=AutoScalingRoleArn,ParameterValue=${AUTO_SCALING_ROLE_ARN} \
    ParameterKey=LogGroupName,ParameterValue=/ecs/prod \
    ParameterKey=VpcId,ParameterValue=${VPC_ID} \
    ParameterKey=PrivateSubnets,ParameterValue=${PRIVATE_SUBNETS} \
    ParameterKey=ECSServiceSecurityGroupId,ParameterValue=${ECS_SG_ID} \
    ParameterKey=LoadBalancerArn,ParameterValue=${ALB_ARN} \
    ParameterKey=MainListenerArn,ParameterValue=${MAIN_LISTENER_ARN} \
    ParameterKey=RDSSecretArn,ParameterValue=${RDS_SECRET_ARN} \
    ParameterKey=RDSHostname,ParameterValue=${RDS_HOSTNAME} \
    ParameterKey=RedisEndpoint,ParameterValue=${REDIS_ENDPOINT} \
  --region us-east-1
```

### **STEP 6: Verify Deployment** (10 minutes)

```bash
# Check all ECS services
aws ecs list-services --cluster ${CLUSTER_NAME} --region us-east-1

# Check service status
for service in wallet-payment backoffice auth-user group-community chat-notification uptime-kuma; do
  echo "Checking $service..."
  aws ecs describe-services \
    --cluster ${CLUSTER_NAME} \
    --services prod-${service} \
    --region us-east-1 \
    --query 'services[0].[serviceName,runningCount,desiredCount,status]' \
    --output table
done

# Check running tasks
aws ecs list-tasks --cluster ${CLUSTER_NAME} --region us-east-1

# Test endpoints
echo "Testing endpoints at: http://${ALB_DNS}"
curl -v http://${ALB_DNS}/wallet/actuator/health
curl -v http://${ALB_DNS}/backoffice/actuator/health
curl -v http://${ALB_DNS}/auth/actuator/health
curl -v http://${ALB_DNS}/group/actuator/health
curl -v http://${ALB_DNS}/chat/health
curl -v http://${ALB_DNS}/monitoring/
```

### **STEP 7: Post-Deployment Configuration**

#### 7.1 Configure Uptime Kuma
1. Access: `http://${ALB_DNS}/monitoring/`
2. Set up monitors for all services
3. Configure alerting channels

#### 7.2 Update Application Code (if needed)
- Verify MongoDB connection string construction in chat-notification
- Verify Spring Boot datasource configuration uses environment variables

#### 7.3 Set Up Monitoring
```bash
# Create CloudWatch dashboard
# Set up alarms for:
# - ECS service CPU/Memory
# - RDS connection count
# - ALB target health
```

## 🔄 Ongoing Operations

### Update Service Images
Your existing CI/CD workflows will push new images. To deploy:

```bash
# Force new deployment after image push
aws ecs update-service \
  --cluster ${CLUSTER_NAME} \
  --service prod-wallet-payment \
  --force-new-deployment \
  --region us-east-1
```

### Scale Services
```bash
# Update desired count
aws ecs update-service \
  --cluster ${CLUSTER_NAME} \
  --service prod-wallet-payment \
  --desired-count 4 \
  --region us-east-1
```

### View Logs
```bash
# View service logs
aws logs tail /ecs/prod --follow --region us-east-1

# Filter by service
aws logs tail /ecs/prod --follow --filter-pattern "wallet-payment" --region us-east-1
```

## 📊 Quick Reference

### Key Endpoints
- **ALB DNS**: `http://${ALB_DNS}`
- **Services**:
  - Wallet: `/wallet/*`
  - Backoffice: `/backoffice/*`
  - Auth: `/auth/*`
  - Group: `/group/*`
  - Chat: `/chat/*`
  - Monitoring: `/monitoring/*`

### Important Commands
```bash
# List all stacks
aws cloudformation list-stacks --region us-east-1

# Delete a service stack
aws cloudformation delete-stack --stack-name hoop-prod-wallet-payment --region us-east-1

# Get stack outputs
aws cloudformation describe-stacks --stack-name hoop-prod-master --query 'Stacks[0].Outputs' --region us-east-1
```

## ⚠️ Important Notes

1. **Database Passwords**: Change default passwords in `master-params.json`
2. **SSL Certificate**: Add certificate ARN when ready for HTTPS
3. **Cost Monitoring**: Set up AWS billing alerts
4. **Backups**: RDS and DocumentDB have 7-day backup retention
5. **Health Checks**: Ensure container images include `curl` for health checks

## 🆘 Troubleshooting

### Service Not Starting
```bash
# Check CloudWatch logs
aws logs tail /ecs/prod --filter-pattern "ERROR" --region us-east-1

# Check ECS service events
aws ecs describe-services \
  --cluster ${CLUSTER_NAME} \
  --services prod-wallet-payment \
  --region us-east-1 \
  --query 'services[0].events[:5]'
```

### Database Connection Issues
```bash
# Verify security groups
aws ec2 describe-security-groups \
  --group-ids ${ECS_SG_ID} \
  --region us-east-1

# Test RDS connectivity (from ECS task)
# Check Secrets Manager
aws secretsmanager get-secret-value \
  --secret-id prod/rds/postgres \
  --region us-east-1
```

---

## 🎯 Summary

**You're ready to deploy!** Follow steps 1-7 in order. The entire process takes approximately 1-2 hours.

**Start with Step 1** - verifying ECR repositories and images exist.

Need help? Check `VALIDATION.md` for validation details or `DEPLOYMENT.md` for detailed deployment guide.
