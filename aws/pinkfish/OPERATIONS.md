## Pinkfish Operations Guide

This document covers manual steps required after `tofu apply` to get the Pinkfish platform fully operational.

### Prerequisites

- AWS CLI v2 configured with appropriate profile
- Docker (Desktop or engine) for image loading/pushing
- VPN connected for EC2 access
- Vendor delivery bundle (tarballs + admin-app zip) — currently v0.3.0

### Environment variables

Set these before running the commands below:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
export ACCOUNT_ID=$(aws sts get-caller-identity --profile "$AWS_PROFILE" --query Account --output text)
```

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

### Admin App Setup (EC2)

The admin app is the management plane for Pinkfish — used by SRE to deploy MCPs, create connections, and mint JWT tokens.

Terraform creates the EC2 with:
- Node.js 22 installed
- JWT keys pulled from SSM into `/opt/pinkfish-admin-app/keys/`
- `.env` pre-configured with `API_BASE_URL` pointing to pinkconnect
- A systemd service (`pinkfish-admin`) enabled but not started

#### Step 1: Get the instance private IP

```bash
aws ssm get-parameter \
  --name "/<environment>/riai/pinkfish/admin/private_ip" \
  --region "$AWS_REGION" --profile "$AWS_PROFILE" \
  --query "Parameter.Value" --output text
```

Or from Terraform output:

```bash
tofu output -raw admin_app_private_ip
```

#### Step 2: SCP the admin-app zip

Connect to VPN first, then:

```bash
scp -i <path-to-key.pem> \
  pinkfish-connections-admin-app-main.zip \
  ec2-user@<private_ip>:/opt/pinkfish-admin-app/
```

#### Step 3: SSH in and install

```bash
ssh -i <path-to-key.pem> ec2-user@<private_ip>

cd /opt/pinkfish-admin-app
unzip pinkfish-connections-admin-app-main.zip
cd pinkfish-connections-admin-app-main
npm install

# Copy the keys and .env that user_data already placed
cp ../keys/* keys/
cp ../.env .

# Start the service
sudo systemctl start pinkfish-admin

# Verify it's running
sudo systemctl status pinkfish-admin
curl http://localhost:3000
```

#### Step 4: Access the admin UI

From your workstation (VPN connected):

```
http://<private_ip>:3000
```

#### Upgrading the admin app

When the vendor delivers a new version:

```bash
ssh -i <key.pem> ec2-user@<private_ip>

sudo systemctl stop pinkfish-admin
cd /opt/pinkfish-admin-app
rm -rf pinkfish-connections-admin-app-main
# SCP new zip from workstation, then:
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

Via the admin app UI at `http://<admin_ip>:3000`:

1. Navigate to the catalog
2. Find the vendor service (e.g. Salesforce)
3. Click deploy — provide client ID and client secret
4. The service becomes active in pinkconnect

Or via API:

```bash
curl -X POST "http://<admin_ip>:3000/api/admin/services/<service_id>/deploy" \
  -H 'x-is-admin: true' \
  -H 'content-type: application/json' \
  -d '{}'
```

#### Create a user connection

```bash
curl -X POST "http://<admin_ip>:3000/api/connections/core/<service_id>" \
  -H 'content-type: application/json' \
  -d '{"name":"<connection_name>","custom_fields":{"api_key":"<vendor_key>"}}'
```

The response returns a `connection_id` (PCID) which Construct uses at runtime.

---

### Troubleshooting

| Issue | Fix |
|-------|-----|
| Admin app won't start | Check `journalctl -u pinkfish-admin -f` for errors |
| `ECONNREFUSED` to pinkconnect | Verify pinkconnect ECS service is healthy: `curl https://<pinkconnect_hostname>/health/ready` |
| Keys not found | Ensure `/opt/pinkfish-admin-app/keys/` has `private.pem` + `public.pem` from user_data |
| Permission denied on keys | `chmod 600 keys/*.pem && chown ec2-user:ec2-user keys/*.pem` |
| EC2 unreachable | Confirm VPN is connected and SG allows your VPN CIDR on ports 22/3000 |
| Container exits with code 1 | Check CloudWatch `/ecs/pinkconnect` — likely a missing env var or secret |
