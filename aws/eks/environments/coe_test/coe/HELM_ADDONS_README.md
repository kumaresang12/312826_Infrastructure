# Helm Add-ons Module - Automated Installation Guide

## Overview

This Terraform module automatically installs and configures essential Kubernetes add-ons for your EKS cluster using Helm charts. All installations are now part of the Terraform workflow - no manual post-deployment steps required!

## What's Included

The module installs the following components when enabled:

1. **AWS Load Balancer Controller** - Manages Application Load Balancers (ALB) and Network Load Balancers (NLB) for Kubernetes Ingress
2. **ExternalDNS** - Automatically creates and manages Route53 DNS records for services and ingress
3. **cert-manager** - Manages TLS certificates with Let's Encrypt integration
4. **Cluster Autoscaler** - Automatically scales EKS worker nodes based on workload demands

## How It Works

### Automated Setup

When you run `terraform apply`, the following happens automatically:

1. **EKS Cluster Creation** - Your EKS cluster is deployed with OIDC provider enabled
2. **IAM Roles Creation** - IRSA (IAM Roles for Service Accounts) roles are created for each add-on
3. **Helm Installation** - Each enabled add-on is installed via Helm with proper configuration
4. **Integration** - All components are configured to work together seamlessly

### Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     EKS Cluster (Private API)               │
│                                                             │
│  ┌──────────────────┐  ┌─────────────────┐                  │
│  │ AWS LB Controller│  │  ExternalDNS    │                  │
│  │  (IRSA Role)     │  │  (IRSA Role)    │                  │
│  └────────┬─────────┘  └────────┬────────┘                  │
│           │                     │                           │
│           ▼                     ▼                           │
│  ┌─────────────────┐  ┌─────────────────┐                   │
│  │  cert-manager   │  │ Cluster         │                   │
│  │  (IRSA Role)    │  │ Autoscaler      │                   │
│  │                 │  │  (IRSA Role)    │                   │
│  └─────────────────┘  └─────────────────┘                   │
│                                                             │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
           ┌────────────────────────┐
           │   Gateway Subnets      │
           │   (Public ALBs)        │
           └────────────────────────┘
```

## Configuration

### Basic Configuration (terraform.tfvars)

All add-ons are enabled by default in your configuration:

```hcl
# AWS Load Balancer Controller
enable_aws_load_balancer_controller       = true
aws_load_balancer_controller_chart_version = "1.7.0"

# ExternalDNS
enable_external_dns                = true
external_dns_chart_version         = "1.14.3"
external_dns_domain_filters        = []  # Add your domain(s)
external_dns_source                = ["ingress", "service"]

# cert-manager
enable_cert_manager                = true
cert_manager_chart_version         = "v1.14.0"
cert_manager_email                 = ""  # Add your email
cert_manager_enable_route53        = false  # Set to true for DNS-01

# Cluster Autoscaler
enable_cluster_autoscaler          = true
cluster_autoscaler_chart_version   = "9.36.0"
cluster_autoscaler_image_tag       = "v1.32.0"
```

### Important Configuration Items

#### 1. ExternalDNS Domain Filters

To use ExternalDNS, specify your domains:

```hcl
external_dns_domain_filters = ["example.com", "subdomain.example.com"]
```

**Note:** You must have a Route53 hosted zone for these domains.

#### 2. cert-manager Email

Required for Let's Encrypt certificate notifications:

```hcl
cert_manager_email = "admin@example.com"
```

#### 3. Cluster Autoscaler Version

Match the image tag to your Kubernetes version:

- Kubernetes 1.32 → `v1.32.0`
- Kubernetes 1.31 → `v1.31.0`
- Kubernetes 1.30 → `v1.30.0`

## Subnet Tagging Requirements

For the AWS Load Balancer Controller to work properly, ensure your subnets are tagged:

### Public Subnets (Gateway subnets)
```hcl
tags = {
  "kubernetes.io/role/elb"                    = "1"
  "kubernetes.io/cluster/${cluster_name}"     = "shared"
}
```

### Private Subnets (EKS subnets)
```hcl
tags = {
  "kubernetes.io/role/internal-elb"           = "1"
  "kubernetes.io/cluster/${cluster_name}"     = "shared"
}
```

These tags should be automatically added by the module, but verify them after deployment.

## Deployment

### First-Time Deployment

```bash
# 1. Navigate to your environment directory
cd environments/coe_test/coe

# 2. Initialize Terraform (downloads Helm and Kubernetes providers)
terraform init

# 3. Review the plan
terraform plan

# 4. Apply the configuration
terraform apply
```

### Expected Deployment Time

- **EKS Cluster**: ~15-20 minutes
- **Helm Add-ons**: ~5-10 minutes
- **Total**: ~20-30 minutes

## Verification

After deployment, verify the installations:

### 1. Configure kubectl

```bash
aws eks update-kubeconfig --name <cluster-name> --region us-east-1 --profile coe_test
```

### 2. Check Pod Status

```bash
# AWS Load Balancer Controller
kubectl get pods -n kube-system | grep aws-load-balancer-controller

# ExternalDNS
kubectl get pods -n external-dns

# cert-manager
kubectl get pods -n cert-manager

# Cluster Autoscaler
kubectl get pods -n kube-system | grep cluster-autoscaler
```

### 3. Verify IAM Roles

```bash
# Check service account annotations
kubectl describe sa aws-load-balancer-controller -n kube-system | grep role-arn
kubectl describe sa external-dns -n external-dns | grep role-arn
kubectl describe sa cert-manager -n cert-manager | grep role-arn
kubectl describe sa cluster-autoscaler -n kube-system | grep role-arn
```

### 4. Check ClusterIssuers (cert-manager)

```bash
kubectl get clusterissuers
```

Expected output:
```
NAME                     READY   AGE
letsencrypt-prod         True    5m
letsencrypt-staging      True    5m
```

## Usage Examples

### Example 1: Create an Internet-Facing Ingress with HTTPS

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: myapp
  namespace: default
  annotations:
    # AWS Load Balancer Controller
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}, {"HTTPS": 443}]'
    alb.ingress.kubernetes.io/ssl-redirect: '443'
    
    # ExternalDNS
    external-dns.alpha.kubernetes.io/hostname: myapp.example.com
    
    # cert-manager
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  ingressClassName: alb
  tls:
  - hosts:
    - myapp.example.com
    secretName: myapp-tls
  rules:
  - host: myapp.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: myapp-service
            port:
              number: 80
```

**What happens automatically:**
1. ALB Controller creates an internet-facing ALB in your Gateway subnets
2. ExternalDNS creates a Route53 A record: `myapp.example.com → ALB DNS`
3. cert-manager requests a TLS certificate from Let's Encrypt
4. Traffic flows: Internet → ALB → Pods in private subnets

### Example 2: Internal Load Balancer

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: internal-api
  namespace: default
  annotations:
    alb.ingress.kubernetes.io/scheme: internal
    alb.ingress.kubernetes.io/target-type: ip
    external-dns.alpha.kubernetes.io/hostname: api-internal.example.com
spec:
  ingressClassName: alb
  rules:
  - host: api-internal.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: internal-api-service
            port:
              number: 8080
```

### Example 3: Trigger Cluster Autoscaler

The Cluster Autoscaler automatically scales nodes when pods are pending due to insufficient capacity:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: resource-intensive-app
spec:
  replicas: 10
  template:
    spec:
      containers:
      - name: app
        image: nginx
        resources:
          requests:
            memory: "4Gi"
            cpu: "2"
```

If current nodes can't accommodate all replicas, Cluster Autoscaler will add nodes automatically.

## Disabling Add-ons

To disable any add-on, set its enable flag to `false` in `terraform.tfvars`:

```hcl
enable_cluster_autoscaler = false
```

Then run:
```bash
terraform apply
```

Terraform will destroy the Helm release and clean up resources.

## Troubleshooting

### 1. AWS Load Balancer Controller Logs

```bash
kubectl logs -n kube-system deployment/aws-load-balancer-controller
```

Common issues:
- Missing subnet tags
- Insufficient IAM permissions
- VPC/subnet not found

### 2. ExternalDNS Logs

```bash
kubectl logs -n external-dns -l app.kubernetes.io/name=external-dns
```

Common issues:
- Route53 hosted zone not found
- Missing IAM permissions
- Domain filters misconfigured

### 3. cert-manager Logs

```bash
kubectl logs -n cert-manager deployment/cert-manager
kubectl describe certificaterequest -A
kubectl describe challenge -A
```

Common issues:
- Email not configured
- Let's Encrypt rate limits
- HTTP-01 challenge failures (ingress not accessible)

### 4. Cluster Autoscaler Logs

```bash
kubectl logs -n kube-system deployment/cluster-autoscaler
```

Common issues:
- IAM permissions insufficient
- Auto Scaling Group not found
- Node group configuration issues

### 5. Provider Authentication Issues

If you see errors about cluster authentication:

```bash
# Ensure AWS CLI is configured
aws sts get-caller-identity --profile coe_test

# Update kubeconfig
aws eks update-kubeconfig --name <cluster-name> --region us-east-1 --profile coe_test
```

## Updating Add-ons

To update to a newer version:

1. Update the chart version in `terraform.tfvars`:
   ```hcl
   aws_load_balancer_controller_chart_version = "1.8.0"
   ```

2. Run:
   ```bash
   terraform apply
   ```

Terraform will perform a Helm upgrade.

## Cost Considerations

- **AWS Load Balancer Controller**: Creates ALBs/NLBs which incur AWS charges (~$20-30/month per ALB)
- **ExternalDNS**: Only Route53 API calls (minimal cost)
- **cert-manager**: Free (Let's Encrypt is free)
- **Cluster Autoscaler**: Only EC2 instances added (scales down when not needed)

## Security Best Practices

1. **Use HTTPS**: Always enable TLS with cert-manager
2. **Restrict Access**: Use security groups and network policies
3. **Monitor Certificates**: Set a valid email for cert-manager notifications
4. **IAM Least Privilege**: The module creates minimal IAM policies per add-on
5. **Keep Updated**: Regularly update Helm chart versions

## Additional Resources

- [AWS Load Balancer Controller Docs](https://kubernetes-sigs.github.io/aws-load-balancer-controller/)
- [ExternalDNS Docs](https://github.com/kubernetes-sigs/external-dns)
- [cert-manager Docs](https://cert-manager.io/docs/)
- [Cluster Autoscaler Docs](https://github.com/kubernetes/autoscaler/tree/master/cluster-autoscaler)

## Support

For issues or questions:
1. Check the troubleshooting section above
2. Review Terraform output for errors
3. Check pod logs for specific add-ons
4. Verify IAM permissions and subnet tags

---

**Note**: The manual post-deployment guide (`post-deployment-helm-setup.md`) is still available for reference or manual installations if needed, but is no longer required with this automated approach.
