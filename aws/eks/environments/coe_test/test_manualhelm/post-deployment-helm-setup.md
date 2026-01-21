# EKS Post-Deployment Helm Configuration

This guide covers the installation of essential Kubernetes add-ons using Helm charts after the EKS cluster is deployed.

## Prerequisites

1. EKS cluster deployed and running
2. `kubectl` configured to access the cluster
3. Helm 3 installed
4. AWS CLI configured with appropriate permissions

## Environment Variables Setup

```bash
# Set your cluster details
export CLUSTER_NAME="<your-cluster-name>"
export AWS_REGION="us-east-1"
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export VPC_ID="<your-vpc-id>"
```

---

## 1. AWS Load Balancer Controller

### Step 1.1: Create IAM Policy

```bash
# Download the IAM policy document
curl -o iam-policy.json https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v2.7.0/docs/install/iam_policy.json

# Create the IAM policy
aws iam create-policy \
    --policy-name AWSLoadBalancerControllerIAMPolicy \
    --policy-document file://iam-policy.json
```

### Step 1.2: Create IAM Role for Service Account (IRSA)

```bash
# Get OIDC provider URL
export OIDC_PROVIDER=$(aws eks describe-cluster --name $CLUSTER_NAME --region $AWS_REGION --query "cluster.identity.oidc.issuer" --output text | sed -e "s/^https:\/\///")

# Create trust policy document
cat > trust-policy-alb.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/${OIDC_PROVIDER}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "${OIDC_PROVIDER}:aud": "sts.amazonaws.com",
          "${OIDC_PROVIDER}:sub": "system:serviceaccount:kube-system:aws-load-balancer-controller"
        }
      }
    }
  ]
}
EOF

# Create IAM role
aws iam create-role \
    --role-name AmazonEKSLoadBalancerControllerRole \
    --assume-role-policy-document file://trust-policy-alb.json

# Attach policy to role
aws iam attach-role-policy \
    --role-name AmazonEKSLoadBalancerControllerRole \
    --policy-arn arn:aws:iam::${AWS_ACCOUNT_ID}:policy/AWSLoadBalancerControllerIAMPolicy
```

### Step 1.3: Install AWS Load Balancer Controller via Helm

```bash
# Add EKS Helm repository
helm repo add eks https://aws.github.io/eks-charts
helm repo update

# Install AWS Load Balancer Controller
helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system \
  --set clusterName=$CLUSTER_NAME \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="arn:aws:iam::${AWS_ACCOUNT_ID}:role/AmazonEKSLoadBalancerControllerRole" \
  --set region=$AWS_REGION \
  --set vpcId=$VPC_ID
```

### Step 1.4: Verify Installation

```bash
kubectl get deployment -n kube-system aws-load-balancer-controller
kubectl logs -n kube-system deployment/aws-load-balancer-controller
```

---

## 2. ExternalDNS

### Step 2.1: Create IAM Policy for ExternalDNS

```bash
# Create IAM policy document
cat > external-dns-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "route53:ChangeResourceRecordSets"
      ],
      "Resource": [
        "arn:aws:route53:::hostedzone/*"
      ]
    },
    {
      "Effect": "Allow",
      "Action": [
        "route53:ListHostedZones",
        "route53:ListResourceRecordSets",
        "route53:ListTagsForResource"
      ],
      "Resource": [
        "*"
      ]
    }
  ]
}
EOF

# Create the IAM policy
aws iam create-policy \
    --policy-name ExternalDNSIAMPolicy \
    --policy-document file://external-dns-policy.json
```

### Step 2.2: Create IAM Role for Service Account (IRSA)

```bash
# Create trust policy document
cat > trust-policy-externaldns.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/${OIDC_PROVIDER}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "${OIDC_PROVIDER}:aud": "sts.amazonaws.com",
          "${OIDC_PROVIDER}:sub": "system:serviceaccount:external-dns:external-dns"
        }
      }
    }
  ]
}
EOF

# Create IAM role
aws iam create-role \
    --role-name ExternalDNSRole \
    --assume-role-policy-document file://trust-policy-externaldns.json

# Attach policy to role
aws iam attach-role-policy \
    --role-name ExternalDNSRole \
    --policy-arn arn:aws:iam::${AWS_ACCOUNT_ID}:policy/ExternalDNSIAMPolicy
```

### Step 2.3: Install ExternalDNS via Helm

```bash
# Create namespace
kubectl create namespace external-dns

# Add Bitnami Helm repository
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo update

# Install ExternalDNS
# Note: Replace <your-domain.com> with your actual domain or remove the domainFilters line
helm install external-dns bitnami/external-dns \
  --namespace external-dns \
  --set provider=aws \
  --set aws.region=$AWS_REGION \
  --set serviceAccount.create=true \
  --set serviceAccount.name=external-dns \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="arn:aws:iam::${AWS_ACCOUNT_ID}:role/ExternalDNSRole" \
  --set policy=sync \
  --set txtOwnerId=$CLUSTER_NAME
  # --set domainFilters[0]=<your-domain.com>  # Uncomment and set your domain
```

### Step 2.4: Verify Installation

```bash
kubectl get pods -n external-dns
kubectl logs -n external-dns -l app.kubernetes.io/name=external-dns
```

---

## 3. cert-manager

### Step 3.1: Install cert-manager via Helm

```bash
# Add Jetstack Helm repository
helm repo add jetstack https://charts.jetstack.io
helm repo update

# Install cert-manager (includes CRDs)
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --version v1.14.0 \
  --set installCRDs=true
```

### Step 3.2: Verify Installation

```bash
kubectl get pods -n cert-manager
kubectl get crd | grep cert-manager
```

### Step 3.3: Create ClusterIssuer (Let's Encrypt)

**For Production (Let's Encrypt):**

```bash
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: your-email@example.com  # Change this
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
    - http01:
        ingress:
          class: alb
EOF
```

**For Staging (Testing):**

```bash
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-staging
spec:
  acme:
    server: https://acme-staging-v02.api.letsencrypt.org/directory
    email: your-email@example.com  # Change this
    privateKeySecretRef:
      name: letsencrypt-staging
    solvers:
    - http01:
        ingress:
          class: alb
EOF
```

### Step 3.4: (Optional) IAM Role for Route53 DNS Challenge

If you want to use DNS-01 challenge with Route53:

```bash
# Create IAM policy for cert-manager Route53
cat > cert-manager-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "route53:GetChange",
      "Resource": "arn:aws:route53:::change/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "route53:ChangeResourceRecordSets",
        "route53:ListResourceRecordSets"
      ],
      "Resource": "arn:aws:route53:::hostedzone/*"
    },
    {
      "Effect": "Allow",
      "Action": "route53:ListHostedZonesByName",
      "Resource": "*"
    }
  ]
}
EOF

# Create the IAM policy
aws iam create-policy \
    --policy-name CertManagerRoute53Policy \
    --policy-document file://cert-manager-policy.json

# Create trust policy
cat > trust-policy-certmanager.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/${OIDC_PROVIDER}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "${OIDC_PROVIDER}:aud": "sts.amazonaws.com",
          "${OIDC_PROVIDER}:sub": "system:serviceaccount:cert-manager:cert-manager"
        }
      }
    }
  ]
}
EOF

# Create IAM role
aws iam create-role \
    --role-name CertManagerRoute53Role \
    --assume-role-policy-document file://trust-policy-certmanager.json

# Attach policy
aws iam attach-role-policy \
    --role-name CertManagerRoute53Role \
    --policy-arn arn:aws:iam::${AWS_ACCOUNT_ID}:policy/CertManagerRoute53Policy

# Annotate cert-manager service account
kubectl annotate serviceaccount cert-manager \
    -n cert-manager \
    eks.amazonaws.com/role-arn=arn:aws:iam::${AWS_ACCOUNT_ID}:role/CertManagerRoute53Role

# Restart cert-manager
kubectl rollout restart deployment cert-manager -n cert-manager
```

**ClusterIssuer with DNS-01 challenge:**

```bash
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-dns-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: your-email@example.com  # Change this
    privateKeySecretRef:
      name: letsencrypt-dns-prod
    solvers:
    - dns01:
        route53:
          region: ${AWS_REGION}
EOF
```

---

## 4. Cluster Autoscaler

### Step 4.1: Create IAM Policy for Cluster Autoscaler

```bash
# Create IAM policy document
cat > cluster-autoscaler-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "autoscaling:DescribeAutoScalingGroups",
        "autoscaling:DescribeAutoScalingInstances",
        "autoscaling:DescribeLaunchConfigurations",
        "autoscaling:DescribeScalingActivities",
        "autoscaling:DescribeTags",
        "ec2:DescribeImages",
        "ec2:DescribeInstanceTypes",
        "ec2:DescribeLaunchTemplateVersions",
        "ec2:GetInstanceTypesFromInstanceRequirements",
        "eks:DescribeNodegroup"
      ],
      "Resource": ["*"]
    },
    {
      "Effect": "Allow",
      "Action": [
        "autoscaling:SetDesiredCapacity",
        "autoscaling:TerminateInstanceInAutoScalingGroup"
      ],
      "Resource": ["*"]
    }
  ]
}
EOF

# Create the IAM policy
aws iam create-policy \
    --policy-name ClusterAutoscalerIAMPolicy \
    --policy-document file://cluster-autoscaler-policy.json
```

### Step 4.2: Create IAM Role for Service Account (IRSA)

```bash
# Create trust policy document
cat > trust-policy-autoscaler.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${AWS_ACCOUNT_ID}:oidc-provider/${OIDC_PROVIDER}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "${OIDC_PROVIDER}:aud": "sts.amazonaws.com",
          "${OIDC_PROVIDER}:sub": "system:serviceaccount:kube-system:cluster-autoscaler"
        }
      }
    }
  ]
}
EOF

# Create IAM role
aws iam create-role \
    --role-name ClusterAutoscalerRole \
    --assume-role-policy-document file://trust-policy-autoscaler.json

# Attach policy to role
aws iam attach-role-policy \
    --role-name ClusterAutoscalerRole \
    --policy-arn arn:aws:iam::${AWS_ACCOUNT_ID}:policy/ClusterAutoscalerIAMPolicy
```

### Step 4.3: Install Cluster Autoscaler via Helm

```bash
# Add autoscaler Helm repository
helm repo add autoscaler https://kubernetes.github.io/autoscaler
helm repo update

# Get Kubernetes version (e.g., 1.32)
K8S_VERSION=$(kubectl version --short | grep -i server | awk '{print $3}' | cut -d'.' -f1,2 | sed 's/v//')

# Install Cluster Autoscaler
helm install cluster-autoscaler autoscaler/cluster-autoscaler \
  --namespace kube-system \
  --set autoDiscovery.clusterName=$CLUSTER_NAME \
  --set awsRegion=$AWS_REGION \
  --set rbac.serviceAccount.create=true \
  --set rbac.serviceAccount.name=cluster-autoscaler \
  --set rbac.serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="arn:aws:iam::${AWS_ACCOUNT_ID}:role/ClusterAutoscalerRole" \
  --set extraArgs.balance-similar-node-groups=true \
  --set extraArgs.skip-nodes-with-system-pods=false \
  --set image.tag=v${K8S_VERSION}.0
```

### Step 4.4: Verify Installation

```bash
kubectl get deployment -n kube-system cluster-autoscaler
kubectl logs -n kube-system deployment/cluster-autoscaler
```

---

## Validation & Testing

### Verify All Components

```bash
# Check all pods are running
kubectl get pods -n kube-system | grep -E "aws-load-balancer-controller|cluster-autoscaler"
kubectl get pods -n external-dns
kubectl get pods -n cert-manager

# Check service accounts have IRSA annotations
kubectl describe sa aws-load-balancer-controller -n kube-system | grep role-arn
kubectl describe sa external-dns -n external-dns | grep role-arn
kubectl describe sa cert-manager -n cert-manager | grep role-arn
kubectl describe sa cluster-autoscaler -n kube-system | grep role-arn
```

### Test with Sample Application

Create a test ingress to validate the setup:

```bash
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Namespace
metadata:
  name: test-app
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-test
  namespace: test-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: nginx-test
  template:
    metadata:
      labels:
        app: nginx-test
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
  name: nginx-test
  namespace: test-app
spec:
  type: ClusterIP
  selector:
    app: nginx-test
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: nginx-test
  namespace: test-app
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}]'
    # external-dns.alpha.kubernetes.io/hostname: test.your-domain.com  # Uncomment if using ExternalDNS
    # cert-manager.io/cluster-issuer: letsencrypt-staging  # Uncomment for HTTPS
spec:
  ingressClassName: alb
  rules:
  - http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: nginx-test
            port:
              number: 80
  # Uncomment for HTTPS with cert-manager
  # tls:
  # - hosts:
  #   - test.your-domain.com
  #   secretName: nginx-test-tls
EOF
```

Check the ingress:

```bash
kubectl get ingress -n test-app
kubectl describe ingress nginx-test -n test-app
```

The ALB will be created in your Gateway subnets and will be accessible via the internet.

---

## Cleanup Test Resources

```bash
kubectl delete namespace test-app
```

---

## Important Notes

1. **Subnet Tagging**: Ensure your Gateway subnets are tagged for ALB discovery:
   - `kubernetes.io/role/elb = 1` (for public load balancers)
   - `kubernetes.io/cluster/<cluster-name> = shared` or `owned`

2. **Private Subnets**: Tag your EKS subnets for internal load balancers:
   - `kubernetes.io/role/internal-elb = 1`
   - `kubernetes.io/cluster/<cluster-name> = shared` or `owned`

3. **Security**: Replace placeholder email addresses and domains with actual values.

4. **Versions**: Update Helm chart versions as needed. The versions in this guide are current as of November 2025.

5. **Cost**: ALBs incur AWS charges. Monitor your AWS costs after deployment.

6. **DNS**: ExternalDNS requires a Route53 hosted zone for your domain.

---

## References

- [AWS Load Balancer Controller Documentation](https://kubernetes-sigs.github.io/aws-load-balancer-controller/)
- [ExternalDNS Documentation](https://github.com/kubernetes-sigs/external-dns)
- [cert-manager Documentation](https://cert-manager.io/docs/)
- [Cluster Autoscaler Documentation](https://github.com/kubernetes/autoscaler/tree/master/cluster-autoscaler)
