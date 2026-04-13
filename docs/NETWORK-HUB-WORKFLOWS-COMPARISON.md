# Network Hub Configuration: AWS CLI vs. OpenTofu

Vergleich der beiden Ansätze für Hub-Netzwerk-Konfiguration.

---

## Übersicht

Es gibt zwei Workflows für die Hub-Netzwerk-Konfiguration:

| Workflow | Technologie | Komplexität | Empfehlung |
|----------|-------------|-------------|------------|
| `ot_network_hub_configuration.yml` | **AWS CLI** | ⭐ Niedrig | ✅ **Empfohlen** für einfache Operationen |
| `ot_network_hub_tofu_deployment.yml` | **OpenTofu** | ⭐⭐⭐ Hoch | Für State-Management & Konsistenz |

---

## Detaillierter Vergleich

### 1. AWS CLI Workflow (Original)

**Datei:** `.github/workflows/ot_network_hub_configuration.yml`

#### ✅ Vorteile

```
✓ Einfache Bash-Scripts
✓ Schnelle Ausführung (~2-3 Minuten)
✓ Kein State Management nötig
✓ Flexibles Retry-Handling beim Peering-Wait
✓ Built-in Idempotenz-Checks
✓ Einfache Cross-Account Credentials
✓ Leicht zu debuggen
```

#### ❌ Nachteile

```
✗ Keine automatische Drift Detection
✗ Kein deklaratives State Management
✗ Routen müssen manuell getrackt werden
✗ Schwieriger zu testen (kein Plan)
```

#### Ablauf

```yaml
Job 1: Load Target Config from SSM
  └── OIDC → Spoke Account
  └── Liest SSM Parameter

Job 2: Load Hub Config
  └── Liest Environment Variables

Job 3: Accept Peering (Hub)
  └── Static Keys → Hub Account
  └── aws ec2 accept-transit-gateway-peering-attachment

Job 4: Configure Hub Routes (Hub)
  └── aws ec2 create-transit-gateway-route
  └── aws ec2 create-route (Public + Private RT)

Job 5: Configure Local Routes (Spoke)
  └── OIDC → Spoke Account
  └── aws ec2 create-route
```

**Ausführung:**
```bash
# Manual Trigger
gh workflow run ot_network_hub_configuration.yml \
  -f environment=devops03 \
  -f skip_if_configured=true
```

---

### 2. OpenTofu Workflow (Neu)

**Datei:** `.github/workflows/ot_network_hub_tofu_deployment.yml`  
**Modul:** `aws/network-hub-tofu/`

#### ✅ Vorteile

```
✓ Deklaratives State Management
✓ Automatische Drift Detection
✓ Plan vor Apply (Sicherheit)
✓ Konsistent mit network-tofu Modul
✓ Versioniertes State (S3)
✓ Einfaches Rollback via State
✓ Testbar (tofu plan)
```

#### ❌ Nachteile

```
✗ Komplexere Setup (2 Provider)
✗ Längere Ausführung (~5-7 Minuten)
✗ State Management overhead
✗ Cross-Account Provider-Konfiguration kompliziert
✗ Hub Credentials müssen im Backend konfiguriert werden
✗ Weniger flexible bei Timing-Problemen
```

#### Ablauf

```yaml
Job 1: Validate
  └── OIDC → Spoke Account
  └── SSM Parameter prüfen

Job 2: OpenTofu
  ├── Spoke Credentials (OIDC)
  ├── Hub Credentials (Static)
  ├── Provider Config generieren
  ├── tofu init (S3 Backend im Hub Account)
  ├── tofu plan
  └── tofu apply
      ├── Accept Peering (Hub)
      ├── Hub TGW Route
      ├── Hub VPC Routes
      ├── Spoke TGW Route
      └── Spoke VPC Routes
```

**Ausführung:**
```bash
# Plan
gh workflow run ot_network_hub_tofu_deployment.yml \
  -f environment=devops03 \
  -f action=plan

# Apply (auto-approve)
gh workflow run ot_network_hub_tofu_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

---

## Welchen Workflow verwenden?

### ✅ Verwende **AWS CLI** wenn:

- Du **schnelle** Deployments brauchst
- **Einfachheit** wichtiger ist als State Management
- Du die Routen **einmalig** konfigurierst und selten änderst
- **Kein Team** arbeitet parallel an Hub-Konfiguration
- Du **keine Drift Detection** brauchst

### ✅ Verwende **OpenTofu** wenn:

- Du **State Management** für alle Infrastruktur willst
- Du **Plan vor Apply** für Sicherheit brauchst
- **Mehrere Teams** an Hub-Konfiguration arbeiten
- Du **Drift Detection** brauchst
- Du **Rollback-Fähigkeit** via State willst
- **Konsistenz** mit anderen Modulen wichtig ist

---

## Konfiguration

### Hub Environment Variables

Beide Workflows benötigen Hub-Konfiguration. Diese wird unterschiedlich geladen:

#### AWS CLI Workflow

Liest aus Environment `account_<hub_account_name>`:

```yaml
vars.ACCOUNT_ID                    # Hub AWS Account ID
vars.REGION                        # Hub Region
vars.VPC_ID                        # Hub VPC ID
vars.VPC_BLOCK                     # Hub VPC CIDR
vars.TRANSIT_GW_ID                 # Hub TGW ID
vars.TRANSIT_GW_ROUTE_TABLE_ID     # Hub TGW Route Table ID
vars.PUBLIC_ROUTE_TABLE_ID         # Hub Public RT
vars.PRIVATE_ROUTE_TABLE_ID        # Hub Private RT
```

#### OpenTofu Workflow

Liest aus Environment `<spoke_environment>`:

```yaml
vars.HUB_VPC_CIDR                     # Hub VPC CIDR (z.B. 10.0.0.0/16)
vars.HUB_TRANSIT_GATEWAY_ID           # Hub TGW ID
vars.HUB_TRANSIT_GW_ROUTE_TABLE_ID    # Hub TGW RT ID
vars.HUB_PUBLIC_ROUTE_TABLE_ID        # Hub Public RT ID
vars.HUB_PRIVATE_ROUTE_TABLE_ID       # Hub Private RT ID
```

**WICHTIG:** OpenTofu-Workflow benötigt Hub-Variablen im **Spoke Environment**, da GitHub Actions keinen Cross-Environment-Zugriff erlaubt.

---

## Secrets

Beide Workflows benötigen:

```yaml
secrets.AWS_HUB_ACCESS_KEY_ID         # Static IAM User für Hub Account
secrets.AWS_HUB_SECRET_ACCESS_KEY     # Static IAM User Secret
```

Diese müssen im Repository oder Environment konfiguriert sein.

---

## State Backend (nur OpenTofu)

OpenTofu speichert State im Hub Account:

```hcl
Backend: S3
  Bucket: <TERRAFORM_STATE_BUCKET>
  Key:    network-hub/<environment>.tfstate
  Region: <AWS_REGION>
  Lock:   <TERRAFORM_STATE_LOCK_TABLE>
```

Diese Variablen müssen im Spoke Environment konfiguriert sein:
```yaml
vars.TERRAFORM_STATE_BUCKET           # S3 Bucket für State
vars.TERRAFORM_STATE_LOCK_TABLE       # DynamoDB Table für Locking
```

---

## Migration: AWS CLI → OpenTofu

Falls du von AWS CLI auf OpenTofu migrieren willst:

### Schritt 1: State Import

```bash
cd aws/network-hub-tofu

# Init
tofu init -backend-config=...

# Import existierender Ressourcen
tofu import 'aws_ec2_transit_gateway_peering_attachment_accepter.hub' tgw-attach-xxx
tofu import 'aws_ec2_transit_gateway_route.hub_to_spoke' <tgw-rtb-id>_<cidr>
tofu import 'aws_route.hub_public_to_spoke' <rtb-id>_<cidr>
# ... etc
```

### Schritt 2: Plan prüfen

```bash
tofu plan
# Sollte "No changes" zeigen
```

### Schritt 3: Workflow verwenden

```bash
gh workflow run ot_network_hub_tofu_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

---

## Empfehlung 💡

**Für die meisten Fälle: Bleib bei AWS CLI**

Der AWS CLI Workflow ist:
- ✅ Einfacher
- ✅ Schneller
- ✅ Ausreichend für diese Use Case
- ✅ Bereits getestet

**Wechsel zu OpenTofu nur wenn:**
- Du explizit State Management brauchst
- Du mit anderen OpenTofu-Modulen konsistent sein willst
- Du Plan-before-Apply für Compliance brauchst

---

## Troubleshooting

### Problem: Hub Environment Variables nicht gefunden

**AWS CLI:**
```bash
# Prüfe Environment: account_<hub_name>
gh variable list --env account_hub001
```

**OpenTofu:**
```bash
# Prüfe Spoke Environment
gh variable list --env devops03
# HUB_* Variablen müssen hier sein!
```

### Problem: Peering nicht gefunden

Beide Workflows warten auf Peering. Stelle sicher:
```bash
# 1. network-tofu wurde erfolgreich deployed
# 2. SSM Parameter existieren
aws ssm get-parameter --name /devops03/riai/network/peering_attachment_id
```

### Problem: Credentials Invalid

```bash
# Teste Hub Credentials
export AWS_ACCESS_KEY_ID=<hub-key>
export AWS_SECRET_ACCESS_KEY=<hub-secret>
aws sts get-caller-identity
```

---

## Siehe auch

- [network-tofu Module](../aws/network-tofu/README.md)
- [network-hub-tofu Module](../aws/network-hub-tofu/README.md)
- [NETWORK-ARCHITECTURE.md](NETWORK-ARCHITECTURE.md)
