# OPA-Modul: Open Policy Agent

Diese Dokumentation erklärt das OPA-Modul, das zentrale Policy-Durchsetzung für Kubernetes ermöglicht. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was sind Policies?](#1-einführung-was-sind-policies)
2. [OPA erklärt](#2-opa-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [OPA Gatekeeper](#4-opa-gatekeeper)
5. [Rego-Sprache](#5-rego-sprache)
6. [OPA auf Kubernetes](#6-opa-auf-kubernetes)
7. [Anwendungsfälle](#7-anwendungsfälle)
8. [Workflow-Ablauf](#8-workflow-ablauf)
9. [Glossar](#9-glossar)

---

## 1. Einführung: Was sind Policies?

### Das Problem: Unkontrollierte Deployments

```
┌─────────────────────────────────────────────────────────────────────┐
│                    DAS PROBLEM                                       │
│                                                                      │
│   Ohne Policy-Kontrolle kann jeder ALLES deployen!                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickler: "Ich deploye mal schnell meinen Container"     │ │
│   │                                                                │ │
│   │   apiVersion: apps/v1                                         │ │
│   │   kind: Deployment                                            │ │
│   │   spec:                                                        │ │
│   │     containers:                                                │ │
│   │       - name: my-app                                          │ │
│   │         image: random-registry/untrusted:latest  ← ⚠️         │ │
│   │         securityContext:                                       │ │
│   │           privileged: true                       ← ⚠️         │ │
│   │           runAsRoot: true                        ← ⚠️         │ │
│   │         resources: {}                            ← ⚠️         │ │
│   │                                                                │ │
│   │   Kubernetes: "OK, deploye ich!" ✅                           │ │
│   │                                                                │ │
│   │   Probleme:                                                    │ │
│   │   ├── Unbekanntes Image von fremder Registry                 │ │
│   │   ├── Container läuft als Root                               │ │
│   │   ├── Privilegierter Modus (kann Host übernehmen!)           │ │
│   │   └── Keine Resource-Limits (kann Cluster crashen)           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Was sind Policies?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WAS SIND POLICIES?                                │
│                                                                      │
│   Policies = Regeln die durchgesetzt werden müssen                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Beispiele für Security Policies:                            │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ ❌ Keine Root-Container                               │   │ │
│   │   │    "Container dürfen nicht als root User laufen"      │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ ❌ Keine privilegierten Container                      │   │ │
│   │   │    "privileged: true ist verboten"                    │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ ✅ Nur interne Registry                               │   │ │
│   │   │    "Images müssen von registry.internal.com kommen"   │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ ✅ Resource-Limits erforderlich                       │   │ │
│   │   │    "CPU/Memory Limits müssen gesetzt sein"           │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ ✅ Labels erforderlich                                │   │ │
│   │   │    "app und team Labels sind Pflicht"                │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. OPA erklärt

### Was ist OPA?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         OPA                                          │
│                                                                      │
│   OPA = Open Policy Agent                                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickelt von: Styra                                       │ │
│   │   CNCF: Graduated Project                                     │ │
│   │   Lizenz: Apache 2.0                                          │ │
│   │                                                                │ │
│   │   Bekannte Nutzer:                                            │ │
│   │   ├── Netflix                                                 │ │
│   │   ├── Atlassian                                               │ │
│   │   ├── Capital One                                             │ │
│   │   └── Pinterest                                               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Was macht OPA?                                                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. POLICY ENGINE                                            │ │
│   │      Evaluiert Policies gegen Daten                          │ │
│   │      Eingabe: "Darf User X Aktion Y auf Resource Z?"         │ │
│   │      Ausgabe: "Ja" oder "Nein (+ Grund)"                     │ │
│   │                                                                │ │
│   │   2. UNIVERSELL EINSETZBAR                                    │ │
│   │      ├── Kubernetes Admission Control                        │ │
│   │      ├── API Authorization                                   │ │
│   │      ├── Microservice Authorization                          │ │
│   │      ├── Terraform Plan Validation                           │ │
│   │      └── CI/CD Pipeline Gates                                │ │
│   │                                                                │ │
│   │   3. DEKLARATIVE POLICIES                                     │ │
│   │      Policies als Code (Policy-as-Code)                      │ │
│   │      Versioniert in Git                                      │ │
│   │      Überprüfbar und testbar                                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### OPA Funktionsweise

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WIE FUNKTIONIERT OPA?                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │                    ┌─────────────────┐                        │ │
│   │                    │     ANFRAGE     │                        │ │
│   │                    │                 │                        │ │
│   │                    │ "Deployment     │                        │ │
│   │                    │  erstellen"     │                        │ │
│   │                    └────────┬────────┘                        │ │
│   │                             │                                 │ │
│   │                             ▼                                 │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                       OPA                                │ │ │
│   │   │                                                          │ │ │
│   │   │   ┌─────────────────┐   ┌─────────────────────────────┐ │ │ │
│   │   │   │    POLICIES     │   │          DATA               │ │ │ │
│   │   │   │    (Rego)       │   │                             │ │ │ │
│   │   │   │                 │   │ • Anfrage-Details           │ │ │ │
│   │   │   │ "Container      │ + │ • User-Infos               │ │ │ │
│   │   │   │  nicht als      │   │ • Resource-Daten           │ │ │ │
│   │   │   │  Root"          │   │ • Kontext                  │ │ │ │
│   │   │   │                 │   │                             │ │ │ │
│   │   │   └─────────────────┘   └─────────────────────────────┘ │ │ │
│   │   │             │                     │                      │ │ │
│   │   │             └─────────┬───────────┘                      │ │ │
│   │   │                       │                                  │ │ │
│   │   │                       ▼                                  │ │ │
│   │   │              ┌─────────────────┐                        │ │ │
│   │   │              │   ENTSCHEIDUNG   │                        │ │ │
│   │   │              │   allow: false   │                        │ │ │
│   │   │              │   reason: "..."  │                        │ │ │
│   │   │              └─────────────────┘                        │ │ │
│   │   │                                                          │ │ │
│   │   └──────────────────────────────────────────────────────────┘ │ │
│   │                             │                                 │ │
│   │                             ▼                                 │ │
│   │                    ┌─────────────────┐                        │ │
│   │                    │ ❌ ABGELEHNT    │                        │ │
│   │                    │                 │                        │ │
│   │                    │ "Container darf │                        │ │
│   │                    │  nicht als root │                        │ │
│   │                    │  laufen"        │                        │ │
│   │                    └─────────────────┘                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Policy-as-Code

```
┌─────────────────────────────────────────────────────────────────────┐
│                    POLICY-AS-CODE                                    │
│                                                                      │
│   Policies werden wie Code behandelt                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   TRADITIONELL:                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   📋 Word-Dokument: "Security Guidelines v2.1"       │   │ │
│   │   │                                                       │   │ │
│   │   │   Regel 4.2.1:                                       │   │ │
│   │   │   "Container sollen nicht als root laufen"           │   │ │
│   │   │                                                       │   │ │
│   │   │   ❌ Nicht automatisch durchsetzbar                  │   │ │
│   │   │   ❌ Keine Versionierung                             │   │ │
│   │   │   ❌ Keine Tests                                     │   │ │
│   │   │   ❌ Wird oft ignoriert                              │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   MIT OPA:                                                     │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   📄 policies/no-root-containers.rego                │   │ │
│   │   │                                                       │   │ │
│   │   │   package kubernetes.admission                       │   │ │
│   │   │                                                       │   │ │
│   │   │   deny[msg] {                                        │   │ │
│   │   │     input.spec.securityContext.runAsUser == 0        │   │ │
│   │   │     msg := "Container darf nicht als root laufen"    │   │ │
│   │   │   }                                                   │   │ │
│   │   │                                                       │   │ │
│   │   │   ✅ Automatisch durchgesetzt!                       │   │ │
│   │   │   ✅ Versioniert in Git                              │   │ │
│   │   │   ✅ Unit-Tests möglich                              │   │ │
│   │   │   ✅ Code Review für Policy-Änderungen               │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Admission Control

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ADMISSION CONTROL                                 │
│                                                                      │
│   Prüfung BEVOR Resource erstellt wird                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   kubectl apply -f deployment.yaml                            │ │
│   │         │                                                      │ │
│   │         ▼                                                      │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                KUBERNETES API SERVER                     │ │ │
│   │   │                                                          │ │ │
│   │   │   1. Authentication  ✅ "Wer bist du?"                  │ │ │
│   │   │         │                                                │ │ │
│   │   │         ▼                                                │ │ │
│   │   │   2. Authorization   ✅ "Darfst du das prinzipiell?"    │ │ │
│   │   │         │                                                │ │ │
│   │   │         ▼                                                │ │ │
│   │   │   3. Mutating Admission Webhooks                        │ │ │
│   │   │         │   "Füge Standard-Labels hinzu"                │ │ │
│   │   │         ▼                                                │ │ │
│   │   │   4. Validating Admission Webhooks  ← OPA/GATEKEEPER    │ │ │
│   │   │         │   "Entspricht das unseren Policies?"          │ │ │
│   │   │         ▼                                                │ │ │
│   │   │   5. Resource erstellen                                  │ │ │
│   │   │                                                          │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Bei Policy-Verletzung:                                      │ │
│   │   └── Schritt 4 schlägt fehl → Resource wird NICHT erstellt  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. OPA Gatekeeper

### Was ist Gatekeeper?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OPA GATEKEEPER                                    │
│                                                                      │
│   Gatekeeper = OPA spezialisiert für Kubernetes                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   OPA (generisch)                                             │ │
│   │   ├── Kann überall eingesetzt werden                         │ │
│   │   ├── Muss manuell integriert werden                         │ │
│   │   └── Policies als Rego-Dateien                              │ │
│   │                                                                │ │
│   │   ↓ spezialisiert für Kubernetes ↓                           │ │
│   │                                                                │ │
│   │   GATEKEEPER                                                  │ │
│   │   ├── Fertige Kubernetes-Integration                         │ │
│   │   ├── Custom Resources für Policies                          │ │
│   │   ├── Validating Admission Webhook                           │ │
│   │   └── Audit-Funktion für bestehende Resources                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### ConstraintTemplates und Constraints

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CONSTRAINTTEMPLATES + CONSTRAINTS                 │
│                                                                      │
│   Zwei-Stufen-System für Policies                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   STUFE 1: ConstraintTemplate (wiederverwendbar)              │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   apiVersion: templates.gatekeeper.sh/v1              │   │ │
│   │   │   kind: ConstraintTemplate                            │   │ │
│   │   │   metadata:                                            │   │ │
│   │   │     name: k8sallowedrepos                             │   │ │
│   │   │   spec:                                                │   │ │
│   │   │     crd:                                               │   │ │
│   │   │       spec:                                            │   │ │
│   │   │         names:                                         │   │ │
│   │   │           kind: K8sAllowedRepos                       │   │ │
│   │   │         validation:                                    │   │ │
│   │   │           openAPIV3Schema:                            │   │ │
│   │   │             properties:                                │   │ │
│   │   │               repos:                                   │   │ │
│   │   │                 type: array                           │   │ │
│   │   │     targets:                                           │   │ │
│   │   │       - target: admission.k8s.gatekeeper.sh           │   │ │
│   │   │         rego: |                                       │   │ │
│   │   │           package k8sallowedrepos                     │   │ │
│   │   │           violation[{"msg": msg}] {                   │   │ │
│   │   │             container := input.review.object...       │   │ │
│   │   │             not strings.any_prefix_match(             │   │ │
│   │   │               container.image, input.parameters.repos)│   │ │
│   │   │             msg := sprintf("Image %v nicht erlaubt",  │   │ │
│   │   │               [container.image])                      │   │ │
│   │   │           }                                            │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   STUFE 2: Constraint (konkrete Anwendung)                    │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   apiVersion: constraints.gatekeeper.sh/v1beta1       │   │ │
│   │   │   kind: K8sAllowedRepos                               │   │ │
│   │   │   metadata:                                            │   │ │
│   │   │     name: allowed-image-repos                         │   │ │
│   │   │   spec:                                                │   │ │
│   │   │     match:                                             │   │ │
│   │   │       kinds:                                           │   │ │
│   │   │         - apiGroups: [""]                             │   │ │
│   │   │           kinds: ["Pod"]                              │   │ │
│   │   │       namespaces: ["production"]                      │   │ │
│   │   │     parameters:                                        │   │ │
│   │   │       repos:                                           │   │ │
│   │   │         - "registry.internal.com/"                    │   │ │
│   │   │         - "gcr.io/google-containers/"                 │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Rego-Sprache

### Rego Grundlagen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REGO SPRACHE                                      │
│                                                                      │
│   Rego = Die Sprache für OPA Policies                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   GRUNDSTRUKTUR:                                              │ │
│   │                                                                │ │
│   │   package kubernetes.admission                                │ │
│   │                                                                │ │
│   │   # Regel die "true" zurückgibt wenn Bedingungen erfüllt     │ │
│   │   deny[msg] {                                                 │ │
│   │     # Bedingung 1                                             │ │
│   │     input.request.kind.kind == "Deployment"                  │ │
│   │                                                                │ │
│   │     # Bedingung 2                                             │ │
│   │     container := input.request.object.spec.containers[_]     │ │
│   │                                                                │ │
│   │     # Bedingung 3                                             │ │
│   │     container.securityContext.privileged == true             │ │
│   │                                                                │ │
│   │     # Fehlermeldung                                           │ │
│   │     msg := "Privilegierte Container sind verboten"           │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   # Alle Bedingungen müssen erfüllt sein (AND)               │ │
│   │   # Mehrere deny-Blöcke → alle werden geprüft               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Rego Beispiele

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REGO BEISPIELE                                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   BEISPIEL 1: Keine Root Container                           │ │
│   │                                                                │ │
│   │   deny[msg] {                                                 │ │
│   │     container := input.request.object.spec.containers[_]     │ │
│   │     container.securityContext.runAsUser == 0                 │ │
│   │     msg := sprintf("Container %v läuft als root",            │ │
│   │       [container.name])                                       │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   BEISPIEL 2: Resource Limits erforderlich                   │ │
│   │                                                                │ │
│   │   deny[msg] {                                                 │ │
│   │     container := input.request.object.spec.containers[_]     │ │
│   │     not container.resources.limits.memory                    │ │
│   │     msg := sprintf("Container %v hat kein Memory-Limit",     │ │
│   │       [container.name])                                       │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   deny[msg] {                                                 │ │
│   │     container := input.request.object.spec.containers[_]     │ │
│   │     not container.resources.limits.cpu                       │ │
│   │     msg := sprintf("Container %v hat kein CPU-Limit",        │ │
│   │       [container.name])                                       │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   BEISPIEL 3: Erlaubte Image-Registries                      │ │
│   │                                                                │ │
│   │   allowed_registries := [                                     │ │
│   │     "registry.internal.com/",                                │ │
│   │     "gcr.io/google-containers/"                              │ │
│   │   ]                                                            │ │
│   │                                                                │ │
│   │   deny[msg] {                                                 │ │
│   │     container := input.request.object.spec.containers[_]     │ │
│   │     not image_allowed(container.image)                       │ │
│   │     msg := sprintf("Image %v nicht von erlaubter Registry",  │ │
│   │       [container.image])                                      │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   image_allowed(image) {                                      │ │
│   │     startswith(image, allowed_registries[_])                 │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. OPA auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    GATEKEEPER AUF KUBERNETES                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: gatekeeper-system                │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                                                        │  │ │
│   │   │   Deployment: gatekeeper-controller-manager            │  │ │
│   │   │   ┌────────────────────────────────────────────────┐  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   │  Pod: gatekeeper-controller-manager-xxx       │  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   │  • Validating Webhook empfängt Requests       │  │  │ │
│   │   │   │  • Führt Rego-Policies aus                    │  │  │ │
│   │   │   │  • Gibt Approve/Deny zurück                   │  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   └────────────────────────────────────────────────┘  │  │ │
│   │   │                                                        │  │ │
│   │   │   Deployment: gatekeeper-audit                         │  │ │
│   │   │   ┌────────────────────────────────────────────────┐  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   │  Pod: gatekeeper-audit-xxx                    │  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   │  • Prüft BESTEHENDE Resources                 │  │  │ │
│   │   │   │  • Findet Policy-Violations                   │  │  │ │
│   │   │   │  • Periodischer Scan                          │  │  │ │
│   │   │   │                                                │  │  │ │
│   │   │   └────────────────────────────────────────────────┘  │  │ │
│   │   │                                                        │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    ValidatingWebhookConfiguration             │ │
│   │                                                                │ │
│   │   Registriert bei Kubernetes API Server:                     │ │
│   │   "Bei CREATE/UPDATE von Pods, Deployments, etc.             │ │
│   │    → Schicke Request an gatekeeper-webhook-service"          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Anwendungsfälle

### Security Policies

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE: SECURITY                                │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   TYPISCHE SECURITY POLICIES:                                 │ │
│   │                                                                │ │
│   │   Container Security:                                         │ │
│   │   ├── ❌ Container als root                                   │ │
│   │   ├── ❌ Privilegierte Container                              │ │
│   │   ├── ❌ hostNetwork: true                                    │ │
│   │   ├── ❌ hostPID: true                                        │ │
│   │   └── ✅ readOnlyRootFilesystem: true                        │ │
│   │                                                                │ │
│   │   Image Security:                                             │ │
│   │   ├── ❌ Images von fremden Registries                       │ │
│   │   ├── ❌ :latest Tag                                          │ │
│   │   └── ✅ Nur signierte Images                                │ │
│   │                                                                │ │
│   │   Network Security:                                           │ │
│   │   ├── ✅ NetworkPolicy für jeden Namespace                   │ │
│   │   └── ❌ Services mit LoadBalancer ohne Annotation           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Compliance Policies

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE: COMPLIANCE                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   LABELING & ORGANIZATION:                                    │ │
│   │                                                                │ │
│   │   ✅ Pflicht-Labels:                                          │ │
│   │   ├── app: (Anwendungsname)                                  │ │
│   │   ├── team: (verantwortliches Team)                          │ │
│   │   ├── environment: (dev/staging/prod)                        │ │
│   │   └── cost-center: (Kostenstelle)                            │ │
│   │                                                                │ │
│   │   RESOURCE MANAGEMENT:                                        │ │
│   │                                                                │ │
│   │   ✅ Pflicht für alle Pods:                                   │ │
│   │   ├── resources.requests.cpu                                 │ │
│   │   ├── resources.requests.memory                              │ │
│   │   ├── resources.limits.cpu                                   │ │
│   │   └── resources.limits.memory                                │ │
│   │                                                                │ │
│   │   ❌ Limits dürfen nicht überschreiten:                       │ │
│   │   ├── CPU: 4 Cores                                           │ │
│   │   └── Memory: 8Gi                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 8. Workflow-Ablauf

### OPA/Gatekeeper Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    OPA DEPLOYMENT WORKFLOW                               │
│                                                                          │
│   Voraussetzungen:                                                       │
│   └── Foundation Pipeline abgeschlossen (EKS Cluster)                   │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider initialisieren                        │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      └── EKS Cluster Name + Endpoint                              │ │
│   │                                                                    │ │
│   │   3. Gatekeeper deployen:                                         │ │
│   │      └── Helm Chart: gatekeeper/gatekeeper                        │ │
│   │                                                                    │ │
│   │   4. ConstraintTemplates deployen:                                │ │
│   │      ├── K8sAllowedRepos (Image Registry)                        │ │
│   │      ├── K8sRequiredLabels (Pflicht-Labels)                      │ │
│   │      ├── K8sContainerLimits (Resource Limits)                    │ │
│   │      ├── K8sBlockPrivileged (Privileged verbieten)               │ │
│   │      └── K8sDisallowRoot (Root verbieten)                        │ │
│   │                                                                    │ │
│   │   5. Constraints deployen:                                        │ │
│   │      └── Konkrete Anwendung der Templates                        │ │
│   │                                                                    │ │
│   │   6. SSM Parameter schreiben:                                     │ │
│   │      └── /env/riai/opa/installed = true                          │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~5 Minuten                                       │
│                                                                          │
│   HINWEIS: Policies initial im "warn" oder "dryrun" Modus              │
│            deployen, dann nach Validierung auf "deny" umschalten!       │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 9. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Admission Control** | Kubernetes-Mechanismus zur Request-Validierung |
| **Constraint** | Konkrete Policy-Instanz mit Parametern |
| **ConstraintTemplate** | Wiederverwendbare Policy-Vorlage |
| **Gatekeeper** | OPA-Integration für Kubernetes |
| **Mutation** | Automatisches Ändern von Resources |
| **OPA** | Open Policy Agent |
| **Policy** | Regel die durchgesetzt wird |
| **Policy-as-Code** | Policies als versionierter Code |
| **Rego** | Policy-Sprache für OPA |
| **Validation** | Prüfung ob Resource Policy entspricht |
| **Violation** | Policy-Verletzung |

---

## Weiterführende Dokumentation

- [OPA Documentation](https://www.openpolicyagent.org/docs/)
- [Gatekeeper Documentation](https://open-policy-agent.github.io/gatekeeper/)
- [Rego Playground](https://play.openpolicyagent.org/)
- [Gatekeeper Policy Library](https://open-policy-agent.github.io/gatekeeper-library/)

---

*Erstellt: März 2026*  
*Modul: `aws/opa/`*  
*Workflow: `ot_opa_aws_deployment.yml`*
