# User Stories - DevOps Improvements Dashboard

## US-01: Dynamic URL Construction from Environment

**As a** DevOps engineer  
**I want** all application URLs to be automatically derived from the environment name and a configurable base domain  
**So that** I can easily deploy to different environments without manual URL configuration

### Acceptance Criteria
- URLs are constructed using the pattern `{environment}.{domain}/{service}` (e.g., `dev01.example.com/keycloak`)
- Domain name is configurable via `DOMAIN_NAME` environment variable
- All services use this consistent URL pattern
- No hardcoded URLs exist in the configuration

---

## US-02: Reusable Pipeline Actions

**As a** DevOps engineer  
**I want** common CI/CD pipeline tasks to be extracted into reusable actions/templates  
**So that** I can reduce code duplication and improve pipeline maintainability

### Acceptance Criteria
- Common tasks across pipelines are identified and documented
- Reusable actions/templates are created for identified common tasks
- Existing pipelines are refactored to use the new reusable components
- Pipeline maintenance effort is reduced

---

## US-03: Master Orchestration Workflow

**As a** DevOps engineer  
**I want** a super-workflow that orchestrates all individual workflows  
**So that** I can execute the complete deployment process with a single trigger

### Acceptance Criteria
- Master workflow can execute all individual workflows in proper sequence
- Parallel execution is used where dependencies allow
- Proper dependency management between workflow steps
- Error handling and rollback capabilities are implemented
- Documentation is updated to reflect the new workflow structure

---

## US-04: Automated Keycloak Realm Configuration

**As a** DevOps engineer  
**I want** Keycloak realm and client configuration to be automated  
**So that** deployments are consistent and require no manual Keycloak setup

### Acceptance Criteria
- `riai-sec` realm is automatically created during deployment
- `temporal` client is created in the `riai-sec` realm
- Client secret is propagated through AWS SSM Parameter Store
- Automation is integrated into the deployment pipeline
- Keycloak configuration is idempotent (can be run multiple times safely)

---

## US-05: IAM Role-Based AWS Resource Access

**As a** DevOps engineer  
**I want** the application to use IAM roles for AWS resource access instead of long-term credentials  
**So that** we follow AWS security best practices and simplify credential management

### Acceptance Criteria
- IAM roles are defined with least-privilege permissions
- Application and deployment scripts assume roles instead of using static credentials
- Role ARN is derived from `ACCOUNT_ID` using pattern `arn:aws:iam::${ACCOUNT_ID}:role/{RoleName}`
- Repository settings are updated to use the role-based approach
- Long-term credentials are eliminated from the deployment process

---
