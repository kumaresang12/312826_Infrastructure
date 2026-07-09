# SUBDOMAIN_NAME Migration - Vollständige Analyse

**Datum:** 2. Juni 2026  
**Ziel:** Entkopplung der externen URL-Subdomain von der internen `environment_name` Variable

---

## 🎯 Ziel der Migration

**Alt:**
```
environment_name = "devops20"
domain_name      = "riai-le.accenture.com"
→ URL: https://devops20.riai-le.accenture.com/...
```

**Neu:**
```
environment_name = "devops20"          # Bleibt für SSM, AWS Resources, Tags
SUBDOMAIN_NAME   = "devops20-bg"       # NEU: Nur für externe URLs
domain_name      = "reinventionai.accenture.com"
→ URL: https://devops20-bg.reinventionai.accenture.com/...
```

---

## 📊 Übersicht: Betroffene Komponenten

### **Hierarchie der URL-Konstruktion:**

```
┌─────────────────────────────────────────────────┐
│ Foundation                                      │
│ - Erstellt: environment_base_url in SSM        │
│ - Pattern: https://{environment_name}.{domain} │
└────────────────┬────────────────────────────────┘
                 │
                 ├─► Services lesen environment_base_url
                 │   und fügen ihren Pfad hinzu
                 │
    ┌────────────┴────────────┬──────────────┬──────────────┐
    │                         │              │              │
┌───▼────┐  ┌─────────┐  ┌──▼──────┐  ┌───▼──────┐  ┌───▼──────┐
│Keycloak│  │Temporal │  │ Milvus  │  │   OPA    │  │ Products │
│/keycloak│  │/temporal│  │/milvus  │  │   /opa   │  │          │
└────────┘  └─────────┘  └─────────┘  └──────────┘  └──────────┘

    Separate Konstruktion (lesen NICHT environment_base_url):
    
┌───────────┐       ┌─────────┐
│  LiteLLM  │       │  MinIO  │
│ /litellm  │       │ /minio  │
│           │       │ + API:  │
│           │       │ {env}-  │
│           │       │ minio.  │
│           │       │ {domain}│
└───────────┘       └─────────┘
```

---

## 🔍 Detaillierte Analyse pro Komponente

### 1️⃣ **Foundation** (aws/foundation/)

**Funktion:** Zentrale URL-Konstruktion für alle nachgelagerten Services

#### **Aktuell:**

**[aws/foundation/locals.tf](../aws/foundation/locals.tf#L42)**
```hcl
environment_base_url = var.domain_name != "" ? 
  "${local.url_protocol}://${var.environment_name}.${var.domain_name}" : ""
```

**Beispiel:**
```
environment_name = "devops20"
domain_name      = "riai-le.accenture.com"
→ environment_base_url = "https://devops20.riai-le.accenture.com"
```

#### **Erforderliche Änderungen:**

**✅ Neue Variable hinzufügen:**

```hcl
# variables.tf
variable "subdomain_name" {
  description = <<-EOT
    Subdomain for external URLs (optional).
    If empty, uses environment_name.
    Use this for Blue-Green deployments or custom URL schemes.
    Example: "devops20-bg" for https://devops20-bg.domain.com
  EOT
  type        = string
  default     = ""
}
```

**✅ locals.tf anpassen:**

```hcl
# Subdomain for external URLs (defaults to environment_name)
subdomain_name = var.subdomain_name != "" ? var.subdomain_name : var.environment_name

# Base URL using subdomain_name instead of environment_name
environment_base_url = var.domain_name != "" ? 
  "${local.url_protocol}://${local.subdomain_name}.${var.domain_name}" : ""
```

**✅ SSM Output:**

```hcl
# ssm-outputs.tf - Neuer SSM Parameter für subdomain_name
resource "aws_ssm_parameter" "subdomain_name" {
  count = var.subdomain_name != "" ? 1 : 0
  
  name        = "${local.ssm_prefix}/environment/subdomain_name"
  type        = "String"
  value       = local.subdomain_name
  description = "Subdomain for external URLs (may differ from environment_name)"
  overwrite   = true
  tags        = local.common_tags
}
```

**⚠️ Wichtig:**
- SSM-Pfade bleiben `/${environment_name}/riai/...` (unverändert!)
- Nur der **Wert** von `environment_base_url` ändert sich
- Tags bleiben `EnvironmentName: devops20` (unverändert!)

---

### 2️⃣ **LiteLLM** (aws/litellm/)

**Status:** ✅ **Bereits implementiert!**

**Implementierung:** Variable `url_subdomain` bereits vorhanden

```hcl
# variables.tf
variable "url_subdomain" {
  description = "Subdomain for external URLs"
  type        = string
  default     = ""
}

# locals.tf
url_subdomain = var.url_subdomain != "" ? var.url_subdomain : var.environment_name

# outputs.tf
litellm_external_url = "https://${local.url_subdomain}.${var.domain_name}/litellm"
```

**Keine Änderungen nötig!** ✅

---

### 3️⃣ **MinIO** (aws/minio/)

**Funktion:** Objektspeicher mit **zwei URLs**:
1. Console UI: `https://{subdomain}.{domain}/minio-console`
2. S3 API: `https://{subdomain}-minio.{domain}`

#### **Aktuell:**

**[aws/minio/outputs.tf](../aws/minio/outputs.tf)**
```hcl
# Console URL
output "minio_console_external_url" {
  value = "https://${var.environment_name}.${var.domain_name}/minio-console"
}

# API Subdomain URL
output "minio_api_subdomain_url" {
  value = "https://${var.environment_name}-minio.${var.domain_name}"
}
```

#### **Erforderliche Änderungen:**

**✅ Neue Variable:**

```hcl
# variables.tf
variable "subdomain_name" {
  description = "Subdomain for external URLs (defaults to environment_name)"
  type        = string
  default     = ""
}
```

**✅ locals.tf:**

```hcl
# Subdomain for URLs
subdomain_name = var.subdomain_name != "" ? var.subdomain_name : var.environment_name
```

**✅ outputs.tf:**

```hcl
output "minio_console_external_url" {
  value = "https://${local.subdomain_name}.${var.domain_name}/minio-console"
}

output "minio_api_subdomain_url" {
  value = "https://${local.subdomain_name}-minio.${var.domain_name}"
}
```

**✅ ssm-outputs.tf:**

```hcl
# Zeile 100
value = "https://${local.subdomain_name}-minio.${var.domain_name}"

# Zeile 113
value = "${local.subdomain_name}-minio.${var.domain_name}"
```

**✅ minio-core.tf (Helm values):**

```hcl
# Zeile 170
value = "https://${local.subdomain_name}.${var.domain_name}/minio-console"

# Zeile 185
value = "https://${local.subdomain_name}-minio.${var.domain_name}"
```

**✅ minio-alb.tf (Host-Routing):**

```hcl
# Zeile 300 - Host-based routing for API subdomain
values = ["${local.subdomain_name}-minio.${var.domain_name}"]
```

**📋 Dateien zu ändern:**
- `variables.tf` (neue Variable)
- `locals.tf` (subdomain_name berechnen)
- `outputs.tf` (2 Änderungen)
- `ssm-outputs.tf` (2 Änderungen)
- `minio-core.tf` (2 Helm values)
- `minio-alb.tf` (1 ALB listener rule)

---

### 4️⃣ **Keycloak** (aws/keycloak/)

**Funktion:** Identity & Access Management

#### **Aktuell:**

**[aws/keycloak/ssm-inputs.tf](../aws/keycloak/ssm-inputs.tf#L114-L121)**
```hcl
# Base URL for the environment
environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
  : ""
)

# Keycloak external URL
keycloak_external_url = "${local.environment_base_url}/keycloak"
```

#### **Erforderliche Änderungen:**

**Option A: Von Foundation SSM lesen (empfohlen)**

```hcl
# ssm-inputs.tf - Neuer SSM Parameter
data "aws_ssm_parameter" "subdomain_name" {
  count = var.subdomain_name == "" && var.use_ssm_subdomain ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}

# ssm-inputs.tf - locals
resolved_subdomain_name = (
  var.subdomain_name != ""
  ? var.subdomain_name
  : (var.use_ssm_subdomain ? try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name) : var.environment_name)
)

environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${local.resolved_subdomain_name}.${local.resolved_domain_name}"
  : ""
)
```

**Option B: Eigene Variable (eigenständig)**

```hcl
# variables.tf
variable "subdomain_name" {
  description = "Subdomain for external URLs"
  type        = string
  default     = ""
}

# ssm-inputs.tf
resolved_subdomain_name = var.subdomain_name != "" ? var.subdomain_name : var.environment_name

environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${local.resolved_subdomain_name}.${local.resolved_domain_name}"
  : ""
)
```

**Ergebnis:**
```
keycloak_external_url = "https://devops20-bg.reinventionai.accenture.com/keycloak"
```

**📋 Dateien zu ändern:**
- `variables.tf` (optional: neue Variable)
- `ssm-inputs.tf` (URL-Konstruktion anpassen)

---

### 5️⃣ **Temporal** (aws/temporal/)

**Funktion:** Workflow Engine

#### **Aktuell:**

**[aws/temporal/ssm-inputs.tf](../aws/temporal/ssm-inputs.tf#L150-L157)**
```hcl
environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
  : ""
)

temporal_external_url = "${local.environment_base_url}/temporal"
```

#### **Erforderliche Änderungen:**

**Gleiche Änderungen wie Keycloak** (siehe oben)

**Ergebnis:**
```
temporal_external_url = "https://devops20-bg.reinventionai.accenture.com/temporal"
```

**📋 Dateien zu ändern:**
- `variables.tf` (optional: neue Variable)
- `ssm-inputs.tf` (URL-Konstruktion anpassen)

---

### 6️⃣ **Milvus** (aws/milvus/)

**Funktion:** Vector Database

#### **Aktuell:**

**[aws/milvus/ssm-inputs.tf](../aws/milvus/ssm-inputs.tf#L99-L106)**
```hcl
environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
  : ""
)

milvus_external_url = "${local.environment_base_url}/milvus"
```

#### **Erforderliche Änderungen:**

**Gleiche Änderungen wie Keycloak** (siehe oben)

**Ergebnis:**
```
milvus_external_url = "https://devops20-bg.reinventionai.accenture.com/milvus"
```

**📋 Dateien zu ändern:**
- `variables.tf` (optional: neue Variable)
- `ssm-inputs.tf` (URL-Konstruktion anpassen)

---

### 7️⃣ **OPA** (aws/opa/)

**Funktion:** Policy Engine

#### **Aktuell:**

**[aws/opa/ssm-inputs.tf](../aws/opa/ssm-inputs.tf#L82-L89)**
```hcl
environment_base_url = (
  local.resolved_domain_name != ""
  ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
  : ""
)

opa_external_url = "${local.environment_base_url}/opa"
```

#### **Erforderliche Änderungen:**

**Gleiche Änderungen wie Keycloak** (siehe oben)

**Ergebnis:**
```
opa_external_url = "https://devops20-bg.reinventionai.accenture.com/opa"
```

**📋 Dateien zu ändern:**
- `variables.tf` (optional: neue Variable)
- `ssm-inputs.tf` (URL-Konstruktion anpassen)

---

### 8️⃣ **Products** (aws/products/)

**Funktion:** Application Deployments (Tools API, etc.)

#### **Aktuell:**

**[aws/products/locals.tf](../aws/products/locals.tf#L24)**
```hcl
environment_base_url = (
  local.resolved_domain_name != ""
  ? "https://${var.environment_name}.${local.resolved_domain_name}"
  : ""
)
```

#### **Erforderliche Änderungen:**

**Option: Von Foundation SSM lesen**

```hcl
# ssm-inputs.tf - Subdomain aus SSM lesen
data "aws_ssm_parameter" "subdomain_name" {
  count = var.use_ssm_subdomain ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}

# locals.tf
resolved_subdomain_name = var.use_ssm_subdomain ? 
  try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name) : 
  var.environment_name

environment_base_url = (
  local.resolved_domain_name != ""
  ? "https://${local.resolved_subdomain_name}.${local.resolved_domain_name}"
  : ""
)
```

**Ergebnis:**
```
environment_base_url = "https://devops20-bg.reinventionai.accenture.com"
```

**📋 Dateien zu ändern:**
- `ssm-inputs.tf` (subdomain_name lesen)
- `locals.tf` (URL-Konstruktion anpassen)

---

### 9️⃣ **Weitere Services**

#### **Kafka** (aws/kafka/)
- ❓ **Prüfen:** Hat keine externe URL-Konstruktion erkannt
- ✅ **Vermutlich keine Änderungen nötig**

#### **Redis** (aws/redis/)
- ❓ **Prüfen:** Hat keine externe URL-Konstruktion erkannt
- ✅ **Vermutlich keine Änderungen nötig**

#### **TimescaleDB** (aws/timescaledb/)
- ❓ **Prüfen:** Hat keine externe URL-Konstruktion erkannt
- ✅ **Vermutlich keine Änderungen nötig**

#### **SecGov** (aws/secgov/)
- ✅ **Liest Keycloak URL aus SSM**
- ✅ **Keine Änderungen nötig** (nutzt automatisch neue URL)

---

## 📋 Zusammenfassung: Änderungsumfang

### **Komponenten mit Änderungen:**

| Komponente | Dateien | Komplexität | Status |
|-----------|---------|-------------|--------|
| **Foundation** | 3 Dateien | ⭐⭐⭐ Hoch | ✅ Kritisch |
| **LiteLLM** | 0 Dateien | ✅ Fertig | ✅ Done |
| **MinIO** | 6 Dateien | ⭐⭐ Mittel | ❌ TODO |
| **Keycloak** | 2 Dateien | ⭐ Niedrig | ❌ TODO |
| **Temporal** | 2 Dateien | ⭐ Niedrig | ❌ TODO |
| **Milvus** | 2 Dateien | ⭐ Niedrig | ❌ TODO |
| **OPA** | 2 Dateien | ⭐ Niedrig | ❌ TODO |
| **Products** | 2 Dateien | ⭐ Niedrig | ❌ TODO |

**Gesamt:** ~19 Dateien zu ändern (exkl. LiteLLM)

---

## 🚀 Empfohlene Implementierungsstrategie

### **Phase 1: Foundation (Basis-Infrastruktur)**

```
1. Foundation Module anpassen
   - Variable subdomain_name hinzufügen
   - locals.tf: subdomain_name berechnen
   - ssm-outputs.tf: subdomain_name in SSM speichern
   - environment_base_url mit subdomain_name bauen

2. Foundation deployen
   → Alle SSM Parameter werden aktualisiert
   → Services, die SSM lesen, erhalten automatisch neue URLs
```

**Betroffene Services (lesen von Foundation SSM):**
- ✅ Keycloak (liest environment_base_url via SSM - optional)
- ✅ Temporal (liest environment_base_url via SSM - optional)
- ✅ Milvus (liest environment_base_url via SSM - optional)
- ✅ OPA (liest environment_base_url via SSM - optional)
- ✅ Products (liest domain_name via SSM)

---

### **Phase 2: Services mit eigenständiger URL-Konstruktion**

**MinIO (höchste Priorität - 2 URLs):**
```
1. Variable subdomain_name hinzufügen
2. locals.tf anpassen
3. outputs.tf, ssm-outputs.tf, minio-core.tf, minio-alb.tf anpassen
4. Deployen
```

**Andere Services (nur wenn sie NICHT von Foundation SSM lesen):**
```
Für jeden Service:
1. Prüfen: Liest der Service environment_base_url von Foundation SSM?
   JA → Keine Änderung nötig (wird automatisch aktualisiert)
   NEIN → Eigene Variable subdomain_name hinzufügen

2. URL-Konstruktion anpassen
3. Deployen
```

---

### **Phase 3: DNS & Testing**

```
1. DNS-Einträge erstellen für neue Subdomains
   - devops20-bg.reinventionai.accenture.com → ALB
   - devops20-bg-minio.reinventionai.accenture.com → ALB

2. SSL-Zertifikat prüfen
   - Deckt neue Subdomains ab?
   - Falls nein: Neues Zertifikat mit SAN

3. Tests durchführen
   - Alle Service-URLs prüfen
   - OIDC Callbacks testen (Keycloak)
   - MCP Server URLs testen (LiteLLM)
```

---

## ⚠️ Kritische Punkte

### **1. Foundation ist der Schlüssel**

**Warum?**
- Foundation erstellt `environment_base_url` in SSM
- Viele Services lesen diesen Wert
- **Wenn Foundation geändert wird, bekommen alle nachgelagerten Services automatisch neue URLs!**

**Vorteil:**
- ✅ Minimale Änderungen an einzelnen Services
- ✅ Zentrale Kontrolle

**Nachteil:**
- ⚠️ Wenn Foundation falsch konfiguriert wird, brechen ALLE Services

---

### **2. SSM-Pfade bleiben unverändert**

```
WICHTIG:
environment_name = "devops20"  →  SSM Pfade: /devops20/riai/...
subdomain_name   = "devops20-bg" →  Nur für URLs!

SSM-Pfade ändern sich NICHT!
Tags ändern sich NICHT!
AWS Resource-Namen ändern sich NICHT!
```

---

### **3. DNS-Konforme Subdomains**

**⚠️ Unterstriche in DNS vermeiden:**

```
✅ RICHTIG: devops20-bg  (Bindestrich)
❌ FALSCH:  devops20_bg  (Unterstrich, kann DNS-Probleme verursachen)
```

**Empfehlung:**
```
subdomain_name = "devops20-bg"   # Bindestrich verwenden!
```

---

### **4. Rückwärtskompatibilität**

```hcl
# Default-Wert sichert Rückwärtskompatibilität
subdomain_name = ""  # → verwendet environment_name

# Explizit setzen für neue URLs
subdomain_name = "devops20-bg"  # → verwendet devops20-bg
```

**Bedeutet:**
- ✅ Bestehende Deployments funktionieren weiter
- ✅ Neue Variable ist optional
- ✅ Kein Breaking Change

---

## 🧪 Testing-Checkliste

Nach der Migration prüfen:

### **Foundation:**
```bash
# SSM Parameter prüfen
aws ssm get-parameter --name "/devops20/riai/environment/subdomain_name"
aws ssm get-parameter --name "/devops20/riai/environment/base_url"

# Erwartete Werte:
# subdomain_name = "devops20-bg"
# base_url = "https://devops20-bg.reinventionai.accenture.com"
```

### **Services:**
```bash
# Keycloak
curl https://devops20-bg.reinventionai.accenture.com/keycloak/health

# Temporal
curl https://devops20-bg.reinventionai.accenture.com/temporal/

# Milvus
curl https://devops20-bg.reinventionai.accenture.com/milvus/healthz

# OPA
curl https://devops20-bg.reinventionai.accenture.com/opa/health

# MinIO Console
curl -I https://devops20-bg.reinventionai.accenture.com/minio-console

# MinIO API
curl -I https://devops20-bg-minio.reinventionai.accenture.com/

# LiteLLM
curl https://devops20-bg.reinventionai.accenture.com/litellm/health
```

### **DNS:**
```bash
nslookup devops20-bg.reinventionai.accenture.com
nslookup devops20-bg-minio.reinventionai.accenture.com
```

### **SSL:**
```bash
openssl s_client -connect devops20-bg.reinventionai.accenture.com:443 \
  -servername devops20-bg.reinventionai.accenture.com < /dev/null 2>/dev/null | \
  openssl x509 -noout -text | grep -E "Subject:|DNS:"
```

---

## 📊 Deployment-Reihenfolge

**Empfohlene Reihenfolge für devops20 → devops20-bg Migration:**

1. ✅ **LiteLLM** (bereits fertig, keine Änderung nötig)
2. ⭐ **Foundation** (kritisch - ändert SSM für alle Services)
3. 🔄 **MinIO** (eigenständige URL-Konstruktion)
4. 🔄 **Keycloak** (falls nicht von Foundation SSM liest)
5. 🔄 **Temporal** (falls nicht von Foundation SSM liest)
6. 🔄 **Milvus** (falls nicht von Foundation SSM liest)
7. 🔄 **OPA** (falls nicht von Foundation SSM liest)
8. 🔄 **Products** (falls nicht von Foundation SSM liest)
9. 🌐 **DNS** (Einträge für neue Subdomains)
10. 🔒 **SSL** (Zertifikat für neue Subdomains)
11. ✅ **Testing** (alle URLs durchtesten)

**Zeitaufwand (geschätzt):**
- Foundation: 1-2 Stunden (Code + Deploy + Verify)
- MinIO: 1 Stunde
- Andere Services: je 30 Minuten
- DNS + SSL: 1 Stunde
- Testing: 1 Stunde

**Gesamt:** ~6-8 Stunden für vollständige Migration

---

## 🎯 Quick-Start für devops20-bg Migration

**Minimalste Änderungen für sofortigen Start:**

### **Schritt 1: Foundation anpassen**

```bash
cd aws/foundation

# Variable hinzufügen, locals.tf anpassen, SSM-Output hinzufügen
# Dann deployen mit:
tofu apply \
  -var="environment_name=devops20" \
  -var="subdomain_name=devops20-bg" \
  -var="domain_name=reinventionai.accenture.com"
```

### **Schritt 2: Services deployen**

**Nur wenn Service NICHT von Foundation SSM liest:**

```bash
# Beispiel: MinIO
cd aws/minio
tofu apply \
  -var="environment_name=devops20" \
  -var="subdomain_name=devops20-bg" \
  -var="domain_name=reinventionai.accenture.com"
```

### **Schritt 3: DNS**

```bash
# Route53 Einträge erstellen
devops20-bg.reinventionai.accenture.com → [ALB DNS]
devops20-bg-minio.reinventionai.accenture.com → [ALB DNS]
```

---

## 📚 Weiterführende Dokumentation

- [LiteLLM URL Subdomain README](../aws/litellm/README_URL_SUBDOMAIN.md)
- [LiteLLM Implementation Summary](../aws/litellm/IMPLEMENTATION_SUMMARY.md)
- [Naming Standards](../NAMING_STANDARDS.md)

---

**Erstellt:** 2. Juni 2026  
**Status:** 📝 Analyse abgeschlossen, Implementation ausstehend  
**Nächster Schritt:** Foundation Module anpassen
