# Manuelle Konfigurationsschritte - RIAI Infrastructure

Diese Dokumentation führt Schritt für Schritt durch alle **manuell notwendigen** Konfigurationen für die RIAI Infrastructure mit OpenTofu/Terraform und GitHub Actions.

---

## Inhaltsverzeichnis

1. [Voraussetzungen](#1-voraussetzungen)
2. [AWS Account Setup](#2-aws-account-setup)
3. [GitHub OIDC Provider in AWS](#3-github-oidc-provider-in-aws)
4. [IAM Rollen für OIDC](#4-iam-rollen-für-oidc)
5. [Hub Account Setup (Statische Credentials)](#5-hub-account-setup-statische-credentials)
6. [S3 Backend für Terraform State](#6-s3-backend-für-terraform-state)
7. [GitHub Repository Setup](#7-github-repository-setup)
8. [GitHub Environments](#8-github-environments)
9. [GitHub Secrets](#9-github-secrets)
10. [GitHub Variables - Environment Level](#10-github-variables---environment-level)
11. [GitHub Variables - Hub Account Environment](#11-github-variables---hub-account-environment)
12. [Erste Deployment-Reihenfolge](#12-erste-deployment-reihenfolge)
13. [Troubleshooting](#13-troubleshooting)
14. [Checkliste](#14-checkliste)

---

## 1. Voraussetzungen

### Tools installieren

```powershell
# GitHub CLI
winget install GitHub.cli

# AWS CLI
winget install Amazon.AWSCLI

# OpenTofu
winget install OpenTofu.OpenTofu

# Terraform (optional, falls OpenTofu nicht verfügbar)
winget install Hashicorp.Terraform

# jq (JSON processing)
winget install jqlang.jq
```

### Zugriffe benötigt

- ✅ AWS Console Zugriff für **alle Accounts** (Dev, Staging, Prod, Hub)
- ✅ GitHub Repository Admin-Rechte
- ✅ IAM Berechtigung zum Erstellen von Rollen/Policies
- ✅ Berechtigung zum Erstellen von S3 Buckets

---

## 2. AWS Account Setup

### 2.1 Account-Übersicht

Für das Projekt werden folgende AWS Accounts benötigt:

| Account Name | Account ID | Zweck | OIDC? |
|--------------|-----------|-------|-------|
| `devops03` | 123456789012 | Development/Test | ✅ Ja |
| `devops11` | 123456789013 | Staging | ✅ Ja |
| `prod01` | 123456789014 | Production | ✅ Ja |
| `hub001` | 999888777666 | Hub/Transit Gateway | ❌ Nein (Static Keys) |

**Hinweis:** Account IDs sind Beispiele - durch echte IDs ersetzen!

### 2.2 Account Naming Convention

```
Format: <type><number>

Beispiele:
  devops03   → Dev/Test Environment
  devops11   → Staging Environment  
  prod01     → Production Environment
  hub001     → Hub Account
```

### 2.3 AWS Account Limits prüfen

Für jeden Account prüfen:

```bash
# VPC Limit
aws ec2 describe-account-attributes \
  --attribute-names max-vpcs \
  --region eu-central-1

# EIP Limit
aws ec2 describe-account-attributes \
  --attribute-names max-elastic-ips \
  --region eu-central-1

# Transit Gateway Limit
aws service-quotas get-service-quota \
  --service-code vpc \
  --quota-code L-A4707A72 \
  --region eu-central-1
```

---

## 3. GitHub OIDC Provider in AWS

Für jeden **Spoke Account** (devops03, devops11, prod01) durchführen.

### 3.1 OIDC Provider erstellen

**AWS Console → IAM → Identity Providers → Add Provider**

```yaml
Provider Type: OpenID Connect
Provider URL:  https://token.actions.githubusercontent.com
Audience:      sts.amazonaws.com
```

Oder via AWS CLI:

```bash
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com \
  --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 \
  --region eu-central-1
```

**Ausgabe notieren:**
```
arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com
```

### 3.2 Verifizierung

```bash
# OIDC Providers auflisten
aws iam list-open-id-connect-providers

# Details anzeigen
aws iam get-open-id-connect-provider \
  --open-id-connect-provider-arn arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com
```

---

## 4. IAM Rollen für OIDC

Für jeden **Spoke Account** eine Rolle erstellen.

### 4.1 Trust Policy erstellen

**Datei: `iam-policies/github-oidc-trust-policy.json`**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:Accenture-NEU/312826_Infrastructure:environment:devops03"
        }
      }
    }
  ]
}
```

**WICHTIG:** 
- `123456789012` durch echte Account ID ersetzen
- `devops03` durch Environment-Name ersetzen
- Repository-Name anpassen: `Accenture-NEU/312826_Infrastructure`

### 4.2 IAM Rolle erstellen

```bash
# Rolle erstellen
aws iam create-role \
  --role-name GitHubActions-devops03 \
  --assume-role-policy-document file://iam-policies/github-oidc-trust-policy.json \
  --description "GitHub Actions OIDC Role for devops03"
```

### 4.3 Permissions Policy anfügen

**Option A: AdministratorAccess (für Test/Dev)**

```bash
aws iam attach-role-policy \
  --role-name GitHubActions-devops03 \
  --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
```

**Option B: Custom Policy (Produktion - empfohlen)**

Siehe Datei `iam-policies/github-actions-deploy.json` im Repository.

```bash
# Custom Policy erstellen
aws iam create-policy \
  --policy-name GitHubActionsDeployPolicy \
  --policy-document file://iam-policies/github-actions-deploy.json

# An Rolle anfügen
aws iam attach-role-policy \
  --role-name GitHubActions-devops03 \
  --policy-arn arn:aws:iam::123456789012:policy/GitHubActionsDeployPolicy
```

### 4.4 Rolle ARN notieren

```bash
aws iam get-role --role-name GitHubActions-devops03 \
  --query 'Role.Arn' --output text
```

**Ausgabe:**
```
arn:aws:iam::123456789012:role/GitHubActions-devops03
```

### 4.5 Für alle Environments wiederholen

Wiederhole Schritte 4.1-4.4 für:
- ✅ devops03
- ✅ devops11  
- ✅ prod01

---

## 5. Hub Account Setup (Statische Credentials)

Der Hub Account verwendet **KEINE OIDC** sondern statische IAM User Credentials.

### 5.1 IAM User erstellen

**AWS Console → IAM → Users → Add Users**

```yaml
User Name: github-actions-hub
Access Type: Programmatic access
```

**Oder via CLI:**

```bash
# User erstellen
aws iam create-user --user-name github-actions-hub

# Access Key erstellen
aws iam create-access-key --user-name github-actions-hub
```

**⚠️ WICHTIG:** Access Key **sofort** sichern - wird nur einmal angezeigt!

```json
{
  "AccessKeyId": "AKIA...",
  "SecretAccessKey": "..."
}
```

### 5.2 Permissions anfügen

```bash
# Policy für Hub Operations
aws iam attach-user-policy \
  --user-name github-actions-hub \
  --policy-arn arn:aws:iam::aws:policy/AmazonVPCFullAccess

aws iam attach-user-policy \
  --user-name github-actions-hub \
  --policy-arn arn:aws:iam::aws:policy/AmazonEC2FullAccess
```

**Custom Policy (empfohlen):**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:AcceptTransitGatewayPeeringAttachment",
        "ec2:DescribeTransitGatewayPeeringAttachments",
        "ec2:CreateTransitGatewayRoute",
        "ec2:SearchTransitGatewayRoutes",
        "ec2:CreateRoute",
        "ec2:DescribeRouteTables",
        "ec2:DescribeTransitGateways"
      ],
      "Resource": "*"
    }
  ]
}
```

---

## 6. S3 Backend für Terraform State

### 6.1 S3 Bucket erstellen

**Für jeden Account** einen State-Bucket erstellen.

```bash
# Spoke Account (devops03)
aws s3 mb s3://terraform-state-devops03-riai \
  --region eu-central-1

# Versioning aktivieren
aws s3api put-bucket-versioning \
  --bucket terraform-state-devops03-riai \
  --versioning-configuration Status=Enabled

# Encryption aktivieren
aws s3api put-bucket-encryption \
  --bucket terraform-state-devops03-riai \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {
        "SSEAlgorithm": "AES256"
      }
    }]
  }'

# Public Access blockieren
aws s3api put-public-access-block \
  --bucket terraform-state-devops03-riai \
  --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
```

### 6.2 DynamoDB Table für State Locking

```bash
aws dynamodb create-table \
  --table-name terraform-state-lock \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region eu-central-1
```

### 6.3 Für alle Accounts wiederholen

| Account | Bucket Name | DynamoDB Table |
|---------|-------------|----------------|
| devops03 | `terraform-state-devops03-riai` | `terraform-state-lock` |
| devops11 | `terraform-state-devops11-riai` | `terraform-state-lock` |
| prod01 | `terraform-state-prod01-riai` | `terraform-state-lock` |
| hub001 | `terraform-state-hub001-riai` | `terraform-state-lock` |

---

## 7. GitHub Repository Setup

### 7.1 Repository Settings

**Settings → Actions → General**

```yaml
Actions permissions: Allow all actions and reusable workflows
Workflow permissions: Read and write permissions
  ✅ Allow GitHub Actions to create and approve pull requests
```

### 7.2 Repository Secrets (Repository-Level)

**Settings → Secrets and variables → Actions → Secrets**

Nur für Hub Account Credentials (werden von allen Environments verwendet):

```bash
# Via GitHub CLI
gh secret set AWS_HUB_ACCESS_KEY_ID --body "AKIA..."
gh secret set AWS_HUB_SECRET_ACCESS_KEY --body "..."
```

Oder manuell in der UI:

| Secret Name | Value | Beschreibung |
|-------------|-------|--------------|
| `AWS_HUB_ACCESS_KEY_ID` | `AKIA...` | Hub Account Access Key |
| `AWS_HUB_SECRET_ACCESS_KEY` | `wJalr...` | Hub Account Secret Key |

---

## 8. GitHub Environments

### 8.1 Environments erstellen

**Settings → Environments → New environment**

Folgende Environments erstellen:

1. **devops03** (Development)
2. **devops11** (Staging) 
3. **prod01** (Production)
4. **account_hub001** (Hub Account Konfiguration)

### 8.2 Environment Protection Rules

**Für Production (prod01):**

```yaml
✅ Required reviewers: 
   - DevOps Team
   - Tech Lead

✅ Wait timer: 5 minutes

⬜ Prevent self-review (optional)
```

**Für Dev/Staging:**
Protection Rules optional.

---

## 9. GitHub Secrets

Keine weiteren Secrets auf Environment-Level nötig (OIDC verwendet keine Secrets).

Falls doch statische Keys für Spoke Accounts:

```bash
# Beispiel für Environment-spezifisches Secret
gh secret set AWS_ACCESS_KEY_ID \
  --env devops03 \
  --body "AKIA..."
```

---

## 10. GitHub Variables - Environment Level

### 10.1 Spoke Environments (devops03, devops11, prod01)

Für **jedes Spoke Environment** setzen:

```bash
# Account Informationen
gh variable set AWS_ACCOUNT_NAME --env devops03 --body "devops03"
gh variable set AWS_REGION --env devops03 --body "eu-central-1"
gh variable set CLIENT_ID --env devops03 --body "riai"

# AWS Account IDs
gh variable set AWS_DEVOPS03_ACCOUNT_ID --env devops03 --body "123456789012"

# Hub Konfiguration
gh variable set HUB_ACCOUNT_NAME --env devops03 --body "hub001"

# VPC Konfiguration
gh variable set VPC_CIDR --env devops03 --body "10.3.0.0/16"

# Terraform Backend
gh variable set TERRAFORM_STATE_BUCKET --env devops03 --body "terraform-state-devops03-riai"
gh variable set TERRAFORM_STATE_LOCK_TABLE --env devops03 --body "terraform-state-lock"

# Hub Konfiguration (für OpenTofu Hub Workflow)
gh variable set HUB_VPC_CIDR --env devops03 --body "10.0.0.0/16"
gh variable set HUB_TRANSIT_GATEWAY_ID --env devops03 --body "tgw-0123456789abcdef0"
gh variable set HUB_TRANSIT_GW_ROUTE_TABLE_ID --env devops03 --body "tgw-rtb-0123456789abcdef0"
gh variable set HUB_PUBLIC_ROUTE_TABLE_ID --env devops03 --body "rtb-0123456789abcdef0"
gh variable set HUB_PRIVATE_ROUTE_TABLE_ID --env devops03 --body "rtb-0123456789abcdef1"
```

### 10.2 VPC CIDR Blöcke

**WICHTIG:** Keine Überlappungen!

| Environment | VPC CIDR | Verfügbare IPs |
|-------------|----------|----------------|
| devops03 | `10.3.0.0/16` | 65,536 |
| devops11 | `10.11.0.0/16` | 65,536 |
| prod01 | `10.1.0.0/16` | 65,536 |
| hub001 | `10.0.0.0/16` | 65,536 |

### 10.3 Komplette Variable-Liste pro Spoke Environment

```yaml
# Pflicht-Variablen:
AWS_ACCOUNT_NAME                  # z.B. "devops03"
AWS_REGION                        # z.B. "eu-central-1"
CLIENT_ID                         # z.B. "riai"
AWS_<ACCOUNT>_ACCOUNT_ID          # z.B. AWS_DEVOPS03_ACCOUNT_ID="123456789012"
HUB_ACCOUNT_NAME                  # z.B. "hub001"
VPC_CIDR                          # z.B. "10.3.0.0/16"
TERRAFORM_STATE_BUCKET            # z.B. "terraform-state-devops03-riai"
TERRAFORM_STATE_LOCK_TABLE        # z.B. "terraform-state-lock"

# Für OpenTofu Hub Workflow:
HUB_VPC_CIDR                      # Hub VPC CIDR
HUB_TRANSIT_GATEWAY_ID            # Hub TGW ID
HUB_TRANSIT_GW_ROUTE_TABLE_ID     # Hub TGW Route Table ID
HUB_PUBLIC_ROUTE_TABLE_ID         # Hub Public Route Table ID
HUB_PRIVATE_ROUTE_TABLE_ID        # Hub Private Route Table ID
```

---

## 11. GitHub Variables - Hub Account Environment

### 11.1 Hub Environment (account_hub001)

```bash
# Hub Account Informationen
gh variable set ACCOUNT_ID --env account_hub001 --body "999888777666"
gh variable set REGION --env account_hub001 --body "eu-central-1"

# Hub VPC Konfiguration
gh variable set VPC_ID --env account_hub001 --body "vpc-hub0123456789abc"
gh variable set VPC_BLOCK --env account_hub001 --body "10.0.0.0/16"

# Hub Transit Gateway
gh variable set TRANSIT_GW_ID --env account_hub001 --body "tgw-hub0123456789abc"
gh variable set TRANSIT_GW_ROUTE_TABLE_ID --env account_hub001 --body "tgw-rtb-hub123456789"

# Hub Route Tables
gh variable set PUBLIC_ROUTE_TABLE_ID --env account_hub001 --body "rtb-hub111111111111"
gh variable set PRIVATE_ROUTE_TABLE_ID --env account_hub001 --body "rtb-hub222222222222"
```

### 11.2 Hub VPC & TGW IDs ermitteln

**Diese IDs aus dem existierenden Hub Account auslesen:**

```bash
# Hub Account Credentials setzen
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."
export AWS_REGION="eu-central-1"

# VPC ID
aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=Hub-VPC" \
  --query 'Vpcs[0].VpcId' --output text

# Transit Gateway ID
aws ec2 describe-transit-gateways \
  --filters "Name=tag:Name,Values=Hub-TGW" \
  --query 'TransitGateways[0].TransitGatewayId' --output text

# Transit Gateway Route Table ID
aws ec2 describe-transit-gateway-route-tables \
  --filters "Name=transit-gateway-id,Values=tgw-xxx" \
  --query 'TransitGatewayRouteTables[0].TransitGatewayRouteTableId' --output text

# Public Route Table ID
aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=vpc-xxx" "Name=tag:Name,Values=*Public*" \
  --query 'RouteTables[0].RouteTableId' --output text

# Private Route Table ID
aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=vpc-xxx" "Name=tag:Name,Values=*Private*" \
  --query 'RouteTables[0].RouteTableId' --output text
```

---

## 12. Erste Deployment-Reihenfolge

### 12.1 Audit Modul (ZUERST!)

```bash
# 1. Audit in allen Accounts deployen
gh workflow run ot_audit_aws_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

**Grund:** Audit-Logging muss VOR allen anderen Aktionen aktiv sein.

### 12.2 Network Modul (Spoke Account)

```bash
# 2. Network Infrastructure deployen
gh workflow run ot_network_aws_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

**WICHTIG:** Warten bis komplett abgeschlossen!

### 12.3 Hub Configuration

**Option A: AWS CLI (empfohlen)**

```bash
# 3. Hub Routen konfigurieren
gh workflow run ot_network_hub_configuration.yml \
  -f environment=devops03 \
  -f skip_if_configured=true
```

**Option B: OpenTofu**

```bash
# 3. Hub Routen konfigurieren (OpenTofu)
gh workflow run ot_network_hub_tofu_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

### 12.4 Foundation Modul (EKS Cluster)

```bash
# 4. EKS Cluster deployen
gh workflow run ot_foundation_aws_deployment.yml \
  -f environment=devops03 \
  -f action=apply \
  -f auto_approve=true
```

**Dauer:** ~20-30 Minuten

### 12.5 Weitere Module

Nach Foundation in beliebiger Reihenfolge:

```bash
# Aurora (PostgreSQL)
gh workflow run ot_aurora_aws_deployment.yml -f environment=devops03 -f action=apply

# Redis
gh workflow run ot_redis_aws_deployment.yml -f environment=devops03 -f action=apply

# Kafka
gh workflow run ot_kafka_aws_deployment.yml -f environment=devops03 -f action=apply

# Temporal
gh workflow run ot_temporal_aws_deployment.yml -f environment=devops03 -f action=apply

# ... etc
```

---

## 13. Troubleshooting

### 13.1 OIDC Fehler: "No OpenID Connect provider found"

**Problem:**
```
Error: error creating sts session: operation error STS: AssumeRoleWithWebIdentity
```

**Lösung:**
```bash
# Provider prüfen
aws iam list-open-id-connect-providers

# Falls nicht vorhanden - neu erstellen (Schritt 3)
```

### 13.2 "AssumeRole failed: Access Denied"

**Problem:** Trust Policy stimmt nicht.

**Lösung:**
```bash
# Trust Policy prüfen
aws iam get-role --role-name GitHubActions-devops03 \
  --query 'Role.AssumeRolePolicyDocument'

# Wichtig:
# - Repository-Name korrekt?
# - Environment-Name korrekt?
# - OIDC Provider ARN korrekt?
```

### 13.3 "Backend initialization required"

**Problem:** S3 Backend nicht konfiguriert.

**Lösung:**
```bash
# Bucket prüfen
aws s3 ls s3://terraform-state-devops03-riai

# Falls nicht vorhanden - erstellen (Schritt 6.1)
```

### 13.4 Hub Peering nicht gefunden

**Problem:** Peering Request wurde nicht erstellt.

**Lösung:**
```bash
# SSM Parameter prüfen
aws ssm get-parameter \
  --name /devops03/riai/network/peering_attachment_id

# Network Workflow zuerst ausführen!
```

### 13.5 Variable nicht gefunden

**Problem:**
```
Error: Environment variable not found: AWS_DEVOPS03_ACCOUNT_ID
```

**Lösung:**
```bash
# Variables prüfen
gh variable list --env devops03

# Variable setzen
gh variable set AWS_DEVOPS03_ACCOUNT_ID --env devops03 --body "123456789012"
```

---

## 14. Checkliste

### ✅ AWS Setup

- [ ] AWS Accounts vorhanden (Dev, Staging, Prod, Hub)
- [ ] Account IDs notiert
- [ ] Zugriff auf alle Accounts verifiziert
- [ ] Account Limits geprüft

### ✅ OIDC Setup (pro Spoke Account)

- [ ] OIDC Provider in AWS erstellt
- [ ] IAM Role für GitHub Actions erstellt
- [ ] Trust Policy konfiguriert
- [ ] Permissions Policy angehängt
- [ ] Role ARN notiert

### ✅ Hub Account Setup

- [ ] IAM User `github-actions-hub` erstellt
- [ ] Access Keys generiert und gesichert
- [ ] Permissions konfiguriert

### ✅ S3 Backend (pro Account)

- [ ] S3 Bucket erstellt
- [ ] Versioning aktiviert
- [ ] Encryption aktiviert
- [ ] Public Access blockiert
- [ ] DynamoDB Lock Table erstellt

### ✅ GitHub Repository

- [ ] Actions aktiviert
- [ ] Workflow Permissions: Read/Write
- [ ] Repository Secrets gesetzt (Hub)

### ✅ GitHub Environments

- [ ] Environment `devops03` erstellt
- [ ] Environment `devops11` erstellt
- [ ] Environment `prod01` erstellt
- [ ] Environment `account_hub001` erstellt
- [ ] Protection Rules konfiguriert (prod)

### ✅ GitHub Variables - Spoke

Für jedes Spoke Environment (devops03, devops11, prod01):

- [ ] `AWS_ACCOUNT_NAME`
- [ ] `AWS_REGION`
- [ ] `CLIENT_ID`
- [ ] `AWS_<ACCOUNT>_ACCOUNT_ID`
- [ ] `HUB_ACCOUNT_NAME`
- [ ] `VPC_CIDR`
- [ ] `TERRAFORM_STATE_BUCKET`
- [ ] `TERRAFORM_STATE_LOCK_TABLE`
- [ ] `HUB_VPC_CIDR`
- [ ] `HUB_TRANSIT_GATEWAY_ID`
- [ ] `HUB_TRANSIT_GW_ROUTE_TABLE_ID`
- [ ] `HUB_PUBLIC_ROUTE_TABLE_ID`
- [ ] `HUB_PRIVATE_ROUTE_TABLE_ID`

### ✅ GitHub Variables - Hub

Environment `account_hub001`:

- [ ] `ACCOUNT_ID`
- [ ] `REGION`
- [ ] `VPC_ID`
- [ ] `VPC_BLOCK`
- [ ] `TRANSIT_GW_ID`
- [ ] `TRANSIT_GW_ROUTE_TABLE_ID`
- [ ] `PUBLIC_ROUTE_TABLE_ID`
- [ ] `PRIVATE_ROUTE_TABLE_ID`

### ✅ Erste Deployments

- [ ] Audit Modul deployed
- [ ] Network Modul deployed
- [ ] Hub Configuration deployed
- [ ] Foundation (EKS) deployed

---

## Anhang: Schnell-Setup-Skripte

### A1: OIDC Provider erstellen (alle Accounts)

```bash
#!/bin/bash
# setup-oidc-providers.sh

ACCOUNTS=("123456789012" "123456789013" "123456789014")
REGION="eu-central-1"

for ACCOUNT_ID in "${ACCOUNTS[@]}"; do
  echo "Creating OIDC Provider in Account: $ACCOUNT_ID"
  
  aws iam create-open-id-connect-provider \
    --url https://token.actions.githubusercontent.com \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 \
    --profile account-$ACCOUNT_ID
    
  echo "✅ Done: $ACCOUNT_ID"
done
```

### A2: S3 Buckets erstellen

```bash
#!/bin/bash
# setup-s3-backends.sh

ENVIRONMENTS=("devops03" "devops11" "prod01" "hub001")
REGION="eu-central-1"

for ENV in "${ENVIRONMENTS[@]}"; do
  BUCKET="terraform-state-${ENV}-riai"
  
  echo "Creating S3 Bucket: $BUCKET"
  
  aws s3 mb s3://$BUCKET --region $REGION
  
  aws s3api put-bucket-versioning \
    --bucket $BUCKET \
    --versioning-configuration Status=Enabled
  
  aws s3api put-bucket-encryption \
    --bucket $BUCKET \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "AES256"
        }
      }]
    }'
  
  aws s3api put-public-access-block \
    --bucket $BUCKET \
    --public-access-block-configuration \
      "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
  
  echo "✅ Done: $BUCKET"
done
```

### A3: GitHub Variables setzen

```bash
#!/bin/bash
# setup-github-vars.sh

ENV="devops03"
ACCOUNT_ID="123456789012"
VPC_CIDR="10.3.0.0/16"

gh variable set AWS_ACCOUNT_NAME --env $ENV --body "$ENV"
gh variable set AWS_REGION --env $ENV --body "eu-central-1"
gh variable set CLIENT_ID --env $ENV --body "riai"
gh variable set AWS_${ENV^^}_ACCOUNT_ID --env $ENV --body "$ACCOUNT_ID"
gh variable set HUB_ACCOUNT_NAME --env $ENV --body "hub001"
gh variable set VPC_CIDR --env $ENV --body "$VPC_CIDR"
gh variable set TERRAFORM_STATE_BUCKET --env $ENV --body "terraform-state-$ENV-riai"
gh variable set TERRAFORM_STATE_LOCK_TABLE --env $ENV --body "terraform-state-lock"

echo "✅ Variables set for $ENV"
```

---

## Support

Bei Problemen:

1. **Checkliste durchgehen** (Abschnitt 14)
2. **Troubleshooting** konsultieren (Abschnitt 13)
3. **Workflow Logs** prüfen in GitHub Actions
4. **AWS CloudTrail** für API-Fehler checken

---

*Letzte Aktualisierung: März 2026*  
*Version: 1.0*
