# Audit-Modul: Logging & Compliance

Diese Dokumentation erklärt das Audit-Modul, das zentrale Protokollierung und Compliance-Überwachung ermöglicht. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Audit Logging?](#1-einführung-was-ist-audit-logging)
2. [AWS-Audit-Dienste](#2-aws-audit-dienste)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [Audit auf Kubernetes](#5-audit-auf-kubernetes)
6. [Anwendungsfälle](#6-anwendungsfälle)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Was ist Audit Logging?

### Warum Audit Logging?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WARUM AUDIT LOGGING?                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Szenario: Sicherheitsvorfall                                │ │
│   │                                                                │ │
│   │   Chef: "Wer hat gestern um 3 Uhr nachts den                  │ │
│   │          Produktions-Server gelöscht?"                        │ │
│   │                                                                │ │
│   │   OHNE AUDIT LOGGING:                                         │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   Admin: "🤷 Keine Ahnung. Wir haben keine Logs."    │   │ │
│   │   │                                                       │   │ │
│   │   │   Konsequenzen:                                       │   │ │
│   │   │   ├── Kein Nachweis wer es war                       │   │ │
│   │   │   ├── Keine Beweise für Forensik                     │   │ │
│   │   │   ├── Compliance-Verstoß                             │   │ │
│   │   │   └── Versicherung zahlt nicht                       │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   MIT AUDIT LOGGING:                                          │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   Admin: "Laut CloudTrail war es User 'test-user'    │   │ │
│   │   │          von IP 192.168.1.50 um 03:14:22 UTC.        │   │ │
│   │   │          Die Session wurde mit kompromittierten      │   │ │
│   │   │          Credentials gestartet."                     │   │ │
│   │   │                                                       │   │ │
│   │   │   Vorteile:                                          │   │ │
│   │   │   ├── Lückenlose Nachvollziehbarkeit                │   │ │
│   │   │   ├── Beweise für Forensik & Rechtliches            │   │ │
│   │   │   ├── Compliance erfüllt (SOC2, ISO 27001)          │   │ │
│   │   │   └── Schnelle Incident Response                    │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Was wird protokolliert?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WAS WIRD PROTOKOLLIERT?                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   WER?                                                         │ │
│   │   ├── User-ID / IAM Role                                      │ │
│   │   ├── Source IP                                               │ │
│   │   ├── User Agent                                              │ │
│   │   └── Session-Informationen                                   │ │
│   │                                                                │ │
│   │   WAS?                                                         │ │
│   │   ├── Aktion (CreateInstance, DeleteBucket, etc.)            │ │
│   │   ├── Betroffene Resource                                    │ │
│   │   ├── Request-Parameter                                       │ │
│   │   └── Response (Erfolg/Fehler)                               │ │
│   │                                                                │ │
│   │   WANN?                                                        │ │
│   │   ├── Timestamp (UTC)                                         │ │
│   │   └── Event-ID                                                │ │
│   │                                                                │ │
│   │   WO?                                                          │ │
│   │   ├── Region                                                  │ │
│   │   ├── Account                                                 │ │
│   │   └── Service/Resource ARN                                   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. AWS-Audit-Dienste

### Übersicht

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AWS AUDIT-DIENSTE                                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              AWS CLOUDTRAIL                             │  │ │
│   │   │                                                         │  │ │
│   │   │   WAS: Alle AWS API Aufrufe                            │  │ │
│   │   │   WIE: Automatisch für jeden AWS API Call              │  │ │
│   │   │                                                         │  │ │
│   │   │   Beispiele:                                           │  │ │
│   │   │   ├── EC2: StartInstance, TerminateInstance           │  │ │
│   │   │   ├── S3: GetObject, PutObject, DeleteBucket          │  │ │
│   │   │   ├── IAM: CreateUser, AttachPolicy                   │  │ │
│   │   │   └── Alle anderen AWS Services                       │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              AWS CONFIG                                 │  │ │
│   │   │                                                         │  │ │
│   │   │   WAS: Konfigurationsänderungen an Resources           │  │ │
│   │   │   WIE: Kontinuierliche Aufzeichnung des Zustands       │  │ │
│   │   │                                                         │  │ │
│   │   │   Beispiele:                                           │  │ │
│   │   │   ├── Security Group Regel geändert                   │  │ │
│   │   │   ├── S3 Bucket Public gemacht                        │  │ │
│   │   │   └── IAM Policy verändert                            │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              GUARDDUTY                                  │  │ │
│   │   │                                                         │  │ │
│   │   │   WAS: Bedrohungserkennung                             │  │ │
│   │   │   WIE: ML-basierte Analyse von Logs                    │  │ │
│   │   │                                                         │  │ │
│   │   │   Erkennt:                                             │  │ │
│   │   │   ├── Kompromittierte Credentials                     │  │ │
│   │   │   ├── Crypto Mining                                   │  │ │
│   │   │   └── Ungewöhnliche API Aufrufe                       │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              SECURITY HUB                               │  │ │
│   │   │                                                         │  │ │
│   │   │   WAS: Zentrales Security Dashboard                    │  │ │
│   │   │   WIE: Aggregiert Findings von allen Services          │  │ │
│   │   │                                                         │  │ │
│   │   │   Integriert:                                          │  │ │
│   │   │   ├── GuardDuty Findings                              │  │ │
│   │   │   ├── Config Violations                               │  │ │
│   │   │   ├── Inspector Vulnerabilities                       │  │ │
│   │   │   └── Macie Findings (Datenschutz)                    │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### CloudTrail im Detail

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CLOUDTRAIL                                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Beispiel CloudTrail Event:                                  │ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "eventVersion": "1.08",                                   │ │
│   │     "userIdentity": {                                         │ │
│   │       "type": "IAMUser",                                      │ │
│   │       "userName": "developer-john",                           │ │
│   │       "arn": "arn:aws:iam::123456789012:user/john"           │ │
│   │     },                                                         │ │
│   │     "eventTime": "2026-03-15T14:32:15Z",                      │ │
│   │     "eventSource": "ec2.amazonaws.com",                       │ │
│   │     "eventName": "TerminateInstances",                        │ │
│   │     "awsRegion": "eu-central-1",                              │ │
│   │     "sourceIPAddress": "192.168.1.50",                        │ │
│   │     "userAgent": "aws-cli/2.0.0",                             │ │
│   │     "requestParameters": {                                     │ │
│   │       "instancesSet": {                                        │ │
│   │         "items": [{"instanceId": "i-1234567890abcdef0"}]      │ │
│   │       }                                                        │ │
│   │     },                                                         │ │
│   │     "responseElements": {                                      │ │
│   │       "instancesSet": {                                        │ │
│   │         "items": [{                                            │ │
│   │           "instanceId": "i-1234567890abcdef0",                │ │
│   │           "currentState": {"name": "shutting-down"}           │ │
│   │         }]                                                     │ │
│   │       }                                                        │ │
│   │     }                                                          │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   Dieser Event zeigt:                                         │ │
│   │   WER: developer-john                                         │ │
│   │   WAS: EC2 Instance terminiert                               │ │
│   │   WANN: 2026-03-15T14:32:15Z                                 │ │
│   │   VON WO: IP 192.168.1.50 via AWS CLI                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Trail-Typen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CLOUDTRAIL TYPEN                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   MANAGEMENT EVENTS                                           │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   = Verwaltungs-Aktionen                              │   │ │
│   │   │                                                       │   │ │
│   │   │   Beispiele:                                          │   │ │
│   │   │   ├── CreateVpc                                       │   │ │
│   │   │   ├── CreateBucket                                    │   │ │
│   │   │   ├── AttachRolePolicy                               │   │ │
│   │   │   └── CreateDBInstance                               │   │ │
│   │   │                                                       │   │ │
│   │   │   ✅ Standardmäßig aktiviert (kostenlos)              │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   DATA EVENTS                                                 │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   = Daten-Operationen (hohes Volumen!)                │   │ │
│   │   │                                                       │   │ │
│   │   │   Beispiele:                                          │   │ │
│   │   │   ├── S3: GetObject, PutObject                       │   │ │
│   │   │   ├── Lambda: Invoke                                 │   │ │
│   │   │   └── DynamoDB: GetItem, PutItem                     │   │ │
│   │   │                                                       │   │ │
│   │   │   ⚠️ Optional (zusätzliche Kosten)                    │   │ │
│   │   │   ⚠️ Kann sehr viele Events generieren               │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   INSIGHTS EVENTS                                             │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   = Anomalie-Erkennung                                │   │ │
│   │   │                                                       │   │ │
│   │   │   Erkennt:                                            │   │ │
│   │   │   ├── Ungewöhnlich viele API Calls                   │   │ │
│   │   │   ├── API Calls zu ungewöhnlichen Zeiten             │   │ │
│   │   │   └── Neue API-Muster                                │   │ │
│   │   │                                                       │   │ │
│   │   │   ⚠️ Optional (zusätzliche Kosten)                    │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Log-Aufbewahrung

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LOG-AUFBEWAHRUNG                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   CloudTrail Console:                                         │ │
│   │   └── 90 Tage kostenlos einsehbar                            │ │
│   │                                                                │ │
│   │   Langzeit-Archivierung (empfohlen):                         │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   CloudTrail ──► S3 Bucket                           │   │ │
│   │   │                    │                                  │   │ │
│   │   │                    ▼                                  │   │ │
│   │   │              Lifecycle Policy:                        │   │ │
│   │   │              ├── 0-30 Tage: Standard                 │   │ │
│   │   │              ├── 30-90 Tage: Infrequent Access       │   │ │
│   │   │              ├── 90-365 Tage: Glacier                │   │ │
│   │   │              └── 1-7 Jahre: Glacier Deep Archive     │   │ │
│   │   │                                                       │   │ │
│   │   │   Compliance-Anforderungen:                          │   │ │
│   │   │   ├── SOC2: Min. 1 Jahr                             │   │ │
│   │   │   ├── HIPAA: Min. 6 Jahre                           │   │ │
│   │   │   └── GDPR: So lange wie nötig                      │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### Gesamtarchitektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AUDIT ARCHITEKTUR                                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │                    AWS SERVICES                                │ │
│   │   ┌─────────┐ ┌─────────┐ ┌─────────┐ ┌─────────┐             │ │
│   │   │   EC2   │ │   S3    │ │   RDS   │ │   EKS   │             │ │
│   │   └────┬────┘ └────┬────┘ └────┬────┘ └────┬────┘             │ │
│   │        │           │           │           │                  │ │
│   │        └───────────┴───────────┴───────────┘                  │ │
│   │                        │                                       │ │
│   │                        ▼                                       │ │
│   │           ┌─────────────────────────────┐                     │ │
│   │           │       CLOUDTRAIL            │                     │ │
│   │           │                              │                     │ │
│   │           │  Erfasst alle API Calls     │                     │ │
│   │           │                              │                     │ │
│   │           └──────────────┬──────────────┘                     │ │
│   │                          │                                    │ │
│   │         ┌────────────────┼────────────────┐                   │ │
│   │         ▼                ▼                ▼                   │ │
│   │   ┌───────────┐   ┌───────────┐   ┌───────────┐              │ │
│   │   │  S3       │   │CloudWatch │   │  Athena   │              │ │
│   │   │  Bucket   │   │  Logs     │   │           │              │ │
│   │   │           │   │           │   │  Queries  │              │ │
│   │   │ Langzeit  │   │ Echtzeit  │   │  Analyse  │              │ │
│   │   │ Archiv    │   │ Alerts    │   │           │              │ │
│   │   └───────────┘   └───────────┘   └───────────┘              │ │
│   │                          │                                    │ │
│   │                          ▼                                    │ │
│   │                   ┌───────────┐                              │ │
│   │                   │   SNS     │                              │ │
│   │                   │           │                              │ │
│   │                   │  Alerts   │                              │ │
│   │                   └─────┬─────┘                              │ │
│   │                         │                                     │ │
│   │         ┌───────────────┼───────────────┐                    │ │
│   │         ▼               ▼               ▼                    │ │
│   │   ┌─────────┐    ┌─────────┐     ┌─────────┐                │ │
│   │   │  Email  │    │  Slack  │     │ PagerD. │                │ │
│   │   └─────────┘    └─────────┘     └─────────┘                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Multi-Account Setup

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MULTI-ACCOUNT AUDIT                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   PRODUKTIONS-ACCOUNTS:          AUDIT-ACCOUNT:               │ │
│   │                                                                │ │
│   │   ┌─────────────────┐                                         │ │
│   │   │  Account: Dev   │────┐                                    │ │
│   │   │  CloudTrail     │    │                                    │ │
│   │   └─────────────────┘    │                                    │ │
│   │                          │      ┌─────────────────────────┐   │ │
│   │   ┌─────────────────┐    ├─────►│    Zentraler S3        │   │ │
│   │   │ Account: Staging│────┤      │    Audit Bucket        │   │ │
│   │   │  CloudTrail     │    │      │                         │   │ │
│   │   └─────────────────┘    │      │ /dev/                   │   │ │
│   │                          │      │ /staging/               │   │ │
│   │   ┌─────────────────┐    │      │ /prod/                  │   │ │
│   │   │  Account: Prod  │────┘      │                         │   │ │
│   │   │  CloudTrail     │           └───────────┬─────────────┘   │ │
│   │   └─────────────────┘                       │                 │ │
│   │                                             ▼                 │ │
│   │                                   ┌─────────────────────────┐ │ │
│   │                                   │    Security Team        │ │ │
│   │                                   │    Dashboard            │ │ │
│   │                                   │                         │ │ │
│   │                                   │    Athena Queries       │ │ │
│   │                                   │    GuardDuty            │ │ │
│   │                                   │    Security Hub         │ │ │
│   │                                   │                         │ │ │
│   │                                   └─────────────────────────┘ │ │
│   │                                                                │ │
│   │   Vorteile:                                                   │ │
│   │   ├── Separation of Duties (Audit ≠ Betrieb)                 │ │
│   │   ├── Zentrale Analyse                                       │ │
│   │   ├── Manipulationsschutz (Read-Only für andere Accounts)   │ │
│   │   └── Einheitliche Retention Policy                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Audit auf Kubernetes

### EKS Audit Logs

```
┌─────────────────────────────────────────────────────────────────────┐
│                    EKS AUDIT LOGGING                                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   EKS Control Plane Logs:                                     │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   api        = Kubernetes API Server Requests        │   │ │
│   │   │   audit      = Kubernetes Audit Logs                 │   │ │
│   │   │   authenticator = AWS IAM Authenticator             │   │ │
│   │   │   controllerManager = Controller Events             │   │ │
│   │   │   scheduler  = Scheduling Decisions                  │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                          │                                    │ │
│   │                          ▼                                    │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │               CLOUDWATCH LOGS                         │   │ │
│   │   │                                                       │   │ │
│   │   │  /aws/eks/cluster-name/cluster                       │   │ │
│   │   │  ├── kube-apiserver-audit-xxx                       │   │ │
│   │   │  ├── kube-apiserver-xxx                             │   │ │
│   │   │  ├── authenticator-xxx                              │   │ │
│   │   │  └── ...                                             │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Kubernetes Audit Event Beispiel:                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "kind": "Event",                                          │ │
│   │     "apiVersion": "audit.k8s.io/v1",                         │ │
│   │     "level": "RequestResponse",                               │ │
│   │     "stage": "ResponseComplete",                              │ │
│   │     "requestURI": "/api/v1/namespaces/prod/secrets/db-creds",│ │
│   │     "verb": "get",                                            │ │
│   │     "user": {                                                  │ │
│   │       "username": "developer@company.com",                    │ │
│   │       "groups": ["dev-team"]                                  │ │
│   │     },                                                         │ │
│   │     "sourceIPs": ["10.0.1.50"],                               │ │
│   │     "objectRef": {                                             │ │
│   │       "resource": "secrets",                                  │ │
│   │       "namespace": "prod",                                    │ │
│   │       "name": "db-creds"                                      │ │
│   │     },                                                         │ │
│   │     "responseStatus": { "code": 200 }                         │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   Zeigt: developer@company.com hat Secret "db-creds" gelesen │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Anwendungsfälle

### Security Incident Investigation

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE: INCIDENT INVESTIGATION                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Szenario: Verdächtige Aktivität um 03:00 nachts            │ │
│   │                                                                │ │
│   │   1. GuardDuty Alert:                                         │ │
│   │      "UnauthorizedAccess:IAMUser/MaliciousIPCaller"          │ │
│   │                                                                │ │
│   │   2. CloudTrail Query (Athena):                               │ │
│   │      ┌─────────────────────────────────────────────────────┐  │ │
│   │      │                                                     │  │ │
│   │      │  SELECT eventTime, eventName, userIdentity.userName,│  │ │
│   │      │         sourceIPAddress, requestParameters          │  │ │
│   │      │  FROM cloudtrail_logs                               │  │ │
│   │      │  WHERE sourceIPAddress = '185.x.x.x'               │  │ │
│   │      │    AND eventTime >= '2026-03-15T02:00:00Z'         │  │ │
│   │      │    AND eventTime <= '2026-03-15T04:00:00Z'         │  │ │
│   │      │  ORDER BY eventTime                                 │  │ │
│   │      │                                                     │  │ │
│   │      └─────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   3. Ergebnis:                                                │ │
│   │      ┌─────────────────────────────────────────────────────┐  │ │
│   │      │  02:15 - AssumeRole (kompromittierter User)       │  │ │
│   │      │  02:17 - ListBuckets                               │  │ │
│   │      │  02:18 - GetObject (sensitive-data.csv)           │  │ │
│   │      │  02:19 - CreateAccessKey (Persistenz!)            │  │ │
│   │      │  02:45 - TerminateInstances (Sabotage)            │  │ │
│   │      │  ...                                               │  │ │
│   │      └─────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   4. Sofortmaßnahmen:                                         │ │
│   │      ├── Access Key deaktivieren                             │ │
│   │      ├── Neu erstellten Access Key löschen                  │ │
│   │      └── Betroffene Resources identifizieren                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Compliance Reporting

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE: COMPLIANCE                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   AWS Config Rules für Compliance:                            │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   s3-bucket-server-side-encryption-enabled           │   │ │
│   │   │   └── Alle S3 Buckets müssen verschlüsselt sein      │   │ │
│   │   │                                                       │   │ │
│   │   │   iam-user-mfa-enabled                               │   │ │
│   │   │   └── Alle IAM User brauchen MFA                     │   │ │
│   │   │                                                       │   │ │
│   │   │   rds-instance-public-access-check                   │   │ │
│   │   │   └── Keine öffentlichen Datenbanken                 │   │ │
│   │   │                                                       │   │ │
│   │   │   vpc-flow-logs-enabled                              │   │ │
│   │   │   └── VPC Flow Logs müssen aktiv sein               │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   Security Hub Compliance Score:                              │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   CIS AWS Foundations Benchmark: 94%                 │   │ │
│   │   │   ├── ✅ 47 Controls passed                         │   │ │
│   │   │   ├── ⚠️ 2 Controls warning                         │   │ │
│   │   │   └── ❌ 1 Control failed                           │   │ │
│   │   │                                                       │   │ │
│   │   │   AWS Foundational Best Practices: 98%              │   │ │
│   │   │                                                       │   │ │
│   │   │   PCI-DSS: 91%                                       │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Workflow-Ablauf

### Audit Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    AUDIT DEPLOYMENT WORKFLOW                             │
│                                                                          │
│   Empfehlung: Audit als ERSTES deployen!                                │
│   "Ohne Audit kein Nachweis was passiert ist"                           │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider initialisieren                        │ │
│   │                                                                    │ │
│   │   2. S3 Bucket für CloudTrail Logs                                │ │
│   │      ├── Verschlüsselung: SSE-S3 oder KMS                        │ │
│   │      ├── Versioning: Enabled                                      │ │
│   │      ├── Object Lock: Compliance Mode                             │ │
│   │      └── Lifecycle: S3 → IA → Glacier                            │ │
│   │                                                                    │ │
│   │   3. CloudTrail Trail erstellen                                   │ │
│   │      ├── Multi-Region: ja                                        │ │
│   │      ├── Management Events: Read + Write                         │ │
│   │      ├── Data Events: S3 (ausgewählte Buckets)                   │ │
│   │      └── CloudWatch Logs: aktiviert                              │ │
│   │                                                                    │ │
│   │   4. AWS Config aktivieren                                        │ │
│   │      └── Managed Rules deployen                                  │ │
│   │                                                                    │ │
│   │   5. GuardDuty aktivieren                                        │ │
│   │                                                                    │ │
│   │   6. Security Hub aktivieren                                     │ │
│   │      └── CIS Benchmark Standards                                 │ │
│   │                                                                    │ │
│   │   7. CloudWatch Alarms                                           │ │
│   │      ├── Root Account Usage                                      │ │
│   │      ├── Unauthorized API Calls                                  │ │
│   │      ├── Security Group Changes                                  │ │
│   │      └── IAM Policy Changes                                      │ │
│   │                                                                    │ │
│   │   8. SSM Parameter schreiben                                     │ │
│   │      ├── /env/riai/audit/cloudtrail_arn                         │ │
│   │      └── /env/riai/audit/log_bucket                             │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~5-10 Minuten                                    │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Athena** | AWS-Service für SQL-Queries auf S3-Daten |
| **CloudTrail** | AWS-Service für API-Logging |
| **CloudWatch** | AWS-Service für Monitoring und Logs |
| **Compliance** | Einhaltung von Vorschriften/Standards |
| **Config Rules** | AWS Config Regeln für Compliance-Checks |
| **Data Events** | CloudTrail Events für Datenoperationen |
| **GuardDuty** | AWS Threat Detection Service |
| **Insights** | CloudTrail Anomalie-Erkennung |
| **Management Events** | CloudTrail Events für Verwaltungsaktionen |
| **Retention** | Aufbewahrungsdauer von Logs |
| **Security Hub** | Zentrales AWS Security Dashboard |
| **Trail** | CloudTrail Konfiguration |

---

## Weiterführende Dokumentation

- [AWS CloudTrail Documentation](https://docs.aws.amazon.com/cloudtrail/)
- [AWS Config Documentation](https://docs.aws.amazon.com/config/)
- [AWS Security Hub Documentation](https://docs.aws.amazon.com/securityhub/)
- [EKS Control Plane Logging](https://docs.aws.amazon.com/eks/latest/userguide/control-plane-logs.html)

---

*Erstellt: März 2026*  
*Modul: `aws/audit/`*  
*Workflow: `ot_audit_aws_deployment.yml`*
