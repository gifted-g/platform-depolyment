#!/bin/bash

###############################################################################
# Hoop Infrastructure Deployment Script
# This script automates the deployment of the Hoop microservices infrastructure
###############################################################################

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
ENVIRONMENT="prod"
REGION="us-east-1"
ACCOUNT_ID="434909725294"
STACK_PREFIX="hoop-${ENVIRONMENT}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Functions
print_header() {
    echo -e "\n${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}\n"
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

print_info() {
    echo -e "${BLUE}ℹ $1${NC}"
}

wait_for_stack() {
    local stack_name=$1
    print_info "Waiting for stack ${stack_name} to complete..."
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
    
    # Check AWS CLI
    if ! command -v aws &> /dev/null; then
        print_error "AWS CLI is not installed. Please install it first."
        exit 1
    fi
    print_success "AWS CLI found"
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        print_error "AWS credentials not configured. Run 'aws configure' first."
        exit 1
    fi
    print_success "AWS credentials configured"
    
    # Check region
    local current_region=$(aws configure get region)
    if [ "$current_region" != "$REGION" ]; then
        print_warning "Current AWS region is ${current_region}, but script uses ${REGION}"
        read -p "Continue anyway? (y/n) " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
    
    # Check if templates exist
    if [ ! -f "${SCRIPT_DIR}/master.yaml" ]; then
        print_error "master.yaml not found in ${SCRIPT_DIR}"
        exit 1
    fi
    print_success "CloudFormation templates found"
}

# Validate templates
validate_templates() {
    print_header "Validating CloudFormation Templates"
    
    print_info "Validating master.yaml..."
    if aws cloudformation validate-template \
        --template-body "file://${SCRIPT_DIR}/master.yaml" \
        --region "${REGION}" &> /dev/null; then
        print_success "master.yaml is valid"
    else
        print_error "master.yaml validation failed"
        exit 1
    fi
    
    local services=("wallet-payment" "backoffice" "auth-user" "group-community" "chat-notification")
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

# Get deployment parameters
get_parameters() {
    print_header "Deployment Parameters"
    
    # Check if parameters file exists
    if [ -f "${SCRIPT_DIR}/master-params.json" ]; then
        print_info "Found master-params.json"
        read -p "Use existing parameters file? (y/n) " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            create_parameters_file
        fi
    else
        print_warning "master-params.json not found"
        create_parameters_file
    fi
}

create_parameters_file() {
    print_info "Creating master-params.json..."
    
    read -p "Enter RDS PostgreSQL password: " -s db_password
    echo
    read -p "Enter DocumentDB password: " -s docdb_password
    echo
    read -p "Enter EC2 Key Pair name (default: hoop-prod-keypair): " key_pair_name
    key_pair_name=${key_pair_name:-hoop-prod-keypair}
    
    read -p "Enter SSL Certificate ARN (optional, press Enter to skip): " ssl_cert_arn
    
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
    "ParameterValue": "${db_password}"
  },
  {
    "ParameterKey": "DocumentDBUsername",
    "ParameterValue": "admin"
  },
  {
    "ParameterKey": "DocumentDBPassword",
    "ParameterValue": "${docdb_password}"
  },
  {
    "ParameterKey": "EC2KeyPairName",
    "ParameterValue": "${key_pair_name}"
  },
  {
    "ParameterKey": "SSLCertificateArn",
    "ParameterValue": "${ssl_cert_arn}"
  }
]
EOF
    
    print_success "Parameters file created"
}

# Deploy master stack
deploy_master() {
    print_header "Deploying Master Stack"
    
    local master_stack="${STACK_PREFIX}-master"
    
    # Check if stack already exists
    if aws cloudformation describe-stacks \
        --stack-name "${master_stack}" \
        --region "${REGION}" &> /dev/null; then
        print_warning "Stack ${master_stack} already exists"
        read -p "Update existing stack? (y/n) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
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
            print_info "Using existing master stack"
        fi
    else
        print_info "Creating master stack..."
        aws cloudformation create-stack \
            --stack-name "${master_stack}" \
            --template-body "file://${SCRIPT_DIR}/master.yaml" \
            --parameters "file://${SCRIPT_DIR}/master-params.json" \
            --capabilities CAPABILITY_NAMED_IAM \
            --region "${REGION}"
        
        wait_for_stack "${master_stack}"
    fi
    
    # Save outputs
    print_info "Saving stack outputs..."
    aws cloudformation describe-stacks \
        --stack-name "${master_stack}" \
        --query 'Stacks[0].Outputs' \
        --region "${REGION}" > "${SCRIPT_DIR}/master-outputs.json"
    
    print_success "Master stack outputs saved to master-outputs.json"
}

# Get master stack outputs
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
    
    # Verify all outputs are set
    local missing_outputs=()
    [ -z "$CLUSTER_ARN" ] && missing_outputs+=("ECSClusterArn")
    [ -z "$CLUSTER_NAME" ] && missing_outputs+=("ECSClusterName")
    [ -z "$VPC_ID" ] && missing_outputs+=("VpcId")
    [ -z "$PRIVATE_SUBNETS" ] && missing_outputs+=("PrivateSubnets")
    [ -z "$EXECUTION_ROLE_ARN" ] && missing_outputs+=("ECSExecutionRoleArn")
    [ -z "$TASK_ROLE_ARN" ] && missing_outputs+=("ECSTaskRoleArn")
    [ -z "$AUTO_SCALING_ROLE_ARN" ] && missing_outputs+=("ECSAutoScalingRoleArn")
    [ -z "$ECS_SG_ID" ] && missing_outputs+=("ECSServiceSecurityGroupId")
    [ -z "$ALB_ARN" ] && missing_outputs+=("LoadBalancerArn")
    [ -z "$MAIN_LISTENER_ARN" ] && missing_outputs+=("MainListenerArn")
    [ -z "$RDS_SECRET_ARN" ] && missing_outputs+=("RDSSecretArn")
    [ -z "$RDS_HOSTNAME" ] && missing_outputs+=("RDSHostname")
    [ -z "$REDIS_ENDPOINT" ] && missing_outputs+=("RedisEndpoint")
    [ -z "$DOCDB_SECRET_ARN" ] && missing_outputs+=("DocumentDBSecretArn")
    [ -z "$DOCDB_ENDPOINT" ] && missing_outputs+=("DocumentDBEndpoint")
    [ -z "$ALB_DNS" ] && missing_outputs+=("LoadBalancerDNS")
    
    if [ ${#missing_outputs[@]} -gt 0 ]; then
        print_error "Missing stack outputs: ${missing_outputs[*]}"
        exit 1
    fi
    
    print_success "All master stack outputs loaded"
    print_info "ALB DNS: ${ALB_DNS}"
}

# Deploy a service
deploy_service() {
    local service=$1
    local port=$2
    local service_stack="${STACK_PREFIX}-${service}"
    
    print_info "Deploying ${service} service..."
    
    # Build parameters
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
    
    # Add service-specific parameters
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
    
    # Check if stack exists
    if aws cloudformation describe-stacks \
        --stack-name "${service_stack}" \
        --region "${REGION}" &> /dev/null; then
        print_warning "Stack ${service_stack} already exists"
        read -p "Update existing stack? (y/n) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            aws cloudformation update-stack \
                --stack-name "${service_stack}" \
                --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
                --parameters "${params[@]}" \
                --region "${REGION}" || {
                print_error "Stack update failed or no changes detected"
                return 1
            }
            wait_for_stack "${service_stack}"
        else
            print_info "Skipping ${service}"
            return 0
        fi
    else
        aws cloudformation create-stack \
            --stack-name "${service_stack}" \
            --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
            --parameters "${params[@]}" \
            --region "${REGION}"
        
        wait_for_stack "${service_stack}"
    fi
    
    print_success "${service} service deployed"
}

# Deploy all services
deploy_services() {
    print_header "Deploying Service Stacks"
    
    # Define services (avoid associative arrays for macOS bash 3.2)
    services=(
        wallet-payment
        backoffice
        auth-user
        group-community
        chat-notification
    )

    for service in "${services[@]}"; do
        deploy_service "${service}" ""
    done
}

# Verify deployment
verify_deployment() {
    print_header "Verifying Deployment"
    
    print_info "Checking ECS services..."
    local services=$(aws ecs list-services \
        --cluster "${CLUSTER_NAME}" \
        --region "${REGION}" \
        --query 'serviceArns[*]' \
        --output text)
    
    if [ -z "$services" ]; then
        print_error "No ECS services found"
        return 1
    fi
    
    print_success "Found ECS services: $(echo $services | wc -w | xargs)"
    
    print_info "Checking service status..."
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
            print_info "${service}: ${running}/${desired} tasks running (${service_status})"
        else
            print_warning "${service}: Service not found"
        fi
    done
    
    print_info "ALB DNS: ${ALB_DNS}"
    print_info "Test endpoints:"
    echo "  - Wallet: http://${ALB_DNS}/wallet/actuator/health"
    echo "  - Backoffice: http://${ALB_DNS}/backoffice/actuator/health"
    echo "  - Auth: http://${ALB_DNS}/auth/actuator/health"
    echo "  - Group: http://${ALB_DNS}/group/actuator/health"
    echo "  - Chat: http://${ALB_DNS}/chat/health"
    echo "  - Monitoring: http://${ALB_DNS}/monitoring/"
}

# Main execution
main() {
    print_header "Hoop Infrastructure Deployment"
    print_info "Environment: ${ENVIRONMENT}"
    print_info "Region: ${REGION}"
    print_info "Account ID: ${ACCOUNT_ID}"
    
    check_prerequisites
    validate_templates
    get_parameters
    
    read -p "Ready to deploy? (y/n) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "Deployment cancelled"
        exit 0
    fi
    
    deploy_master
    load_master_outputs
    
    read -p "Deploy all services? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        deploy_services
        verify_deployment
    else
        print_info "Skipping service deployment"
    fi
    
    print_header "Deployment Complete!"
    print_success "Infrastructure deployed successfully"
    print_info "ALB DNS: ${ALB_DNS}"
    print_info "View logs: aws logs tail /ecs/${ENVIRONMENT} --follow --region ${REGION}"
}

# Run main function
main "$@"
