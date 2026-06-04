# =============================================================================
# demo02-ih-agents ECS Cluster Configuration
# =============================================================================
# This file contains all configurable parameters for the deployment.
# Update the placeholder values before running the deployment script.
# =============================================================================

# -----------------------------------------------------------------------------
# PLACEHOLDERS - Update these values for your target environment
# -----------------------------------------------------------------------------
$Config = @{
    # AWS Account and Region
    AWS_ACCOUNT_ID       = "219024422597"      # Target AWS account ID
    AWS_REGION           = "us-east-1"                        # AWS region
    
    # Resource Naming Prefix (demo02- prefix applied automatically)
    RESOURCE_PREFIX      = "demo02"
    CLUSTER_NAME         = "demo02-ih-agents"
    
    # Tagging
    OWNER_TAG            = "eloy.domingo"
    PROJECT_TAG          = "IH-agent"
    ENVIRONMENT_TAG      = "demo02"
    AIRID_TAG            = "312826"
    
    # VPC Configuration - MUST be updated
    VPC_ID               = "vpc-0a4560dfba2e7c537"               # e.g., vpc-xxxxxxxxxxxxxxxxx
    VPC_CIDR             = "10.35.0.0/16"             # e.g., 10.11.0.0/21
    
    # Subnets - MUST be updated  
    PRIVATE_SUBNET_1     = "subnet-00610d2537244e8c5"     # Private subnet for ECS tasks
    PRIVATE_SUBNET_2     = "subnet-0a08e966614993976"     # Private subnet for ECS tasks
    PUBLIC_SUBNET_1      = "subnet-046e441d8a9791b68"      # Public subnet for ALB
    PUBLIC_SUBNET_2      = "subnet-043bcd3ceb3cd0f79"      # Public subnet for ALB
    
    # Container Image
    ECR_IMAGE            = "219024422597.dkr.ecr.us-east-1.amazonaws.com/reinvention-ai/ih-agents-ecs:latest"            # e.g., 123456789012.dkr.ecr.us-east-1.amazonaws.com/reinvention-ai/ih-agents-ecs:latest
    
    # S3 Bucket for artifacts (used by builder/deployer agents)
    ARTIFACT_BUCKET      = "riai-demo02-builder-agent-artifacts"
    
    # ECS Task Configuration
    TASK_CPU             = "4096"                             # 4 vCPU
    TASK_MEMORY          = "8192"                             # 8 GB
    DESIRED_COUNT        = 2                                  # Number of tasks per service
    CONTAINER_PORT       = 8000
    UVICORN_WORKERS      = "9"
    
    # -------------------------------------------------------------------------
    # Standard Agent Configuration (developer, ui-developer, ux-expert, 
    # architect, business-analyst, scrum-master, tester)
    # -------------------------------------------------------------------------
    MODEL_ID_STANDARD    = "us.anthropic.claude-haiku-4-5-20251001-v1:0"
    MAX_TOKENS_STANDARD  = "8192"
    
    # -------------------------------------------------------------------------
    # Builder/Deployer Agent Configuration
    # These agents have additional capabilities for code generation and deployment
    # -------------------------------------------------------------------------
    MODEL_ID_BUILDER     = "us.anthropic.claude-sonnet-4-5-20250929-v1:0"
    MAX_TOKENS_BUILDER   = "16384"
    BUILD_MAX_TOKENS     = "65536"
    
    # Bedrock timeouts for builder/deployer (longer for code generation)
    BEDROCK_CONNECT_TIMEOUT = "10"
    BEDROCK_READ_TIMEOUT    = "600"
    
    # S3 configuration for builds
    S3_BUILDS_PREFIX     = "builds"
    BUILDS_BASE_DIR      = "/tmp/builds"
    
    # Lambda deployment settings
    DEPLOY_TARGET        = "lambda"
    LAMBDA_FUNCTION_NAME = "agent-deployed-app"
    LAMBDA_RUNTIME       = "python3.11"
    LAMBDA_MEMORY        = "512"
    LAMBDA_TIMEOUT       = "60"
    
    # GitLab integration (for builder/deployer agents)
    GITLAB_ENABLED       = "true"
    GITLAB_URL           = "https://gitlab.com"
    GITLAB_PAT           = "glpat-MCunOHkjISVxaqVpeXgDi2M6MQpvOjEKdTptMm9iag8.01.171eddrgz"           # GitLab Personal Access Token
    GITLAB_NAMESPACE     = "code-builder2"
}

# -----------------------------------------------------------------------------
# Agent Types to Deploy
# Template: "standard" or "builder" - determines which task-definition template to use
# -----------------------------------------------------------------------------
$AgentTypes = @(
    @{ Name = "developer";         Priority = 30;  Template = "standard" }
    @{ Name = "ui-developer";      Priority = 35;  Template = "standard" }
    @{ Name = "ux-expert";         Priority = 60;  Template = "standard" }
    @{ Name = "builder";           Priority = 70;  Template = "builder"  }
    @{ Name = "architect";         Priority = 10;  Template = "standard" }
    @{ Name = "business-analyst";  Priority = 20;  Template = "standard" }
    @{ Name = "scrum-master";      Priority = 40;  Template = "standard" }
    @{ Name = "deployer";          Priority = 80;  Template = "builder"  }
    @{ Name = "tester";            Priority = 50;  Template = "standard" }
)
