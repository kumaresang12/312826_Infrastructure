# EKS Runtime Diagnostics

## Purpose

A reusable, **read-only** runtime diagnostics tool that inspects RIAI EKS demo environments and reports **OK / WARNING / CRITICAL** findings.

Designed for `demo01` and `demo02` environments. Can be extended to any RIAI EKS cluster .

Focuses exclusively on **Kubernetes/EKS runtime state**. External endpoint health checks, application-level tests, and monitoring/alerting are handled by other tools and are explicitly out of scope.

**All operations are strictly read-only** — no `kubectl apply/delete/patch/edit/scale/rollout restart` commands are used.

---

## Prerequisites

| Requirement | Details |
|---|---|
| Python | 3.10+ (stdlib only — no pip dependencies) |
| kubectl | Configured with access to the target EKS cluster |
| AWS CLI v2 | For AWS-specific checks (EKS metadata, subnets, CloudWatch) |
| Cluster access | `aws eks update-kubeconfig` must have been run, or context manually set |

---

## How to Run

### Local — demo01

```bash
python .github/scripts/diagnostics/eks_runtime_diagnostics.py \
    --env demo01 \
    --cluster demo01-riai-eks \
    --region us-east-1
```

### Local — demo02

```bash
python .github/scripts/diagnostics/eks_runtime_diagnostics.py \
    --env demo02 \
    --cluster demo02-riai-eks \
    --region us-east-1
```

### Via GitHub Actions

EKS Runtime Diagnostics is integrated into the **All AWS Check Availability Workflow**.

1. Go to **Actions** → **All AWS Check Availability Workflow** → **Run workflow**
2. Set the **Target Environment** (e.g. `demo01` or `demo02`)
3. Enable **Run EKS Runtime Diagnostics** (`run_eks_diagnostics = true`)
4. Optionally disable individual component checks if you only want diagnostics
5. Click **Run workflow**

The diagnostics report will appear in:
- The workflow **Step Summary** under "EKS Runtime Diagnostics"
- A downloadable artifact: `eks-diagnostics-<env>-<run_number>`

### CLI Options

| Flag | Description |
|---|---|
| `--env` | Environment name (required) |
| `--cluster` | EKS cluster name (required) |
| `--region` | AWS region (required) |
| `--skip-aws` | Skip AWS API calls (useful without AWS credentials) |
| `--skip-control-tower` | Skip control-tower namespace check |
| `--json-only` | Output only JSON to stdout (for CI integration) |
| `--output-dir <path>` | Custom output directory for reports |

---

## What It Checks

| # | Section | Description |
|---|---|---|
| A | Cluster Access | Verifies kubectl context matches target cluster and Kubernetes API is reachable |
| B | Nodes | Node readiness, MemoryPressure/DiskPressure/PIDPressure conditions |
| C | Metrics | metrics-server availability, top nodes/pods by CPU and memory (top 5) |
| D | Pods | CrashLoopBackOff, ImagePullBackOff, OOMKilled, Pending, Failed, Error, ContainerCreating |
| E | Deployments | Checks desired vs ready replica counts across all namespaces |
| F | Events | Recent warning events summarized by top reasons and most affected namespaces |
| G | Services/Endpoints/Ingress | Service count, empty endpoints detection (with allowlist), ingress resources |
| H | Monitoring Stack | amazon-cloudwatch pods, dynatrace pods, Container Insights CloudWatch log groups |
| I | AWS/EKS Metadata | `aws eks describe-cluster`, `list-nodegroups` (with retry for flaky connections) |
| J | Subnet/IP Capacity | Available IP count per subnet from VPC config (fallback: node providerID → EC2 → subnets) |
| K | Control Tower | Optional: namespace existence, CrashLoopBackOff detection, PROMETHEUS_PORT collision analysis |

---

## What Is Out of Scope

EKS Runtime Diagnostics is deliberately limited to Kubernetes/EKS runtime state. The following are **not** covered:

| Area | Reason |
|---|---|
| Public API health checks (HTTP/HTTPS) | Handled by component sanity scripts in the same workflow |
| Component `/health` endpoint checks | Handled by component sanity scripts (canvas-backend, tools, etc.) |
| Application-level smoke tests | Requires authenticated requests and business logic validation |
| Authentication / token checks | Requires Keycloak integration and valid credentials |
| Business-level validation | Out of infrastructure scope — owned by application teams |
| Full monitoring / alerting replacement | This tool is a point-in-time snapshot, not a continuous monitoring system |

If you need health checks for specific application endpoints, use the component sanity checks in the same workflow or dedicated smoke-test pipelines.

---

## Report Structure

The report follows this layout (both terminal and Markdown):

1. **Header** — Environment, cluster, region, timestamp
2. **Executive Summary** — Table with per-section status, critical/warning counts, and short descriptions
3. **Detailed Findings** — Each section with all individual findings
4. **Recommendations** — Actionable suggestions for detected issues

---

## Output

### Terminal

Executive summary table followed by detailed section-by-section findings:

```
  Area                           Status     Crit   Warn   Description
  ----------------------------   --------   ----   ----   ------------------------------
  Cluster Access                 [OK]       0      0      Verifies kubectl context …
  Nodes                          [OK]       0      0      Checks EKS worker nodes …
  Pods                           [CRIT]     2      1      Highlights unhealthy pods …
```

With an overall status: **OK**, **WARNING**, or **CRITICAL**.

### Report Files

Saved to `reports/eks_runtime_diagnostics/<env>/<timestamp>/`:

| File | Content |
|---|---|
| `summary.json` | Machine-readable JSON with executive summary, all checks, findings, recommendations |
| `summary.md` | Human-readable Markdown report with executive summary table |
| `raw_outputs.txt` | Raw command outputs for debugging |

### Exit Codes

| Code | Meaning |
|---|---|
| `0` | OK — no issues found |
| `1` | WARNING — non-critical issues detected |
| `2` | CRITICAL — critical issues found |

---

## Interpreting Results

### OK

All EKS Runtime Diagnostics checks passed. No Kubernetes/EKS runtime issues were detected by this tool.

### WARNING

Non-critical issues were found. Examples:
- metrics-server missing
- Some empty endpoints (may be expected for optional services)
- Cannot reach AWS API (transient network issue)
- Control-tower pods in CrashLoopBackOff (known historical issue)

These should be investigated but do not necessarily indicate a broken environment.

### CRITICAL

Critical issues detected that likely affect application availability. Examples:
- Pods in CrashLoopBackOff / OOMKilled (non-control-tower namespaces)
- Nodes not Ready
- Deployments with 0 ready replicas
- Subnets exhausted (< 10 IPs available)

These require immediate attention.

---

## Manual Debug Commands

Below are the kubectl / AWS CLI commands used by each diagnostic area. Engineers can run these manually to investigate specific issues.

### Cluster Access

```bash
# Current context
kubectl config current-context

# Verify API connectivity
kubectl version
```

### Nodes

```bash
# List all nodes with details
kubectl get nodes -o wide

# Node conditions (readiness, pressure)
kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}|{range .status.conditions[*]}{.type}={.status},{end}\n{end}'

# Describe a specific node
kubectl describe node <node-name>
```

### Metrics

```bash
# Check metrics-server deployment
kubectl get deployment metrics-server -n kube-system

# Top nodes by resource usage
kubectl top nodes

# Top pods by CPU
kubectl top pods -A --sort-by=cpu

# Top pods by memory
kubectl top pods -A --sort-by=memory
```

### Pods

```bash
# All pods across namespaces (wide view)
kubectl get pods -A -o wide

# Pods not in Running/Completed state
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded

# JSON output for programmatic analysis
kubectl get pods -A -o json

# Describe a troubled pod
kubectl describe pod <pod-name> -n <namespace>

# Logs from a crashing pod (previous container)
kubectl logs <pod-name> -n <namespace> --previous --tail=50
```

### Deployments

```bash
# All deployments with replica counts
kubectl get deployments -A

# JSON path for desired vs ready replicas
kubectl get deployments -A -o jsonpath='{range .items[*]}{.metadata.namespace}|{.metadata.name}|{.spec.replicas}|{.status.readyReplicas}\n{end}'
```

### Services / Endpoints

```bash
# All services
kubectl get svc -A

# All endpoints (look for empty subsets)
kubectl get endpoints -A

# Endpoints as JSON path
kubectl get endpoints -A -o jsonpath='{range .items[*]}{.metadata.namespace}|{.metadata.name}|{.subsets}\n{end}'
```

### Ingress

```bash
# All ingress resources
kubectl get ingress -A

# Describe a specific ingress
kubectl describe ingress <name> -n <namespace>
```

### Events

```bash
# Warning events sorted by time
kubectl get events -A --field-selector=type=Warning --sort-by=.metadata.creationTimestamp

# Events for a specific namespace
kubectl get events -n <namespace> --sort-by=.metadata.creationTimestamp
```

### Resource Usage

```bash
# Node resource usage
kubectl top nodes --no-headers

# Pod resource usage across all namespaces
kubectl top pods -A --no-headers --sort-by=cpu
kubectl top pods -A --no-headers --sort-by=memory
```

### CloudWatch / Container Insights

```bash
# Check amazon-cloudwatch namespace
kubectl get pods -n amazon-cloudwatch

# Check dynatrace namespace
kubectl get pods -n dynatrace

# Container Insights log groups
aws logs describe-log-groups \
    --log-group-name-prefix "/aws/containerinsights/<cluster-name>" \
    --region <region> \
    --query "logGroups[].logGroupName" \
    --output table
```

### Subnets / IP Capacity

```bash
# Get subnet IDs from cluster config
aws eks describe-cluster --name <cluster> --region <region> \
    --query "cluster.resourcesVpcConfig.subnetIds" --output json

# Check available IPs per subnet
aws ec2 describe-subnets --subnet-ids <subnet-id-1> <subnet-id-2> \
    --region <region> \
    --query "Subnets[].{SubnetId:SubnetId,AvailableIPs:AvailableIpAddressCount,CIDR:CidrBlock,AZ:AvailabilityZone}" \
    --output table
```

---

## Control Tower (Optional / Historical)

The diagnostics tool includes an optional check for the `control-tower` namespace. This check can be skipped with `--skip-control-tower`.

### Background

In earlier deployments, a known issue caused multiple control-tower pods to enter CrashLoopBackOff due to a **PROMETHEUS_PORT environment variable collision**:

- A Kubernetes Service named `prometheus` in the `control-tower` namespace causes Kubernetes to auto-inject `PROMETHEUS_PORT=tcp://172.20.x.x:9090` into all pods in the same namespace.
- The control-tower application (Pydantic Settings) expects `PROMETHEUS_PORT` to be an integer (e.g. `9090`), causing a validation error on startup.
- Affected deployments: `control-tower-api`, `control-tower-scheduler`, `canvas-consumer`, `connectors-consumer`, `hub-consumer`, `marketplace-consumer`, `memory-consumer`, `tools-consumer`.

### What the tool does

If `control-tower` namespace exists:
1. Checks deployment replica health
2. Detects CrashLoopBackOff pods
3. Fetches recent pod logs and searches for the `PROMETHEUS_PORT` / `int_parsing` / `ValidationError` pattern
4. Reports findings as **WARNING** (not CRITICAL)

If the namespace does not exist, the check is silently skipped with an OK finding.

### Known fix options (for reference)

| Fix | Approach |
|---|---|
| `enableServiceLinks: false` | Add to affected deployment pod specs — prevents auto-injection |
| Rename application setting | Use `CONTROL_TOWER_PROMETHEUS_PORT` or `METRICS_PORT` instead |
| Explicit env var | Set `PROMETHEUS_PORT=9090` in deployment env vars (overrides injection) |

### Open question

> **Is Control Tower still expected to be deployed in demo01/demo02?**
> If Control Tower has been decommissioned or is no longer part of the demo environment baseline, this check and section can be removed entirely. Confirm with the platform team whether the `control-tower` namespace should still exist in active demo environments.

---

## Troubleshooting AWS EKS API Connection Issues

The AWS EKS API can be unstable in some network configurations. The tool includes:

- **Retry logic**: AWS CLI calls retry up to 3 times with 5-second delays on connection failures
- **Fallback checks**: If `aws eks describe-cluster` fails, subnet info is extracted via node providerIDs → EC2 describe-instances
- **`--skip-aws` flag**: Bypass all AWS API calls if credentials are unavailable

Common error:

```
Connection was closed before we received a valid response from endpoint URL
```

This is a transient AWS API issue. Retry usually succeeds. If persistent:
- Check VPC endpoints / NAT gateway configuration
- Verify AWS credentials: `aws sts get-caller-identity`
- Try from a different network or VPN
