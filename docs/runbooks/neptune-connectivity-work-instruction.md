# Neptune DB Connectivity and Validation Work Instruction (Generic)

Purpose: provide a repeatable, parameterized procedure to connect to the target EKS cluster, validate Neptune DB endpoint reachability, and perform post-installation checks.

## 1. Parameterized Variables

Set these once per environment.

```powershell
# Required
$env:AWS_REGION                 = "us-east-1"
$env:AWS_ACCOUNT_ID             = "787673060237"
$env:EKS_CLUSTER_NAME           = "<env>-riai-eks"
$env:KUBE_CONTEXT_ALIAS         = "<env>"   # example: sbeng30
$env:NEPTUNE_CLUSTER_ID         = "<env>-riai-neptune"
$env:NEPTUNE_INSTANCE_ID        = "<env>-riai-neptune"
$env:NEPTUNE_PORT               = "8182"
$env:NEPTUNE_WRITER_ENDPOINT    = "<env>-riai-neptune.cluster-xxxxxxxxxxxx.$env:AWS_REGION.neptune.amazonaws.com"
$env:NEPTUNE_READER_ENDPOINT    = "<env>-riai-neptune.cluster-ro-xxxxxxxxxxxx.$env:AWS_REGION.neptune.amazonaws.com"

# Optional
$env:TEST_NAMESPACE             = "default"
$env:NEPTUNE_HEALTH_PATH        = "/status"
```

Example values for current environment:

```powershell
$env:EKS_CLUSTER_NAME        = "sbeng30-riai-eks"
$env:KUBE_CONTEXT_ALIAS      = "sbeng30"
$env:NEPTUNE_CLUSTER_ID      = "sbeng30-riai-neptune"
$env:NEPTUNE_INSTANCE_ID     = "sbeng30-riai-neptune"
$env:NEPTUNE_PORT            = "8182"
$env:NEPTUNE_WRITER_ENDPOINT = "sbeng30-riai-neptune.cluster-cghsqs04ijs9.us-east-1.neptune.amazonaws.com"
$env:NEPTUNE_READER_ENDPOINT = "sbeng30-riai-neptune.cluster-ro-cghsqs04ijs9.us-east-1.neptune.amazonaws.com"
```

## 2. Prerequisites

1. Network path to EKS API endpoint and Neptune private endpoint (VPN/corporate network as applicable).
2. AWS CLI v2 installed and authenticated.
3. kubectl installed and usable from terminal.
4. IAM permissions at minimum:
   - eks:DescribeCluster
   - sts:GetCallerIdentity
   - neptune:DescribeDBClusters
   - neptune:DescribeDBInstances
5. EKS RBAC permissions for read-only checks:
   - get/list nodes, namespaces, pods
6. (Recommended) A utility pod image approved in your cluster if in-cluster HTTP validation is required.

## 3. Pre-Installation / Pre-Check Steps

### 3.1 Verify Tooling

```powershell
aws --version
kubectl version --client
```

### 3.2 Verify AWS Authentication

```powershell
aws sts get-caller-identity
```

### 3.3 Configure and Verify EKS Context

If context already exists:

```powershell
kubectl config get-contexts
kubectl config use-context $env:KUBE_CONTEXT_ALIAS
```

If context is not present:

```powershell
aws eks update-kubeconfig --name $env:EKS_CLUSTER_NAME --region $env:AWS_REGION --alias $env:KUBE_CONTEXT_ALIAS
kubectl config use-context $env:KUBE_CONTEXT_ALIAS
```

Validate cluster connectivity:

```powershell
kubectl config current-context
kubectl cluster-info
kubectl get nodes -o wide
```

## 4. Installation / Setup Steps

Note: Neptune itself is a managed service. "Installation" in this runbook means endpoint onboarding and connectivity validation from operational tooling.

### 4.1 Validate Neptune Metadata via AWS API (Primary)

```powershell
aws neptune describe-db-clusters --db-cluster-identifier $env:NEPTUNE_CLUSTER_ID --region $env:AWS_REGION --query "DBClusters[0].{Id:DBClusterIdentifier,Status:Status,Engine:Engine,Port:Port,Writer:Endpoint,Reader:ReaderEndpoint}" --output table

aws neptune describe-db-instances --db-instance-identifier $env:NEPTUNE_INSTANCE_ID --region $env:AWS_REGION --query "DBInstances[0].{Id:DBInstanceIdentifier,Status:DBInstanceStatus,Class:DBInstanceClass,AZ:AvailabilityZone,Endpoint:Endpoint.Address,Port:Endpoint.Port}" --output table
```

Expected:
1. Cluster status is `available`.
2. Instance status is `available`.
3. Returned endpoints match configured writer and reader endpoints.

### 4.2 Validate DNS and Port Reachability (Fallback or Complement)

Run from operator host:

```powershell
Resolve-DnsName $env:NEPTUNE_WRITER_ENDPOINT
Resolve-DnsName $env:NEPTUNE_READER_ENDPOINT

Test-NetConnection $env:NEPTUNE_WRITER_ENDPOINT -Port $env:NEPTUNE_PORT
Test-NetConnection $env:NEPTUNE_READER_ENDPOINT -Port $env:NEPTUNE_PORT
```

Expected:
1. DNS resolution succeeds.
2. TcpTestSucceeded is `True` on port `8182`.

### 4.3 Optional In-Cluster HTTP Health Check

Use this if host network is restricted and you need to validate from inside EKS.

```powershell
kubectl run neptune-netcheck \
  --rm -i --tty \
  --restart=Never \
  --image=curlimages/curl:8.8.0 \
  -n $env:TEST_NAMESPACE \
  -- sh -lc "curl -sS -m 5 https://$env:NEPTUNE_WRITER_ENDPOINT:$env:NEPTUNE_PORT$env:NEPTUNE_HEALTH_PATH"
```

Expected:
1. HTTP response returns Neptune status payload (or auth-related response indicating endpoint is reachable).
2. Command exits cleanly.

## 5. Post-Installation Validation Checklist

Mark all as pass/fail for evidence collection.

1. AWS identity verified with expected account.
2. kubectl context points to target EKS cluster.
3. EKS API reachable and nodes are `Ready`.
4. Neptune cluster metadata retrieved successfully.
5. Neptune instance metadata retrieved successfully.
6. Writer and reader endpoints resolve in DNS.
7. TCP 8182 reachable to writer and reader endpoints.
8. (Optional) In-cluster health check completed.

## 6. Evidence to Capture for Confluence

Attach or paste:

1. `aws sts get-caller-identity` output.
2. `kubectl config current-context` and `kubectl get nodes -o wide` output.
3. Neptune describe outputs (cluster + instance).
4. DNS and `Test-NetConnection` outputs for writer and reader endpoints.
5. Timestamp, operator name, and environment name.

## 7. Troubleshooting

### 7.1 Error: Connection closed before valid response from endpoint URL `https://rds.<region>.amazonaws.com/`

Potential causes:
1. Corporate proxy/TLS inspection interruption.
2. Egress firewall restriction from operator host.
3. Transient AWS API network issue.

Actions:
1. Retry with `--debug` once and capture request path.
2. Validate from alternate trusted runner (bastion/CI runner in same network zone).
3. Use fallback DNS/TCP checks to prove endpoint presence and L4 reachability.

### 7.2 `kubectl cluster-info` unreachable

Actions:
1. Re-run `aws eks update-kubeconfig` with correct cluster and region.
2. Verify VPN connectivity.
3. Confirm IAM and aws-auth RBAC mappings.

### 7.3 DNS resolves but TCP fails

Actions:
1. Validate Neptune security group inbound allows source CIDR/SG on 8182.
2. Validate route tables, NACLs, and peering/TGW paths.
3. Validate endpoint is in `available` state.

## 8. Current Environment Verification Notes (sbeng30)

Verified from this workstation:

1. EKS context is `sbeng30` and cluster API is reachable.
2. EKS nodes report `Ready`.
3. Writer endpoint DNS resolves.
4. Reader endpoint DNS resolves.
5. Writer endpoint TCP check on 8182 succeeded.
6. Reader endpoint TCP check on 8182 succeeded.

Observed limitation:

1. `aws neptune describe-db-clusters` and `aws neptune describe-db-instances` returned: connection closed before valid response from `https://rds.us-east-1.amazonaws.com/`.
2. This appears to be an API path/network/proxy issue from the current shell, not proof that Neptune endpoint is unavailable.

## 9. Confluence Copy Template

Use this compact section in the Confluence page:

```text
Environment: <env>
Date: <yyyy-mm-dd>
Operator: <name>

Neptune Cluster: <env>-riai-neptune
Neptune Instance: <env>-riai-neptune
Writer Endpoint: <writer-endpoint>
Reader Endpoint: <reader-endpoint>
Port: 8182

Pre-Req Status:
- AWS Auth: PASS/FAIL
- EKS Access: PASS/FAIL
- IAM Perms: PASS/FAIL

Installation/Setup Status:
- Cluster Metadata Check: PASS/FAIL
- Instance Metadata Check: PASS/FAIL
- DNS Resolution: PASS/FAIL
- TCP Connectivity 8182: PASS/FAIL
- In-Cluster Health Check (optional): PASS/FAIL

Post-Installation Result:
- Overall: PASS/FAIL
- Risks/Open Items: <details>
- Evidence Links: <attachments/URLs>
```
