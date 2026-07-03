# SRE App hosting Infrastructure

IAC code to support hosting of SRE 'apps'. It attempts to strike a sensible balance between security and ease of app deployment.

- The infrastucture is layered:
    - The core infrastructure is an AWS ECS Fargate cluster (wrapped with a VPC and ALB of course)
    - per-app 'secured' infrastructure: essentially establishes a target group and listener rule for the app. Keycloak OIDC is done here as well. This infra is built from a template so is normally a cut-n-paste operation for each new app.
    - Additional per-app infrastructure built ex-IAC as part of each applications workflow: basically the ECS task definition and service.




---

## Deployment Sequencing

Resources are split across three layers that must be applied in order:

```
1. Cluster (once)
      └── 2. App Registration (once per app)
                  └── 3. App Deploy (on every image change)
```

### Step 1 — Provision the cluster

**Workflow:** `ot_sre_apps_aws_deployment` (in `312826_Infrastructure`)  
**Terraform state:** `sre-apps/master/terraform.tfstate`  
**What it creates:**
- VPC, subnets, NAT gateway
- Application Load Balancer (HTTP→HTTPS redirect, HTTPS listener with 404 default)
- ECS Fargate cluster (`riai-sre`)
- KMS key for CloudWatch log encryption
- Shared task execution IAM role
- SSM parameters at `/sre-apps/riai-sre/*` (cluster metadata for downstream consumers)

Run once. Re-run only when cluster-level infrastructure changes.

---

### Step 2 — Register an application

**Workflow:** `ot_sre_app_registration_aws_deployment` (in `312826_Infrastructure`)  
**Terraform:** `aws/sre_apps/apps/<app_name>/main.tf` (calls `modules/sre-app/`)  
**Terraform state:** `sre-apps/apps/<app_name>/terraform.tfstate`  
**What it creates:**
- Task IAM role (permissions defined in code, reviewed via PR)
- Task security group (ingress from ALB only)
- ALB target group (health check, sticky sessions)
- ALB listener rule (path-pattern routing, optional OIDC/Keycloak authentication)
- SSM parameters at `/sre-apps/riai-sre/apps/<app_name>/*`

Run once per app. Re-run when IAM permissions, routing rules, or OIDC config change.  
The deploy workflow in Step 3 **will fail fast** if these SSM parameters are absent.

---

### Step 3 — Deploy an application image

**Workflow:** `build-<app>` → calls `deploy-sre-app` (in `312826_DeveloperToolsAutomation`)  
**What it creates/updates:**
- CloudWatch log group
- ECS task definition (new revision on every deploy)
- ECS Fargate service (create or rolling update)

Run on every image change (typically triggered by a push to `main`).

---

## Directory Structure

```
aws/sre_apps/
├── README.md               # This file
├── main.tf                 # Cluster root module — providers, variables, SSM outputs
├── cluster.tf              # Cluster resources — VPC, ALB, ECS, KMS, execution role
│
├── modules/
│   └── sre-app/
│       └── main.tf         # Reusable per-app module (task role, SG, TG, listener rule)
│
└── apps/
    └── dashboard/
        └── main.tf         # Dashboard app registration (calls modules/sre-app)
```

### Adding a new application

1. Copy `apps/dashboard/` to `apps/<new-app>/` and update the module inputs.
2. Run `ot_sre_app_registration_aws_deployment` with `app_name: <new-app>` and `stage: apply`.
3. Create a build workflow in `312826_DeveloperToolsAutomation` that calls `deploy-sre-app.yml`.

No changes to the cluster module are required.

---

## SSM Parameter Layout

```
/sre-apps/riai-sre/
├── cluster-name
├── cluster-arn
├── alb-https-listener-arn
├── alb-security-group-id
├── vpc-id
├── private-subnet-ids
├── task-execution-role-arn
├── kms-logs-key-arn
├── oidc-enabled
└── apps/
    └── <app-name>/
        ├── target-group-arn
        ├── task-role-arn
        └── task-sg-id
```
