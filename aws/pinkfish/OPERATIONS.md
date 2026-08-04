## Pinkfish Operations Guide

This document covers manual steps required after `tofu apply` to get the Pinkfish platform fully operational.

### Prerequisites

- AWS CLI v2 configured with appropriate profile
- Docker (Desktop or engine) for image loading/pushing
- VPN connected for admin console access
- Vendor delivery bundle (tarballs) — currently v0.3.0

### Environment variables

Set these before running the commands below:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
export ACCOUNT_ID=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --query Account --output text)
```

---

### Architecture Overview

Pinkfish consists of three components:

| Component | Location | Access |
|-----------|----------|--------|
| **pinkconnect** | ECS Fargate (per-account VPC) | Public ALB |
| **mcpfarm** | ECS Fargate (per-account VPC) | Public ALB |
| **Admin Console** | Hub account EC2 (`riai-docker-vm1`) | VPN only (172.16.2.99:3000) |

The admin console is **centralized in the Hub account** and can manage pinkconnect/mcpfarm instances across all accounts by configuring the appropriate API URLs.

---

### Push ECR Images

Both PinkConnect and MCPfarm are delivered as Docker tarballs. They must be loaded and pushed to the ECR repositories created by Terraform.

#### Via CloudShell (recommended)

CloudShell is already authenticated — no profile or credentials needed.

1. Open CloudShell in the target AWS account
2. Upload the tarballs via **Actions → Upload file** (max 1GB per file)
3. Run:

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
AWS_REGION=us-east-1

# --- PinkConnect ---
IMAGE_TAG=3a0863ee1167   # match the tag in the tarball filename
docker load -i pinkconnect-${IMAGE_TAG}.tar.gz
SOURCE_TAG=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep "pinkconnect:${IMAGE_TAG}" | head -1)
docker tag "$SOURCE_TAG" "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/pinkconnect:${IMAGE_TAG}"

aws ecr get-login-password --region $AWS_REGION \
  | docker login --username AWS --password-stdin ${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

docker push "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/pinkconnect:${IMAGE_TAG}"

# --- MCPfarm ---
MCP_TAG=v0.3.0   # match the tarball filename
docker load -i "mcpfarm-${MCP_TAG}.tar.gz"
docker tag "pinkfish-ai/mcpfarm:${MCP_TAG}" "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/mcpfarm:${MCP_TAG}"
docker push "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/mcpfarm:${MCP_TAG}"
```

4. Verify:

```bash
aws ecr describe-images --repository-name pinkconnect --region $AWS_REGION \
  --query 'imageDetails[*].[imageTags,imagePushedAt]' --output table

aws ecr describe-images --repository-name mcpfarm --region $AWS_REGION \
  --query 'imageDetails[*].[imageTags,imagePushedAt]' --output table
```

#### Via local workstation (alternative)

If tarballs exceed CloudShell's 1GB upload limit or you prefer local:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
export ACCOUNT_ID=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --query Account --output text)

IMAGE_TAG=3a0863ee1167
docker load -i pinkconnect-${IMAGE_TAG}.tar.gz
SOURCE_TAG=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep "pinkconnect:${IMAGE_TAG}" | head -1)
docker tag "$SOURCE_TAG" "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/pinkconnect:${IMAGE_TAG}"

aws ecr get-login-password --region "$AWS_REGION" --profile "$AWS_PROFILE" \
  | docker login --username AWS --password-stdin ${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

docker push "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/pinkconnect:${IMAGE_TAG}"

MCP_TAG=v0.3.0
docker load -i "mcpfarm-${MCP_TAG}.tar.gz"
docker tag "pinkfish-ai/mcpfarm:${MCP_TAG}" "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/mcpfarm:${MCP_TAG}"
docker push "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/mcpfarm:${MCP_TAG}"
```

#### Update SSM release selectors

After pushing images, update the SSM parameters that ECS reads. Run in CloudShell or with `--profile`:

```bash
SSM_PREFIX="/<environment>/riai/pinkfish/releases"
PINKCONNECT_URI="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/pinkconnect:${IMAGE_TAG}"
MCPFARM_URI="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/mcpfarm:${MCP_TAG}"

aws ssm put-parameter --name "${SSM_PREFIX}/pinkconnect_image_uri" \
  --value "$PINKCONNECT_URI" \
  --type String --overwrite --region "$AWS_REGION"

aws ssm put-parameter --name "${SSM_PREFIX}/pinkconnect_image_digest" \
  --value "$(docker inspect --format='{{index .RepoDigests 0}}' "$PINKCONNECT_URI" | cut -d@ -f2)" \
  --type String --overwrite --region "$AWS_REGION"

aws ssm put-parameter --name "${SSM_PREFIX}/mcpfarm_image_uri" \
  --value "$MCPFARM_URI" \
  --type String --overwrite --region "$AWS_REGION"

aws ssm put-parameter --name "${SSM_PREFIX}/mcpfarm_image_digest" \
  --value "$(docker inspect --format='{{index .RepoDigests 0}}' "$MCPFARM_URI" | cut -d@ -f2)" \
  --type String --overwrite --region "$AWS_REGION"

aws ssm put-parameter --name "${SSM_PREFIX}/bundle_version" \
  --value "0.3.0" \
  --type String --overwrite --region "$AWS_REGION"
```

Then run `tofu apply` to pick up the new image references and deploy.

---

### Admin Console (Centralized in Hub)

The admin console is the management plane for Pinkfish — used by SRE to deploy MCPs, create connections, and mint JWT tokens.

#### Location

| Property | Value |
|----------|-------|
| Account | Hub (262578989018) |
| Instance | `riai-docker-vm1` (i-022ee8ae9a00c8647) |
| Private IP | 172.16.2.99 |
| URL | http://172.16.2.99:3000 |
| Access | VPN required |

#### Connecting to the Admin Console

1. Connect to VPN
2. Open browser: http://172.16.2.99:3000

#### SSH Access (for maintenance)

```bash
ssh -i "riai-keypair.pem" ec2-user@172.16.2.99
```

#### Configuration

The admin console uses environment variables in `/opt/pinkfish-admin-app/.env`:

```env
# PinkConnect API URL (change per environment)
API_BASE_URL=https://connect.sandbox.example.com

# MCPfarm URL (auto-derived from API_BASE_URL if not set)
# MCPFARM_BASE_URL=https://mcp.sandbox.example.com

# JWT signing
JWT_PRIVATE_KEY_PATH=./keys/private.pem
JWT_PROVIDER_ID=admin-user
JWT_SELECTED_ORG=riai
JWT_TYPE=user
JWT_EXPIRES_IN=1h

PORT=3000
```

#### Switching Between Environments

To manage a different pinkfish deployment (e.g., Engineering instead of Sandbox):

1. SSH into the admin console
2. Update `.env` with the new `API_BASE_URL`:
   - Sandbox: `https://connect.sandbox.example.com`
   - Engineering: `https://connect.engineering.example.com`
3. Restart the service: `sudo systemctl restart pinkfish-admin`

**Note:** The JWT keys must match what's configured in the target pinkconnect instance.

#### Upgrading the Admin App

When the vendor delivers a new version:

```bash
ssh -i "riai-keypair.pem" ec2-user@172.16.2.99

sudo systemctl stop pinkfish-admin
cd /opt/pinkfish-admin-app
rm -rf pinkfish-connections-admin-app-main

# SCP new zip from workstation:
# scp -i "riai-keypair.pem" pinkfish-connections-admin-app-main.zip ec2-user@172.16.2.99:/opt/pinkfish-admin-app/

unzip pinkfish-connections-admin-app-main.zip
cd pinkfish-connections-admin-app-main
npm install
cp ../keys/* keys/
cp ../.env .
sudo systemctl start pinkfish-admin
```

---

### Operational Workflows

#### Deploy an MCP service (SRE)

Via the admin app UI at http://172.16.2.99:3000:

1. Navigate to the catalog
2. Find the vendor service (e.g. Salesforce)
3. Click deploy — provide client ID and client secret
4. The service becomes active in pinkconnect

Or via API:

```bash
curl -X POST "http://172.16.2.99:3000/api/admin/services/<service_id>/deploy" \
  -H 'x-is-admin: true' \
  -H 'content-type: application/json' \
  -d '{}'
```

#### Create a user connection

```bash
curl -X POST "http://172.16.2.99:3000/api/connections/core/<service_id>" \
  -H 'content-type: application/json' \
  -d '{"name":"<connection_name>","custom_fields":{"api_key":"<vendor_key>"}}'
```

The response returns a `connection_id` (PCID) which Construct uses at runtime.

---

### Troubleshooting

| Issue | Fix |
|-------|-----|
| Admin app won't start | SSH to Hub EC2, check `journalctl -u pinkfish-admin -f` |
| `ECONNREFUSED` to pinkconnect | Verify pinkconnect ECS service is healthy: `curl https://<pinkconnect_hostname>/health/ready` |
| Keys not found | Ensure `/opt/pinkfish-admin-app/keys/` has `private.pem` + `public.pem` |
| Admin console unreachable | Confirm VPN is connected |
| Container exits with code 1 | Check CloudWatch `/ecs/pinkconnect` — likely a missing env var or secret |
| Wrong environment | Update `API_BASE_URL` in `.env` and restart the service |
