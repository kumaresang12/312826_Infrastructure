# GitHub Environment Synchronization

Dieses Tool synchronisiert GitHub Environment-Konfigurationen zwischen zwei Environments: einem Quell-Environment und einem automatisch abgeleiteten Ziel-Environment (Quelle + `-plan`).

## Übersicht

### Was wird synchronisiert?

| Element | Automatisch? | Bemerkung |
|---------|--------------|-----------|
| **Environment Variables** | ✅ Ja | Werte können über API gelesen werden → automatische Synchronisation |
| **Environment Secrets** | ⚠️ Nein | Werte können NICHT über API gelesen werden → manuelle Kopie erforderlich |
| **Protection Rules** | ❌ Nein | Müssen manuell konfiguriert werden |
| **Deployment Branches** | ❌ Nein | Müssen manuell konfiguriert werden |

## Verwendung

### Option 1: GitHub Actions Workflow (Empfohlen)

1. **Navigate zu Actions Tab:**
   ```
   https://github.com/Accenture-NEU/312826_Infrastructure/actions
   ```

2. **Workflow auswählen:**
   - Workflow: "Sync GitHub Environments"
   - Button: "Run workflow" klicken

3. **Parameter eingeben:**
   - **Source Environment Name:** Wähle das Quell-Environment (z.B. `dev01`)
   - **Dry Run:** 
     - `true` = Nur Vorschau, keine Änderungen (empfohlen für ersten Durchlauf)
     - `false` = Änderungen werden angewendet

4. **Workflow ausführen:**
   - Button "Run workflow" klicken
   - Output in der Workflow-Ausführung überprüfen

5. **Secrets manuell kopieren:**
   - Im Workflow-Output werden fehlende Secrets aufgelistet
   - Diese müssen manuell von Quelle → Ziel kopiert werden

### Option 2: Lokale PowerShell-Ausführung

**Voraussetzungen:**
- PowerShell 7+ installiert
- GitHub Personal Access Token mit `admin:org` Berechtigung

**Ausführung:**

```powershell
# GitHub Token setzen
$env:GITHUB_TOKEN = "ghp_xxxx"
$env:GITHUB_REPOSITORY = "Accenture-NEU/312826_Infrastructure"

# Dry Run (nur Vorschau)
.\.github\scripts\sync-github-environments.ps1 -SourceEnv "dev01" -DryRun

# Echte Synchronisation
.\.github\scripts\sync-github-environments.ps1 -SourceEnv "dev01" -DryRun:$false
```

**Weitere Beispiele:**

```powershell
# devops14 → devops14-plan synchronisieren
.\.github\scripts\sync-github-environments.ps1 -SourceEnv "devops14"

# Mit explizitem Repository
.\.github\scripts\sync-github-environments.ps1 `
    -SourceEnv "prod01" `
    -Repository "Accenture-NEU/312826_Infrastructure" `
    -DryRun:$false
```

## Setup

### 1. GitHub Token erstellen

**Erforderliche Berechtigungen:**
- `admin:org` - Zum Lesen und Schreiben von Environment-Konfigurationen

**Token erstellen:**
1. GitHub → Settings → Developer settings → Personal access tokens → Tokens (classic)
2. "Generate new token" klicken
3. Scopes auswählen:
   - ✅ `admin:org`
   - ✅ `repo` (full control)
4. Token kopieren (nur einmal sichtbar!)

### 2. Token als Repository Secret speichern

**Für GitHub Actions:**
1. Repository Settings → Secrets and variables → Actions
2. "New repository secret" klicken
3. Name: `GITHUB_TOKEN`
4. Value: [Ihr PAT Token]
5. "Add secret" klicken

**Für lokale Nutzung:**
```powershell
# Windows (Session)
$env:GITHUB_TOKEN = "ghp_xxxx"

# Windows (Persistent)
[System.Environment]::SetEnvironmentVariable('GITHUB_TOKEN', 'ghp_xxxx', 'User')
```

### 3. Ziel-Environment erstellen (falls nicht vorhanden)

**Manuell im UI:**
1. Repository → Settings → Environments
2. "New environment" klicken
3. Name eingeben: `{source_env}-plan` (z.B. `dev01-plan`)
4. **KEINE** Protection Rules aktivieren
5. "Configure environment" klicken

**Was das Workflow macht:**
- Prüft, ob Ziel-Environment existiert
- Gibt Anweisungen zur Erstellung, falls nicht vorhanden
- Synchronisiert automatisch, sobald Environment existiert

## Workflow-Übersicht

### Synchronisationsablauf

```mermaid
graph TD
    A[Start: Source Environment] -->|API Call| B[Liste Secrets]
    A -->|API Call| C[Liste Variables]
    
    B --> D[Prüfe Secrets in Target]
    C --> E[Prüfe Variables in Target]
    
    D --> F{Secrets fehlen?}
    F -->|Ja| G[⚠️ Liste fehlende Secrets]
    F -->|Nein| H[✅ Secrets komplett]
    
    E --> I{Variables unterschiedlich?}
    I -->|Ja| J[✅ Synchronisiere Variables]
    I -->|Nein| K[✅ Variables in Sync]
    
    G --> L[📋 Report generieren]
    H --> L
    J --> L
    K --> L
    
    L --> M{Dry Run?}
    M -->|Ja| N[Nur Vorschau]
    M -->|Nein| O[Änderungen anwenden]
```

### Exit Codes

| Code | Bedeutung | Aktion |
|------|-----------|--------|
| `0` | ✅ Erfolg | Alles synchronisiert, keine Secrets fehlen |
| `2` | ⚠️ Teilerfolgreich | Variables synchronisiert, Secrets brauchen manuelle Kopie |
| `1` | ❌ Fehler | API-Fehler oder Environment nicht gefunden |

## Use Cases

### Use Case 1: Nightly Plan-Pipelines ohne Approval

**Problem:**
- Environment `dev01` hat Required Reviewers aktiviert
- Jede Terraform-Operation braucht Approval
- Nächtliche Plan-Generierung soll automatisch laufen

**Lösung:**
1. Environment `dev01-plan` erstellen (ohne Protection Rules)
2. Sync-Workflow ausführen: `dev01` → `dev01-plan`
3. Nightly-Plan-Pipeline anpassen:
   ```yaml
   jobs:
     plan:
       environment: dev01-plan  # Kein Approval nötig
   ```
4. Apply-Pipeline bleibt bei:
   ```yaml
   jobs:
     apply:
       environment: dev01  # Approval erforderlich
   ```

### Use Case 2: Multi-Environment Setup

**Szenario:** Alle Environments brauchen `-plan` Varianten

**Workflow:**
```yaml
# In .github/workflows/setup-all-plan-environments.yml
name: Setup All Plan Environments

on:
  workflow_dispatch:

jobs:
  sync-all:
    strategy:
      matrix:
        environment:
          - dev01
          - devops14
          - devops15
          - test01
          - prod01
    
    steps:
      - uses: actions/checkout@v4
      
      - name: Sync ${{ matrix.environment }}
        shell: pwsh
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
          GITHUB_REPOSITORY: ${{ github.repository }}
        run: |
          ./.github/scripts/sync-github-environments.ps1 `
            -SourceEnv "${{ matrix.environment }}" `
            -DryRun:$false
```

### Use Case 3: Secrets-Validierung

**Szenario:** Prüfen, ob alle Secrets vorhanden sind

**Befehl:**
```powershell
# Nur Listen, keine Änderungen
.\.github\scripts\sync-github-environments.ps1 -SourceEnv "dev01" -DryRun

# Exit Code prüfen
if ($LASTEXITCODE -eq 2) {
    Write-Host "⚠️ Secrets fehlen - manuelle Aktion erforderlich"
}
```

## Troubleshooting

### Fehler: "GITHUB_TOKEN secret not configured"

**Ursache:** Token nicht als Repository Secret gespeichert

**Lösung:**
1. PAT Token mit `admin:org` erstellen
2. Als Repository Secret mit Namen `GITHUB_TOKEN` speichern

### Fehler: "Target environment does not exist"

**Ursache:** Ziel-Environment `{source}-plan` existiert nicht

**Lösung:**
1. Manuell erstellen: Settings → Environments → New environment
2. Name: `{source}-plan`
3. Workflow erneut ausführen

### Warnung: "Missing secrets in target"

**Ursache:** GitHub API erlaubt kein Lesen von Secret-Werten

**Lösung:**
1. Secrets manuell kopieren:
   - Quelle: Settings → Environments → `{source}` → Secrets
   - Ziel: Settings → Environments → `{source}-plan` → Secrets
2. Jeden Secret-Wert einzeln kopieren

### Script schlägt fehl: "Unauthorized"

**Ursache:** Token hat nicht genug Berechtigungen

**Lösung:**
1. Token-Berechtigungen prüfen
2. Mindestens `admin:org` erforderlich
3. Neuen Token erstellen falls nötig

## Sicherheit

### Best Practices

1. **Token-Berechtigungen:**
   - Nur `admin:org` verwenden, keine weiteren Berechtigungen
   - Token regelmäßig rotieren (alle 90 Tage)
   - Token nie in Code committen

2. **Environment-Schutz:**
   - `-plan` Environments OHNE Protection Rules
   - Original-Environments MIT Protection Rules
   - RBAC über Team-Mitgliedschaften

3. **Audit:**
   - Workflow-Runs werden in Actions-History gespeichert
   - Environment-Änderungen sind in Settings-History sichtbar
   - Logs als Artifacts verfügbar (30 Tage)

## FAQ

**Q: Warum können Secrets nicht automatisch kopiert werden?**  
A: GitHub API erlaubt aus Sicherheitsgründen kein Lesen von Secret-Werten. Nur Secret-Namen sind abrufbar.

**Q: Kann ich Protection Rules auch synchronisieren?**  
A: Nein, das ist nicht gewünscht. `-plan` Environments sollen explizit KEINE Protection Rules haben.

**Q: Funktioniert das auch mit Organization Secrets?**  
A: Nein, nur Environment Secrets/Variables. Organization Secrets sind auf anderem Level.

**Q: Wie oft sollte ich synchronisieren?**  
A: Bei jeder Änderung an Secrets/Variables im Quell-Environment. Oder automatisch per Schedule.

**Q: Kann ich mehrere Ziel-Environments haben?**  
A: Script unterstützt aktuell nur `{source}-plan` Pattern. Für andere Ziele Script anpassen.

## Erweiterungen

### Automatische Scheduled-Synchronisation

```yaml
# In .github/workflows/sync-environments.yml ergänzen:
on:
  schedule:
    - cron: '0 1 * * 1'  # Jeden Montag um 1 Uhr
  workflow_dispatch:
    # ... bestehende Inputs
```

### Slack-Benachrichtigung bei fehlenden Secrets

```yaml
- name: Notify about missing secrets
  if: steps.sync.outputs.exit_code == 2
  uses: slackapi/slack-github-action@v1
  with:
    payload: |
      {
        "text": "⚠️ Environment Sync: Secrets need manual copying",
        "blocks": [
          {
            "type": "section",
            "text": {
              "type": "mrkdwn",
              "text": "Missing secrets in `${{ inputs.source_environment }}-plan`"
            }
          }
        ]
      }
  env:
    SLACK_WEBHOOK_URL: ${{ secrets.SLACK_WEBHOOK }}
```

## Support

Bei Fragen oder Problemen:
- GitHub Issues erstellen
- DevOps Team kontaktieren
- Dokumentation prüfen: `.github/docs/ENVIRONMENT_SYNC.md`
