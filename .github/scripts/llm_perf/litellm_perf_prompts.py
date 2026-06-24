"""Prompt catalog and structured prompt configs for LiteLLM perf tests."""

import json
import logging
import math
import string
from typing import Any, Callable, Final

import jsonschema


RuntimeValidationMessage = str | list[str]
RuntimeValidator = Callable[[dict[str, Any]], tuple[bool, RuntimeValidationMessage]]


def validate_json_response(
    response_content: str,
    schema: dict[str, Any],
    run_logger: logging.Logger,
    custom_validator: RuntimeValidator | None = None,
) -> str:
    """Validate response content against JSON schema and optional custom validator.

    Returns 'pass' if valid, 'fail (<count> errors): <details>' otherwise.
    """
    # Strip markdown fencing if present (models often wrap JSON in ```json ... ```)
    text = response_content.strip()
    if text.startswith("```"):
        first_newline = text.find("\n")
        if first_newline != -1:
            text = text[first_newline + 1:]
        if text.endswith("```"):
            text = text[:-3].rstrip()

    try:
        parsed = json.loads(text)
    except (json.JSONDecodeError, ValueError) as e:
        run_logger.warning("JSON schema validation: failed to parse response as JSON: %s", e)
        return f"fail: invalid JSON ({e})"

    validator = jsonschema.Draft7Validator(schema)
    schema_errors = sorted(
        validator.iter_errors(parsed),
        key=lambda err: (list(err.absolute_path), err.message),
    )

    error_messages: list[str] = []
    for error in schema_errors:
        path = ".".join(str(part) for part in error.absolute_path) or "$"
        msg = f"schema[{path}]: {error.message}"
        error_messages.append(msg)

    if schema_errors:
        run_logger.warning(
            "JSON schema validation failed with %d error(s): %s",
            len(schema_errors),
            " | ".join(error_messages),
        )

    if custom_validator is not None:
        try:
            is_valid, reason = custom_validator(parsed)
        except (TypeError, ValueError) as e:
            run_logger.warning("JSON custom validation raised %s: %s", type(e).__name__, e)
            error_messages.append(f"custom validation error: {type(e).__name__}: {e}")
        else:
            if not is_valid:
                if isinstance(reason, list):
                    custom_errors = [str(item) for item in reason]
                    run_logger.warning(
                        "JSON custom validation failed with %d error(s): %s",
                        len(custom_errors),
                        " | ".join(custom_errors),
                    )
                    error_messages.extend(custom_errors)
                else:
                    run_logger.warning("JSON custom validation failed: %s", reason)
                    error_messages.append(str(reason))

    if error_messages:
        return f"fail ({len(error_messages)} errors): {' | '.join(error_messages)}"

    run_logger.info("JSON schema validation: pass")
    return "pass"


def _derive_instrument_prefix(name: str) -> str:
    """Build the expected 3-letter uppercase instrument prefix from its name."""
    letters_only = "".join(ch for ch in name if ch in string.ascii_letters)
    return letters_only[:3].upper()


def validate_reference_prompt_json_expert_constraints(payload: dict[str, Any]) -> tuple[bool, RuntimeValidationMessage]:
    """Validate constraints that are not fully expressible in JSON Schema."""
    errors: list[str] = []

    missions = payload.get("missions")
    if not isinstance(missions, list):
        errors.append("custom validation: 'missions' must be an array")
        missions = []

    fleet_mass = payload.get("total_fleet_mass_kg")
    if not isinstance(fleet_mass, (int, float)):
        errors.append("custom validation: 'total_fleet_mass_kg' must be numeric")

    mass_sum = 0.0
    mass_values_complete = True
    for mission_index, mission in enumerate(missions):
        if not isinstance(mission, dict):
            errors.append(f"custom validation: missions[{mission_index}] must be an object")
            mass_values_complete = False
            continue

        spacecraft = mission.get("spacecraft")
        if not isinstance(spacecraft, dict):
            errors.append(
                f"custom validation: missions[{mission_index}] must include object 'spacecraft'"
            )
            mass_values_complete = False
            continue

        specifications = spacecraft.get("specifications")
        if not isinstance(specifications, dict):
            errors.append(
                f"custom validation: missions[{mission_index}].spacecraft must include object 'specifications'"
            )
            mass_values_complete = False
            specifications = None

        if isinstance(specifications, dict):
            mass = specifications.get("mass_kg")
            if not isinstance(mass, (int, float)):
                errors.append(
                    f"custom validation: missions[{mission_index}].spacecraft.specifications.mass_kg must be numeric"
                )
                mass_values_complete = False
            else:
                mass_sum += float(mass)

        instruments = spacecraft.get("instruments")
        if not isinstance(instruments, list):
            errors.append(
                f"custom validation: missions[{mission_index}].spacecraft must include array 'instruments'"
            )
            continue

        for instrument_index, instrument in enumerate(instruments):
            if not isinstance(instrument, dict):
                errors.append(
                    f"custom validation: missions[{mission_index}].spacecraft.instruments[{instrument_index}] must be an object"
                )
                continue

            name_keys = [key for key in instrument if key.endswith("-name")]
            if len(name_keys) != 1:
                errors.append(
                    "custom validation: each instrument must contain exactly one '<PREFIX>-name' key"
                )
                continue

            prefix = name_keys[0].split("-", 1)[0]
            instrument_name = instrument.get(name_keys[0])
            if not isinstance(instrument_name, str) or not instrument_name.strip():
                errors.append("custom validation: instrument '<PREFIX>-name' value must be a non-empty string")
                continue

            expected_prefix = _derive_instrument_prefix(instrument_name)
            if len(expected_prefix) != 3:
                errors.append("custom validation: instrument name must contain at least three letters")
                continue

            if prefix != expected_prefix:
                errors.append(
                    f"custom validation: instrument key prefix '{prefix}' does not match "
                    f"name-derived prefix '{expected_prefix}'"
                )

            expected_keys = {
                f"{expected_prefix}-name",
                f"{expected_prefix}-identifier",
                f"{expected_prefix}-active",
            }
            if not expected_keys.issubset(instrument.keys()):
                errors.append(
                    "custom validation: instrument object must contain "
                    "'<PREFIX>-name', '<PREFIX>-identifier', '<PREFIX>-active'"
                )

    if (
        isinstance(fleet_mass, (int, float))
        and mass_values_complete
        and not math.isclose(float(fleet_mass), mass_sum, rel_tol=0.0, abs_tol=1e-6)
    ):
        errors.append(
            f"custom validation: total_fleet_mass_kg={fleet_mass} does not equal "
            f"sum(specifications.mass_kg)={mass_sum}"
        )

    if errors:
        return False, errors

    return True, "pass"


class LiteLlmPerfPrompts:
    """Centralized prompt texts used by latency/perf testing."""

    REFERENCE_PROMPT_100: Final[str] = "Debug check: Reply with corresponding message to 'Ping'."

    REFERENCE_PROMPT_01K: Final[str] = (
        "You are a senior cloud architect reviewing a distributed system. Analyze the following "
        "architecture and provide exactly 5 specific recommendations for improving reliability "
        "and performance. For each recommendation state the expected impact and implementation "
        "complexity (Low, Medium, or High).\n\n"
        "System: E-commerce platform running on Kubernetes (EKS) with the following components:\n"
        "- API Gateway: Kong, handling 2000 req/s average, 8000 req/s peak\n"
        "- Auth Service: Keycloak with PostgreSQL backend, 150ms average latency\n"
        "- Product Catalog: Go microservice with Redis cache, 45ms p99 latency\n"
        "- Order Service: Java Spring Boot, PostgreSQL, processing 500 orders/min\n"
        "- Payment Service: Node.js, integrating with Stripe and PayPal\n"
        "- Notification Service: Python, using SQS for async email/SMS delivery\n"
        "- Search: Elasticsearch cluster (3 nodes), 200ms average query time\n"
        "- CDN: CloudFront distributing static assets across 12 edge locations\n\n"
        "Infrastructure: 3 Availability Zones, auto-scaling (min 3, max 12 pods per service), "
        "RDS Multi-AZ, ElastiCache Redis cluster mode enabled.\n\n"
        "Issues observed:\n"
        "1. Intermittent 502 errors during peak traffic (0.3% error rate)\n"
        "2. Order processing latency spikes to 3s during flash sales\n"
        "3. Search reindexing causes cluster-wide performance degradation\n"
    )

    REFERENCE_PROMPT_05K: Final[str] = (
        "You are a senior cloud architect reviewing a distributed system. Analyze the following "
        "architecture and provide exactly 5 specific recommendations for improving reliability "
        "and performance. For each recommendation state the expected impact and implementation "
        "complexity (Low, Medium, or High).\n\n"
        "=== SYSTEM OVERVIEW ===\n"
        "Platform: Multi-tenant e-commerce SaaS serving 340 B2B merchants across North America "
        "and Europe. The platform processes approximately 2.1 million orders per day with a GMV "
        "of $47M daily. Peak traffic occurs between 10:00-14:00 EST and during promotional "
        "events (flash sales, Black Friday) where traffic increases 4-6x baseline.\n\n"
        "=== INFRASTRUCTURE ===\n"
        "Cloud Provider: AWS (us-east-1 primary, eu-west-1 secondary)\n"
        "Orchestration: Amazon EKS 1.29 with Karpenter for node provisioning\n"
        "Node Groups: m6i.2xlarge (general), r6i.4xlarge (memory-intensive), c6i.4xlarge (compute)\n"
        "Networking: VPC with 3 AZs, Transit Gateway connecting to on-premise data center\n"
        "Service Mesh: Istio 1.20 with mTLS enabled for all east-west traffic\n"
        "Ingress: AWS ALB with WAF rules, rate limiting at 10000 req/s per tenant\n\n"
        "=== CORE SERVICES ===\n"
        "1. API Gateway (Kong 3.5)\n"
        "   - Handles authentication, rate limiting, request transformation\n"
        "   - Current load: 2000 req/s average, 8000 req/s peak\n"
        "   - Deployed as 6 replicas with HPA (CPU target 60%)\n"
        "   - Latency: p50=12ms, p95=45ms, p99=120ms\n\n"
        "2. Auth Service (Keycloak 23.0)\n"
        "   - Manages OAuth2/OIDC flows for all tenants\n"
        "   - Backend: RDS PostgreSQL 15 (db.r6g.xlarge, Multi-AZ)\n"
        "   - Token cache: ElastiCache Redis (cache.r6g.large, 3 nodes)\n"
        "   - Average latency: 150ms for token validation, 800ms for full auth flow\n"
        "   - Issues: Connection pool exhaustion during peak (max_connections=200)\n\n"
        "3. Product Catalog Service (Go 1.22)\n"
        "   - Serves product data, pricing, inventory levels\n"
        "   - Primary store: DynamoDB (on-demand capacity)\n"
        "   - Cache layer: ElastiCache Redis cluster (6 shards, 2 replicas each)\n"
        "   - Cache hit rate: 94%, p99 latency: 45ms (cache hit), 180ms (cache miss)\n"
        "   - Handles 12000 req/s during peak catalog browsing\n\n"
        "4. Order Service (Java 21, Spring Boot 3.2)\n"
        "   - Processes order creation, modification, cancellation\n"
        "   - Database: RDS PostgreSQL 15 (db.r6g.2xlarge, Multi-AZ)\n"
        "   - Message queue: Amazon SQS for async order events\n"
        "   - Processing rate: 500 orders/min steady, 2000 orders/min peak\n"
        "   - Saga pattern for distributed transactions across payment/inventory\n\n"
        "5. Payment Service (Node.js 20)\n"
        "   - Integrates with Stripe, PayPal, and Adyen payment processors\n"
        "   - Implements retry logic with exponential backoff\n"
        "   - PCI DSS compliant, tokenized card storage\n"
        "   - Average processing time: 1.2s (Stripe), 1.8s (PayPal), 0.9s (Adyen)\n\n"
        "6. Notification Service (Python 3.12)\n"
        "   - Sends transactional emails, SMS, and push notifications\n"
        "   - Uses SQS for message buffering, SES for email delivery\n"
        "   - Processes 50000 notifications/hour during peak\n"
        "   - Delivery rate: 99.2% (email), 97.8% (SMS)\n\n"
        "7. Search Service (Elasticsearch 8.12)\n"
        "   - 3-node cluster (r6i.2xlarge), 2TB total index size\n"
        "   - Handles product search, filtering, autocomplete\n"
        "   - Average query time: 200ms, p99: 850ms\n"
        "   - Reindexing schedule: nightly full reindex, real-time partial updates\n\n"
        "=== OBSERVABILITY ===\n"
        "- Metrics: Prometheus + Grafana (15-day retention)\n"
        "- Logging: Fluent Bit to OpenSearch (30-day retention)\n"
        "- Tracing: AWS X-Ray with 5% sampling rate\n"
        "- Alerting: PagerDuty integration, 5-min MTTR target\n\n"
        "=== ISSUES OBSERVED (Last 30 Days) ===\n"
        "1. Intermittent 502 errors during peak traffic (0.3% error rate, affecting ~600 req/s)\n"
        "2. Order processing latency spikes to 3s during flash sales (normal: 400ms)\n"
        "3. Search reindexing causes cluster-wide P99 to spike from 850ms to 4.2s\n"
        "4. Redis cluster failover caused 45s of elevated error rates last week\n"
        "5. Memory pressure on order-service pods triggers OOMKills (2-3 per day)\n"
    )

    REFERENCE_PROMPT_15K: Final[str] = (
        "You are a senior cloud architect reviewing a distributed system. Analyze the following "
        "architecture and provide exactly 5 specific recommendations for improving reliability "
        "and performance. For each recommendation state the expected impact and implementation "
        "complexity (Low, Medium, or High).\n\n"
        "=== SYSTEM OVERVIEW ===\n"
        "Platform: Multi-tenant e-commerce SaaS serving 340 B2B merchants across North America "
        "and Europe. The platform processes approximately 2.1 million orders per day with a GMV "
        "of $47M daily. Peak traffic occurs between 10:00-14:00 EST and during promotional "
        "events (flash sales, Black Friday) where traffic increases 4-6x baseline. The system "
        "must maintain 99.95% availability SLA for enterprise tier merchants and 99.9% for "
        "standard tier. Current measured availability is 99.91% over the trailing 90 days.\n\n"
        "=== INFRASTRUCTURE ===\n"
        "Cloud Provider: AWS (us-east-1 primary, eu-west-1 secondary for DR)\n"
        "Orchestration: Amazon EKS 1.29 with Karpenter 0.33 for node provisioning\n"
        "Node Groups:\n"
        "  - General: m6i.2xlarge (8 vCPU, 32GB) - 18 nodes baseline, scales to 45\n"
        "  - Memory: r6i.4xlarge (16 vCPU, 128GB) - 6 nodes for caching/search workloads\n"
        "  - Compute: c6i.4xlarge (16 vCPU, 32GB) - 4 nodes for batch processing\n"
        "  - GPU: g5.2xlarge - 2 nodes for ML inference (recommendation engine)\n"
        "Networking:\n"
        "  - VPC with 3 AZs (10.0.0.0/16), private subnets for workloads\n"
        "  - Transit Gateway connecting to on-premise data center (1Gbps Direct Connect)\n"
        "  - VPC endpoints for S3, DynamoDB, SQS, ECR\n"
        "  - NAT Gateway in each AZ for outbound internet access\n"
        "Service Mesh: Istio 1.20 with mTLS for east-west, circuit breakers configured\n"
        "Ingress: AWS ALB with WAF (OWASP rules + custom rate limiting per tenant)\n"
        "DNS: Route 53 with health checks, failover routing to eu-west-1\n"
        "Secrets: AWS Secrets Manager with automatic rotation (30-day cycle)\n\n"
        "=== CORE SERVICES (12 microservices total) ===\n\n"
        "1. API Gateway (Kong 3.5)\n"
        "   - Purpose: Authentication, rate limiting, request routing, transformation\n"
        "   - Deployment: 6 replicas, HPA on CPU (target 60%), PDB (minAvailable: 4)\n"
        "   - Resources: 2 vCPU request, 4 vCPU limit, 4Gi memory\n"
        "   - Current load: 2000 req/s average, 8000 req/s peak\n"
        "   - Latency: p50=12ms, p95=45ms, p99=120ms\n"
        "   - Rate limits: 10000 req/s per tenant, 100 req/s per user\n"
        "   - Plugins: jwt, rate-limiting, correlation-id, prometheus, request-transformer\n"
        "   - Known issue: Under extreme load (>7000 req/s), connection pooling to upstream "
        "services becomes saturated, resulting in 502 responses. Current pool size: 1000 "
        "connections per upstream with 60s keepalive timeout.\n\n"
        "2. Auth Service (Keycloak 23.0)\n"
        "   - Purpose: OAuth2/OIDC provider, user federation, role-based access\n"
        "   - Deployment: 4 replicas, session affinity enabled\n"
        "   - Backend: RDS PostgreSQL 15 (db.r6g.xlarge, Multi-AZ, 200 max_connections)\n"
        "   - Token cache: ElastiCache Redis (cache.r6g.large, 3-node cluster)\n"
        "   - Token TTL: Access=5min, Refresh=30min, Offline=7days\n"
        "   - Metrics: 150ms avg token validation, 800ms full auth flow\n"
        "   - User base: 45000 registered users, 8000 concurrent sessions peak\n"
        "   - Known issue: Connection pool exhaustion during peak. HikariCP pool=20 per pod, "
        "total 80 connections vs RDS limit of 200. During auth storms (e.g., shift changes), "
        "queue depth exceeds 500ms wait time. JVM heap: 2GB, GC pauses up to 120ms.\n\n"
        "3. Product Catalog Service (Go 1.22)\n"
        "   - Purpose: Product data, pricing, inventory, variant management\n"
        "   - Deployment: 8 replicas, HPA on custom metric (req/s per pod)\n"
        "   - Primary store: DynamoDB (on-demand, ~4200 WCU, ~18000 RCU peak)\n"
        "   - Cache: ElastiCache Redis cluster (6 shards, 2 replicas, cluster mode)\n"
        "   - Cache strategy: Write-through for inventory, TTL-based (5min) for catalog\n"
        "   - Cache hit rate: 94% overall, 99% for hot products, 72% for long-tail\n"
        "   - Latency: p50=8ms, p95=32ms, p99=45ms (cache hit); 180ms (cache miss)\n"
        "   - Catalog size: 2.8M SKUs across all tenants, 150K active at any time\n"
        "   - Known issue: Cache stampede during flash sales when popular items expire "
        "simultaneously. DynamoDB throttling occurs at >20000 RCU during restock events.\n\n"
        "4. Order Service (Java 21, Spring Boot 3.2)\n"
        "   - Purpose: Order lifecycle management (create, modify, cancel, refund)\n"
        "   - Deployment: 6 replicas, VPA recommendation: 4 vCPU, 8Gi memory\n"
        "   - Database: RDS PostgreSQL 15 (db.r6g.2xlarge, Multi-AZ, 500GB storage)\n"
        "   - Message queue: SQS (order-events, order-dlq, order-notifications)\n"
        "   - Processing: Saga pattern for distributed transactions\n"
        "   - Rate: 500 orders/min steady, 2000 orders/min peak\n"
        "   - Database: 450M rows in orders table, 1.2B in order_items\n"
        "   - Partitioning: Range partition by created_at (monthly), retention 3 years\n"
        "   - Known issues:\n"
        "     a) Latency spikes to 3s during flash sales (normal: 400ms) due to lock "
        "contention on inventory reservation queries (SELECT FOR UPDATE)\n"
        "     b) OOMKills 2-3 per day - heap dump analysis shows unbounded in-memory "
        "collections when processing bulk order imports (>1000 items)\n"
        "     c) Connection pool (HikariCP, pool=30) saturates during combined flash sale + "
        "bulk import scenarios\n\n"
        "5. Payment Service (Node.js 20, Express)\n"
        "   - Purpose: Payment processing, refunds, settlement reconciliation\n"
        "   - Deployment: 4 replicas, HPA on CPU (target 50%)\n"
        "   - Integrations: Stripe (60% volume), PayPal (30%), Adyen (10%)\n"
        "   - Retry policy: Exponential backoff, max 3 retries, jitter enabled\n"
        "   - Idempotency: Request-level idempotency keys stored in Redis (TTL 24h)\n"
        "   - PCI DSS Level 1 compliant, tokenized card storage via Stripe Vault\n"
        "   - Processing time: 1.2s (Stripe), 1.8s (PayPal), 0.9s (Adyen)\n"
        "   - Webhook handling: 15000 webhooks/hour from payment providers\n"
        "   - Known issue: PayPal timeout (30s default) occasionally causes saga rollback "
        "cascade. Stripe webhook delivery can lag 2-5min during Stripe incidents.\n\n"
        "6. Notification Service (Python 3.12, FastAPI)\n"
        "   - Purpose: Transactional emails, SMS, push notifications\n"
        "   - Deployment: 3 replicas, scales based on SQS queue depth\n"
        "   - Channels: SES (email), Twilio (SMS), Firebase (push)\n"
        "   - Queue: SQS with visibility timeout=300s, DLQ after 3 failures\n"
        "   - Throughput: 50000 notifications/hour peak\n"
        "   - Delivery rates: Email 99.2%, SMS 97.8%, Push 95.1%\n"
        "   - Templates: 85 templates across 4 languages (EN, FR, DE, ES)\n"
        "   - Known issue: Burst sends (>5000 in 1 min) hit SES sending rate limits "
        "(500/s soft limit). Retry storms on Twilio 429s during high-SMS periods.\n\n"
        "7. Search Service (Elasticsearch 8.12)\n"
        "   - Purpose: Product search, filtering, autocomplete, analytics queries\n"
        "   - Cluster: 3 data nodes (r6i.2xlarge), 2 master nodes (m6i.large)\n"
        "   - Storage: 2TB total across indices (gp3 volumes, 3000 IOPS each)\n"
        "   - Indices: products (800GB), orders-analytics (600GB), search-logs (400GB)\n"
        "   - Query performance: avg=200ms, p95=600ms, p99=850ms\n"
        "   - Indexing: Nightly full reindex (3h duration), real-time partial via Kafka\n"
        "   - Replicas: 1 replica per shard (6 primary shards for products index)\n"
        "   - Known issue: During nightly reindex, cluster CPU hits 95%, query p99 spikes "
        "to 4.2s. Merge operations cause I/O contention. No dedicated ingest nodes.\n\n"
        "8. Inventory Service (Rust, Actix-web)\n"
        "   - Purpose: Real-time stock tracking, reservation, warehouse sync\n"
        "   - Deployment: 4 replicas, resource-efficient (256Mi memory per pod)\n"
        "   - Store: DynamoDB with DAX (in-memory cache)\n"
        "   - Consistency: Optimistic concurrency with version numbers\n"
        "   - Events: Publishes inventory-changed events to Kafka (500/s)\n"
        "   - Integration: Bi-directional sync with 3 warehouse management systems\n"
        "   - Known issue: Race conditions during flash sales when multiple orders "
        "attempt to reserve last units. DAX cache invalidation lag (up to 2s) causes "
        "overselling in rare cases (0.01% of flash sale orders).\n\n"
        "9. Recommendation Engine (Python 3.12, TensorFlow Serving)\n"
        "   - Purpose: Personalized product recommendations, cross-sell/upsell\n"
        "   - Deployment: 2 GPU pods (g5.2xlarge), inference only\n"
        "   - Model: Collaborative filtering + content-based hybrid, retrained daily\n"
        "   - Latency: p50=80ms, p99=250ms (GPU inference)\n"
        "   - Feature store: Redis with precomputed user embeddings\n"
        "   - Fallback: Popular items by category if model unavailable\n\n"
        "10. Reporting Service (Python 3.12, Celery)\n"
        "    - Purpose: Scheduled and on-demand business reports\n"
        "    - Deployment: 2 web + 4 worker pods\n"
        "    - Database: Read replica of Order Service PostgreSQL\n"
        "    - Output: S3 (CSV/PDF), email delivery via Notification Service\n"
        "    - Schedule: Hourly aggregates, daily summaries, weekly analytics\n"
        "    - Known issue: Large reports (>100K rows) timeout at 5min Lambda limit\n\n"
        "=== DATA STORES ===\n"
        "- PostgreSQL (RDS): 3 instances (auth, orders, reporting-replica)\n"
        "  - Total storage: 1.8TB, IOPS: provisioned 10000 for orders DB\n"
        "  - Backup: Automated daily snapshots, PITR enabled (35-day retention)\n"
        "  - Maintenance window: Sunday 03:00-05:00 UTC\n"
        "- DynamoDB: 4 tables (products, inventory, sessions, idempotency-keys)\n"
        "  - Total capacity: On-demand, ~$4200/month\n"
        "- Redis (ElastiCache): 3 clusters (auth-cache, product-cache, session-store)\n"
        "  - Total memory: 156GB across all clusters\n"
        "  - Eviction policy: allkeys-lru for caches, noeviction for sessions\n"
        "- Elasticsearch: 1 cluster (search), 2TB storage\n"
        "- S3: 12 buckets (assets, reports, backups, logs, etc.), 45TB total\n\n"
        "=== MESSAGING & EVENTS ===\n"
        "- SQS: 8 queues (orders, notifications, reports, inventory-sync, etc.)\n"
        "  - Total message volume: 2M messages/day\n"
        "  - DLQ: 6 DLQs, average 50 messages/day across all DLQs\n"
        "- Kafka (MSK): 3-broker cluster\n"
        "  - Topics: inventory-events, order-events, search-updates, audit-log\n"
        "  - Throughput: 15000 messages/s peak across all topics\n"
        "  - Retention: 7 days for events, 90 days for audit-log\n"
        "  - Consumer groups: 8 groups, max lag: 45s during peak\n\n"
        "=== OBSERVABILITY ===\n"
        "- Metrics: Prometheus (15s scrape) + Grafana (15-day retention)\n"
        "  - Custom metrics: 450 application metrics, 12 SLO dashboards\n"
        "- Logging: Fluent Bit -> OpenSearch (30-day hot, 90-day warm)\n"
        "  - Volume: 2.5TB/day ingestion, structured JSON format\n"
        "- Tracing: AWS X-Ray (5% sampling, 100% for errors)\n"
        "  - Trace retention: 30 days\n"
        "- Alerting: PagerDuty (P1-P4 severity), Slack integration\n"
        "  - Alert volume: ~25 alerts/week, 4 P1 incidents in last 30 days\n"
        "  - MTTR: P1=12min (target 5min), P2=45min (target 30min)\n\n"
        "=== DEPLOYMENT & CI/CD ===\n"
        "- Pipeline: GitHub Actions -> ECR -> ArgoCD (GitOps)\n"
        "- Deployment strategy: Blue/green for critical services, rolling for others\n"
        "- Frequency: 8-12 deployments per day across all services\n"
        "- Rollback: Automated on >1% error rate increase (ArgoCD analysis)\n"
        "- Environments: dev, staging, production (us-east-1), DR (eu-west-1)\n\n"
        "=== ISSUES OBSERVED (Last 30 Days) ===\n"
        "1. Intermittent 502 errors during peak (0.3% error rate, ~600 failed req/s)\n"
        "   - Correlates with Kong upstream connection pool exhaustion\n"
        "   - Retry storms amplify the issue (30% of 502s trigger client retries)\n"
        "2. Order processing latency spikes to 3s during flash sales\n"
        "   - Root cause: PostgreSQL lock contention + connection pool saturation\n"
        "   - Affects 15% of orders during first 5 minutes of flash sale\n"
        "3. Search reindexing causes P99 spike from 850ms to 4.2s\n"
        "   - Duration: 3 hours nightly, impacts EU morning traffic\n"
        "   - No dedicated ingest nodes; search and index share resources\n"
        "4. Redis cluster failover caused 45s elevated errors last week\n"
        "   - Client library (ioredis) reconnection took 12s after failover detection\n"
        "   - 2300 requests failed during the failover window\n"
        "5. OOMKills on order-service (2-3/day)\n"
        "   - Heap dump: ArrayList growing unbounded during bulk imports\n"
        "   - Memory limit: 8Gi, actual usage peaks at 7.8Gi before kill\n"
        "6. Kafka consumer lag spikes to 2min during order-event processing\n"
        "   - Consumer group rebalancing takes 30s (cooperative sticky assignor)\n"
        "   - Partition count: 12, consumer instances: 3 (suboptimal ratio)\n"
    )

    REFERENCE_PROMPT_SHORT: Final[str] = "Reply with exactly one short sentence."
    REFERENCE_PROMPT_MEDIUM: Final[str] = "Write a detailed technical explanation of latency in AI systems. The answer must be around 5000 characters. Do not use markdown tables."
    REFERENCE_PROMPT_LONG: Final[str] = "Write a very detailed technical explanation of latency in AI systems, including LiteLLM proxy, model provider latency, output token length, throughput, retries, rate limits, and regional deployment. The answer must be around 15000 characters. Do not use markdown tables."
    REFERENCE_PROMPT_VERY_LONG: Final[str] = "Write a very detailed technical analysis of AI response latency in enterprise systems. Cover LiteLLM proxy behavior, model provider latency, output token length, throughput, streaming, retries, rate limits, regional deployment, Bedrock, Azure AI Foundry, monitoring, benchmarking methodology, and optimization options. The answer must be around 25000 characters. Do not use markdown tables."
    REFERENCE_PROMPT_JSON: Final[str] = "Generate a strictly formatted JSON object representing a Space Exploration Mission Catalog. The JSON must have exactly four levels of depth and contain at least one array. Do not include any markdown formatting, explanations, or comments in your response; output only the raw JSON." \
                                        "Structure Requirements: "\
                                        "Level 1 (Root):" \
                                        "- catalogId: A string representing the unique identifier for the catalog (e.g., 'CAT-8832')." \
                                        "- metadata: An object containing catalog information." \
                                        "- missions: An array of objects, where each object represents a specific space mission. Include exactly three mission objects to demonstrate variety." \
                                        "Level 2 (Inside metadata and missions array elements):" \
                                        "- Inside metadata:" \
                                        "-- lastUpdated: A string representing an ISO 8601 date." \
                                        "-- curator: A string representing the name of the organization managing the data." \
                                        "- Inside each object of the missions array:" \
                                        "-- missionName: A string." \
                                        "-- launchYear: An integer representing the year." \
                                        "-- isManned: A boolean." \
                                        "-- spacecraft: An object detailing the vehicle." \
                                        "Level 3 (Inside spacecraft):" \
                                        "- Inside the spacecraft object:" \
                                        "-- model: A string representing the spacecraft model." \
                                        "-- manufacturer: A string." \
                                        "-- specifications: An object containing the technical details of the spacecraft." \
                                        "-- instruments: An array of objects representing the scientific equipment on board. Include exactly two instrument objects per spacecraft." \
                                        "Level 4 (Inside specifications and instruments array elements):" \
                                        "- Inside the specifications object:" \
                                        "-- massKg: A floating-point number representing the weight in kilograms." \
                                        "-- powerSource: A string representing the primary power generation method." \
                                        "-- designLifeYears: An integer representing the expected operational lifespan." \
                                        "- Inside each object of the instruments array:" \
                                        "-- name: A string (e.g., 'Infrared Imager')." \
                                        "-- identifier: A string (e.g., 'IRI-01')." \
                                        "-- active: A boolean indicating if the instrument is currently functioning." \

    REFERENCE_PROMPT_JSON_SCHEMA: Final[dict[str, Any]] = {
        "type": "object",
        "required": ["catalogId", "metadata", "missions"],
        "properties": {
            "catalogId": {"type": "string"},
            "metadata": {
                "type": "object",
                "required": ["lastUpdated", "curator"],
                "properties": {
                    "lastUpdated": {"type": "string", "format": "date-time"},
                    "curator": {"type": "string"},
                },
            },
            "missions": {
                "type": "array",
                "minItems": 1,
                "maxItems": 10,
                "items": {
                    "type": "object",
                    "required": ["missionName", "launchYear", "isManned", "spacecraft"],
                    "properties": {
                        "missionName": {"type": "string"},
                        "launchYear": {"type": "integer"},
                        "isManned": {"type": "boolean"},
                        "spacecraft": {
                            "type": "object",
                            "required": ["model", "manufacturer", "specifications", "instruments"],
                            "properties": {
                                "model": {"type": "string"},
                                "manufacturer": {"type": "string"},
                                "specifications": {
                                    "type": "object",
                                    "required": ["massKg", "powerSource", "designLifeYears"],
                                    "properties": {
                                        "massKg": {"type": "number"},
                                        "powerSource": {"type": "string"},
                                        "designLifeYears": {"type": "integer"},
                                    },
                                },
                                "instruments": {
                                    "type": "array",
                                    "minItems": 1,
                                    "maxItems": 10,
                                    "items": {
                                        "type": "object",
                                        "required": ["name", "identifier", "active"],
                                        "properties": {
                                            "name": {"type": "string"},
                                            "identifier": {"type": "string"},
                                            "active": {"type": "boolean"},
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
        },
    }

    REFERENCE_PROMPT_JSON_EXPERT: Final[str] = "" \
        "Generate a strictly formatted JSON object representing a Space Exploration Mission Catalog. " \
        "The JSON must have exactly four levels of depth and contain exactly one array at Level 1 " \
        "(missions) and one array at Level 3 (instruments). Do not include any markdown formatting, " \
        "explanations, or comments in your response; output only the raw JSON.\n\n" \
        "Strict Formatting Rules:\n" \
        "- Case Rules: By default, all keys in the entire JSON must be in strict snake_case.\n" \
        "- Array Item Key Rule: EXCEPTION: Keys belonging to the objects that are direct items " \
        "within ANY array must be in kebab-case (e.g., mission-name).\n" \
        "- Cryptic Key Rule: EXCEPTION: Every key in the objects inside the instruments array must " \
        "be prefixed with an uppercase 3-letter string derived by strict clipping from the instrument " \
        "name, followed by a hyphen. You must perform a literal, character-by-character extraction " \
        "of the first three alphabetic letters in order, without semantic interpretation, acronym " \
        "guessing, or abbreviation logic. (e.g., if the instrument's name is 'Camera', its keys " \
        "must be CAM-name, CAM-identifier, and CAM-active). If a name has fewer than three " \
        "alphabetic letters, regenerate that instrument name so a 3-letter prefix can be derived.\n" \
        "- Prefix Examples (strict clipping): 'Camera' -> CAM-name/CAM-identifier/CAM-active; " \
        "'Life Support Systems' -> LIF-name/LIF-identifier/LIF-active; '3D Mapper' -> " \
        "DMA-name/DMA-identifier/DMA-active; 'X-ray Spectrometer' -> " \
        "XRA-name/XRA-identifier/XRA-active.\n\n" \
        "Global Logical Constraints (State Tracking & Polymorphism):\n" \
        "- Fleet Mass: The root level must contain a field total_fleet_mass_kg. Its value MUST be " \
        "a float that exactly equals the mathematical sum of every mass_kg value found deep within " \
        "the specifications objects of the missions.\n" \
        "- Manned Logic: If a mission is marked 'is-manned': true, its instruments array MUST " \
        "contain at least one object where the instrument name is exactly 'Life Support Systems'. " \
        "If 'is-manned': false, the inclusion of 'Life Support Systems' is strictly forbidden.\n" \
        "- Mission Type Polymorphism: If 'mission-type': 'orbiter', the spacecraft object must " \
        "contain an orbital_parameters object (containing apogee, perigee, inclination). If " \
        "'mission-type': 'lander', the orbital_parameters object must be omitted entirely, and a " \
        "landing_zone object (containing latitude, longitude, terrain_type) must be included " \
        "instead.\n" \
        "- Variety Requirement: You must generate exactly 5 mission objects. Among these 5 " \
        "missions, there must be at least one manned mission, at least one unmanned mission, at " \
        "least one orbiter, and at least one lander.\n\n" \
        "Structure Requirements:\n" \
        "- Level 1 (Root):\n" \
        "-- catalog_id (String)\n" \
        "-- total_fleet_mass_kg (Float, calculated)\n" \
        "-- metadata (Object)\n" \
        "-- missions (Array of exactly 5 objects)\n\n" \
        "- Level 2:\n" \
        "-- Inside metadata: last_updated (ISO 8601 string), curator (String).\n" \
        "-- Inside missions array objects: mission-name (String), launch-year (Integer), " \
        "is-manned (Boolean), mission-type (String: 'orbiter' or 'lander'), spacecraft " \
        "(Object).\n\n" \
        "- Level 3:\n" \
        "-- Inside spacecraft: model (String), manufacturer (String), specifications (Object), " \
        "instruments (Array of 2 objects), AND the polymorphic object (orbital_parameters OR " \
        "landing_zone).\n\n" \
        "- Level 4:\n" \
        "-- Inside specifications: mass_kg (Float), power_source (String), design_life_years " \
        "(Integer).\n" \
        "-- Inside orbital_parameters: apogee (Integer), perigee (Integer), inclination (Float).\n" \
        "-- Inside landing_zone: latitude (Float), longitude (Float), terrain_type (String).\n" \
        "-- Inside instruments array objects: name (String), identifier (String), active " \
        "(Boolean) - Remember the Cryptic Key Rule for these property names!" \

    # Note: JSON Schema covers structure and many conditional rules here,
    # but custom runtime checks are still needed for some prompt constraints
    # (e.g., total_fleet_mass_kg exact sum math and name-derived key prefixes).
    REFERENCE_PROMPT_JSON_EXPERT_SCHEMA: Final[dict[str, Any]] = {
        "$schema": "http://json-schema.org/draft-07/schema#",
        "title": "Complex Space Exploration Mission Catalog",
        "type": "object",
        "required": ["catalog_id", "total_fleet_mass_kg", "metadata", "missions"],
        "additionalProperties": False,
        "properties": {
            "catalog_id": {"type": "string"},
            "total_fleet_mass_kg": {"type": "number"},
            "metadata": {
                "type": "object",
                "required": ["last_updated", "curator"],
                "additionalProperties": False,
                "properties": {
                    "last_updated": {"type": "string", "format": "date-time"},
                    "curator": {"type": "string"},
                },
            },
            "missions": {
                "type": "array",
                "minItems": 5,
                "maxItems": 5,
                "items": {
                    "type": "object",
                    "required": ["mission-name", "launch-year", "is-manned", "mission-type", "spacecraft"],
                    "additionalProperties": False,
                    "properties": {
                        "mission-name": {"type": "string"},
                        "launch-year": {"type": "integer"},
                        "is-manned": {"type": "boolean"},
                        "mission-type": {"type": "string", "enum": ["orbiter", "lander"]},
                        "spacecraft": {
                            "type": "object",
                            "required": ["model", "manufacturer", "specifications", "instruments"],
                            "additionalProperties": False,
                            "properties": {
                                "model": {"type": "string"},
                                "manufacturer": {"type": "string"},
                                "specifications": {
                                    "type": "object",
                                    "required": ["mass_kg", "power_source", "design_life_years"],
                                    "additionalProperties": False,
                                    "properties": {
                                        "mass_kg": {"type": "number"},
                                        "power_source": {"type": "string"},
                                        "design_life_years": {"type": "integer"},
                                    },
                                },
                                "orbital_parameters": {
                                    "type": "object",
                                    "required": ["apogee", "perigee", "inclination"],
                                    "additionalProperties": False,
                                    "properties": {
                                        "apogee": {"type": "integer"},
                                        "perigee": {"type": "integer"},
                                        "inclination": {"type": "number"},
                                    },
                                },
                                "landing_zone": {
                                    "type": "object",
                                    "required": ["latitude", "longitude", "terrain_type"],
                                    "additionalProperties": False,
                                    "properties": {
                                        "latitude": {"type": "number"},
                                        "longitude": {"type": "number"},
                                        "terrain_type": {"type": "string"},
                                    },
                                },
                                "instruments": {
                                    "type": "array",
                                    "minItems": 1,
                                    "items": {
                                        "type": "object",
                                        "patternProperties": {
                                            "^[A-Z]{3}-name$": {"type": "string"},
                                            "^[A-Z]{3}-identifier$": {"type": "string"},
                                            "^[A-Z]{3}-active$": {"type": "boolean"},
                                        },
                                        "additionalProperties": False,
                                    },
                                },
                            },
                        },
                    },
                    "allOf": [
                        {
                            "if": {"properties": {"mission-type": {"const": "orbiter"}}},
                            "then": {
                                "properties": {
                                    "spacecraft": {
                                        "required": ["orbital_parameters"],
                                        "not": {"required": ["landing_zone"]},
                                    },
                                },
                            },
                        },
                        {
                            "if": {"properties": {"mission-type": {"const": "lander"}}},
                            "then": {
                                "properties": {
                                    "spacecraft": {
                                        "required": ["landing_zone"],
                                        "not": {"required": ["orbital_parameters"]},
                                    },
                                },
                            },
                        },
                    ],
                },
            },
        },
    }

    MODEL_DETAILS_PROMPT: Final[str] = "Reply with your model details. Include provider, model name, and knowledge/data cutoff if available. Max 10 Words."
     #"What model are you? Reply with your provider and exact model name if available. Also provide knowledge cutoff or data cutoff. Here is the expected format for your response: Model ID: gemini-3-flash-001 (Stable Release: 2025-12-17; Knowledge Cutoff: 2025-01), Vendor: Google"


PERF_TEST_PROMPTS: Final[dict[str, dict[str, Any]]] = {
    "Short 100 chars": {
        "group": 1,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_100,
        "max_tokens": 200,
    },
    "Medium 1K chars": {
        "group": 1,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_01K,
        "max_tokens": 512,
    },
    "Long 5K chars": {
        "group": 1,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_05K,
        "max_tokens": 1024,
    },
    "XL 15K chars": {
        "group": 1,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_15K,
        "max_tokens": 2048,
    },
    "short": {
        "group": 2,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_SHORT,
        "max_tokens": 80,
    },
    "medium": {
        "group": 2,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_MEDIUM,
        "max_tokens": 1800,
    },
    "long": {
        "group": 2,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_LONG,
        "max_tokens": 5000,
    },
    "very long": {
        "group": 2,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_VERY_LONG,
        "max_tokens": 8500,
    },
    "json": {
        "group": 3,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_JSON,
        "max_tokens": 5000,
        "response_schema": LiteLlmPerfPrompts.REFERENCE_PROMPT_JSON_SCHEMA,
    },
    "json expert": {
        "group": 3,
        "prompt": LiteLlmPerfPrompts.REFERENCE_PROMPT_JSON_EXPERT,
        "max_tokens": 7000,
        "response_schema": LiteLlmPerfPrompts.REFERENCE_PROMPT_JSON_EXPERT_SCHEMA,
        "custom_validator": validate_reference_prompt_json_expert_constraints,
    },
}

DEFAULT_PERF_TEST_PROMPT: Final[dict[str, Any]] = PERF_TEST_PROMPTS["Short 100 chars"]
MODEL_DETAILS_PROMPT: Final[str] = LiteLlmPerfPrompts.MODEL_DETAILS_PROMPT
