# Hoop CloudFormation Infrastructure

## Quick Start

### Full Deployment (Master + All Services)

```bash
cd cloudformation
./deploy.sh
```

The script will:
1. ✅ Check prerequisites (AWS CLI, credentials)
2. ✅ Validate all CloudFormation templates
3. ✅ Prompt for deployment parameters
4. ✅ Deploy master stack (VPC, ECS, databases, ALB)
5. ✅ Deploy all 6 service stacks
6. ✅ Verify deployment

### What You'll Need

1. **AWS CLI configured** with appropriate permissions
2. **ECR images** already pushed (your CI/CD should handle this)
3. **EC2 Key Pair** for Coturn server (script will prompt)
4. **Database passwords** (script will prompt securely)

### Script Features

- ✅ Interactive prompts for parameters
- ✅ Validates templates before deployment
- ✅ Checks for existing stacks (update vs create)
- ✅ Color-coded output for easy reading
- ✅ Error handling and rollback on failure
- ✅ Saves stack outputs automatically

### Manual Deployment

If you prefer manual control, see `NEXT_STEPS.md` for step-by-step instructions.

### Troubleshooting

```bash
# View stack events if deployment fails
aws cloudformation describe-stack-events \
  --stack-name hoop-prod-master \
  --max-items 20 \
  --region us-east-1

# Check ECS service logs
aws logs tail /ecs/prod --follow --region us-east-1

# List all stacks
aws cloudformation list-stacks --region us-east-1
```

### Files

- `deploy.sh` - Main deployment script
- `master.yaml` - Master infrastructure template
- `ecs-services/*.yaml` - Individual service templates
- `NEXT_STEPS.md` - Detailed deployment guide
- `DEPLOYMENT.md` - Full deployment documentation
- `VALIDATION.md` - Validation report


