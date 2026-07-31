# ALB Listener Rule Priorities

This document tracks all ALB listener rule priorities to avoid conflicts.

## Priority Allocation

| Priority Range | Service | Path Pattern | Module |
|----------------|---------|--------------|--------|
| 100 | Keycloak | `/keycloak`, `/keycloak/*` | `aws/keycloak` |
| 110 | Temporal Web | `/temporal`, `/temporal/*` | `aws/temporal` |
| 120 | Milvus | `/milvus`, `/milvus/*` | `aws/milvus` |
| 130 | LiteLLM | `/litellm`, `/litellm/*` | `aws/litellm` |
| 140 | OPA Management API | `/api/opa-management`, `/api/opa-management/*` | `aws/opa` |
| 141 | OPA Management Web | `/opa-management`, `/opa-management/*` | `aws/opa` |
| 200 | nginx-ingress | `/api`, `/api/*` | `aws/foundation` |
| 210 | Dynatrace RUM (marketplace) | `/ruxitagentjs_*`, `/rb_*` + Referer: `*marketplace-ui*` | `aws/foundation` |
| 211 | Dynatrace RUM (canvas) | `/ruxitagentjs_*`, `/rb_*` + Referer: `*canvas-web*` | `aws/foundation` |
| 300 | MinIO Console | `/minio-console`, `/minio-console/*` | `aws/minio` |
| 301 | MinIO API | `/minio`, `/minio/*` | `aws/minio` |
| 400 | .well-known Marketplace | `/.well-known/*/riai/marketplace-neumcp*` | `aws/products` |

## Architecture Note

Services like MinIO create their **own ALB listener rules** (Priority 300, 301) that forward traffic 
to the **nginx-ingress target group**. nginx-ingress then handles path rewriting via Kubernetes 
Ingress annotations before routing to the actual service.

```
ALB Listener Rule (Priority 300: /minio-console/*)
    └── nginx-ingress Target Group
          └── nginx-ingress Controller (rewrite-target: /$1)
                └── MinIO Console Service
```

This pattern allows:
- ALB to route by path prefix
- nginx-ingress to handle complex path rewriting
- Services to remain internal (ClusterIP)

## Reserved Ranges

| Range | Purpose |
|-------|---------|
| 100-199 | Core Services (Keycloak, Temporal, Milvus) |
| 200-299 | nginx-ingress catch-all + Observability (Dynatrace RUM) |
| 300-399 | Storage Services (MinIO) |
| 400-499 | Future Services |

## Important Notes

1. **Lower priority number = Higher precedence** - Requests are matched against rules in order of priority (lowest first)
2. **nginx-ingress at 200** should handle all paths not explicitly matched by other services
3. **Each environment shares the same ALB**, so priorities must be globally unique
4. **When adding a new service**, choose a priority from the appropriate range and update this document

## Troubleshooting

If you see the error:
```
Error: creating ELBv2 Listener Rule: PriorityInUse: Priority 'X' is currently in use
```

Check this document and choose an unused priority.
