# Temporal Helm Chart Installation Guide

# Placeholders

piab-temporal: Name of the Helm release for Temporal installation.
temporal-ns: Kubernetes namespace for Temporal installation.
VPC_ID, ASG_NAME, LISTENER_ARN, HOSTED_ZONE_ID: AWS-specific identifiers for networking and DNS configuration.

# Update Helm repository
```bash
helm repo update
```

# Install Temporal using Helm Chart (Linux/Mac)
```bash
helm install \
    --repo https://go.temporal.io/helm-charts \
    --set server.replicaCount=1 \
    --set cassandra.config.cluster_size=1 \
    --set elasticsearch.replicas=1 \
    --set prometheus.enabled=false \
    --set grafana.enabled=false \
    -f values.yaml \
    piab-temporal \
    temporal \
    --namespace temporal-ns \
    --create-namespace \
    --timeout 15m
```

# Install Temporal using Helm Chart (Windows)

```bash
helm install --repo https://go.temporal.io/helm-charts --set server.replicaCount=1 --set cassandra.config.cluster_size=1 --set elasticsearch.replicas=1 --set prometheus.enabled=false --set grafana.enabled=false -f values.yaml piab-temporal temporal --namespace temporal-ns --create-namespace --timeout 15m    
```

# Verify the installation

```bash
kubectl --namespace temporal-ns get pods -l "app.kubernetes.io/instance=piab-temporal"
```

# Uninstall Temporal Helm Chart
```bash
helm uninstall piab-temporal --namespace temporal-ns
```

# Configure External Access for Temporal Web
The following steps outline the process to expose the Temporal Web UI externally using an Application Load Balancer (ALB) and Route53.

| Step | Component | Details |
|------|-----------|---------|
| 1 | Service | Changed piab-temporal-web from ClusterIP to NodePort |
| 2 | Target Group | Created eks-temporal-web-dev with NodePort |
| 3 | ASG Attachment | Attached target group to Auto Scaling Group (automatic registration) |
| 4 | ALB Rule | Created host header rule for temporal-dev.app-coe.com → target group (priority 16) |
| 5 | Route53 | Created A record alias pointing to the ALB |

## Step 1: Patch the service to be NodePort

```bash
kubectl patch svc piab-temporal-web --namespace temporal-ns --type=merge -p='{"spec":{"type":"NodePort"}}'
```

## Step 2: Retrieve the NodePort assigned

```bash
kubectl get svc piab-temporal-web --namespace temporal-ns
```

Note the NodePort value (e.g., 31223) from the output.

## Step 3: Create the Target Group

Replace `31223` with the actual NodePort from the previous step:

```bash
# Set variables
NODEPORT=31223  # Replace with actual NodePort
VPC_ID=vpc-03d191033285cc69a
TG_NAME=eks-temporal-web-dev

# Create target group
aws elbv2 create-target-group \
  --name ${TG_NAME} \
  --protocol HTTP \
  --port ${NODEPORT} \
  --vpc-id ${VPC_ID} \
  --target-type instance \
  --health-check-path "/" \
  --health-check-protocol HTTP \
  --health-check-port "traffic-port" \
  --output json
```

Save the `TargetGroupArn` from the output.

## Step 4: Attach Target Group to Auto Scaling Group (IMPORTANT!)

This ensures automatic registration/deregistration of instances when the cluster restarts:

```bash
# Set variables
ASG_NAME=eks-autoscaling-group-dev
TG_ARN=arn:aws:elasticloadbalancing:us-east-1:382027692032:targetgroup/eks-temporal-web-dev/XXXXXXXXXX  # From previous step

# Attach target group to ASG
aws autoscaling attach-load-balancer-target-groups \
  --auto-scaling-group-name ${ASG_NAME} \
  --target-group-arns ${TG_ARN}
```

Verify the attachment:

```bash
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names ${ASG_NAME} \
  --query 'AutoScalingGroups[0].TargetGroupARNs' \
  --output json
```

Check target health (instances should automatically register):

```bash
aws elbv2 describe-target-health \
  --target-group-arn ${TG_ARN} \
  --output table
```

## Step 5: Create ALB Listener Rule

```bash
# Set variables
LISTENER_ARN=arn:aws:elasticloadbalancing:us-east-1:382027692032:listener/app/eks-alb-application-dev/4f16f5a9c2f8ed33/39f09b0625d7a21a
TG_ARN=arn:aws:elasticloadbalancing:us-east-1:382027692032:targetgroup/eks-temporal-web-dev/XXXXXXXXXX
DOMAIN=temporal-dev.app-coe.com
PRIORITY=16

# Create listener rule
aws elbv2 create-rule \
  --listener-arn ${LISTENER_ARN} \
  --priority ${PRIORITY} \
  --conditions Field=host-header,Values=${DOMAIN} \
  --actions Type=forward,TargetGroupArn=${TG_ARN} \
  --output json
```

## Step 6: Create Route53 DNS Record

```bash
HOSTED_ZONE_ID=Z2KCK2XN2QRSX0

aws route53 change-resource-record-sets \
  --hosted-zone-id ${HOSTED_ZONE_ID} \
  --change-batch file://route53-temporal.json \
  --output json
```

Or create the record directly:

```bash
ALB_DNS_NAME=eks-alb-application-dev-1451278397.us-east-1.elb.amazonaws.com
ALB_HOSTED_ZONE_ID=Z35SXDOTRQ7X7K  # ALB's hosted zone (use the one from your ALB)
DOMAIN=temporal-dev.app-coe.com

aws route53 change-resource-record-sets \
  --hosted-zone-id ${HOSTED_ZONE_ID} \
  --change-batch "{
    \"Changes\": [{
      \"Action\": \"CREATE\",
      \"ResourceRecordSet\": {
        \"Name\": \"${DOMAIN}\",
        \"Type\": \"A\",
        \"AliasTarget\": {
          \"HostedZoneId\": \"${ALB_HOSTED_ZONE_ID}\",
          \"DNSName\": \"${ALB_DNS_NAME}\",
          \"EvaluateTargetHealth\": false
        }
      }
    }]
  }"
```

## Verification

Check that everything is working:

```bash
# Check target health
aws elbv2 describe-target-health --target-group-arn ${TG_ARN}

# Check DNS resolution
nslookup ${DOMAIN}

# Test the endpoint
curl -I https://${DOMAIN}
```

## Create initial namespace:

```bash
kubectl exec -it $(kubectl get pods --namespace temporal-ns -l app.kubernetes.io/component=admintools -o jsonpath="{.items[0].metadata.name}") --namespace temporal-ns -- tctl --namespace default namespace register
```

# Port forwarding Temporal service to localhost

```bash
kubectl port-forward services/piab-temporal-frontend-headless 7233:7233 --namespace temporal-ns
```

# After kubernetes restart, reapply the schema job

First time, download the job yaml:

```bash
kubectl get job piab-temporal-schema-1 --namespace temporal-ns -o yaml > piab-temporal-schema-1.yaml
```

Remove the following fields from the downloaded yaml file before reapplying it:

```yaml
controller-uid, batch.kubernetes.io/controller-uid, and job-name labels from the pod template (auto-generated)
spec.selector field (auto-generated for Jobs)
uid, resourceVersion, creationTimestamp, generation from metadata
Entire status section (runtime-only)
```

Then delete and reapply the job:

```bash
kubectl delete job piab-temporal-schema-1 --namespace temporal-ns

kubectl apply -f piab-temporal-schema-1.yaml --namespace temporal-ns

```

Go to target groups in AWS console, look for eks-temporal-web-dev target group, and deregister the targets to avoid 503 errors.

Finally, create the default namespace again:

```bash
kubectl exec -it $(kubectl get pods --namespace temporal-ns -l app.kubernetes.io/component=admintools -o jsonpath="{.items[0].metadata.name}") --namespace temporal-ns -- tctl --namespace default namespace register
```


