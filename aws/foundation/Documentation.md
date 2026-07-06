# AWS EKS Infrastructure Deployment Documentation

## Table of Contents
1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Prerequisites](#prerequisites)
4. [Infrastructure Components](#infrastructure-components)
5. [Deployment Steps](#deployment-steps)
6. [Post-Deployment Configuration](#post-deployment-configuration)
7. [Testing with Nginx ALB](#testing-with-nginx-alb)
8. [Security Group Configuration](#security-group-configuration)
9. [Troubleshooting](#troubleshooting)
10. [Clean Up](#clean-up)

---

## Overview

This infrastructure deployment creates a complete AWS EKS (Elastic Kubernetes Service) environment with supporting resources including VPC, subnets, Aurora PostgreSQL database, EFS storage, and Helm add-ons for Kubernetes management.

**Key Features:**
- Modular OpenTofu/Terraform configuration
- Multi-AZ deployment for high availability
- Private and public subnet segregation
- AWS Load Balancer Controller for ALB/NLB provisioning
- Automated subnet tagging for Kubernetes integration
- Security groups configured for EKS communication

---

## Architecture

### Network Architecture
```
VPC (10.0.0.0/21)
├── EKS Subnets (Private)
│   ├── us-east-1a: 10.0.0.0/24
│   └── us-east-1b: 10.0.1.0/24
├── Gateway Subnets (Public)
│   ├── us-east-1a: 10.0.4.0/24
│   └── us-east-1b: 10.0.5.0/24
└── SQL Subnets (Private)
    ├── us-east-1a: 10.0.2.0/24
    └── us-east-1b: 10.0.3.0/24
```

### Components
- **EKS Cluster**: Kubernetes 1.34
- **Node Group**: r6i.2xlarge instances (1-2 nodes)
- **Aurora PostgreSQL**: Version 16.6
- **EFS**: Encrypted filesystem with backup policy
- **VPC Endpoints**: EC2, ECR, EKS, S3, STS, CloudWatch Logs
- **Helm Add-ons**: AWS Load Balancer Controller, cert-manager, Cluster Autoscaler

---

## Prerequisites

### Required Tools
1. **OpenTofu/Terraform**: v1.6+ (Infrastructure provisioning)
2. **AWS CLI**: v2.x (AWS resource management)
3. **kubectl**: v1.34+ (Kubernetes management)
4. **helm**: v3.x (Kubernetes package manager)

### AWS Configuration
1. AWS credentials configured with profile `coe_test`
2. IAM user with appropriate permissions for:
   - VPC and networking resources
   - EKS cluster and node group management
   - RDS (Aurora) provisioning
   - EFS management
   - IAM role/policy creation

### Environment Setup
```powershell
# Verify AWS CLI configuration
aws sts get-caller-identity --profile coe_test

# Verify required tools
tofu version
kubectl version --client
helm version
```

---

## Infrastructure Components

### 1. VPC Module
- **VPC CIDR**: 10.0.0.0/21
- **DNS hostnames**: Enabled
- **DNS support**: Enabled

### 2. Subnets Module
Automatically creates subnets with dynamic Kubernetes tags:

**EKS Subnets** (Private):
- Tags: `kubernetes.io/role/internal-elb=1`, `kubernetes.io/cluster/<cluster-name>=shared`
- Used for: EKS control plane ENIs, worker nodes

**Gateway Subnets** (Public):
- Tags: `kubernetes.io/role/elb=1`, `kubernetes.io/cluster/<cluster-name>=shared`
- Used for: NAT Gateway, public-facing Load Balancers (ALB/NLB)

**SQL Subnets** (Private):
- Used for: Aurora PostgreSQL database

### 3. Networking Module
- **Internet Gateway**: For public subnet internet access
- **NAT Gateway**: For private subnet outbound internet access
- **Route Tables**: Separate for public and private subnets

### 4. VPC Endpoints Module
Private connectivity to AWS services (no internet required):
- EC2, ECR (API + DKR), EKS, S3, STS, CloudWatch Logs

### 5. EKS Module
**Cluster Configuration:**
- Name: `eks-<client_id>-<environment>-01` (e.g., eks-coe-test-01)
- Version: 1.34
- Authentication: API_AND_CONFIG_MAP mode
- Endpoints: Public and private access enabled

**Node Group:**
- Instance type: r6i.2xlarge
- Capacity type: ON_DEMAND
- Desired size: 1 node
- Min size: 1, Max size: 2

**Add-ons:**
- CoreDNS
- kube-proxy
- VPC CNI
- EBS CSI Driver
- EFS CSI Driver

**Security Groups:**
- Additional Security Group: Attached to cluster control plane
  - Ingress: 443, 8443 from VPC
  - Egress: 443, 80, 53 (TCP/UDP) to internet
- Cluster Security Group: EKS-managed, with additional rules
  - Egress: 443, 80, 53 (TCP/UDP) to internet
  - Ingress: 443, 9443, 10250 from VPC

### 6. Aurora Module
- **Engine**: PostgreSQL 16.6
- **Instance Class**: db.t4g.medium
- **Database Name**: postgres
- **Master Username**: admincoe
- **Backup Retention**: 7 days
- **Monitoring**: Enhanced monitoring (60s interval)
- **Performance Insights**: Enabled (7-day retention)

### 7. EFS Module
- **Performance Mode**: generalPurpose
- **Throughput Mode**: bursting
- **Encryption**: Enabled
- **Backup Policy**: Enabled

### 8. Helm Add-ons Module
**AWS Load Balancer Controller** (v1.7.0):
- Manages ALB and NLB for Kubernetes Ingress and Services
- IRSA (IAM Roles for Service Accounts) enabled
- Automatically discovers subnets via tags

**cert-manager** (v1.14.0):
- TLS certificate management
- Let's Encrypt integration ready

**Cluster Autoscaler** (v9.36.0):
- Auto-scales worker nodes based on pod requirements

---

## Deployment Steps

### Step 1: Navigate to Project Directory
```powershell
cd "C:\Users\c.acedo.llorente\Documents\Cloud CoE\Scripts\DevOpsRepo\coe-local-resources\CoE Foundation\AWS\Modular"
```

### Step 2: Review Configuration
Edit the tfvars file for your environment:
```powershell
notepad "environments\coe_test\coe\terraform.tfvars"
```

Key variables to review:
- `environment`: test or prod
- `aws_region`: us-east-1
- `vpc_cidr`: 10.0.0.0/21
- `eks_public_access_cidrs`: Your IP for kubectl access
- `aurora_master_password`: Change for production!

### Step 3: Initialize OpenTofu
```powershell
tofu init
```

### Step 4: Plan Deployment
```powershell
tofu plan -var-file="environments/coe_test/coe/terraform.tfvars" -out=tfplan
```

Review the plan output to ensure:
- Expected number of resources (approximately 71)
- Correct subnet CIDR blocks
- Security group rules are properly configured

### Step 5: Apply Configuration
```powershell
tofu apply -var-file="environments/coe_test/coe/terraform.tfvars"
```

Or use the saved plan:
```powershell
tofu apply tfplan
```

**Deployment Time**: Approximately 15-20 minutes

### Step 6: Verify Deployment
```powershell
# Check EKS cluster status
aws eks describe-cluster --name eks-coe-test-01 --profile coe_test --region us-east-1 --query 'cluster.status'

# List all resources
tofu show
```

---

## Post-Deployment Configuration

### Configure kubectl Access

1. **Update kubeconfig**:
```powershell
aws eks update-kubeconfig --name eks-coe-test-01 --profile coe_test --region us-east-1
```

2. **Verify connectivity**:
```powershell
kubectl get nodes
kubectl get pods -A
```

Expected output:
- 1 node in Ready state
- All system pods (coredns, aws-node, kube-proxy, ebs-csi, efs-csi) in Running state
- AWS Load Balancer Controller pods (2) in Running state

### Verify Helm Releases

```powershell
helm list -A
```

Expected releases:
- `aws-load-balancer-controller` (kube-system namespace)
- `cert-manager` (cert-manager namespace)
- `cluster-autoscaler` (kube-system namespace)

### Check Security Groups

Verify security group rules are properly configured:

```powershell
# Get cluster security group ID
aws eks describe-cluster --name eks-coe-test-01 --profile coe_test --region us-east-1 --query 'cluster.resourcesVpcConfig.clusterSecurityGroupId' --output text

# Get additional security group ID
tofu output eks_additional_security_group_id
```

---

## Testing with Nginx ALB

### Step 1: Create Nginx Deployment Manifest

Create file `nginx-alb.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-hello-world
  namespace: default
spec:
  replicas: 2
  selector:
    matchLabels:
      app: nginx-hello-world
  template:
    metadata:
      labels:
        app: nginx-hello-world
    spec:
      containers:
      - name: nginx
        image: nginx:latest
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: nginx-hello-service
  namespace: default
spec:
  type: ClusterIP
  selector:
    app: nginx-hello-world
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: nginx-hello-ingress
  namespace: default
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}]'
    alb.ingress.kubernetes.io/healthcheck-path: /
spec:
  ingressClassName: alb
  rules:
  - http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: nginx-hello-service
            port:
              number: 80
```

### Step 2: Deploy Nginx Application

```powershell
kubectl apply -f nginx-alb.yaml
```

Expected output:
```
deployment.apps/nginx-hello-world created
service/nginx-hello-service created
ingress.networking.k8s.io/nginx-hello-ingress created
```

### Step 3: Verify Deployment

```powershell
# Check pods are running
kubectl get pods -l app=nginx-hello-world

# Check service
kubectl get svc nginx-hello-service

# Check ingress
kubectl get ingress nginx-hello-ingress
```

Expected pod output:
```
NAME                                 READY   STATUS    RESTARTS   AGE
nginx-hello-world-79786776db-4m4pp   1/1     Running   0          1m
nginx-hello-world-79786776db-wrltk   1/1     Running   0          1m
```

### Step 4: Wait for ALB Provisioning

The AWS Load Balancer Controller will automatically create an ALB. This takes 2-3 minutes.

Monitor ALB creation:
```powershell
# Watch ingress for ADDRESS field
kubectl get ingress nginx-hello-ingress -w
```

When ready, you'll see an ADDRESS like:
```
NAME                  CLASS   HOSTS   ADDRESS                                                                 PORTS   AGE
nginx-hello-ingress   alb     *       k8s-default-nginxhel-7bb420f82b-583580462.us-east-1.elb.amazonaws.com   80      2m
```

### Step 5: Check ALB Status in AWS

```powershell
# List ALBs created by controller
aws elbv2 describe-load-balancers --profile coe_test --region us-east-1 --query 'LoadBalancers[?contains(LoadBalancerName, `k8s-default-nginxhel`)].{Name:LoadBalancerName,DNS:DNSName,State:State.Code}' --output table
```

Wait until State shows `active`.

### Step 6: Test ALB Endpoint

```powershell
# Get ALB DNS name
$ALB_DNS = kubectl get ingress nginx-hello-ingress -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'

# Test HTTP endpoint
Invoke-WebRequest -Uri "http://$ALB_DNS" -UseBasicParsing
```

Expected output:
```
StatusCode        : 200
StatusDescription : OK
```

### Step 7: View Nginx Welcome Page (Optional)

```powershell
# Open in browser
Start-Process "http://$ALB_DNS"
```

You should see the default Nginx welcome page.

### Step 8: Verify ALB Target Health

```powershell
# Get ALB ARN
$ALB_ARN = aws elbv2 describe-load-balancers --profile coe_test --region us-east-1 --query 'LoadBalancers[?contains(LoadBalancerName, `k8s-default-nginxhel`)].LoadBalancerArn' --output text

# Get target group ARN
$TG_ARN = aws elbv2 describe-target-groups --load-balancer-arn $ALB_ARN --profile coe_test --region us-east-1 --query 'TargetGroups[0].TargetGroupArn' --output text

# Check target health
aws elbv2 describe-target-health --target-group-arn $TG_ARN --profile coe_test --region us-east-1
```

All targets should show `State: healthy`.

### Step 9: Clean Up Test Deployment

When finished testing:

```powershell
kubectl delete -f nginx-alb.yaml
```

This will:
- Delete the Deployment, Service, and Ingress
- Automatically delete the ALB (via AWS Load Balancer Controller)
- Clean up associated target groups and security groups

Verify ALB deletion:
```powershell
aws elbv2 describe-load-balancers --profile coe_test --region us-east-1 --query 'LoadBalancers[?contains(LoadBalancerName, `k8s-default-nginxhel`)]'
```

Should return empty after 1-2 minutes.

---

## Security Group Configuration

### Cluster Security Group (EKS-Managed)
**ID**: Retrieved via `aws eks describe-cluster`

**Ingress Rules**:
- TCP 443 from 10.0.0.0/21 (HTTPS from VPC)
- TCP 9443 from 10.0.0.0/21 (AWS Load Balancer Controller webhook)
- TCP 10250 from 10.0.0.0/21 (Kubelet API)
- All traffic from itself (pod-to-pod communication)

**Egress Rules**:
- TCP 443 to 0.0.0.0/0 (HTTPS to internet/AWS APIs)
- TCP 80 to 0.0.0.0/0 (HTTP to internet)
- TCP 53 to 0.0.0.0/0 (DNS TCP)
- UDP 53 to 0.0.0.0/0 (DNS UDP)

### Additional Security Group
**ID**: Output as `eks_additional_security_group_id`

**Ingress Rules**:
- TCP 443 from 10.0.0.0/21 (HTTPS from VPC)
- TCP 8443 from 10.0.0.0/21 (EKS API server secondary port)

**Egress Rules**:
- TCP 443 to 0.0.0.0/0 (HTTPS)
- TCP 80 to 0.0.0.0/0 (HTTP)
- TCP 53 to 0.0.0.0/0 (DNS TCP)
- UDP 53 to 0.0.0.0/0 (DNS UDP)

### ALB Security Group (Auto-Created)
Created automatically by AWS Load Balancer Controller when Ingress is deployed.

**Typical Ingress Rules**:
- TCP 80 from 0.0.0.0/0 (HTTP from internet)
- TCP 443 from 0.0.0.0/0 (HTTPS from internet, if configured)

**Typical Egress Rules**:
- All traffic to worker node security group (for target pod communication)

---

## Troubleshooting

### AWS Load Balancer Controller Issues

**Pods in CrashLoopBackOff**:
```powershell
# Check pod logs
kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller

# Check pod events
kubectl describe pod -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller
```

**Common causes**:
1. Missing egress rules on security groups
2. Incorrect subnet tags
3. IAM role missing permissions

**Solution**: Verify security group rules match the configuration above.

### Webhook Timeout Errors

**Error**: `failed calling webhook: context deadline exceeded`

**Causes**:
1. AWS Load Balancer Controller pods not running
2. Security group blocking port 9443
3. Network connectivity issues

**Verification**:
```powershell
# Check controller pods
kubectl get pods -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller

# Check webhook service
kubectl get svc -n kube-system aws-load-balancer-webhook-service

# Test webhook connectivity
kubectl run test-curl --image=curlimages/curl:latest -it --rm --restart=Never -- curl -k https://aws-load-balancer-webhook-service.kube-system.svc:443/healthz -v
```

### ALB Not Provisioning

**Check Ingress events**:
```powershell
kubectl describe ingress nginx-hello-ingress
```

Look for events like "Successfully reconciled" or error messages.

**Common issues**:
1. Subnet tags missing or incorrect
2. No public subnets available for internet-facing ALB
3. IAM role permissions insufficient

**Verify subnet tags**:
```powershell
# Get subnet IDs
tofu output subnet_ids

# Check tags on gateway subnets
aws ec2 describe-subnets --subnet-ids <gateway-subnet-id> --profile coe_test --region us-east-1 --query 'Subnets[0].Tags'
```

Required tags:
- `kubernetes.io/role/elb` = `1`
- `kubernetes.io/cluster/eks-coe-test-01` = `shared`

### Node Connection Issues

**Error**: `dial tcp 10.0.1.x:10250: i/o timeout`

**Cause**: Security group missing kubelet port (10250) ingress rule

**Solution**: Already configured in the cluster security group. Verify with:
```powershell
aws ec2 describe-security-groups --group-ids <cluster-sg-id> --profile coe_test --region us-east-1 --query 'SecurityGroups[0].IpPermissions[?FromPort==`10250`]'
```

### kubectl Access Issues

**Error**: `Unable to connect to the server`

**Solutions**:
```powershell
# Re-configure kubeconfig
aws eks update-kubeconfig --name eks-coe-test-01 --profile coe_test --region us-east-1

# Verify AWS credentials
aws sts get-caller-identity --profile coe_test

# Check EKS access entry
aws eks describe-access-entry --cluster-name eks-coe-test-01 --principal-arn arn:aws:iam::523152375163:user/coe_test --profile coe_test --region us-east-1
```

---

## Clean Up

### Delete Test Resources
```powershell
# Delete nginx deployment (if exists)
kubectl delete -f nginx-alb.yaml

# Wait for ALB deletion (1-2 minutes)
```

### Destroy Infrastructure
```powershell
# Review resources to be destroyed
tofu plan -destroy -var-file="environments/coe_test/coe/terraform.tfvars"

# Destroy all resources
tofu destroy -var-file="environments/coe_test/coe/terraform.tfvars"
```

**Destruction Time**: Approximately 10-15 minutes

**Note**: Ensure all ALBs created by the AWS Load Balancer Controller are deleted first, or the VPC deletion may fail due to ENI attachments.

---

## Additional Resources

### Useful Commands

**EKS Cluster Info**:
```powershell
kubectl cluster-info
kubectl get nodes -o wide
kubectl get pods -A -o wide
```

**View Helm Values**:
```powershell
helm get values -n kube-system aws-load-balancer-controller
helm get values -n cert-manager cert-manager
helm get values -n kube-system cluster-autoscaler
```

**View Logs**:
```powershell
# AWS Load Balancer Controller
kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller --tail=100 -f

# CoreDNS
kubectl logs -n kube-system -l k8s-app=kube-dns --tail=100
```

**AWS Resources**:
```powershell
# List all ALBs
aws elbv2 describe-load-balancers --profile coe_test --region us-east-1 --output table

# List EKS clusters
aws eks list-clusters --profile coe_test --region us-east-1

# List Aurora clusters
aws rds describe-db-clusters --profile coe_test --region us-east-1 --output table
```

### Configuration Files Structure

```
CoE Foundation/AWS/Modular/
├── main.tf                          # Main configuration
├── variables.tf                     # Variable definitions
├── locals.tf                        # Local values and naming
├── outputs.tf                       # Output definitions
├── providers.tf                     # Provider configuration
├── nginx-alb.yaml                   # Test deployment manifest
├── Documentation.md                 # This file
├── environments/
│   └── coe_test/
│       └── coe/
│           └── terraform.tfvars     # Environment-specific values
└── modules/
    ├── vpc/                         # VPC module
    ├── subnets/                     # Subnets with K8s tags
    ├── networking/                  # IGW, NAT, Route tables
    ├── vpc_endpoints/               # VPC endpoints
    ├── eks/                         # EKS cluster and node group
    ├── aurora/                      # Aurora PostgreSQL
    ├── efs/                         # EFS filesystem
    └── helm_addons/                 # Helm charts deployment
```

---

## Support and Maintenance

### Version Compatibility

| Component | Version | Notes |
|-----------|---------|-------|
| Kubernetes | 1.34 | EKS cluster version |
| AWS Load Balancer Controller | 2.7.0 | Helm chart 1.7.0 |
| cert-manager | 1.14.0 | TLS certificate management |
| Cluster Autoscaler | 9.36.0 | Image tag v1.32.0 |
| Aurora PostgreSQL | 16.6 | RDS engine version |

### Upgrade Considerations

When upgrading components:
1. Review AWS EKS compatibility matrix
2. Test in non-production environment first
3. Backup Aurora database before major version upgrades
4. Update Helm chart versions in `terraform.tfvars`
5. Plan and apply changes during maintenance window

---

**Document Version**: 1.0  
**Last Updated**: November 27, 2025  
**Author**: Cloud CoE Team
