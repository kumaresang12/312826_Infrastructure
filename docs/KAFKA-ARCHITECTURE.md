# Kafka-Modul: Verteilte Streaming-Plattform

Diese Dokumentation erklärt das Kafka-Modul, das eine hochverfügbare Messaging-Plattform auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Message Broker](#1-einführung-message-broker)
2. [Kafka erklärt](#2-kafka-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [Kafka auf Kubernetes](#5-kafka-auf-kubernetes)
6. [Use Cases](#6-use-cases)
7. [Vergleich mit anderen Systemen](#7-vergleich-mit-anderen-systemen)
8. [Workflow-Ablauf](#8-workflow-ablauf)
9. [Glossar](#9-glossar)

---

## 1. Einführung: Message Broker

### Das Problem: Direkte Kommunikation

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OHNE MESSAGE BROKER                               │
│                                                                      │
│   Jeder Service muss jeden anderen kennen:                          │
│                                                                      │
│   ┌─────────────┐           ┌─────────────┐                         │
│   │   Order     │ ─────────► │  Inventory  │                         │
│   │   Service   │ ─────────► │  Service    │                         │
│   └──────┬──────┘           └─────────────┘                         │
│          │                                                           │
│          ├──────────────────────────────────►┌─────────────┐        │
│          │                                   │  Shipping   │        │
│          │                                   │  Service    │        │
│          │                                   └─────────────┘        │
│          │                                                           │
│          └──────────────────────────────────►┌─────────────┐        │
│                                              │  Billing    │        │
│                                              │  Service    │        │
│                                              └─────────────┘        │
│                                                                      │
│   Probleme:                                                          │
│   - Enge Kopplung: Jeder kennt jeden                                │
│   - Ausfälle: Wenn Inventory offline → Order wartet/scheitert       │
│   - Skalierung: Jeder neue Service braucht Änderungen überall       │
│   - Last: Inventory kann überlastet werden                          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Message Broker

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MIT MESSAGE BROKER                                │
│                                                                      │
│   Services kommunizieren über einen zentralen Vermittler:           │
│                                                                      │
│   ┌─────────────┐                                                   │
│   │   Order     │                                                   │
│   │   Service   │ ──► "Neue Bestellung erstellt"                    │
│   └─────────────┘            │                                       │
│                              │                                       │
│                              ▼                                       │
│                    ┌───────────────────┐                            │
│                    │   MESSAGE BROKER  │                            │
│                    │                   │                            │
│                    │   ┌───────────┐   │                            │
│                    │   │ orders    │   │                            │
│                    │   │ topic     │   │                            │
│                    │   └───────────┘   │                            │
│                    │                   │                            │
│                    └──────────┬────────┘                            │
│                               │                                      │
│              ┌────────────────┼────────────────┐                    │
│              │                │                │                    │
│              ▼                ▼                ▼                    │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                │
│   │  Inventory  │  │  Shipping   │  │  Billing    │                │
│   │  Service    │  │  Service    │  │  Service    │                │
│   └─────────────┘  └─────────────┘  └─────────────┘                │
│                                                                      │
│   Vorteile:                                                          │
│   - Entkopplung: Services kennen nur den Broker                     │
│   - Ausfallsicher: Nachrichten werden gepuffert                     │
│   - Skalierbar: Neue Consumer jederzeit hinzufügbar                │
│   - Lastausgleich: Nachrichten werden verteilt                      │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. Kafka erklärt

### Was ist Apache Kafka?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         APACHE KAFKA                                 │
│                                                                      │
│   "Eine verteilte Streaming-Plattform"                              │
│                                                                      │
│   Entwickelt bei LinkedIn, jetzt Open Source (Apache Foundation)    │
│   Bekannte Nutzer: Netflix, Uber, LinkedIn, Spotify, Airbnb        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Was Kafka NICHT ist:           Was Kafka IST:               │ │
│   │                                                                │ │
│   │   ❌ Normale Queue              ✅ Distributed Log             │ │
│   │   ❌ RabbitMQ-Ersatz            ✅ Event Streaming Platform    │ │
│   │   ❌ Datenbank                  ✅ Dauerhafter Nachrichtenspeicher│
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Kernprinzip: Kafka speichert Nachrichten dauerhaft als Log       │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Zeit ─────────────────────────────────────────────────────►  │ │
│   │                                                                │ │
│   │   │  Msg 1  │  Msg 2  │  Msg 3  │  Msg 4  │  Msg 5  │  ...   │ │
│   │   └─────────┴─────────┴─────────┴─────────┴─────────┴──────── │ │
│   │   ▲                                       ▲         ▲         │ │
│   │   │                                       │         │         │ │
│   │   Consumer A liest                Consumer B    Neue Msg      │ │
│   │   von Anfang                      liest hier    wird hier     │ │
│   │                                                 angehängt     │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   = Nachrichten bleiben erhalten, auch nachdem sie gelesen wurden!  │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Kafka vs. Traditionelle Queue

```
┌─────────────────────────────────────────────────────────────────────┐
│                    QUEUE vs. KAFKA                                   │
│                                                                      │
│   TRADITIONELLE QUEUE (z.B. RabbitMQ):                              │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Nachricht wird abgeholt → Nachricht ist weg                 │ │
│   │                                                                │ │
│   │   [Msg 1] [Msg 2] [Msg 3]                                      │ │
│   │       │                                                        │ │
│   │       ▼                                                        │ │
│   │   Consumer holt ab                                             │ │
│   │       │                                                        │ │
│   │       ▼                                                        │ │
│   │   [     ] [Msg 2] [Msg 3]  ← Msg 1 ist gelöscht               │ │
│   │                                                                │ │
│   │   + Einfach                                                    │ │
│   │   - Nachricht kann nur einmal gelesen werden                  │ │
│   │   - Kein "Replay" möglich                                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   KAFKA:                                                             │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Nachricht bleibt erhalten → Jeder kann sie lesen            │ │
│   │                                                                │ │
│   │   [Msg 1] [Msg 2] [Msg 3] [Msg 4] [Msg 5]                     │ │
│   │       │       │                       │                        │ │
│   │       │       │                       └── Producer schreibt   │ │
│   │       │       │                           neue Nachrichten    │ │
│   │       │       │                                               │ │
│   │       │       └── Consumer B liest hier (Offset 2)            │ │
│   │       │                                                        │ │
│   │       └── Consumer A liest hier (Offset 1)                    │ │
│   │                                                                │ │
│   │   + Mehrere Consumer können dieselbe Nachricht lesen          │ │
│   │   + "Time Travel": Von Anfang an neu lesen möglich            │ │
│   │   + Nachrichten bleiben X Tage (konfigurierbar)               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Topics und Partitionen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TOPICS UND PARTITIONEN                            │
│                                                                      │
│   TOPIC = Kategorie für Nachrichten                                 │
│   Wie ein Kanal oder ein Ordner                                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    Topic: "orders"                             │ │
│   │                                                                │ │
│   │   Partition 0:  [Order1] [Order4] [Order7] [Order10]          │ │
│   │                                                                │ │
│   │   Partition 1:  [Order2] [Order5] [Order8] [Order11]          │ │
│   │                                                                │ │
│   │   Partition 2:  [Order3] [Order6] [Order9] [Order12]          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   PARTITION = Unterteilung eines Topics                             │
│                                                                      │
│   Warum Partitionen?                                                │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. PARALLELITÄT                                              │ │
│   │      - Mehr Partitionen = Mehr parallele Consumer             │ │
│   │      - 3 Partitionen → max. 3 Consumer gleichzeitig           │ │
│   │                                                                │ │
│   │   2. SKALIERUNG                                                │ │
│   │      - Partitionen können auf verschiedene Server verteilt    │ │
│   │      - Mehr Partitionen = Mehr Durchsatz                      │ │
│   │                                                                │ │
│   │   3. ORDNUNG                                                   │ │
│   │      - Innerhalb einer Partition: Strenge Reihenfolge         │ │
│   │      - Über Partitionen hinweg: Keine garantierte Reihenfolge │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Producer und Consumer

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PRODUCER UND CONSUMER                             │
│                                                                      │
│   PRODUCER = Schreibt Nachrichten in Topics                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Order Service (Producer)                                     │ │
│   │        │                                                       │ │
│   │        │  Nachricht: {                                         │ │
│   │        │    "orderId": "123",                                  │ │
│   │        │    "customer": "Max",                                 │ │
│   │        │    "amount": 99.99                                    │ │
│   │        │  }                                                    │ │
│   │        │                                                       │ │
│   │        ▼                                                       │ │
│   │   ┌────────────────────────────────┐                          │ │
│   │   │    Topic: "orders"             │                          │ │
│   │   │    Partition: (nach Key)       │                          │ │
│   │   └────────────────────────────────┘                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   CONSUMER = Liest Nachrichten aus Topics                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌────────────────────────────────┐                          │ │
│   │   │    Topic: "orders"             │                          │ │
│   │   │    Partition 0, Offset 42      │                          │ │
│   │   └────────────────┬───────────────┘                          │ │
│   │                    │                                           │ │
│   │                    ▼                                           │ │
│   │   Billing Service (Consumer)                                   │ │
│   │        │                                                       │ │
│   │        │  "Aha, Order 123 für 99.99€ - Rechnung erstellen"    │ │
│   │        │                                                       │ │
│   │        ▼                                                       │ │
│   │   Offset 43 merken (nächste Nachricht)                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Consumer Groups

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CONSUMER GROUPS                                   │
│                                                                      │
│   Consumer Group = Gruppe von Consumern die zusammenarbeiten        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    Topic: "orders"                             │ │
│   │                                                                │ │
│   │   Partition 0 ──┐                                             │ │
│   │   Partition 1 ──┼──────►  Consumer Group "billing"            │ │
│   │   Partition 2 ──┘         ┌─────────────────────────────────┐  │ │
│   │                           │                                  │  │ │
│   │                           │  Consumer 1 ◄── Partition 0      │  │ │
│   │                           │  Consumer 2 ◄── Partition 1      │  │ │
│   │                           │  Consumer 3 ◄── Partition 2      │  │ │
│   │                           │                                  │  │ │
│   │                           └─────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   Partition 0 ──┐                                             │ │
│   │   Partition 1 ──┼──────►  Consumer Group "analytics"          │ │
│   │   Partition 2 ──┘         ┌─────────────────────────────────┐  │ │
│   │                           │                                  │  │ │
│   │                           │  Consumer 1 ◄── Partition 0, 1   │  │ │
│   │                           │  Consumer 2 ◄── Partition 2      │  │ │
│   │                           │                                  │  │ │
│   │                           └─────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Wichtige Regeln:                                                   │
│   1. Eine Partition → nur ein Consumer pro Group                    │
│   2. Mehr Consumer als Partitionen → überschüssige Consumer idle   │
│   3. Verschiedene Groups → bekommen ALLE Nachrichten                │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Offsets

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OFFSETS                                           │
│                                                                      │
│   Offset = Position einer Nachricht in der Partition                │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    Partition 0                                 │ │
│   │                                                                │ │
│   │   Offset:   0       1       2       3       4       5         │ │
│   │            ┌───┐   ┌───┐   ┌───┐   ┌───┐   ┌───┐   ┌───┐     │ │
│   │            │Msg│   │Msg│   │Msg│   │Msg│   │Msg│   │Msg│     │ │
│   │            └───┘   └───┘   └───┘   └───┘   └───┘   └───┘     │ │
│   │                                      ▲                         │ │
│   │                                      │                         │ │
│   │                            Consumer ist hier                   │ │
│   │                            (committed offset: 3)               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Consumer speichert seinen Fortschritt:                            │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   __consumer_offsets (internes Topic)                          │ │
│   │                                                                │ │
│   │   Group: "billing", Topic: "orders", Partition: 0, Offset: 3  │ │
│   │   Group: "billing", Topic: "orders", Partition: 1, Offset: 7  │ │
│   │   Group: "analytics", Topic: "orders", Partition: 0, Offset: 1│ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Bei Neustart: Consumer liest ab gespeichertem Offset weiter      │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### Kafka Cluster

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KAFKA CLUSTER                                     │
│                                                                      │
│   Ein Kafka Cluster besteht aus mehreren Brokern                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐        │ │
│   │   │  Broker 1   │   │  Broker 2   │   │  Broker 3   │        │ │
│   │   │  (Leader)   │   │  (Follower) │   │  (Follower) │        │ │
│   │   │             │   │             │   │             │        │ │
│   │   │ Partition 0 │◄──│ Partition 0 │   │ Partition 0 │◄──┐   │ │
│   │   │ (Leader)    │   │ (Replica)   │   │ (Replica)   │   │   │ │
│   │   │             │   │             │   │             │   │   │ │
│   │   │ Partition 1 │   │ Partition 1 │◄──│ Partition 1 │   │   │ │
│   │   │ (Replica)   │   │ (Leader)    │   │ (Replica)   │   │   │ │
│   │   │             │   │             │   │             │   │   │ │
│   │   │ Partition 2 │   │ Partition 2 │   │ Partition 2 │───┘   │ │
│   │   │ (Replica)   │   │ (Replica)   │   │ (Leader)    │        │ │
│   │   │             │   │             │   │             │        │ │
│   │   └─────────────┘   └─────────────┘   └─────────────┘        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Begriffe:                                                          │
│   - Broker: Ein Kafka Server                                        │
│   - Leader: Nimmt Schreib- und Leseanfragen entgegen               │
│   - Replica: Kopie zur Ausfallsicherheit                           │
│   - ISR: In-Sync Replicas (aktuelle Kopien)                        │
│                                                                      │
│   Bei Broker-Ausfall: Ein Replica wird zum neuen Leader!           │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### ZooKeeper / KRaft

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CLUSTER KOORDINATION                              │
│                                                                      │
│   TRADITIONELL: ZooKeeper (bis Kafka 3.x)                           │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌──────────────────────────────────────────────────────────┐│ │
│   │   │                    ZOOKEEPER                              ││ │
│   │   │                                                           ││ │
│   │   │   - Speichert Cluster-Metadaten                          ││ │
│   │   │   - Wählt Partition-Leader                               ││ │
│   │   │   - Verwaltet Broker-Liste                               ││ │
│   │   │                                                           ││ │
│   │   └──────────────────────┬───────────────────────────────────┘│ │
│   │                          │                                     │ │
│   │          ┌───────────────┼───────────────┐                    │ │
│   │          ▼               ▼               ▼                    │ │
│   │   ┌─────────────┐ ┌─────────────┐ ┌─────────────┐            │ │
│   │   │  Broker 1   │ │  Broker 2   │ │  Broker 3   │            │ │
│   │   └─────────────┘ └─────────────┘ └─────────────┘            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   NEU: KRaft (Kafka Raft) ab Kafka 3.3+                            │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Kein ZooKeeper mehr nötig!                                  │ │
│   │                                                                │ │
│   │   ┌─────────────┐ ┌─────────────┐ ┌─────────────┐            │ │
│   │   │  Broker 1   │ │  Broker 2   │ │  Broker 3   │            │ │
│   │   │             │ │             │ │             │            │ │
│   │   │  Controller │ │  Controller │ │  Controller │            │ │
│   │   │  (Leader)   │ │  (Follower) │ │  (Follower) │            │ │
│   │   └─────────────┘ └─────────────┘ └─────────────┘            │ │
│   │                                                                │ │
│   │   Vorteile:                                                    │ │
│   │   - Weniger Komponenten                                       │ │
│   │   - Schnelleres Failover                                      │ │
│   │   - Einfachere Verwaltung                                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Kafka auf Kubernetes

### Strimzi Operator

```
┌─────────────────────────────────────────────────────────────────────┐
│                    STRIMZI KAFKA OPERATOR                            │
│                                                                      │
│   Strimzi = Kubernetes Operator für Kafka                           │
│   "Macht Kafka auf Kubernetes einfach"                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Was ist ein Operator?                                        │ │
│   │                                                                │ │
│   │   - Ein Controller der Custom Resources verwaltet             │ │
│   │   - Automatisiert: Installation, Updates, Skalierung          │ │
│   │   - Weiß wie Kafka funktioniert (Domain-Wissen)               │ │
│   │                                                                │ │
│   │   Ohne Operator:                                               │ │
│   │   "Ich muss StatefulSets, Services, ConfigMaps, Secrets       │ │
│   │    manuell erstellen und verwalten"                           │ │
│   │                                                                │ │
│   │   Mit Strimzi:                                                 │ │
│   │   "Ich definiere was ich will, Strimzi macht den Rest"        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Strimzi Custom Resources:                                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Kafka           → Der Kafka Cluster selbst                   │ │
│   │   KafkaTopic      → Topics verwalten                          │ │
│   │   KafkaUser       → Benutzer & Berechtigungen                 │ │
│   │   KafkaConnect    → Kafka Connect Cluster                     │ │
│   │   KafkaMirrorMaker→ Cross-Cluster Replikation                 │ │
│   │   KafkaBridge     → HTTP Bridge für Kafka                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Kubernetes Deployment

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KAFKA AUF KUBERNETES                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: kafka                            │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              STRIMZI OPERATOR                           │  │ │
│   │   │                                                         │  │ │
│   │   │   Überwacht Kafka Custom Resources                     │  │ │
│   │   │   Erstellt/Updatet Kubernetes Ressourcen               │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                              │                                │ │
│   │                              │ verwaltet                      │ │
│   │                              ▼                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              STATEFULSET: kafka                         │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────┐  ┌──────────┐  ┌──────────┐            │  │ │
│   │   │   │ kafka-0  │  │ kafka-1  │  │ kafka-2  │            │  │ │
│   │   │   │          │  │          │  │          │            │  │ │
│   │   │   │ PVC 100Gi│  │ PVC 100Gi│  │ PVC 100Gi│            │  │ │
│   │   │   └──────────┘  └──────────┘  └──────────┘            │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              SERVICES                                    │  │ │
│   │   │                                                         │  │ │
│   │   │   kafka-bootstrap:9092  → LoadBalancer zu allen Brokern│  │ │
│   │   │   kafka-brokers:9092    → Headless für direkte Verbindung│  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Use Cases

### 6.1 Event Sourcing

```
┌─────────────────────────────────────────────────────────────────────┐
│                    EVENT SOURCING                                    │
│                                                                      │
│   Statt aktuellen Zustand zu speichern → Alle Events speichern      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Traditionell:                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │   Konto-Tabelle                                          │ │ │
│   │   │   ID: 1, Kontostand: 850€                                │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Event Sourcing (mit Kafka):                                  │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │   Topic: "account-events"                                │ │ │
│   │   │                                                          │ │ │
│   │   │   Event 1: { type: "created", balance: 0 }              │ │ │
│   │   │   Event 2: { type: "deposit", amount: 1000 }            │ │ │
│   │   │   Event 3: { type: "withdraw", amount: 150 }            │ │ │
│   │   │                                                          │ │ │
│   │   │   → Replay: 0 + 1000 - 150 = 850€                       │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Vorteile:                                                    │ │
│   │   - Komplette Historie                                        │ │
│   │   - Audit-Trail                                               │ │
│   │   - Zeitreisen möglich ("Wie war der Stand vor 3 Tagen?")    │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.2 Microservices-Kommunikation

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MICROSERVICES MIT KAFKA                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐    orders     ┌─────────────┐              │ │
│   │   │   Order     │ ────────────► │   Kafka     │              │ │
│   │   │   Service   │    topic      │   Cluster   │              │ │
│   │   └─────────────┘               └──────┬──────┘              │ │
│   │                                        │                      │ │
│   │                    ┌───────────────────┼────────────────┐    │ │
│   │                    │                   │                │    │ │
│   │                    ▼                   ▼                ▼    │ │
│   │   ┌─────────────┐    ┌─────────────┐    ┌─────────────┐     │ │
│   │   │  Inventory  │    │  Shipping   │    │  Analytics  │     │ │
│   │   │  Service    │    │  Service    │    │  Service    │     │ │
│   │   └─────────────┘    └─────────────┘    └─────────────┘     │ │
│   │                                                              │ │
│   │   Jeder Service:                                             │ │
│   │   - Hat eigene Consumer Group                               │ │
│   │   - Liest unabhängig in eigenem Tempo                       │ │
│   │   - Kann bei Ausfall neu starten und weiterlesen            │ │
│   │                                                              │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.3 Log Aggregation

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LOG AGGREGATION                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Server 1 ──┐                                                │ │
│   │   Server 2 ──┼──► Filebeat ──► Kafka ──► Logstash ──► Elastic│ │
│   │   Server 3 ──┘                "logs"                          │ │
│   │                                                                │ │
│   │   Warum Kafka dazwischen?                                      │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │   OHNE KAFKA:                                          │   │ │
│   │   │   - Elasticsearch überlastet → Logs gehen verloren    │   │ │
│   │   │   - Peak-Last kann nicht abgefangen werden            │   │ │
│   │   │                                                        │   │ │
│   │   │   MIT KAFKA:                                           │   │ │
│   │   │   - Kafka puffert alle Logs                           │   │ │
│   │   │   - Elasticsearch kann in eigenem Tempo verarbeiten   │   │ │
│   │   │   - Bei Ausfall: Logs bleiben in Kafka erhalten       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Vergleich mit anderen Systemen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MESSAGE BROKER VERGLEICH                          │
│                                                                      │
│   ┌─────────────┬────────────────┬─────────────┬─────────────────┐  │
│   │  Feature    │     Kafka      │  RabbitMQ   │  Amazon SQS     │  │
│   ├─────────────┼────────────────┼─────────────┼─────────────────┤  │
│   │ Modell      │ Pub/Sub + Log  │ Queue       │ Queue           │  │
│   │ Persistenz  │ Langzeit       │ Kurzzeit    │ 14 Tage max     │  │
│   │ Replay      │ Ja             │ Nein        │ Nein            │  │
│   │ Ordnung     │ Pro Partition  │ Pro Queue   │ FIFO optional   │  │
│   │ Durchsatz   │ Sehr hoch      │ Mittel      │ Hoch            │  │
│   │ Latenz      │ Niedrig        │ Sehr niedrig│ Niedrig         │  │
│   │ Komplexität │ Hoch           │ Mittel      │ Niedrig         │  │
│   │ Skalierung  │ Horizontal     │ Vertikal    │ Automatisch     │  │
│   │ Consumer    │ Pull           │ Push/Pull   │ Pull            │  │
│   │ Delivery    │ At-least-once  │ At-most-once│ At-least-once   │  │
│   └─────────────┴────────────────┴─────────────┴─────────────────┘  │
│                                                                      │
│   Wann Kafka verwenden:                                              │
│   ✅ Hoher Durchsatz (>100k Nachrichten/Sekunde)                    │
│   ✅ Event Sourcing / Event-Driven Architecture                     │
│   ✅ Replay von Nachrichten nötig                                   │
│   ✅ Mehrere Consumer für dieselben Nachrichten                     │
│   ✅ Stream Processing (Kafka Streams, ksqlDB)                      │
│                                                                      │
│   Wann NICHT Kafka:                                                  │
│   ❌ Einfache Task-Queue (RabbitMQ ist einfacher)                   │
│   ❌ Sehr niedrige Latenz kritisch (<1ms)                           │
│   ❌ Kleine Teams ohne Kafka-Erfahrung                              │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 8. Workflow-Ablauf

### Kafka Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    KAFKA DEPLOYMENT WORKFLOW                             │
│                                                                          │
│   Voraussetzungen:                                                       │
│   ├── Foundation Pipeline abgeschlossen (EKS Cluster)                   │
│   └── Strimzi Operator installiert                                      │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider initialisieren                        │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      ├── EKS Cluster Name                                         │ │
│   │      └── EKS Cluster Endpoint                                     │ │
│   │                                                                    │ │
│   │   3. Strimzi Operator deployen (falls nicht vorhanden)            │ │
│   │      └── Helm Chart: strimzi/strimzi-kafka-operator               │ │
│   │                                                                    │ │
│   │   4. Kafka Cluster erstellen:                                      │ │
│   │      ├── Kafka Custom Resource                                    │ │
│   │      ├── 3 Broker (StatefulSet)                                   │ │
│   │      ├── PersistentVolumeClaims                                   │ │
│   │      └── Services                                                  │ │
│   │                                                                    │ │
│   │   5. Topics erstellen:                                             │ │
│   │      ├── KafkaTopic Resources                                     │ │
│   │                                                                    │ │
│   │   6. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/kafka/bootstrap-servers                        │ │
│   │      └── /env/riai/kafka/port                                     │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~8-12 Minuten                                    │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 9. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Broker** | Ein einzelner Kafka Server |
| **Cluster** | Gruppe von Brokern die zusammenarbeiten |
| **Consumer** | Anwendung die Nachrichten aus Topics liest |
| **Consumer Group** | Gruppe von Consumern die sich Partitionen teilen |
| **ISR** | In-Sync Replicas – aktuelle Kopien einer Partition |
| **KRaft** | Kafka Raft – ZooKeeper-freier Koordinationsmodus |
| **Leader** | Broker der für eine Partition verantwortlich ist |
| **Message** | Einzelner Datensatz in Kafka (auch: Record) |
| **Offset** | Position einer Nachricht in einer Partition |
| **Partition** | Unterteilung eines Topics für Parallelität |
| **Producer** | Anwendung die Nachrichten in Topics schreibt |
| **Replica** | Kopie einer Partition auf anderem Broker |
| **Retention** | Wie lange Nachrichten aufbewahrt werden |
| **Strimzi** | Kubernetes Operator für Kafka |
| **Topic** | Kategorie/Kanal für Nachrichten |
| **ZooKeeper** | Legacy-Koordinationssystem für Kafka |

---

## Weiterführende Dokumentation

- [Apache Kafka Documentation](https://kafka.apache.org/documentation/)
- [Strimzi Documentation](https://strimzi.io/documentation/)
- [Kafka: The Definitive Guide](https://www.confluent.io/resources/kafka-the-definitive-guide/)

---

*Erstellt: März 2026*  
*Modul: `aws/kafka/`*  
*Workflow: `ot_kafka_aws_deployment.yml`*
