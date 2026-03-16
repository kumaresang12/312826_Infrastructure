# Kafka Deployment Module

This module deploys Apache Kafka on Amazon EKS using the Strimzi Kafka Operator.

## Overview

Deploys Kafka in **KRaft mode** (no Zookeeper required) with separate controller and broker nodes for high availability and scalability.

## Features

- **KRaft Mode**: No Zookeeper dependency
- **Topic Operator**: `KafkaTopic` resources are reconciled by Strimzi
- **High Availability**: Separate controller and broker nodes
- **Configurable Resources**: CPU, memory, and heap settings per environment
- **Persistent Storage**: gp3-encrypted EBS volumes
- **Security**: SASL/PLAIN authentication
- **Metrics**: Prometheus metrics enabled
- **Multi-Environment**: Sandbox → Production configurations

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│                     Kafka Cluster                         │
│                                                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐  │
│  │ Controller 1 │  │ Controller 2 │  │ Controller 3 │  │
│  └──────────────┘  └──────────────┘  └──────────────┘  │
│                                                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐  │
│  │  Broker 1    │  │  Broker 2    │  │  Broker 3    │  │
│  └──────────────┘  └──────────────┘  └──────────────┘  │
└──────────────────────────────────────────────────────────┘
```

## Prerequisites

- EKS cluster deployed via Foundation module
- gp3-encrypted StorageClass configured
- Kubernetes namespace created (default: `kafka`)

## Usage

### 1. Select Environment Configuration

```bash
cd aws/kafka

# Sandbox (minimal)
tofu init
tofu plan -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars

# Development
tofu plan -var-file=tfvars/base.tfvars -var-file=tfvars/development.tfvars

# Production
tofu plan -var-file=tfvars/base.tfvars -var-file=tfvars/production.tfvars
```

### 2. Deploy

```bash
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/production.tfvars
```

When upgrading Strimzi via Helm, update the CRDs separately as well. `helm upgrade`
does not upgrade Strimzi CRDs automatically, and an operator/CRD version mismatch
can prevent the Topic Operator from starting.

```bash
# Example: apply CRDs from the matching Strimzi release after bumping the chart
kubectl apply -f strimzi-0.51.0/install/cluster-operator/040-Crd-kafka.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/041-Crd-kafkaconnect.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/042-Crd-strimzipodset.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/043-Crd-kafkatopic.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/044-Crd-kafkauser.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/045-Crd-kafkanodepool.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/046-Crd-kafkabridge.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/047-Crd-kafkaconnector.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/048-Crd-kafkamirrormaker2.yaml
kubectl apply -f strimzi-0.51.0/install/cluster-operator/049-Crd-kafkarebalance.yaml
```

### 3. Verify Deployment

```bash
# Check Kafka pods
kubectl get pods -n kafka

# Check Topic Operator
kubectl get pods -n kafka -l strimzi.io/name=kafka-cluster-entity-operator

# Check Kafka service
kubectl get svc -n kafka

# View Kafka logs
kubectl logs -n kafka kafka-broker-0 -f
```

## Environment Configurations

| Environment | Controllers | Brokers | Broker Memory | Storage | Retention |
|------------|-------------|---------|---------------|---------|-----------|
| Sandbox    | 1           | 1       | 2Gi-4Gi       | 20Gi    | 24h       |
| Development| 2           | 2       | 4Gi-8Gi       | 50Gi    | 72h       |
| Test       | 3           | 3       | 8Gi-16Gi      | 100Gi   | 168h      |
| Performance| 3           | 5       | 16Gi-32Gi     | 200Gi   | 336h      |
| Production | 3           | 3       | 16Gi-32Gi     | 200Gi   | 168h      |

## Connection Information

### From Within Kubernetes

```bash
# Bootstrap servers
kafka.kafka.svc.cluster.local:9092
```

### From Application Code

```python
from kafka import KafkaProducer, KafkaConsumer

# Producer
producer = KafkaProducer(
    bootstrap_servers='kafka.kafka.svc.cluster.local:9092',
    sasl_mechanism='PLAIN',
    security_protocol='SASL_PLAINTEXT',
    sasl_plain_username='user1',
    sasl_plain_password='<password>'
)

# Consumer
consumer = KafkaConsumer(
    'my-topic',
    bootstrap_servers='kafka.kafka.svc.cluster.local:9092',
    group_id='my-group',
    sasl_mechanism='PLAIN',
    security_protocol='SASL_PLAINTEXT',
    sasl_plain_username='user1',
    sasl_plain_password='<password>'
)
```

## Configuration Variables

### Required Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `environment_name` | Environment identifier | `dev01`, `prod01` |
| `environment_type` | Environment type | `sandbox`, `production` |
| `eks_cluster_name` | EKS cluster name | Fetched from SSM if empty |

### Key Optional Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `kafka_controller_replicas` | `3` | Number of controller nodes |
| `kafka_broker_replicas` | `3` | Number of broker nodes |
| `kafka_broker_heap_opts` | `-Xms4096m -Xmx4096m` | JVM heap settings |
| `kafka_log_retention_hours` | `168` | Log retention (hours) |
| `kafka_default_replication_factor` | `3` | Default replication factor |
| `kafka_storage_class` | `gp3-encrypted` | StorageClass for persistence |

See [variables.tf](variables.tf) for complete list.

## Outputs

| Output | Description |
|--------|-------------|
| `kafka_bootstrap_servers` | Kafka bootstrap servers connection string |
| `kafka_namespace` | Kubernetes namespace |
| `kafka_service_port` | Kafka service port (9092) |
| `kafka_ssm_parameters` | SSM parameter paths for connection info |

## SSM Parameters

Connection details are stored in SSM Parameter Store:

```
/${environment_name}/riai/kafka/bootstrap_servers
/${environment_name}/riai/kafka/namespace
/${environment_name}/riai/kafka/service_port
```

## Monitoring

### Prometheus Metrics

Metrics are exposed on port 9308 (JMX Exporter):

```bash
kubectl port-forward -n kafka svc/kafka-broker 9308:9308
curl http://localhost:9308/metrics
```

### Key Metrics

- `kafka_server_brokertopicmetrics_messagesin_total` - Messages received
- `kafka_server_brokertopicmetrics_bytesin_total` - Bytes received
- `kafka_controller_kafkacontroller_activecontrollercount` - Active controller
- `kafka_server_replicamanager_underreplicatedpartitions` - Under-replicated partitions

## Troubleshooting

### Pods Not Starting

```bash
# Check pod status
kubectl get pods -n kafka

# View pod events
kubectl describe pod -n kafka kafka-broker-0

# Check logs
kubectl logs -n kafka kafka-broker-0
```

### Common Issues

1. **OOMKilled**: Increase `kafka_broker_resources.limits.memory` and `kafka_broker_heap_opts`
2. **Disk Full**: Increase `kafka_broker_storage_size` or reduce `kafka_log_retention_hours`
3. **Under-Replicated Partitions**: Check broker health, ensure sufficient replicas

### Testing Connection

```bash
# Create a topic declaratively via Strimzi Topic Operator
# NOTE: replicas must be <= the number of brokers in the cluster.
# Adjust replicas to match your environment (e.g. 1 for single-broker dev clusters).
cat <<EOF | kubectl apply -f -
apiVersion: kafka.strimzi.io/v1
kind: KafkaTopic
metadata:
  name: test-topic
  namespace: kafka
  labels:
    strimzi.io/cluster: kafka-cluster
spec:
  partitions: 3
  replicas: 3  # Set to 1 if running fewer than 3 brokers
EOF

# Create test topic
kubectl exec -it -n kafka kafka-broker-0 -- kafka-topics.sh \
  --bootstrap-server localhost:9092 \
  --create \
  --topic test-topic \
  --partitions 3 \
  --replication-factor 3

# List topics
kubectl exec -it -n kafka kafka-broker-0 -- kafka-topics.sh \
  --bootstrap-server localhost:9092 \
  --list

# Produce test message
kubectl exec -it -n kafka kafka-broker-0 -- kafka-console-producer.sh \
  --bootstrap-server localhost:9092 \
  --topic test-topic

# Consume messages
kubectl exec -it -n kafka kafka-broker-0 -- kafka-console-consumer.sh \
  --bootstrap-server localhost:9092 \
  --topic test-topic \
  --from-beginning
```

## Upgrading

### Helm Chart Version

1. Update `kafka_chart_version` in tfvars files
2. Run `tofu plan` to preview changes
3. Run `tofu apply` to upgrade

### Scaling

```bash
# Horizontal scaling (add brokers)
# Update kafka_broker_replicas in tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/production.tfvars

# Vertical scaling (increase resources)
# Update kafka_broker_resources in tfvars
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/production.tfvars
```

## Security Considerations

- **SASL Authentication**: Disabled by default. Enable via `kafka_enable_sasl = true` and configure `kafka_sasl_mechanism` (SCRAM-SHA-256, SCRAM-SHA-512, or PLAIN)
- **Network Policies**: Apply Kubernetes NetworkPolicies to restrict access
- **Encryption**: Consider enabling SSL/TLS for production (set `auth.client.tls.enabled = true` in Helm values)
- **Secrets**: Store credentials in AWS Secrets Manager or Kubernetes Secrets

## References

- [Bitnami Kafka Helm Chart](https://artifacthub.io/packages/helm/bitnami/kafka)
- [Apache Kafka KRaft Mode](https://kafka.apache.org/documentation/#kraft)
- [Kafka Configuration Reference](https://kafka.apache.org/documentation/#configuration)

## Support

For issues or questions, contact the RAI Infrastructure team.
