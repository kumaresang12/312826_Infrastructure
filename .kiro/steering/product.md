# Product Overview

This repository contains AWS infrastructure-as-code for deploying cloud-native applications using OpenTofu (Terraform-compatible). The infrastructure supports Center of Excellence (CoE) applications with a focus on Kubernetes-based workloads.

## Core Components

- **EKS Infrastructure**: Managed Kubernetes clusters with auto-scaling, security groups, and essential add-ons
- **Database Services**: Aurora PostgreSQL serverless v2 clusters with high availability
- **Storage Solutions**: EFS (Elastic File System) for persistent storage across availability zones
- **Application Services**: Keycloak (identity management), Milvus (vector database), Temporal (workflow engine), OPA (policy engine)
- **Networking**: VPC configuration with private/public subnet segregation and VPC endpoints

## Architecture Pattern

The infrastructure follows a pipeline-based deployment model where each component reads configuration from SSM Parameter Store written by upstream pipelines:

```
Network Pipeline → EKS Pipeline → Application Pipelines (Keycloak, Milvus, etc.)
```

This enables modular, dependency-aware deployments with proper configuration propagation between infrastructure layers.