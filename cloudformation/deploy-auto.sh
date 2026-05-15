#!/bin/bash

###############################################################################
# Automated Deployment Script (Non-Interactive)
# Reads passwords from environment variables or uses defaults
###############################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
ENVIRONMENT="${ENVIRONMENT:-prod}"
REGION="${AWS_REGION:-us-east-1}"
ACCOUNT_ID="${ECR_ACCOUNT_ID:-434909725294}"
STACK_PREFIX="hoop-${ENVIRONMENT}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Passwords from environment or generate defaults
DB_PASSWORD="${DB_PASSWORD:-$(openssl rand -base64 32)}"
DOCDB_PASSWORD="${DOCDB_PASSWORD:-$(openssl rand -base64 32)}"
EC2_KEY_PAIR="${EC2_KEY_PAIR:-hoop-prod-keypair}"
SSL_CERT_ARN="${SSL_CERT_ARN:-}"

print_header() {
    echo -e "\n${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}\n"
}

print_success() { echo -e "${GREEN}✓ $1${NC}"; }
print_error() { echo -e "${RED}✗ $1${NC}"; }
print_warning() { echo -e "${YELLOW}⚠ $1${NC}"; }
print_info() { echo -e "${BLUE}ℹ $1${NC}"; }

wait_for_stack() {
    local stack_name=$1
    print_info "Waiting for stack ${stack_name} to complete (this may take 15-30 minutes)..."
    aws cloudformation wait stack-create-complete \
        --stack-name "${stack_name}" \
        --region "${REGION}" 2>/dev/null || {
        print_error "Stack ${stack_name} failed to create"
        aws cloudformation describe-stack-events \
            --stack-name "${stack_name}" \
            --max-items 10 \
            --region "${REGION}" \
            --query 'StackEvents[?ResourceStatus==`CREATE_FAILED`].[Timestamp,LogicalResourceId,ResourceStatusReason]' \
            --output table
        exit 1
    }
    print_success "Stack ${stack_name} created successfully"
}

get_stack_output() {
    local stack_name=$1
    local output_key=$2
    aws cloudformation describe-stacks \
        --stack-name "${stack_name}" \
        --query "Stacks[0].Outputs[?OutputKey=='${output_key}'].OutputValue" \
        --output text \
        --region "${REGION}"
}

# Check prerequisites
check_prerequisites() {
    print_header "Checking Prerequisites"
    
    if ! command -v aws &> /dev/null; then
        print_error "AWS CLI is not installed"
        exit 1
    fi
    print_success "AWS CLI found"
    
    if ! aws sts get-caller-identity &> /dev/null; then
        print_error "AWS credentials not configured"
        exit 1
    fi
    print_success "AWS credentials configured"
    
    if [ ! -f "${SCRIPT_DIR}/master.yaml" ]; then
        print_error "master.yaml not found"
        exit 1
    fi
    print_success "CloudFormation templates found"
    
    # Check/create key pair
    if ! aws ec2 describe-key-pairs --key-names "${EC2_KEY_PAIR}" --region "${REGION}" &> /dev/null; then
        print_info "Creating EC2 key pair: ${EC2_KEY_PAIR}"
        aws ec2 create-key-pair \
            --key-name "${EC2_KEY_PAIR}" \
            --region "${REGION}" \
            --query 'KeyMaterial' \
            --output text > ~/.ssh/${EC2_KEY_PAIR}.pem 2>/dev/null || {
            print_warning "Could not save key pair to ~/.ssh/${EC2_KEY_PAIR}.pem"
        }
        chmod 400 ~/.ssh/${EC2_KEY_PAIR}.pem 2>/dev/null || true
        print_success "Key pair created"
    else
        print_success "Key pair exists: ${EC2_KEY_PAIR}"
    fi
}

# Validate templates
validate_templates() {
    print_header "Validating CloudFormation Templates"
    
    local templates=("master.yaml")
    local services=("wallet-payment" "backoffice" "auth-user" "group-community" "chat-notification")
    
    for template in "${templates[@]}"; do
        print_info "Validating ${template}..."
        if aws cloudformation validate-template \
            --template-body "file://${SCRIPT_DIR}/${template}" \
            --region "${REGION}" &> /dev/null; then
            print_success "${template} is valid"
        else
            print_error "${template} validation failed"
            exit 1
        fi
    done
    
    for service in "${services[@]}"; do
        print_info "Validating ${service}.yaml..."
        if aws cloudformation validate-template \
            --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
            --region "${REGION}" &> /dev/null; then
            print_success "${service}.yaml is valid"
        else
            print_error "${service}.yaml validation failed"
            exit 1
        fi
    done
}

# Create parameters file
create_parameters_file() {
    print_header "Creating Parameters File"
    
    cat > "${SCRIPT_DIR}/master-params.json" << EOF
[
  {
    "ParameterKey": "Environment",
    "ParameterValue": "${ENVIRONMENT}"
  },
  {
    "ParameterKey": "ECRAccountId",
    "ParameterValue": "${ACCOUNT_ID}"
  },
  {
    "ParameterKey": "AWSRegion",
    "ParameterValue": "${REGION}"
  },
  {
    "ParameterKey": "DBUsername",
    "ParameterValue": "postgres"
  },
  {
    "ParameterKey": "DBPassword",
    "ParameterValue": "${DB_PASSWORD}"
  },
    {
    "ParameterKey": "DocumentDBUsername",
    "ParameterValue": "docdbadmin"
  },
  {
    "ParameterKey": "DocumentDBPassword",
    "ParameterValue": "${DOCDB_PASSWORD}"
  },
  {
    "ParameterKey": "EC2KeyPairName",
    "ParameterValue": "${EC2_KEY_PAIR}"
  },
  {
    "ParameterKey": "SSLCertificateArn",
    "ParameterValue": "${SSL_CERT_ARN}"
  }
]
EOF
    
    print_success "Parameters file created"
    print_warning "Database passwords have been generated. Save them securely!"
    print_info "RDS Password: ${DB_PASSWORD}"
    print_info "DocumentDB Password: ${DOCDB_PASSWORD}"
    echo ""
    print_info "To save passwords, run:"
    echo "  echo 'DB_PASSWORD=${DB_PASSWORD}' >> ~/.hoop-secrets"
    echo "  echo 'DOCDB_PASSWORD=${DOCDB_PASSWORD}' >> ~/.hoop-secrets"
}

# Deploy master stack
deploy_master() {
    print_header "Deploying Master Stack"
    
    local master_stack="${STACK_PREFIX}-master"
    
    if aws cloudformation describe-stacks \
        --stack-name "${master_stack}" \
        --region "${REGION}" &> /dev/null; then
        print_warning "Stack ${master_stack} already exists"
        print_info "Updating stack..."
        aws cloudformation update-stack \
            --stack-name "${master_stack}" \
            --template-body "file://${SCRIPT_DIR}/master.yaml" \
            --parameters "file://${SCRIPT_DIR}/master-params.json" \
            --capabilities CAPABILITY_NAMED_IAM \
            --region "${REGION}" || {
            print_error "Stack update failed or no changes detected"
            exit 1
        }
        wait_for_stack "${master_stack}"
    else
        print_info "Creating master stack (this will take 20-30 minutes)..."
        aws cloudformation create-stack \
            --stack-name "${master_stack}" \
            --template-body "file://${SCRIPT_DIR}/master.yaml" \
            --parameters "file://${SCRIPT_DIR}/master-params.json" \
            --capabilities CAPABILITY_NAMED_IAM \
            --region "${REGION}"
        
        wait_for_stack "${master_stack}"
    fi
    
    # Save outputs
    aws cloudformation describe-stacks \
        --stack-name "${master_stack}" \
        --query 'Stacks[0].Outputs' \
        --region "${REGION}" > "${SCRIPT_DIR}/master-outputs.json"
    
    print_success "Master stack outputs saved"
}

# Load master outputs
load_master_outputs() {
    print_header "Loading Master Stack Outputs"
    
    local master_stack="${STACK_PREFIX}-master"
    
    CLUSTER_ARN=$(get_stack_output "${master_stack}" "ECSClusterArn")
    CLUSTER_NAME=$(get_stack_output "${master_stack}" "ECSClusterName")
    VPC_ID=$(get_stack_output "${master_stack}" "VpcId")
    PRIVATE_SUBNETS=$(get_stack_output "${master_stack}" "PrivateSubnets")
    EXECUTION_ROLE_ARN=$(get_stack_output "${master_stack}" "ECSExecutionRoleArn")
    TASK_ROLE_ARN=$(get_stack_output "${master_stack}" "ECSTaskRoleArn")
    AUTO_SCALING_ROLE_ARN=$(get_stack_output "${master_stack}" "ECSAutoScalingRoleArn")
    ECS_SG_ID=$(get_stack_output "${master_stack}" "ECSServiceSecurityGroupId")
    ALB_ARN=$(get_stack_output "${master_stack}" "LoadBalancerArn")
    MAIN_LISTENER_ARN=$(get_stack_output "${master_stack}" "MainListenerArn")
    RDS_SECRET_ARN=$(get_stack_output "${master_stack}" "RDSSecretArn")
    RDS_HOSTNAME=$(get_stack_output "${master_stack}" "RDSHostname")
    REDIS_ENDPOINT=$(get_stack_output "${master_stack}" "RedisEndpoint")
    DOCDB_SECRET_ARN=$(get_stack_output "${master_stack}" "DocumentDBSecretArn")
    DOCDB_ENDPOINT=$(get_stack_output "${master_stack}" "DocumentDBEndpoint")
    ALB_DNS=$(get_stack_output "${master_stack}" "LoadBalancerDNS")
    
    print_success "All outputs loaded"
    print_info "ALB DNS: ${ALB_DNS}"
}

# Deploy service
deploy_service() {
    local service=$1
    local service_stack="${STACK_PREFIX}-${service}"
    
    print_info "Deploying ${service}..."
    
    local params=(
        "ParameterKey=Environment,ParameterValue=${ENVIRONMENT}"
        "ParameterKey=ClusterArn,ParameterValue=${CLUSTER_ARN}"
        "ParameterKey=ClusterName,ParameterValue=${CLUSTER_NAME}"
        "ParameterKey=ExecutionRoleArn,ParameterValue=${EXECUTION_ROLE_ARN}"
        "ParameterKey=TaskRoleArn,ParameterValue=${TASK_ROLE_ARN}"
        "ParameterKey=AutoScalingRoleArn,ParameterValue=${AUTO_SCALING_ROLE_ARN}"
        "ParameterKey=LogGroupName,ParameterValue=/ecs/${ENVIRONMENT}"
        "ParameterKey=VpcId,ParameterValue=${VPC_ID}"
        "ParameterKey=PrivateSubnets,ParameterValue=${PRIVATE_SUBNETS}"
        "ParameterKey=ECSServiceSecurityGroupId,ParameterValue=${ECS_SG_ID}"
        "ParameterKey=LoadBalancerArn,ParameterValue=${ALB_ARN}"
        "ParameterKey=MainListenerArn,ParameterValue=${MAIN_LISTENER_ARN}"
    )
    
    if [[ "$service" != "uptime-kuma" ]]; then
        params+=("ParameterKey=RDSSecretArn,ParameterValue=${RDS_SECRET_ARN}")
        params+=("ParameterKey=RDSHostname,ParameterValue=${RDS_HOSTNAME}")
        params+=("ParameterKey=RedisEndpoint,ParameterValue=${REDIS_ENDPOINT}")
    fi
    
    if [[ "$service" == "chat-notification" ]]; then
        params+=("ParameterKey=DocumentDBSecretArn,ParameterValue=${DOCDB_SECRET_ARN}")
        params+=("ParameterKey=DocumentDBEndpoint,ParameterValue=${DOCDB_ENDPOINT}")
        params+=("ParameterKey=LoadBalancerDNS,ParameterValue=${ALB_DNS}")
        [[ -n "${JWT_SECRET_ARN}" ]] && params+=("ParameterKey=JwtSecretArn,ParameterValue=${JWT_SECRET_ARN}")
        [[ -n "${ONESIGNAL_APP_ID}" ]] && params+=("ParameterKey=OneSignalAppId,ParameterValue=${ONESIGNAL_APP_ID}")
        [[ -n "${ONESIGNAL_API_KEY}" ]] && params+=("ParameterKey=OneSignalApiKey,ParameterValue=${ONESIGNAL_API_KEY}")
        [[ -n "${ALLOWED_ORIGINS}" ]] && params+=("ParameterKey=AllowedOrigins,ParameterValue=${ALLOWED_ORIGINS}")
    fi
    
    if [[ "$service" == "group-community" ]]; then
        params+=("ParameterKey=LoadBalancerDNS,ParameterValue=${ALB_DNS}")
    fi
    
    if aws cloudformation describe-stacks \
        --stack-name "${service_stack}" \
        --region "${REGION}" &> /dev/null; then
        print_info "Updating existing stack..."
        aws cloudformation update-stack \
            --stack-name "${service_stack}" \
            --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
            --parameters "${params[@]}" \
            --region "${REGION}" || {
            print_warning "Update failed or no changes (continuing...)"
            return 0
        }
        wait_for_stack "${service_stack}"
    else
        aws cloudformation create-stack \
            --stack-name "${service_stack}" \
            --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
            --parameters "${params[@]}" \
            --region "${REGION}"
        
        wait_for_stack "${service_stack}"
    fi
    
    print_success "${service} deployed"
}

# Deploy all services
deploy_services() {
    print_header "Deploying Service Stacks"
    
    declare -A services=(
        ["wallet-payment"]="8090"
        ["backoffice"]="8180"
        ["auth-user"]="8080"
        ["group-community"]="8081"
        ["chat-notification"]="3105"
    )
    
    for service in "${!services[@]}"; do
        deploy_service "${service}" "${services[$service]}"
    done
}

# Verify deployment
verify_deployment() {
    print_header "Verifying Deployment"
    
    print_info "Checking ECS services..."
    local service_count=$(aws ecs list-services \
        --cluster "${CLUSTER_NAME}" \
        --region "${REGION}" \
        --query 'length(serviceArns)' \
        --output text)
    
    print_success "Found ${service_count} ECS services"
    
    print_info "Service status:"
    for service in wallet-payment backoffice auth-user group-community chat-notification; do
        local service_name="${ENVIRONMENT}-${service}"
        local status=$(aws ecs describe-services \
            --cluster "${CLUSTER_NAME}" \
            --services "${service_name}" \
            --region "${REGION}" \
            --query 'services[0].[runningCount,desiredCount,status]' \
            --output text 2>/dev/null || echo "NOT_FOUND")
        
        if [ "$status" != "NOT_FOUND" ]; then
            local running=$(echo $status | cut -d' ' -f1)
            local desired=$(echo $status | cut -d' ' -f2)
            local service_status=$(echo $status | cut -d' ' -f3)
            print_info "  ${service}: ${running}/${desired} tasks (${service_status})"
        fi
    done
    
    echo ""
    print_success "Deployment Complete!"
    print_info "ALB DNS: ${ALB_DNS}"
    echo ""
    print_info "Service Endpoints:"
    echo "  - Wallet: http://${ALB_DNS}/wallet/actuator/health"
    echo "  - Backoffice: http://${ALB_DNS}/backoffice/actuator/health"
    echo "  - Auth: http://${ALB_DNS}/auth/actuator/health"
    echo "  - Group: http://${ALB_DNS}/group/actuator/health"
    echo "  - Chat: http://${ALB_DNS}/chat/health"
    echo "  - Monitoring: http://${ALB_DNS}/monitoring/"
    echo ""
    print_info "View logs: aws logs tail /ecs/${ENVIRONMENT} --follow --region ${REGION}"
}

# Main execution
main() {
    print_header "Hoop Infrastructure Automated Deployment"
    print_info "Environment: ${ENVIRONMENT}"
    print_info "Region: ${REGION}"
    print_info "Account ID: ${ACCOUNT_ID}"
    echo ""
    
    if [ -z "$DB_PASSWORD" ] || [ "$DB_PASSWORD" == "$(openssl rand -base64 32)" ]; then
        print_warning "Using auto-generated passwords (save them securely!)"
    fi
    
    check_prerequisites
    validate_templates
    create_parameters_file
    deploy_master
    load_master_outputs
    deploy_services
    verify_deployment
    
    print_header "Deployment Summary"
    print_success "All infrastructure deployed successfully!"
    print_info "Save your passwords from above if they were auto-generated"
}

# Run
main "$@"

