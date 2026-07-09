# Neptune Analytics Private Graph Endpoint - Migration Guide

## Problem

Nach dem Upgrade von AWS Provider 5.x auf 6.26+ für native `aws_neptunegraph_graph` Unterstützung fehlt der **Graph Private Endpoint** in der AWS Console.

### Symptome
- In AWS Console: Neptune Analytics > Graphs > [Graph] > Connectivity & security zeigt **"No private endpoints"**
- Der Graph selbst funktioniert
- Ein **VPC Endpoint** für den Neptune Analytics Service existiert (`com.amazonaws.region.neptune-graph`)
- Aber: Kein **graph-spezifischer Private Graph Endpoint**

### Ursache

Der AWS Terraform Provider (Stand 6.26.0) unterstützt:
- ✅ `aws_neptunegraph_graph` - Neptune Analytics Graph
- ✅ `aws_vpc_endpoint` - Service-level VPC Endpoints
- ❌ `aws_neptunegraph_private_graph_endpoint` - Graph-spezifische Private Endpoints (noch nicht verfügbar)

### Vergleich der Endpoint-Typen

| Typ | Ressource | Zweck | Sichtbar in Console |
|-----|-----------|-------|---------------------|
| **VPC Endpoint** | `aws_vpc_endpoint` | Service-level Zugang zu Neptune Analytics | VPC > Endpoints |
| **Private Graph Endpoint** | CloudFormation `AWS::NeptuneGraph::PrivateGraphEndpoint` | Graph-spezifischer privater Endpoint | Neptune Analytics > Graph > Connectivity |

## Lösung

### Option 1: CloudFormation-basierter Private Graph Endpoint (empfohlen)

Die Datei `neptune-analytics-private-graph-endpoint-cf.tf` erstellt einen Private Graph Endpoint über CloudFormation.

**Vorteile:**
- ✅ Konsistent mit bestehenden Umgebungen (z.B. sbeng20)
- ✅ Erscheint in der AWS Console unter "Graph private endpoints"
- ✅ Vollständige Integration mit native Terraform Graph

**Implementierung:**
```hcl
# In neptune-analytics-private-graph-endpoint-cf.tf
resource "aws_cloudformation_stack" "neptune_private_graph_endpoint" {
  name = "${var.environment_name}-riai-enterprise-memory-neptune-pge"
  
  template_body = jsonencode({
    Resources = {
      PrivateGraphEndpoint = {
        Type = "AWS::NeptuneGraph::PrivateGraphEndpoint"
        Properties = {
          GraphIdentifier  = aws_neptunegraph_graph.enterprise_memory.id
          VpcId            = var.vpc_id
          SubnetIds        = slice(var.private_subnet_ids, 0, 2)
          SecurityGroupIds = [aws_security_group.neptune_vpc_endpoint.id]
        }
      }
    }
  })
}
```

**Deployment:**
```bash
# Terraform/OpenTofu plan und apply wie gewohnt
tofu plan -var-file="terraform.tfvars"
tofu apply -var-file="terraform.tfvars"
```

### Option 2: Vollständig CloudFormation-basiert

Verwenden Sie die backup Datei `neptune-analytics-cloudformation.tf.txt`:

**Schritte:**
1. Umbenennen: `neptune-analytics-cloudformation.tf.txt` → `neptune-analytics-cloudformation.tf`
2. Deaktivieren: `neptune-analytics.tf` → `neptune-analytics.tf.disabled`
3. Deaktivieren: `neptune-analytics-private-endpoint.tf` → `neptune-analytics-private-endpoint.tf.disabled`
4. Deaktivieren: `neptune-analytics-private-graph-endpoint-cf.tf` → `neptune-analytics-private-graph-endpoint-cf.tf.disabled`
5. Provider Version zurücksetzen (optional): `~> 5.0` in `versions.tf`

**Nachteile:**
- ❌ Kein native Terraform Support
- ❌ CloudFormation Stack Management erforderlich

### Option 3: Warten auf AWS Provider Update

Die AWS Terraform Provider Community arbeitet an der Unterstützung für `aws_neptunegraph_private_graph_endpoint`.

Bis dahin: Option 1 verwenden.

## Deployment-Anleitung für devops14

### Schritt 1: Aktuellen Stand prüfen
```powershell
# AWS Console überprüfen
aws neptune-graph list-private-graph-endpoints `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1
```

### Schritt 2: Neue Datei deployen
```powershell
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs

# Plan erstellen
tofu plan -out=neptune-pge.tfplan

# Bei Erfolg: Apply
tofu apply neptune-pge.tfplan
```

### Schritt 3: Validierung
```powershell
# CloudFormation Stack prüfen
aws cloudformation describe-stacks `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1

# Private Graph Endpoints auflisten
aws neptune-graph list-private-graph-endpoints `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1
```

## Wichtige Hinweise

### Security Groups
Der Private Graph Endpoint verwendet die Security Group `aws_security_group.neptune_vpc_endpoint`, die bereits:
- ✅ HTTPS (443) von EKS erlaubt
- ✅ Neptune Analytics Port (8182) von EKS erlaubt

### Subnets
Es werden die ersten 2 private Subnets verwendet:
```hcl
SubnetIds = slice(var.private_subnet_ids, 0, min(2, length(var.private_subnet_ids)))
```

Für HA sollten mindestens 2 Subnets in verschiedenen AZs bereitgestellt werden.

### Kosten
Private Graph Endpoints verursachen VPC Endpoint Kosten (~$0.01/Stunde + Datenübertragung).

## Fehlerbehebung

### Graph existiert nicht (Status Code 404)

**Fehler:**
```
Private Graph Endpoint to Graph: g-xxxxx from VPC: vpc-xxxxx does not exist
Status Code: 404, HandlerErrorCode: NotFound
```

**Ursache:** Der Neptune Analytics Graph existiert nicht oder wurde gelöscht.

**Lösung:**
```powershell
# 1. Überprüfen, ob der Graph existiert
aws neptune-graph list-graphs --region us-east-1

# 2. Graph-Details abrufen
aws neptune-graph get-graph `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1

# 3. Wenn der Graph nicht existiert: Terraform State überprüfen
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu state list | grep neptune

# 4. Wenn Graph im State existiert aber nicht in AWS:
# State bereinigen (VORSICHT: Nur wenn Graph wirklich nicht existiert!)
tofu state rm 'module.enterprise_memory[0].aws_neptunegraph_graph.enterprise_memory'

# 5. Erneut apply ausführen - erstellt den Graph neu
tofu apply -var-file="terraform.tfvars"
```

**Präventivmaßnahme:** Die neue Konfiguration enthält eine Wartebedingung (`null_resource.wait_for_neptune_graph`), die sicherstellt, dass der Graph vollständig verfügbar ist, bevor der Private Graph Endpoint erstellt wird.

### CloudFormation Stack schlägt fehl
```powershell
# Stack Events anzeigen
aws cloudformation describe-stack-events `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1 `
  --max-items 20
```

Häufige Fehler:
- **Graph nicht gefunden**: Graph ID überprüfen
- **Subnet nicht verfügbar**: Private Subnet IDs validieren
- **Security Group ungültig**: Security Group existiert und ist im richtigen VPC

### VPC Endpoint wird nicht erstellt
```powershell
# VPC Endpoints auflisten
aws ec2 describe-vpc-endpoints `
  --filters "Name=vpc-id,Values=<VPC-ID>" `
  --region us-east-1
```

### Konnektivitätstest
```powershell
# Aus EKS Pod testen
kubectl run -it --rm debug --image=alpine --restart=Never -- sh
apk add curl
curl -v https://<graph-endpoint>:8182/status
```

## Referenzen

- [AWS Neptune Analytics Documentation](https://docs.aws.amazon.com/neptune-analytics/)
- [CloudFormation AWS::NeptuneGraph::PrivateGraphEndpoint](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-resource-neptunegraph-privategraphendpoint.html)
- [AWS Provider Issue Tracker](https://github.com/hashicorp/terraform-provider-aws/issues)
