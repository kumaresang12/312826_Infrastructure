# KEDA-Modul: Event-driven Autoscaling

Diese Dokumentation erklärt das KEDA-Modul, das ereignisbasierte Skalierung für Kubernetes ermöglicht. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Autoscaling?](#1-einführung-was-ist-autoscaling)
2. [KEDA erklärt](#2-keda-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Scaler-Typen](#4-scaler-typen)
5. [KEDA auf Kubernetes](#5-keda-auf-kubernetes)
6. [Beispiele](#6-beispiele)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Was ist Autoscaling?

### Das Problem: Fixe Ressourcen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OHNE AUTOSCALING                                  │
│                                                                      │
│   Szenario: E-Commerce Shop                                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   NORMALE TAGE:                                                │ │
│   │                                                                │ │
│   │   3 Pods konstant  │ Last 10%   │ 90% Verschwendung!          │ │
│   │   ┌───┐ ┌───┐ ┌───┐           │                                │ │
│   │   │▓░░│ │▓░░│ │▓░░│           │ Zahlen für ungenutzte         │ │
│   │   │░░░│ │░░░│ │░░░│           │ Ressourcen                     │ │
│   │   └───┘ └───┘ └───┘           │                                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   BLACK FRIDAY:                                                │ │
│   │                                                                │ │
│   │   3 Pods konstant  │ Last 500%  │ System bricht zusammen!     │ │
│   │   ┌───┐ ┌───┐ ┌───┐                                           │ │
│   │   │▓▓▓│ │▓▓▓│ │▓▓▓│  ← Alle überlastet!                       │ │
│   │   │▓▓▓│ │▓▓▓│ │▓▓▓│                                           │ │
│   │   └───┘ └───┘ └───┘                                           │ │
│   │                     ⚠️ Kunden warten, kaufen woanders         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Autoscaling

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MIT AUTOSCALING                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   NORMALE TAGE:                                                │ │
│   │                                                                │ │
│   │   1 Pod            │ Last passend │ Kosteneffizient!          │ │
│   │   ┌───┐                                                       │ │
│   │   │▓░░│            │                                          │ │
│   │   │░░░│            │                                          │ │
│   │   └───┘            │                                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   BLACK FRIDAY:                                                │ │
│   │                                                                │ │
│   │   10 Pods          │ Last verteilt │ Alle Kunden happy!       │ │
│   │   ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ ┌───┐ │
│   │   │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░│ │▓░░││ │
│   │   └───┘ └───┘ └───┘ └───┘ └───┘ └───┘ └───┘ └───┘ └───┘ └───┘│ │
│   │                                                                │ │
│   │   → Automatisch mehr Pods bei mehr Last!                      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### HPA vs. KEDA

```
┌─────────────────────────────────────────────────────────────────────┐
│                    HPA vs. KEDA                                      │
│                                                                      │
│   HPA (Horizontal Pod Autoscaler) = Kubernetes-Standard             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   HPA kann skalieren basierend auf:                           │ │
│   │   ├── CPU-Auslastung                                          │ │
│   │   └── Memory-Auslastung                                       │ │
│   │                                                                │ │
│   │   Das war's! 😕                                                │ │
│   │                                                                │ │
│   │   Problem 1: Kafka Queue hat 1000 Nachrichten?                │ │
│   │              → HPA weiß nichts davon!                         │ │
│   │                                                                │ │
│   │   Problem 2: Keine Nachrichten?                               │ │
│   │              → HPA kann nicht auf 0 skalieren!                │ │
│   │              → Mindestens 1 Pod läuft immer                   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   KEDA = Kubernetes Event-Driven Autoscaling                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   KEDA kann skalieren basierend auf:                          │ │
│   │   ├── CPU/Memory (wie HPA)                                    │ │
│   │   ├── Kafka Queue-Länge                                       │ │
│   │   ├── RabbitMQ Messages                                       │ │
│   │   ├── AWS SQS Queue                                           │ │
│   │   ├── PostgreSQL Query Ergebnis                               │ │
│   │   ├── Prometheus Metriken                                     │ │
│   │   ├── Cron (zeitbasiert)                                      │ │
│   │   ├── HTTP Requests                                           │ │
│   │   └── 60+ weitere Scaler!                                     │ │
│   │                                                                │ │
│   │   UND: Kann auf 0 Pods skalieren! 🎉                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. KEDA erklärt

### Was ist KEDA?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         KEDA                                         │
│                                                                      │
│   Kubernetes Event-Driven Autoscaling                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickelt von: Microsoft & Red Hat                         │ │
│   │   CNCF: Graduated Project                                     │ │
│   │   Lizenz: Apache 2.0                                          │ │
│   │   Bekannte Nutzer: Alibaba, Bloomberg, Zapier                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Was macht KEDA?                                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. SKALIERT basierend auf Events/Metriken                   │ │
│   │      "Kafka hat 1000 Messages? → 10 Pods starten"            │ │
│   │                                                                │ │
│   │   2. SKALIERT AUF NULL                                        │ │
│   │      "Keine Events? → Alle Pods stoppen"                      │ │
│   │      → Spart Kosten!                                          │ │
│   │                                                                │ │
│   │   3. AKTIVIERT Pods bei Events                                │ │
│   │      "Erste Nachricht kommt → Pod startet automatisch"        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Wie funktioniert KEDA?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KEDA ARCHITEKTUR                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │                    ┌─────────────────────┐                     │ │
│   │                    │    Event Source     │                     │ │
│   │                    │    (z.B. Kafka)     │                     │ │
│   │                    └──────────┬──────────┘                     │ │
│   │                               │                                │ │
│   │                               │ Metriken (Queue-Länge)         │ │
│   │                               ▼                                │ │
│   │                    ┌─────────────────────┐                     │ │
│   │                    │       KEDA          │                     │ │
│   │                    │                     │                     │ │
│   │                    │  ┌───────────────┐  │                     │ │
│   │                    │  │  Scaler       │  │ "Hole Metriken"     │ │
│   │                    │  │  (Kafka)      │  │                     │ │
│   │                    │  └───────────────┘  │                     │ │
│   │                    │         │           │                     │ │
│   │                    │         ▼           │                     │ │
│   │                    │  ┌───────────────┐  │                     │ │
│   │                    │  │  Berechne     │  │ "1000 Msgs /        │ │
│   │                    │  │  Pod-Anzahl   │  │  100 pro Pod        │ │
│   │                    │  └───────────────┘  │  = 10 Pods"         │ │
│   │                    │                     │                     │ │
│   │                    └──────────┬──────────┘                     │ │
│   │                               │                                │ │
│   │                               │ Skaliere!                      │ │
│   │                               ▼                                │ │
│   │                    ┌─────────────────────┐                     │ │
│   │                    │    Kubernetes       │                     │ │
│   │                    │    Deployment       │                     │ │
│   │                    │                     │                     │ │
│   │                    │   ┌───┐ ┌───┐ ┌───┐ │                     │ │
│   │                    │   │Pod│ │Pod│ │...│ │  10 Pods           │ │
│   │                    │   └───┘ └───┘ └───┘ │                     │ │
│   │                    └─────────────────────┘                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### ScaledObject

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SCALEDOBJECT                                      │
│                                                                      │
│   ScaledObject = Die Konfiguration für KEDA                         │
│   "Wie soll dieses Deployment skaliert werden?"                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   apiVersion: keda.sh/v1alpha1                                 │ │
│   │   kind: ScaledObject                                           │ │
│   │   metadata:                                                    │ │
│   │     name: order-processor-scaler                               │ │
│   │   spec:                                                        │ │
│   │     scaleTargetRef:                                            │ │
│   │       name: order-processor      # Deployment-Name             │ │
│   │                                                                │ │
│   │     minReplicaCount: 0           # Auf 0 skalieren!            │ │
│   │     maxReplicaCount: 100         # Maximum                     │ │
│   │                                                                │ │
│   │     pollingInterval: 30          # Alle 30 Sek. prüfen         │ │
│   │     cooldownPeriod: 300          # 5 Min. warten vor Scale-Down│ │
│   │                                                                │ │
│   │     triggers:                    # Worauf reagieren?           │ │
│   │       - type: kafka                                            │ │
│   │         metadata:                                              │ │
│   │           bootstrapServers: kafka:9092                         │ │
│   │           topic: orders                                        │ │
│   │           consumerGroup: order-processor                       │ │
│   │           lagThreshold: "100"    # 100 Msgs pro Pod           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Ergebnis:                                                         │
│   - 0 Messages → 0 Pods (spart Geld!)                               │
│   - 100 Messages → 1 Pod                                            │
│   - 500 Messages → 5 Pods                                           │
│   - 10.000 Messages → 100 Pods (Maximum)                            │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### ScaledJob

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SCALEDJOB                                         │
│                                                                      │
│   ScaledJob = Für Jobs statt Deployments                            │
│   "Starte einen Job pro Message"                                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   SCALEDOBJECT                    SCALEDJOB                    │ │
│   │   (für Deployments)               (für Jobs)                   │ │
│   │                                                                │ │
│   │   ┌─────────────────┐            ┌─────────────────┐          │ │
│   │   │  Deployment     │            │  Job Template   │          │ │
│   │   │                 │            │                 │          │ │
│   │   │  Pod läuft      │            │  Job läuft,     │          │ │
│   │   │  dauerhaft,     │            │  beendet sich,  │          │ │
│   │   │  verarbeitet    │            │  neuer Job      │          │ │
│   │   │  viele Msgs     │            │  pro Msg/Batch  │          │ │
│   │   │                 │            │                 │          │ │
│   │   └─────────────────┘            └─────────────────┘          │ │
│   │                                                                │ │
│   │   Gut für:                       Gut für:                      │ │
│   │   - Stream Processing            - Batch Jobs                  │ │
│   │   - Dauerlaufende Worker         - Einmalige Aufgaben         │ │
│   │   - Schnelle Verarbeitung        - Lange Verarbeitung         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### TriggerAuthentication

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TRIGGERAUTHENTICATION                             │
│                                                                      │
│   Credentials für den Zugriff auf Event-Quellen                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   apiVersion: keda.sh/v1alpha1                                 │ │
│   │   kind: TriggerAuthentication                                  │ │
│   │   metadata:                                                    │ │
│   │     name: kafka-auth                                           │ │
│   │   spec:                                                        │ │
│   │     secretTargetRef:                                           │ │
│   │       - parameter: sasl_username                               │ │
│   │         name: kafka-credentials                                │ │
│   │         key: username                                          │ │
│   │       - parameter: sasl_password                               │ │
│   │         name: kafka-credentials                                │ │
│   │         key: password                                          │ │
│   │                                                                │ │
│   │   # Referenzieren im ScaledObject:                             │ │
│   │   triggers:                                                    │ │
│   │     - type: kafka                                              │ │
│   │       authenticationRef:                                       │ │
│   │         name: kafka-auth                                       │ │
│   │       metadata:                                                │ │
│   │         ...                                                    │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Scaler-Typen

### Beliebte Scaler

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KEDA SCALER                                       │
│                                                                      │
│   KEDA unterstützt 60+ Scaler. Hier die wichtigsten:               │
│                                                                      │
│   MESSAGE QUEUES:                                                   │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │   Kafka     │  │  RabbitMQ   │  │  AWS SQS    │           │ │
│   │   │             │  │             │  │             │           │ │
│   │   │ Lag-basiert │  │ Queue-Länge │  │ Queue-Länge │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │  Azure SB   │  │   Redis     │  │   NATS      │           │ │
│   │   │             │  │  (Streams)  │  │  JetStream  │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   DATENBANKEN:                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │ PostgreSQL  │  │    MySQL    │  │   MongoDB   │           │ │
│   │   │             │  │             │  │             │           │ │
│   │   │SQL Query →  │  │SQL Query →  │  │ Collection  │           │ │
│   │   │Anzahl Rows  │  │Anzahl Rows  │  │ Count       │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   │   Beispiel: "SELECT COUNT(*) FROM jobs WHERE status='pending'"│ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   METRIKEN:                                                         │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │ Prometheus  │  │  Datadog    │  │ CloudWatch  │           │ │
│   │   │             │  │             │  │             │           │ │
│   │   │ Beliebige   │  │ Custom      │  │ AWS         │           │ │
│   │   │ PromQL      │  │ Metrics     │  │ Metrics     │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   SONSTIGE:                                                         │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │    Cron     │  │    HTTP     │  │    CPU      │           │ │
│   │   │             │  │             │  │   (wie HPA) │           │ │
│   │   │ Zeitbasiert │  │Request Rate │  │             │           │ │
│   │   │ "Mo-Fr 9-17"│  │             │  │             │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. KEDA auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KEDA AUF KUBERNETES                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: keda                             │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              KEDA OPERATOR                              │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────────────────────────────────────────────┐ │  │ │
│   │   │   │                 keda-operator                     │ │  │ │
│   │   │   │                                                   │ │  │ │
│   │   │   │  - Beobachtet ScaledObject/ScaledJob             │ │  │ │
│   │   │   │  - Verwaltet HPA für jedes ScaledObject          │ │  │ │
│   │   │   │  - Reagiert auf Skalierungsentscheidungen        │ │  │ │
│   │   │   │                                                   │ │  │ │
│   │   │   └──────────────────────────────────────────────────┘ │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────────────────────────────────────────────┐ │  │ │
│   │   │   │            keda-metrics-apiserver                 │ │  │ │
│   │   │   │                                                   │ │  │ │
│   │   │   │  - Stellt Metriken für Kubernetes bereit         │ │  │ │
│   │   │   │  - Holt Metriken von Event-Quellen               │ │  │ │
│   │   │   │  - Kommuniziert mit Scalern                      │ │  │ │
│   │   │   │                                                   │ │  │ │
│   │   │   └──────────────────────────────────────────────────┘ │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    ANDERE NAMESPACES                           │ │
│   │                                                                │ │
│   │   ScaledObject ──────► keda-operator ──────► HPA ──────► Pods │ │
│   │   (Custom Resource)     (erstellt)           (verwaltet)       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Scale-to-Zero Mechanismus

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SCALE-TO-ZERO                                     │
│                                                                      │
│   KEDA's Superpower: Von 0 auf N und zurück                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Zeit ──────────────────────────────────────────────────────►│ │
│   │                                                                │ │
│   │   Pods                                                         │ │
│   │    5 │                          ████                          │ │
│   │    4 │                         █████                          │ │
│   │    3 │                        ██████                          │ │
│   │    2 │                  █████████████                         │ │
│   │    1 │      █████████████████████████████████                 │ │
│   │    0 │██████                               ████████████████   │ │
│   │      └───────────────────────────────────────────────────────│ │
│   │           ↑                     ↑                  ↑          │ │
│   │       Keine Events         Peak Load          Ruhig          │ │
│   │       → 0 Pods!            → 5 Pods           → 0 Pods       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Ablauf beim Scale-from-Zero:                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. Erste Nachricht kommt in Kafka                           │ │
│   │      │                                                         │ │
│   │      ▼                                                         │ │
│   │   2. KEDA pollt Metriken (alle 30 Sek.)                       │ │
│   │      Sieht: lag > 0                                           │ │
│   │      │                                                         │ │
│   │      ▼                                                         │ │
│   │   3. KEDA aktiviert Deployment                                │ │
│   │      Setzt replicas: 0 → 1                                    │ │
│   │      │                                                         │ │
│   │      ▼                                                         │ │
│   │   4. Pod startet, beginnt Verarbeitung                        │ │
│   │      │                                                         │ │
│   │      ▼                                                         │ │
│   │   5. Mehr Messages? → Mehr Pods!                              │ │
│   │                                                                │ │
│   │   Latenz: ~30-60 Sekunden (pollingInterval + Pod-Start)      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Beispiele

### Kafka Consumer skalieren

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: order-processor-scaler
  namespace: orders
spec:
  scaleTargetRef:
    name: order-processor
  
  minReplicaCount: 0        # Auf 0 skalieren wenn idle
  maxReplicaCount: 50       # Maximum 50 Pods
  pollingInterval: 15       # Alle 15 Sekunden prüfen
  cooldownPeriod: 300       # 5 Min. warten vor Scale-Down
  
  triggers:
    - type: kafka
      metadata:
        bootstrapServers: kafka.kafka.svc.cluster.local:9092
        consumerGroup: order-processor
        topic: orders
        lagThreshold: "50"  # 50 Messages pro Pod
```

### Cron-basierte Skalierung

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: business-hours-scaler
spec:
  scaleTargetRef:
    name: web-app
  
  triggers:
    # Werktags 9-17 Uhr: Mehr Pods
    - type: cron
      metadata:
        timezone: Europe/Berlin
        start: 0 9 * * 1-5     # Mo-Fr 9:00
        end: 0 17 * * 1-5      # Mo-Fr 17:00
        desiredReplicas: "10"
    
    # Außerhalb: Weniger Pods
    - type: cron
      metadata:
        timezone: Europe/Berlin
        start: 0 17 * * 1-5
        end: 0 9 * * 1-5
        desiredReplicas: "2"
```

### PostgreSQL Query-basiert

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: job-processor-scaler
spec:
  scaleTargetRef:
    name: job-processor
  
  triggers:
    - type: postgresql
      metadata:
        host: postgres.db.svc.cluster.local
        port: "5432"
        userName: keda_user
        dbName: jobs_db
        sslmode: require
        query: "SELECT COUNT(*) FROM jobs WHERE status = 'pending'"
        targetQueryValue: "10"  # 10 pending jobs pro Pod
      authenticationRef:
        name: postgres-auth
```

---

## 7. Workflow-Ablauf

### KEDA Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    KEDA DEPLOYMENT WORKFLOW                              │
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
│   │   3. KEDA Operator deployen:                                      │ │
│   │      └── Helm Chart: kedacore/keda                                │ │
│   │                                                                    │ │
│   │   4. TriggerAuthentications erstellen:                            │ │
│   │      ├── kafka-auth (für Kafka Scaler)                            │ │
│   │      ├── postgres-auth (für PostgreSQL Scaler)                    │ │
│   │      └── prometheus-auth (für Prometheus Scaler)                  │ │
│   │                                                                    │ │
│   │   5. SSM Parameter schreiben:                                     │ │
│   │      └── /env/riai/keda/installed = true                          │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~3-5 Minuten                                     │
│                                                                          │
│   HINWEIS: ScaledObjects werden von den jeweiligen                      │
│            Anwendungs-Pipelines erstellt!                               │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Cooldown Period** | Wartezeit vor dem Scale-Down |
| **HPA** | Horizontal Pod Autoscaler (Kubernetes-Standard) |
| **Lag** | Anzahl unverarbeiteter Nachrichten in einer Queue |
| **Polling Interval** | Wie oft KEDA Metriken abfragt |
| **Scale-to-Zero** | Reduzieren auf 0 Pods bei Inaktivität |
| **ScaledJob** | KEDA-Resource für Job-Skalierung |
| **ScaledObject** | KEDA-Resource für Deployment-Skalierung |
| **Scaler** | Plugin das Metriken von einer Quelle holt |
| **Trigger** | Event-Quelle die Skalierung auslöst |
| **TriggerAuth** | Credentials für Scaler-Zugriff |

---

## Weiterführende Dokumentation

- [KEDA Documentation](https://keda.sh/docs/)
- [KEDA Scalers](https://keda.sh/docs/scalers/)
- [KEDA GitHub](https://github.com/kedacore/keda)

---

*Erstellt: März 2026*  
*Modul: `aws/keda/`*  
*Workflow: `ot_keda_aws_deployment.yml`*
