# KEDA Deployment with OpenTofu

This directory contains OpenTofu (Terraform) scripts to automate the deployment of KEDA (Kubernetes Event-driven Autoscaling) on AWS EKS.

KEDA is a Kubernetes-based Event Driven Autoscaler that allows you to scale your containers based on the number of events needing to be processed. It supports various event sources such as Kafka, RabbitMQ, Azure Event Hubs, Prometheus metrics, and many more.

## Features

- KEDA Helm chart installation
- Kubernetes namespace creation
- Configurable operator and metrics server replicas
- Resource limits configuration
- Admission webhooks support
- Logging configuration

## Prerequisites

- OpenTofu or Terraform >= 1.0
- AWS CLI configured with appropriate credentials
- kubectl configured to access your EKS cluster
- An existing EKS cluster with worker nodes
- Helm 3.x (for local testing)

## Directory Structure

```
keda/
├── main.tf              # Main configuration and providers
├── keda-core.tf         # KEDA Helm release and resources
├── variables.tf         # Input variables
├── outputs.tf           # Output values
├── rai_specific.tf      # RAI-specific backend configuration
├── README.md            # This file
└── environments/        # Environment-specific variables
    ├── devops03.tfvars  # DevOps03 environment configuration
    └── terraform.tfvars # Default configuration
```

## Configuration

The `variables.tf` file contains all the configuration with sensible defaults. Key variables include:

| Variable | Description | Default |
|----------|-------------|---------|
| `aws_region` | AWS region | - |
| `eks_cluster_name` | EKS cluster name | - |
| `environment` | Environment name | - |
| `keda_namespace` | Kubernetes namespace for KEDA | `keda` |
| `keda_release_name` | Helm release name | `keda` |
| `keda_chart_version` | KEDA Helm chart version | `2.17.0` |
| `keda_operator_replica_count` | Number of operator replicas | `1` |
| `keda_metrics_server_replica_count` | Number of metrics server replicas | `1` |
| `keda_admission_webhooks_enabled` | Enable admission webhooks | `true` |
| `keda_log_level` | Log level (debug, info, error) | `info` |

## Usage

### 1. Initialize OpenTofu

```bash
cd aws/keda
tofu init -backend-config="key=keda/<environment>/terraform.tfstate"
```

Or with Terraform:

```bash
terraform init -backend-config="key=keda/<environment>/terraform.tfstate"
```

### 2. Review the Plan

Using environment-specific variables:

```bash
tofu plan -var-file=environments/devops03.tfvars
```

### 3. Apply the Configuration

```bash
tofu apply -var-file=environments/devops03.tfvars
```

Review the changes and type `yes` to confirm.

### 4. Verify the Deployment

After the deployment completes, verify KEDA is running:

```bash
# Check all pods are running in the KEDA namespace
kubectl get pods -n keda-sb

# Check KEDA CRDs are installed
kubectl get crd | grep keda

# Verify the KEDA operator is ready
kubectl get deployment -n keda-sb
```

## KEDA Components

After deployment, the following components will be running:

1. **KEDA Operator** - The main controller that manages ScaledObjects and ScaledJobs
2. **KEDA Metrics Server** - Exposes external metrics to the Kubernetes HPA
3. **KEDA Admission Webhooks** - Validates ScaledObject and ScaledJob configurations

## Using KEDA with ScaledObjects

Once KEDA is deployed, you can create ScaledObjects to enable event-driven autoscaling. Example:

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: my-app-scaledobject
  namespace: my-namespace
spec:
  scaleTargetRef:
    name: my-deployment
  minReplicaCount: 1
  maxReplicaCount: 10
  triggers:
    - type: prometheus
      metadata:
        serverAddress: http://prometheus-server:9090
        threshold: '100'
        query: sum(rate(http_requests_total[2m]))
```

## Supported Scalers

KEDA supports 50+ scalers including:

- **Messaging**: Kafka, RabbitMQ, AWS SQS, Azure Service Bus
- **Databases**: PostgreSQL, MySQL, MongoDB, Redis
- **Metrics**: Prometheus, Datadog, New Relic
- **Cloud**: AWS CloudWatch, Azure Monitor, GCP Pub/Sub
- **Other**: Cron, External, CPU/Memory

For a complete list, see: https://keda.sh/docs/2.17/scalers/

## Troubleshooting

### Check KEDA Operator Logs

```bash
kubectl logs -n keda-sb -l app.kubernetes.io/name=keda-operator
```

### Check Metrics Server Logs

```bash
kubectl logs -n keda-sb -l app.kubernetes.io/name=keda-operator-metrics-apiserver
```

### Verify ScaledObject Status

```bash
kubectl describe scaledobject <scaledobject-name> -n <namespace>
```

## Uninstalling

To remove KEDA from the cluster:

```bash
tofu destroy -var-file=environments/devops03.tfvars
```

**Note**: Before destroying, ensure all ScaledObjects and ScaledJobs are deleted first to avoid orphaned resources.

## Additional Resources

- [KEDA Documentation](https://keda.sh/docs/2.17/)
- [KEDA GitHub Repository](https://github.com/kedacore/keda)
- [KEDA Helm Charts](https://github.com/kedacore/charts)
- [KEDA Scalers](https://keda.sh/docs/2.17/scalers/)
