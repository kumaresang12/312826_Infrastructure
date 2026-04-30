# demo02-ih-agents ECS Cluster Deployment

This directory contains PowerShell scripts and configuration files to deploy the `demo02-ih-agents` ECS cluster with all 9 agent services.

## Overview

The deployment creates:
- **ECS Cluster** (`demo02-ih-agents`) with Fargate capacity provider and Container Insights
- **9 Agent Services**: developer, ui-developer, ux-expert, builder, architect, business-analyst, scrum-master, deployer, tester
- **Application Load Balancer** with path-based routing (`/riai/agent/{agent-type}/*`)
- **IAM Roles** for task execution and task operations (Bedrock, Lambda, S3 access)
- **Security Groups** for ALB (HTTP/HTTPS ingress) and ECS tasks (VPC internal)
- **CloudWatch Log Groups** for each agent type

## Directory Structure

```
demo02-ih-agents/
├── config.ps1                                    # Configuration with placeholders
├── deploy.ps1                                    # Main deployment script
├── destroy.ps1                                   # Cleanup script
├── status.ps1                                    # Status check script
├── README.md                                     # This file
├── policies/
│   ├── ecs-task-trust-policy.json                # IAM trust policy for ECS tasks
│   └── task-role-policy.template.json            # Task role permissions (Bedrock, Lambda, S3)
├── task-definitions/
│   ├── task-definition-standard.template.json    # Standard agents (haiku model, basic env)
│   ├── task-definition-builder.template.json     # Builder/deployer agents (sonnet model, extended env)
│   └── generated/                                # Generated task definitions (after deploy)
├── services/
│   └── service.template.json                     # Service definition template
└── alb/
    └── target-group.template.json                # Target group template
```

## Agent Types

| Agent | Template | Model | Description |
|-------|----------|-------|-------------|
| developer | standard | Claude Haiku 4.5 | Code development assistance |
| ui-developer | standard | Claude Haiku 4.5 | UI/frontend development |
| ux-expert | standard | Claude Haiku 4.5 | UX design guidance |
| architect | standard | Claude Haiku 4.5 | Architecture decisions |
| business-analyst | standard | Claude Haiku 4.5 | Business requirements |
| scrum-master | standard | Claude Haiku 4.5 | Agile process guidance |
| tester | standard | Claude Haiku 4.5 | Testing strategies |
| **builder** | **builder** | **Claude Sonnet 4.5** | Code generation with Lambda/GitLab integration |
| **deployer** | **builder** | **Claude Sonnet 4.5** | Deployment automation with Lambda/GitLab integration |

## Prerequisites

1. **AWS CLI v2** installed and configured
2. **PowerShell 7+** (Core)
3. **AWS credentials** with permissions to create:
   - ECS clusters, services, task definitions
   - IAM roles and policies
   - EC2 security groups
   - ELBv2 load balancers, target groups, listeners
   - CloudWatch log groups

## Configuration

Before deploying, edit `config.ps1` and replace all `PLACEHOLDER_*` values:

```powershell
$Config = @{
    # REQUIRED - Update these values
    AWS_ACCOUNT_ID       = "123456789012"                     # Your AWS account ID
    VPC_ID               = "vpc-xxxxxxxxxxxxxxxxx"            # Target VPC
    VPC_CIDR             = "10.0.0.0/16"                      # VPC CIDR for security groups
    PRIVATE_SUBNET_1     = "subnet-xxxxxxxxxxxxxxxxx"         # Private subnet for ECS tasks
    PRIVATE_SUBNET_2     = "subnet-yyyyyyyyyyyyyyyyy"         # Private subnet for ECS tasks
    PUBLIC_SUBNET_1      = "subnet-aaaaaaaaaaaaaaaa"          # Public subnet for ALB
    PUBLIC_SUBNET_2      = "subnet-bbbbbbbbbbbbbbbb"          # Public subnet for ALB
    ECR_IMAGE            = "123456789012.dkr.ecr.us-east-1.amazonaws.com/reinvention-ai/ih-agents-ecs:latest"
    
    # Optional - defaults are usually fine
    AWS_REGION           = "us-east-1"
    TASK_CPU             = "4096"                             # 4 vCPU
    TASK_MEMORY          = "8192"                             # 8 GB
    DESIRED_COUNT        = 2
    # ...
}
```

## Usage

### Deploy

```powershell
# Navigate to the deployment directory
cd c:\Work\RIAI-GHE\312826_Infrastructure\aws\ecs\demo02-ih-agents

# Dry run to see what will be created
.\deploy.ps1 -DryRun

# Deploy (will prompt for confirmation if placeholders not updated)
.\deploy.ps1

# With verbose output
.\deploy.ps1 -Verbose
```

### Check Status

```powershell
.\status.ps1
```

### Destroy

```powershell
# Dry run
.\destroy.ps1 -DryRun

# Destroy with confirmation prompt
.\destroy.ps1

# Destroy without confirmation
.\destroy.ps1 -Force
```

## Agent Endpoints

After deployment, agents are accessible via the ALB with path-based routing:

| Agent Type | Endpoint |
|------------|----------|
| architect | `http://{ALB-DNS}/riai/agent/architect/` |
| business-analyst | `http://{ALB-DNS}/riai/agent/business-analyst/` |
| developer | `http://{ALB-DNS}/riai/agent/developer/` |
| ui-developer | `http://{ALB-DNS}/riai/agent/ui-developer/` |
| scrum-master | `http://{ALB-DNS}/riai/agent/scrum-master/` |
| tester | `http://{ALB-DNS}/riai/agent/tester/` |
| ux-expert | `http://{ALB-DNS}/riai/agent/ux-expert/` |
| builder | `http://{ALB-DNS}/riai/agent/builder/` |
| deployer | `http://{ALB-DNS}/riai/agent/deployer/` |

Health check endpoint: `/api/health`

## Resource Tagging

All resources are tagged with:
- `Owner`: eloy.domingo
- `Environment`: demo02
- `Project`: IH-agent
- `AgentType`: (varies per agent service)

## Troubleshooting

### Services not starting
```powershell
# Check service events
aws ecs describe-services --cluster demo02-ih-agents --services demo02-ih-agent-developer-service --query "services[].events[:5]"

# Check task failures
aws ecs list-tasks --cluster demo02-ih-agents --desired-status STOPPED --query taskArns
aws ecs describe-tasks --cluster demo02-ih-agents --tasks <task-arn>
```

### Target group unhealthy
```powershell
# Check target health
aws elbv2 describe-target-health --target-group-arn <tg-arn>

# Check container logs
aws logs tail /ecs/demo02-ih-agents/developer --follow
```

### IAM permission issues
Ensure the task role has the required permissions for Bedrock, Lambda, S3, and CloudWatch Logs.

## Notes

- The deployment script is idempotent - running it multiple times will skip already-created resources
- Services are created with deployment circuit breaker enabled for automatic rollback on failures
- Container Insights is enabled on the cluster for enhanced monitoring
- ALB listener rules use URL rewriting to strip the path prefix before forwarding to containers
