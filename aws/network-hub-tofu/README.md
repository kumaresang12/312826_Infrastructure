# Network Hub Configuration Module (OpenTofu)

Konfiguriert Transit Gateway Peering und Routen zwischen Hub- und Spoke-Accounts.

## Übersicht

Dieses Modul wird **NACH** dem `network-tofu` Modul ausgeführt und:

1. **Akzeptiert TGW Peering** im Hub-Account
2. **Erstellt Hub-Routen** zu Spoke VPC (TGW + VPC Route Tables)
3. **Erstellt Spoke-Routen** zurück zum Hub (TGW + VPC Route Tables)

## Architektur

```
┌─────────────────────────────────────────────────────────────────┐
│                         HUB ACCOUNT                              │
│                                                                  │
│   ┌──────────────────────────────────────────────────────────┐  │
│   │  Transit Gateway                                         │  │
│   │  ├── Route Table                                         │  │
│   │  │   └── Route: 10.x.0.0/16 → Peering Attachment       │  │
│   │  └── Peering Attachment (ACCEPTED ✓)                    │  │
│   └──────────────────────────────────────────────────────────┘  │
│                           │                                      │
│   ┌──────────────────────────────────────────────────────────┐  │
│   │  VPC Route Tables                                        │  │
│   │  ├── Public RT:  10.x.0.0/16 → TGW                     │  │
│   │  └── Private RT: 10.x.0.0/16 → TGW                     │  │
│   └──────────────────────────────────────────────────────────┘  │
│                                                                  │
└──────────────────────────┬───────────────────────────────────────┘
                           │ Peering
                           │
┌──────────────────────────┴───────────────────────────────────────┐
│                       SPOKE ACCOUNT                              │
│                                                                  │
│   ┌──────────────────────────────────────────────────────────┐  │
│   │  Transit Gateway                                         │  │
│   │  ├── Route Table                                         │  │
│   │  │   └── Route: 10.hub.0.0/16 → Peering Attachment     │  │
│   │  └── Peering Attachment (created by network-tofu)       │  │
│   └──────────────────────────────────────────────────────────┘  │
│                                                                  │
│   ┌──────────────────────────────────────────────────────────┐  │
│   │  VPC Route Tables                                        │  │
│   │  ├── Public RT:  10.hub.0.0/16 → TGW                   │  │
│   │  └── Private RTs: 10.hub.0.0/16 → TGW                  │  │
│   └──────────────────────────────────────────────────────────┘  │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

## Provider-Konfiguration

Dieses Modul benötigt **zwei AWS Provider**:

```hcl
provider "aws" {
  alias  = "hub"
  region = "eu-central-1"
  # Hub Account Credentials
}

provider "aws" {
  alias  = "spoke"
  region = "eu-central-1"
  # Spoke Account Credentials (OIDC)
}

module "hub_routes" {
  source = "./aws/network-hub-tofu"

  providers = {
    aws.hub   = aws.hub
    aws.spoke = aws.spoke
  }

  # ... variables ...
}
```

## Inputs

### Erforderliche Variablen

| Name | Beschreibung | Typ |
|------|-------------|-----|
| `environment` | Environment name (z.B. devops03) | `string` |
| `spoke_vpc_cidr` | CIDR des Spoke VPC | `string` |
| `spoke_transit_gateway_id` | TGW ID im Spoke Account | `string` |
| `spoke_peering_attachment_id` | Peering Attachment ID | `string` |
| `hub_vpc_cidr` | CIDR des Hub VPC | `string` |
| `hub_transit_gateway_id` | TGW ID im Hub Account | `string` |
| `hub_transit_gateway_route_table_id` | Hub TGW Route Table ID | `string` |
| `hub_public_route_table_id` | Hub Public Route Table ID | `string` |
| `hub_private_route_table_id` | Hub Private Route Table ID | `string` |

### Optionale Variablen

| Name | Beschreibung | Default |
|------|-------------|---------|
| `client_id` | Client identifier für SSM | `"riai"` |
| `spoke_public_route_table_id` | Public Route Table im Spoke | `""` |
| `spoke_private_route_table_ids` | Private Route Tables im Spoke | `[]` |
| `create_spoke_routes` | Spoke-Routen erstellen | `true` |
| `tags` | Zusätzliche Tags | `{}` |

## Outputs

| Name | Beschreibung |
|------|-------------|
| `peering_attachment_id` | Akzeptierte Peering Attachment ID |
| `peering_status` | Status des Peerings |
| `hub_tgw_route_created` | Hub TGW Route erstellt |
| `spoke_tgw_route_created` | Spoke TGW Route erstellt |
| `hub_routes_summary` | Zusammenfassung Hub-Routen |
| `spoke_routes_summary` | Zusammenfassung Spoke-Routen |

## Verwendung

Wird automatisch durch den Workflow `ot_network_hub_tofu_deployment.yml` verwendet.

### Manuell testen

```bash
cd aws/network-hub-tofu

# Hub Credentials konfigurieren
export AWS_ACCESS_KEY_ID="hub-key"
export AWS_SECRET_ACCESS_KEY="hub-secret"

# Init mit Backend
tofu init \
  -backend-config="bucket=terraform-state-hub" \
  -backend-config="key=network-hub/devops03.tfstate" \
  -backend-config="region=eu-central-1"

# Plan
tofu plan -var-file="tfvars/devops03.tfvars"

# Apply
tofu apply -var-file="tfvars/devops03.tfvars"
```

## Abhängigkeiten

### Voraussetzungen

1. **network-tofu Modul** muss erfolgreich deployed sein
2. SSM Parameter im Spoke Account müssen existieren:
   - `/env/riai/network/vpc_cidr`
   - `/env/riai/network/transit_gateway_id`
   - `/env/riai/network/peering_attachment_id`
   - etc.

### Workflow-Reihenfolge

```
1. ot_network_aws_deployment.yml (Spoke Account - OpenTofu)
   └── Erstellt VPC, TGW, Peering Request

2. ot_network_hub_tofu_deployment.yml (Hub Account - OpenTofu)
   └── Akzeptiert Peering, erstellt Routen
```

## State Management

- **Backend:** S3 im Hub Account
- **State Key:** `network-hub/{environment}.tfstate`
- **Locking:** DynamoDB

## Troubleshooting

### Peering nicht verfügbar

```bash
# Prüfe Peering Status im Hub Account
aws ec2 describe-transit-gateway-peering-attachments \
  --filters "Name=state,Values=pendingAcceptance,available" \
  --query 'TransitGatewayPeeringAttachments[*].[TransitGatewayAttachmentId,State]'
```

### Routen existieren bereits

OpenTofu aktualisiert bestehende Routen. Bei Konflikten:

```bash
# Import existing routes
tofu import 'aws_route.hub_public_to_spoke' "rtb-xxx_10.x.0.0/16"
```

### Cross-Account Berechtigungen

Hub Account benötigt:
```json
{
  "Effect": "Allow",
  "Action": [
    "ec2:AcceptTransitGatewayPeeringAttachment",
    "ec2:CreateTransitGatewayRoute",
    "ec2:CreateRoute"
  ],
  "Resource": "*"
}
```

## Siehe auch

- [network-tofu Module](../network-tofu/README.md)
- [NETWORK-ARCHITECTURE.md](../../docs/NETWORK-ARCHITECTURE.md)
