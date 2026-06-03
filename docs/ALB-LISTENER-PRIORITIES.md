# ALB Listener Rule Priorities

This document tracks all ALB listener rule priorities to avoid conflicts.

## Priority Allocation

| Priority Range | Service | Path Pattern | Module |
|----------------|---------|--------------|--------|
| 100 | Keycloak | `/keycloak`, `/keycloak/*` | `aws/keycloak` |
| 110 | Temporal Web | `/temporal`, `/temporal/*` | `aws/temporal` |
| 120 | Milvus | `/milvus`, `/milvus/*` | `aws/milvus` |
| 130 | LiteLLM | `/litellm`, `/litellm/*` | `aws/litellm` |
| 210 | Dynatrace RUM (marketplace) | `/ruxitagentjs_*`, `/rb_*` + Referer: `*marketplace-ui*` | `aws/foundation` |
| 211 | Dynatrace RUM (canvas) | `/ruxitagentjs_*`, `/rb_*` + Referer: `*canvas-web*` | `aws/foundation` |
| 300 | MinIO Console | `/minio-console`, `/minio-console/*` | `aws/minio` |
| 301 | MinIO API | `/minio`, `/minio/*` | `aws/minio` |
| 400 | .well-known Marketplace | `/.well-known/*/marketplace-neumcp*` | `aws/products` |
| 49000 | nginx-ingress (default) | `/*` | `aws/foundation` |

## Architecture Note

The nginx-ingress controller acts as the **default/fallback rule** for all application traffic.
All requests that don't match explicit service rules (Keycloak, Temporal, MinIO, etc.) are 
forwarded to nginx-ingress for Kubernetes-based routing.

### Traffic Flow

```
Request to /canvas-web
    └── ALB (no match at 100-400)
          └── nginx-ingress (match at 49000: /*)
                └── nginx-ingress Controller
                      └── Canvas Web Service (via K8s Ingress)
```

### Services with Dedicated ALB Rules

Services like Keycloak and Temporal have their own ALB listener rules with lower
priority numbers (higher precedence) that forward directly to their target groups.
MinIO also has dedicated rules, but in nginx-ingress mode they forward to the
nginx-ingress target group for path rewriting.

```
Request to /keycloak/*
    └── ALB Listener Rule (Priority 100)
          └── Keycloak Target Group
```

### MinIO Pattern (via nginx-ingress)

MinIO rules forward to the nginx-ingress target group for path rewriting:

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
| 100-199 | Core Infrastructure Services (Keycloak, Temporal, Milvus, LiteLLM) |
| 200-299 | Observability (Dynatrace RUM) |
| 300-399 | Storage Services (MinIO) |
| 400-499 | Application-Specific Rules (.well-known) |
| 49000-49999 | nginx-ingress Default/Fallback |

## Important Notes

1. **Lower priority number = Higher precedence** - Requests are matched against rules in order of priority (lowest first)
2. **nginx-ingress at 49000** acts as the default rule, catching all traffic not matched by other services
3. **Each environment shares the same ALB**, so priorities must be globally unique
4. **When adding a new service**, choose a priority from the appropriate range and update this document
5. **Application paths** (e.g., `/canvas-web`, `/marketplace`, `/enterprise-memory`) are handled by nginx-ingress via Kubernetes Ingress resources

## Troubleshooting

If you see the error:
```
Error: creating ELBv2 Listener Rule: PriorityInUse: Priority 'X' is currently in use
```

Check this document and choose an unused priority.
