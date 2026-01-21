# Deprecated Modules

This folder contains modules that are no longer used by the EKS deployment.

These modules were previously used or planned but have been superseded by:
- Network infrastructure managed by the network pipeline (Phase 1)
- AWS Load Balancer Controller installed via helm_addons module
- Redis managed separately if needed

## Modules in this folder:

| Module | Reason for Deprecation |
|--------|------------------------|
| `alb` | ALB/NLB is now managed via AWS Load Balancer Controller (helm_addons) |
| `networking` | VPC networking is managed by the network pipeline |
| `redis` | Redis/ElastiCache to be managed by a separate pipeline |
| `subnets` | Subnets are managed by the network pipeline |
| `vpc` | VPC is managed by the network pipeline |
| `vpc_endpoints` | VPC endpoints are managed by the network pipeline |

## Migration Date

These modules were deprecated on 2026-01-21 as part of the SSM parameter store migration.
