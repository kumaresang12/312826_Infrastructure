# =============================================================================
# Neptune Analytics Private Graph Endpoint (null_resource + Neptune native CLI)
# =============================================================================
# Creates a graph-specific private endpoint via Neptune's own API:
#   aws neptune-graph create-private-graph-endpoint
#
# Why CLI and not a Terraform provider resource?
# - aws provider (hashicorp/aws): does not have this resource yet (≤ v6.54)
# - awscc provider (hashicorp/awscc): fails because Neptune's Cloud Control
#   Type Handler polls by vpc_endpoint_id (only available in AVAILABLE state)
#   instead of (graphId, vpcId) - this is an AWS bug in the handler.
# - Neptune native CLI: works reliably because it polls via
#   get-private-graph-endpoint using (graphId, vpcId), not vpc_endpoint_id.
#
# This endpoint will appear in the AWS Console under:
# Neptune Analytics > Graphs > [Graph Name] > Connectivity & security > Graph private endpoints
#
# Backup of the awscc approach: neptune-analytics-private-graph-endpoint-cf.tf.awscc-backup
# =============================================================================

# Data source to get current AWS region
data "aws_region" "current" {}

# Data source to get VPC details (CIDR block for SG rules)
data "aws_vpc" "neptune_endpoint_vpc" {
  id = var.vpc_id
}

# Security group for Neptune Analytics Private Graph Endpoint
resource "aws_security_group" "neptune_vpc_endpoint" {
  name        = "${var.environment_name}-riai-neptune-vpce-sg"
  description = "Security group for Neptune Analytics Private Graph Endpoint"
  vpc_id      = var.vpc_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-sg"
  })
}

# Inbound rule: Allow HTTPS (443) from EKS cluster security group
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_https_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow HTTPS from EKS cluster to Neptune VPC Endpoint"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-from-eks"
  })
}

# Inbound rule: Allow Neptune Analytics port (8182) from EKS cluster
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_eks" {
  security_group_id            = aws_security_group.neptune_vpc_endpoint.id
  description                  = "Allow Neptune Analytics Graph access from EKS cluster"
  from_port                    = 8182
  to_port                      = 8182
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.eks_cluster_security_group_id

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-eks"
  })
}

# Inbound rule: Allow Neptune Analytics port (8182) from VPC CIDR (Neptune internal communication)
resource "aws_vpc_security_group_ingress_rule" "neptune_vpce_graph_from_vpc" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune internal communication on port 8182 from VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-graph-from-vpc"
  })
}

# Outbound rule: Allow HTTPS (443) - required for AWS service communication
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_https_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTPS outbound for AWS service communication"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-https-out"
  })
}

# Outbound rule: Allow Neptune Analytics port (8182) to VPC CIDR
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_graph_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow Neptune Analytics Graph port outbound to VPC"
  from_port         = 8182
  to_port           = 8182
  ip_protocol       = "tcp"
  cidr_ipv4         = data.aws_vpc.neptune_endpoint_vpc.cidr_block

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-graph-out"
  })
}

# Outbound rule: Allow HTTP (80) - required for metadata/health checks
resource "aws_vpc_security_group_egress_rule" "neptune_vpce_http_outbound" {
  security_group_id = aws_security_group.neptune_vpc_endpoint.id
  description       = "Allow HTTP outbound"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-neptune-vpce-http-out"
  })
}

resource "null_resource" "neptune_private_graph_endpoint" {
  triggers = {
    graph_id          = aws_neptunegraph_graph.enterprise_memory.id
    vpc_id            = var.vpc_id
    subnet_ids        = join(",", slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids))))
    security_group_id = aws_security_group.neptune_vpc_endpoint.id
    aws_region        = var.aws_region
    # Bump this value to force endpoint recreation (format: YYYY-MM-DD)
    recreate_date     = var.neptune_endpoint_recreate_date
  }

  # Create via Neptune native API
  provisioner "local-exec" {
    command = <<-EOF
      set -e

      GRAPH_ID="${self.triggers.graph_id}"
      VPC_ID="${self.triggers.vpc_id}"
      REGION="${self.triggers.aws_region}"
      SUBNET_ARGS=$(echo "${self.triggers.subnet_ids}" | tr ',' '\n' | while read s; do printf '%s ' "$s"; done)
      SG_ID="${self.triggers.security_group_id}"

      # ==========================================================================
      # DIAGNOSTIC: Snapshot state before create
      # ==========================================================================
      echo "=== DIAGNOSTIC: Graph status ==="
      aws neptune-graph get-graph \
        --graph-identifier "$GRAPH_ID" \
        --region "$REGION" \
        --output json 2>&1 || true

      echo "=== DIAGNOSTIC: Existing endpoints for graph $GRAPH_ID ==="
      LIST_OUTPUT=$(aws neptune-graph list-private-graph-endpoints \
        --graph-identifier "$GRAPH_ID" \
        --region "$REGION" \
        --output json 2>&1) || true
      echo "$LIST_OUTPUT"

      # ==========================================================================
      # DIAGNOSTIC: CloudTrail - who deleted the endpoint previously?
      # Look for DeletePrivateGraphEndpoint events in the last 7 days.
      # This reveals if a Lambda/Security function is deleting the endpoint.
      # ==========================================================================
      echo "=== DIAGNOSTIC: CloudTrail DeletePrivateGraphEndpoint events (last 7 days) ==="
      aws cloudtrail lookup-events \
        --lookup-attributes AttributeKey=EventName,AttributeValue=DeletePrivateGraphEndpoint \
        --start-time "$(date -u -d '7 days ago' '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -v-7d '+%Y-%m-%dT%H:%M:%SZ')" \
        --region "$REGION" \
        --output json 2>&1 | python3 -c "
import sys, json
data = json.load(sys.stdin)
events = data.get('Events', [])
print(f'Found {len(events)} DeletePrivateGraphEndpoint event(s):')
for e in events:
    ct_event = json.loads(e.get('CloudTrailEvent', '{}'))
    print(json.dumps({
        'EventTime': e.get('EventTime', ''),
        'EventName': e.get('EventName', ''),
        'Username':  e.get('Username', ''),
        'SourceIPAddress': ct_event.get('sourceIPAddress', ''),
        'UserAgent':       ct_event.get('userAgent', ''),
        'UserIdentity':    ct_event.get('userIdentity', {}),
        'RequestParameters': ct_event.get('requestParameters', {}),
        'ErrorCode':    ct_event.get('errorCode', ''),
        'ErrorMessage': ct_event.get('errorMessage', ''),
    }, indent=2))
" 2>/dev/null || true

      echo "=== DIAGNOSTIC: CloudTrail CreatePrivateGraphEndpoint events (last 7 days) ==="
      aws cloudtrail lookup-events \
        --lookup-attributes AttributeKey=EventName,AttributeValue=CreatePrivateGraphEndpoint \
        --start-time "$(date -u -d '7 days ago' '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -v-7d '+%Y-%m-%dT%H:%M:%SZ')" \
        --region "$REGION" \
        --output json 2>&1 | python3 -c "
import sys, json
data = json.load(sys.stdin)
events = data.get('Events', [])
print(f'Found {len(events)} CreatePrivateGraphEndpoint event(s):')
for e in events:
    ct_event = json.loads(e.get('CloudTrailEvent', '{}'))
    print(json.dumps({
        'EventTime': e.get('EventTime', ''),
        'Username':  e.get('Username', ''),
        'SourceIPAddress': ct_event.get('sourceIPAddress', ''),
        'UserAgent':       ct_event.get('userAgent', ''),
        'UserIdentity':    ct_event.get('userIdentity', {}),
        'RequestParameters': ct_event.get('requestParameters', {}),
        'ErrorCode':    ct_event.get('errorCode', ''),
        'ErrorMessage': ct_event.get('errorMessage', ''),
    }, indent=2))
" 2>/dev/null || true

      # Wait for any DELETING endpoint to fully disappear before creating a new one.
      # Neptune blocks new endpoint creation if an old one is still in DELETING state.
      DELETING_VPC=$(echo "$LIST_OUTPUT" | python3 -c "
import sys, json
data = json.load(sys.stdin)
for ep in data.get('privateGraphEndpoints', []):
    if ep.get('status') == 'DELETING':
        print(ep.get('vpcId', ''))
" 2>/dev/null || true)

      if [ -n "$DELETING_VPC" ]; then
        echo "Found endpoint in DELETING state for VPC $DELETING_VPC — waiting for it to finish..."
        for d in $(seq 1 30); do
          DEL_STATUS=$(aws neptune-graph get-private-graph-endpoint \
            --graph-identifier "$GRAPH_ID" \
            --vpc-id "$DELETING_VPC" \
            --region "$REGION" \
            --query 'status' --output text 2>/dev/null || echo "NOT_FOUND")
          echo "  Deleting wait $d/30: status=$DEL_STATUS"
          if [ "$DEL_STATUS" = "NOT_FOUND" ]; then
            echo "  Old DELETING endpoint is gone."
            break
          fi
          sleep 30
        done
      fi

      echo "=== DIAGNOSTIC: All Neptune VPC endpoints in VPC $VPC_ID ==="
      aws ec2 describe-vpc-endpoints \
        --filters "Name=service-name,Values=com.amazonaws.$REGION.neptune-graph-data" \
                  "Name=vpc-id,Values=$VPC_ID" \
        --query "VpcEndpoints[*].{ID:VpcEndpointId,State:State,Created:CreationTimestamp}" \
        --region "$REGION" \
        --output json 2>&1 || true

      # Check if endpoint already exists for current graph
      EXISTING_STATUS=$(aws neptune-graph get-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --region "$REGION" \
        --query 'status' --output text 2>/dev/null || echo "NOT_FOUND")

      echo "Pre-create endpoint status: $EXISTING_STATUS"

      if [ "$EXISTING_STATUS" = "NOT_FOUND" ] || [ "$EXISTING_STATUS" = "FAILED" ]; then
        echo "Creating Neptune private graph endpoint for graph $GRAPH_ID in VPC $VPC_ID..."
        CREATE_OUTPUT=$(aws neptune-graph create-private-graph-endpoint \
          --graph-identifier "$GRAPH_ID" \
          --vpc-id "$VPC_ID" \
          --subnet-ids $SUBNET_ARGS \
          --vpc-security-group-ids "$SG_ID" \
          --region "$REGION" 2>&1) || { echo "ERROR: create-private-graph-endpoint failed: $CREATE_OUTPUT"; exit 1; }
        echo "Create response: $CREATE_OUTPUT"
      else
        echo "Endpoint already exists with status $EXISTING_STATUS, skipping create."
      fi

      echo "Waiting for Neptune private graph endpoint (max 5 min, polling every 10s)..."
      LAST_SEEN_STATUS=""
      for i in $(seq 1 30); do
        FULL_OUTPUT=$(aws neptune-graph get-private-graph-endpoint \
          --graph-identifier "$GRAPH_ID" \
          --vpc-id "$VPC_ID" \
          --region "$REGION" 2>&1) || true
        STATUS=$(echo "$FULL_OUTPUT" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('status','UNKNOWN'))" 2>/dev/null || echo "NOT_FOUND")

        echo "  Attempt $i/30: status=$STATUS ($(date -u '+%H:%M:%S'))"
        if [ "$STATUS" != "NOT_FOUND" ]; then
          echo "  Full response: $FULL_OUTPUT"
        fi

        if [ "$STATUS" = "AVAILABLE" ]; then
          echo "Neptune private graph endpoint is AVAILABLE."
          exit 0
        fi

        # AVAILABLE → DELETING: endpoint was available but something deleted it
        if [ "$STATUS" = "DELETING" ]; then
          echo "  DIAGNOSTIC: Endpoint transitioned to DELETING — running CloudTrail lookup for who triggered deletion"
          aws cloudtrail lookup-events \
            --lookup-attributes AttributeKey=EventName,AttributeValue=DeletePrivateGraphEndpoint \
            --start-time "$(date -u -d '15 minutes ago' '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -v-15M '+%Y-%m-%dT%H:%M:%SZ')" \
            --region "$REGION" \
            --output json 2>&1 | python3 -c "
import sys, json
data = json.load(sys.stdin)
for e in data.get('Events', []):
    ct = json.loads(e.get('CloudTrailEvent','{}'))
    print(json.dumps({'time': e.get('EventTime',''), 'user': e.get('Username',''), 'sourceIP': ct.get('sourceIPAddress',''), 'userAgent': ct.get('userAgent',''), 'userIdentity': ct.get('userIdentity',{})}, indent=2))
" 2>/dev/null || true
          echo "  WARNING: Endpoint went DELETING — continuing apply without blocking"
          exit 0
        fi

        # CREATING → NOT_FOUND: Neptune rolled it back internally
        if [ "$STATUS" = "NOT_FOUND" ] && [ "$LAST_SEEN_STATUS" = "CREATING" ]; then
          echo "  DIAGNOSTIC: Endpoint transitioned CREATING → NOT_FOUND — running CloudTrail lookup"
          aws cloudtrail lookup-events \
            --lookup-attributes AttributeKey=EventName,AttributeValue=DeletePrivateGraphEndpoint \
            --start-time "$(date -u -d '15 minutes ago' '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -v-15M '+%Y-%m-%dT%H:%M:%SZ')" \
            --region "$REGION" \
            --output json 2>&1 | python3 -c "
import sys, json
data = json.load(sys.stdin)
for e in data.get('Events', []):
    ct = json.loads(e.get('CloudTrailEvent','{}'))
    print(json.dumps({'time': e.get('EventTime',''), 'user': e.get('Username',''), 'sourceIP': ct.get('sourceIPAddress',''), 'userAgent': ct.get('userAgent',''), 'userIdentity': ct.get('userIdentity',{})}, indent=2))
" 2>/dev/null || true
          echo "  WARNING: Endpoint was rolled back — continuing apply without blocking"
          exit 0
        fi

        if [ "$STATUS" != "NOT_FOUND" ]; then
          LAST_SEEN_STATUS="$STATUS"
        fi

        sleep 10
      done

      echo "WARNING: Timeout (5 min) — endpoint last status: $LAST_SEEN_STATUS — continuing apply without blocking"
    EOF
  }

  # Delete via Neptune native API
  provisioner "local-exec" {
    when = destroy
    command = <<-EOF
      set -e

      GRAPH_ID="${self.triggers.graph_id}"
      VPC_ID="${self.triggers.vpc_id}"
      REGION="${self.triggers.aws_region}"

      STATUS=$(aws neptune-graph get-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --region "$REGION" \
        --query 'status' --output text 2>/dev/null || echo "NOT_FOUND")

      if [ "$STATUS" = "NOT_FOUND" ] || [ "$STATUS" = "DELETING" ]; then
        echo "Neptune private graph endpoint not found or already deleting, skipping."
        exit 0
      fi

      echo "Deleting Neptune private graph endpoint for graph $GRAPH_ID in VPC $VPC_ID..."
      aws neptune-graph delete-private-graph-endpoint \
        --graph-identifier "$GRAPH_ID" \
        --vpc-id "$VPC_ID" \
        --region "$REGION"

      for i in $(seq 1 30); do
        STATUS=$(aws neptune-graph get-private-graph-endpoint \
          --graph-identifier "$GRAPH_ID" \
          --vpc-id "$VPC_ID" \
          --region "$REGION" \
          --query 'status' --output text 2>/dev/null || echo "NOT_FOUND")

        echo "  Attempt $i/30: status=$STATUS"

        if [ "$STATUS" = "NOT_FOUND" ]; then
          echo "Neptune private graph endpoint deleted successfully."
          exit 0
        fi

        sleep 30
      done

      echo "Timeout waiting for Neptune private graph endpoint deletion"
      exit 1
    EOF
  }

  depends_on = [
    aws_neptunegraph_graph.enterprise_memory,
    aws_security_group.neptune_vpc_endpoint,
    aws_vpc_security_group_egress_rule.neptune_vpce_https_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_graph_outbound,
    aws_vpc_security_group_egress_rule.neptune_vpce_http_outbound,
    aws_vpc_security_group_ingress_rule.neptune_vpce_https_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_eks,
    aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_vpc,
  ]
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "neptune_private_graph_endpoint_vpc_id" {
  description = "VPC ID for which the Private Graph Endpoint was created"
  value       = var.vpc_id
}


