# Quick Start Guide - Temporal Deployment

This guide will help you deploy Temporal to your EKS cluster in minutes.

## Prerequisites Checklist

- [ ] OpenTofu or Terraform installed
- [ ] AWS CLI configured with credentials
- [ ] kubectl configured for your EKS cluster
- [ ] Existing EKS cluster with worker nodes

## 5-Minute Deployment

### Step 0 Install OpenTofu

```bash
# Download the installer script:
curl --proto '=https' --tlsv1.2 -fsSL https://get.opentofu.org/install-opentofu.sh -o install-opentofu.sh
# Alternatively: wget --secure-protocol=TLSv1_2 --https-only https://get.opentofu.org/install-opentofu.sh -O install-opentofu.sh

# Grant execution permissions:
chmod +x install-opentofu.sh

# Please inspect the downloaded script at this point.

# Run the installer:
./install-opentofu.sh --install-method standalone

# Remove the installer:
rm -f install-opentofu.sh
```

### Step 1: Navigate to deployment directory

```bash
cd temporal
```

### Step 2: Review and customize variables (optional)

```bash
# Copy example variables
cp terraform.tfvars.example terraform.tfvars

# Edit if needed
nano terraform.tfvars
```

If you don't create a `terraform.tfvars` file, the defaults from `variables.tf` will be used.


## Manual Deployment (without Make)

### Using OpenTofu

```bash
# Initialize
tofu init

# Plan
tofu plan

# Apply
tofu apply

```

## What Gets Deployed?

### Kubernetes Resources (namespace: temporal)
- ✓ Temporal Server (1 replica)
- ✓ Cassandra database (1 node, no persistence yet)
- ✓ Elasticsearch (1 replica)
- ✓ Temporal Web UI (Keycloak auth pending)
- ✓ Admin tools pod

## Verification Commands

```bash
# Check all pods are running
kubectl get pods -n temporal

# Check services
kubectl get svc -n temporal
```

## Troubleshooting

### Pods not starting?

```bash
# Check pod status
kubectl describe pod -n temporal <pod-name>

# Check logs
kubectl logs -n temporal <pod-name>

# Check events
kubectl get events -n temporal --sort-by='.lastTimestamp'
```

### Target group unhealthy?

```bash
# Get the NodePort
kubectl get svc riai-temporal-web -n temporal

# Verify security groups allow traffic on NodePort
# Verify network connectivity from ALB to nodes
```

### Helm timeout?

The initial deployment can take 10-15 minutes. If it times out:

```bash
# Check progress
kubectl get pods -n temporal -w

# Re-run apply when pods are ready
make apply
```

### DNS not resolving?

```bash
# Wait a few minutes for DNS propagation
# Check Route53 record exists
aws route53 list-resource-record-sets \
  --hosted-zone-id Z2KCK2XN2QRSX0 \
  --query "ResourceRecordSets[?Name=='temporal-dev.app-coe.com.']"

# Flush DNS cache
sudo systemd-resolve --flush-caches  # Linux
```

## Cleanup

### Destroy everything

```bash
tofu destroy
```

### Manual cleanup

```bash
# Delete Helm release
helm uninstall riai-temporal -n temporal

# Delete namespace
kubectl delete namespace temporal

# Delete PVCs (if needed)
kubectl delete pvc -n temporal --all

```

## Next Steps

1. **Deploy your workflows**: Build and push your worker image to ECR
2. **Configure monitoring**: Enable Prometheus and Grafana if needed
3. **Set up alerts**: Configure CloudWatch alarms for target group health
4. **Enable backups**: Set up Cassandra backup strategy
5. **Scale as needed**: Increase replicas and storage as your workload grows

## Production Considerations

Before using in production:

1. **Secrets Management**: Move sensitive values to AWS Secrets Manager or Parameter Store
2. **High Availability**: Increase replica counts and Cassandra cluster size
3. **Monitoring**: Enable Prometheus and Grafana
4. **Backup Strategy**: Implement Cassandra backup and restore procedures
5. **Resource Limits**: Adjust CPU/memory based on workload
6. **Network Policies**: Implement Kubernetes network policies
7. **TLS**: Enable TLS for Temporal internal communication
8. **Disaster Recovery**: Document and test recovery procedures

## Support Resources

- **Temporal Docs**: https://docs.temporal.io/
- **Helm Chart**: https://github.com/temporalio/helm-charts
- **OpenTofu**: https://opentofu.org/docs/
- **AWS EKS**: https://docs.aws.amazon.com/eks/

## Variables Reference

See `variables.tf` for all configurable options. Key variables:

- `eks_cluster_name`: EKS cluster name
- `temporal_namespace`: Kubernetes namespace prefix for Temporal
- `environment`: Kubernetes namespace postfix for Temporal

---

