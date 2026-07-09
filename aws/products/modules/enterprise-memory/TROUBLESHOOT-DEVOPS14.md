# devops14 Neptune Private Graph Endpoint - Troubleshooting

## Aktueller Fehler

```
Error: Private Graph Endpoint to Graph: g-nqt9tfk8g7 from VPC: vpc-077a877aa9a941e5f does not exist
Status Code: 404
```

## Sofort-Prüfung

Führen Sie diese Befehle aus, um den aktuellen Status zu verstehen:

```powershell
# 1. Alle Neptune Analytics Graphs in us-east-1 auflisten
aws neptune-graph list-graphs --region us-east-1 --output table

# 2. Spezifisch nach devops14 Graph suchen
aws neptune-graph get-graph `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1 `
  --output json

# 3. Alternative: Suche nach der Graph-ID aus dem Fehler
aws neptune-graph get-graph `
  --graph-identifier g-nqt9tfk8g7 `
  --region us-east-1 `
  --output json
```

## Szenario 1: Graph existiert nicht

**Wenn der Befehl einen Fehler zurückgibt (GraphNotFoundException):**

Der Graph wurde gelöscht oder existiert nicht. Sie müssen ihn neu erstellen:

```powershell
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs

# Terraform State überprüfen
tofu state list | Select-String "neptune"

# Wenn Graph im State existiert aber nicht in AWS - State bereinigen
tofu state rm 'module.enterprise_memory[0].aws_neptunegraph_graph.enterprise_memory'

# Graph neu erstellen (ohne Private Graph Endpoint)
# Temporär die Private Graph Endpoint Datei deaktivieren:
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\aws\products\modules\enterprise-memory
Rename-Item neptune-analytics-private-graph-endpoint-cf.tf neptune-analytics-private-graph-endpoint-cf.tf.temp

# Apply durchführen (erstellt nur den Graph)
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu apply -var-file="terraform.tfvars"

# Nach erfolgreicher Graph-Erstellung: Datei wieder aktivieren
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\aws\products\modules\enterprise-memory
Rename-Item neptune-analytics-private-graph-endpoint-cf.tf.temp neptune-analytics-private-graph-endpoint-cf.tf

# Erneut apply für Private Graph Endpoint
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu apply -var-file="terraform.tfvars"
```

## Szenario 2: Graph existiert aber ist nicht AVAILABLE

**Wenn der Graph existiert aber Status != AVAILABLE:**

```powershell
# Graph Status prüfen
aws neptune-graph get-graph `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1 `
  --query 'status' `
  --output text

# Mögliche Status: CREATING, AVAILABLE, DELETING, FAILED, UPDATING

# Wenn Status = CREATING: Warten Sie, bis Status = AVAILABLE
# Wenn Status = FAILED oder DELETING: Siehe Szenario 1
```

**Wartezeit-Script:**
```powershell
# Automatisches Warten auf AVAILABLE Status
$maxAttempts = 30
$attempt = 0

do {
    $attempt++
    Write-Host "Attempt $attempt of $maxAttempts..."
    
    $status = aws neptune-graph get-graph `
        --graph-identifier devops14-riai-enterprise-memory-graph `
        --region us-east-1 `
        --query 'status' `
        --output text 2>$null
    
    Write-Host "Current status: $status"
    
    if ($status -eq "AVAILABLE") {
        Write-Host "Graph is now AVAILABLE!"
        break
    }
    
    if ($status -in @("FAILED", "DELETING", "")) {
        Write-Host "Graph is in invalid state: $status"
        exit 1
    }
    
    Write-Host "Waiting 20 seconds before next check..."
    Start-Sleep -Seconds 20
    
} while ($attempt -lt $maxAttempts)

if ($status -ne "AVAILABLE") {
    Write-Host "Timeout: Graph did not become AVAILABLE after $($maxAttempts * 20) seconds"
    exit 1
}

Write-Host "Graph is ready. You can now apply the Private Graph Endpoint."
```

## Szenario 3: VPC oder Subnets sind falsch

**Überprüfen Sie die VPC und Subnets:**

```powershell
# VPC-ID aus dem Fehler: vpc-077a877aa9a941e5f

# 1. VPC Details überprüfen
aws ec2 describe-vpcs `
  --vpc-ids vpc-077a877aa9a941e5f `
  --region us-east-1 `
  --output table

# 2. Private Subnets in der VPC finden
aws ec2 describe-subnets `
  --filters "Name=vpc-id,Values=vpc-077a877aa9a941e5f" `
  --region us-east-1 `
  --query "Subnets[?MapPublicIpOnLaunch==\`false\`].[SubnetId,AvailabilityZone,CidrBlock]" `
  --output table

# 3. Terraform State für VPC/Subnets überprüfen
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu state show 'module.enterprise_memory[0].var.vpc_id'
tofu state show 'module.enterprise_memory[0].var.private_subnet_ids'
```

## Szenario 4: CloudFormation Stack ist in ROLLBACK_COMPLETE

**Wenn der CloudFormation Stack existiert aber in ROLLBACK_COMPLETE State:**

```powershell
# 1. Stack-Status überprüfen
aws cloudformation describe-stacks `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1 `
  --query 'Stacks[0].StackStatus' `
  --output text

# 2. Stack-Events anzeigen (letzte 20)
aws cloudformation describe-stack-events `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1 `
  --max-items 20 `
  --query 'StackEvents[].[Timestamp,ResourceStatus,ResourceType,ResourceStatusReason]' `
  --output table

# 3. Stack löschen (damit Terraform ihn neu erstellen kann)
aws cloudformation delete-stack `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1

# 4. Warten bis Stack gelöscht ist
aws cloudformation wait stack-delete-complete `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1

# 5. Terraform State bereinigen
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu state rm 'module.enterprise_memory[0].aws_cloudformation_stack.neptune_private_graph_endpoint'

# 6. Erneut apply
tofu apply -var-file="terraform.tfvars"
```

## Empfohlener Workflow für devops14

Basierend auf dem aktuellen Fehler:

```powershell
# SCHRITT 1: Status feststellen
aws neptune-graph get-graph `
  --graph-identifier devops14-riai-enterprise-memory-graph `
  --region us-east-1 `
  --output json

# SCHRITT 2: CloudFormation Stack bereinigen
aws cloudformation delete-stack `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1

aws cloudformation wait stack-delete-complete `
  --stack-name devops14-riai-enterprise-memory-neptune-pge `
  --region us-east-1

# SCHRITT 3: Terraform State bereinigen
cd c:\Users\frank.peters\GitHub\312826_Infrastructure\environments\devops14\outputs
tofu state rm 'module.enterprise_memory[0].aws_cloudformation_stack.neptune_private_graph_endpoint'

# SCHRITT 4: Wenn Graph nicht existiert - siehe Szenario 1
# SCHRITT 5: Wenn Graph existiert und AVAILABLE ist - erneut apply

tofu apply -var-file="terraform.tfvars"
```

## Kontakt

Bei weiteren Fragen oder Problemen:
- Terraform State Datei prüfen: `tofu show`
- AWS CloudFormation Console: https://console.aws.amazon.com/cloudformation
- AWS Neptune Analytics Console: https://console.aws.amazon.com/neptune-analytics
