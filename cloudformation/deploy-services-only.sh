#!/bin/bash

###############################################################################
# Deploy Services Only (Master stack must already exist)
# Use this script to deploy/update services after master stack is deployed
###############################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ENVIRONMENT="prod"
REGION="us-east-1"
STACK_PREFIX="hoop-${ENVIRONMENT}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

print_header() {
    echo -e "\n${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}\n"
}

print_success() { echo -e "${GREEN}✓ $1${NC}"; }
print_error() { echo -e "${RED}✗ $1${NC}"; }
print_info() { echo -e "${BLUE}ℹ $1${NC}"; }

get_stack_output() {
    local stack_name=$1
    local output_key=$2
    aws cloudformation describe-stacks \
        --stack-name "${stack_name}" \
        --query "Stacks[0].Outputs[?OutputKey=='${output_key}'].OutputValue" \
        --output text \
        --region "${REGION}"
}

get_stack_status() {
    local stack_name=$1
    aws cloudformation describe-stacks \
        --stack-name "${stack_name}" \
        --query 'Stacks[0].StackStatus' \
        --output text \
        --region "${REGION}"
}

# Load master stack outputs
load_master_outputs() {
    print_header "Loading Master Stack Outputs"
    
    local master_stack="${STACK_PREFIX}-master"
    
    if ! aws cloudformation describe-stacks \
        --stack-name "${master_stack}" \
        --region "${REGION}" &> /dev/null; then
        print_error "Master stack ${master_stack} not found. Deploy master stack first."
        exit 1
    fi
    
    local status
    status=$(get_stack_status "${master_stack}")
    case "${status}" in
        CREATE_COMPLETE|UPDATE_COMPLETE|UPDATE_ROLLBACK_COMPLETE)
            ;;
        *)
            print_error "Master stack ${master_stack} is not ready (status: ${status}). Resolve it, then re-run."
            exit 1
            ;;
    esac
    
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
    # Redis endpoint compatibility: prefer Primary endpoint if available (replication group), else legacy RedisEndpoint
    REDIS_ENDPOINT=$(get_stack_output "${master_stack}" "RedisPrimaryEndpoint")
    if [[ -z "${REDIS_ENDPOINT}" || "${REDIS_ENDPOINT}" == "None" ]]; then
        REDIS_ENDPOINT=$(get_stack_output "${master_stack}" "RedisEndpoint")
    fi
    DOCDB_SECRET_ARN=$(get_stack_output "${master_stack}" "DocumentDBSecretArn")
    DOCDB_ENDPOINT=$(get_stack_output "${master_stack}" "DocumentDBEndpoint")
    ALB_DNS=$(get_stack_output "${master_stack}" "LoadBalancerDNS")
    
    print_success "Master stack outputs loaded"
}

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
            print_error "Update failed or no changes"
            return 1
        }
    else
        aws cloudformation create-stack \
            --stack-name "${service_stack}" \
            --template-body "file://${SCRIPT_DIR}/ecs-services/${service}.yaml" \
            --parameters "${params[@]}" \
            --region "${REGION}"
    fi
    
    aws cloudformation wait stack-create-complete \
        --stack-name "${service_stack}" \
        --region "${REGION}" 2>/dev/null || \
    aws cloudformation wait stack-update-complete \
        --stack-name "${service_stack}" \
        --region "${REGION}" 2>/dev/null
    
    print_success "${service} deployed"
}

main() {
    print_header "Deploy Services Only"
    
    # Select services to deploy (uptime: use CloudWatch alarms in each service – free, no uptime-kuma)
    declare -A services=(
        ["wallet-payment"]="8090"
        ["backoffice"]="8180"
        ["auth-user"]="8080"
        ["group-community"]="8081"
        ["chat-notification"]="3105"
    )
    
    load_master_outputs
    
    echo "Available services:"
    for service in "${!services[@]}"; do
        echo "  - ${service}"
    done
    
    read -p "Deploy all services? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        for service in "${!services[@]}"; do
            deploy_service "${service}"
        done
    else
        read -p "Enter service name to deploy: " service_name
        if [[ -n "${services[$service_name]}" ]]; then
            deploy_service "${service_name}"
        else
            print_error "Invalid service name"
            exit 1
        fi
    fi
    
    print_success "Deployment complete!"
    print_info "ALB DNS: ${ALB_DNS}"
    print_info "Redis Endpoint: ${REDIS_ENDPOINT}"
}

main "$@"


