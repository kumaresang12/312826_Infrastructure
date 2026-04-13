# Temporal-Modul: Workflow Orchestration Engine

Diese Dokumentation erklärt das Temporal-Modul, das eine robuste Workflow-Engine auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Workflow-Probleme](#1-einführung-workflow-probleme)
2. [Temporal erklärt](#2-temporal-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [Temporal auf Kubernetes](#5-temporal-auf-kubernetes)
6. [Use Cases](#6-use-cases)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Workflow-Probleme

### Das Problem: Komplexe Geschäftsprozesse

```
┌─────────────────────────────────────────────────────────────────────┐
│                    BESTELLUNG VERARBEITEN                            │
│                                                                      │
│   Ein "einfacher" Bestellprozess:                                   │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                                                              │   │
│   │   1. Bestellung empfangen                                    │   │
│   │   2. Zahlung verarbeiten                                     │   │
│   │   3. Lagerbestand prüfen                                     │   │
│   │   4. Bestellung an Lager senden                              │   │
│   │   5. Versandetikett erstellen                                │   │
│   │   6. Kunde benachrichtigen                                   │   │
│   │   7. Nach 30 Tagen: Bewertung anfragen                       │   │
│   │                                                              │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   WAS KANN ALLES SCHIEFGEHEN?                                       │
│                                                                      │
│   ❌ Zahlung scheitert → Retry? Wie oft? Wann?                      │
│   ❌ Server stürzt bei Schritt 4 ab → Wo weitermachen?             │
│   ❌ Lager-API antwortet nicht → Timeout? Wie lange warten?        │
│   ❌ Kunde storniert bei Schritt 5 → Rückabwicklung?               │
│   ❌ 30 Tage warten → Wo speichere ich den Timer?                  │
│                                                                      │
│   Traditionelle Lösung: Zustandsmaschine + Datenbank + Scheduler    │
│   = SEHR komplex, fehleranfällig, schwer zu warten                  │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Temporal

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MIT TEMPORAL                                      │
│                                                                      │
│   Der gleiche Prozess - aber als normaler Code:                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   def order_workflow(order):                                   │ │
│   │       # 1. Zahlung verarbeiten                                 │ │
│   │       payment = process_payment(order.amount)                  │ │
│   │                                                                │ │
│   │       # 2. Lagerbestand prüfen                                 │ │
│   │       stock = check_inventory(order.items)                     │ │
│   │                                                                │ │
│   │       # 3. An Lager senden                                     │ │
│   │       warehouse_send(order, stock)                             │ │
│   │                                                                │ │
│   │       # 4. Versandetikett erstellen                            │ │
│   │       label = create_shipping_label(order)                     │ │
│   │                                                                │ │
│   │       # 5. Kunde benachrichtigen                               │ │
│   │       notify_customer(order, label)                            │ │
│   │                                                                │ │
│   │       # 6. 30 Tage warten, dann Bewertung anfragen             │ │
│   │       sleep(days=30)                                           │ │
│   │       request_review(order.customer)                           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   TEMPORAL GARANTIERT:                                               │
│                                                                      │
│   ✅ Bei Fehler: Automatischer Retry mit Backoff                    │
│   ✅ Bei Absturz: Fortsetzung genau wo es aufgehört hat            │
│   ✅ Bei Timeout: Konfigurierbares Verhalten                       │
│   ✅ 30 Tage warten: Temporal merkt sich das (kein Cron nötig!)    │
│   ✅ Stornierung: Handled über Temporal Signals                    │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. Temporal erklärt

### Was ist Temporal?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         TEMPORAL                                     │
│                                                                      │
│   "Durable Execution Platform"                                       │
│                                                                      │
│   Temporal macht Code "unzerstörbar":                               │
│   - Überlebt Abstürze                                               │
│   - Überlebt Neustarts                                              │
│   - Kann Tage/Monate laufen                                         │
│   - Erinnert sich an alles                                          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Geschichte:                                                  │ │
│   │   - Entwickelt von Ex-AWS und Ex-Uber Engineers               │ │
│   │   - Basiert auf Uber's "Cadence" (2016)                       │ │
│   │   - Open Source seit 2020                                     │ │
│   │   - Genutzt von: Netflix, Snap, Stripe, DoorDash              │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Kernidee: "Workflow as Code"                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Traditionell:                    Temporal:                   │ │
│   │                                                                │ │
│   │   - State Machine DSL              - Normaler Code            │ │
│   │   - Datenbank für Zustand          - Temporal speichert       │ │
│   │   - Scheduler für Timer            - sleep() im Code          │ │
│   │   - Queue für Retries              - Automatisch              │ │
│   │   - Monitoring selbst bauen        - UI mitgeliefert          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Wie funktioniert die "Magie"?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    EVENT SOURCING                                    │
│                                                                      │
│   Temporal speichert jeden Schritt als "Event":                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    WORKFLOW HISTORY                            │ │
│   │                                                                │ │
│   │   Event 1:  WorkflowStarted { input: order }                  │ │
│   │   Event 2:  ActivityScheduled { name: "process_payment" }     │ │
│   │   Event 3:  ActivityStarted { worker: "worker-1" }            │ │
│   │   Event 4:  ActivityCompleted { result: "payment_123" }       │ │
│   │   Event 5:  ActivityScheduled { name: "check_inventory" }     │ │
│   │   Event 6:  ActivityStarted { worker: "worker-2" }            │ │
│   │   ────────── SERVER CRASH ──────────                          │ │
│   │                                                                │ │
│   │   Nach Neustart:                                               │ │
│   │   - Temporal "replayed" Events 1-4                            │ │
│   │   - process_payment wird NICHT nochmal aufgerufen             │ │
│   │   - check_inventory wird fortgesetzt                          │ │
│   │                                                                │ │
│   │   Event 7:  ActivityCompleted { result: "in_stock" }          │ │
│   │   Event 8:  ActivityScheduled { name: "warehouse_send" }      │ │
│   │   ...                                                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   DETERMINISMUS:                                                     │
│   Der Workflow-Code muss bei gleichem Input immer                   │
│   die gleichen Entscheidungen treffen!                              │
│                                                                      │
│   ❌ random()           ❌ datetime.now()                           │
│   ❌ Externe API-Calls  ❌ Umgebungsvariablen                       │
│                                                                      │
│   ✅ workflow.random()  ✅ workflow.now()                           │
│   ✅ Activities         ✅ workflow.info()                          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Workflows

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WORKFLOW                                          │
│                                                                      │
│   = Der "orchestrierende" Code                                       │
│   = Definiert die Geschäftslogik                                    │
│   = Muss deterministisch sein                                       │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   @workflow.defn                                               │ │
│   │   class OrderWorkflow:                                         │ │
│   │                                                                │ │
│   │       @workflow.run                                            │ │
│   │       async def run(self, order: Order) -> str:                │ │
│   │           # Koordiniert die Activities                         │ │
│   │           payment = await workflow.execute_activity(           │ │
│   │               process_payment,                                 │ │
│   │               order.amount,                                    │ │
│   │               start_to_close_timeout=timedelta(minutes=5)      │ │
│   │           )                                                    │ │
│   │                                                                │ │
│   │           if not payment.success:                              │ │
│   │               return "Payment failed"                          │ │
│   │                                                                │ │
│   │           # Warten auf Signal (z.B. Stornierung)               │ │
│   │           await workflow.wait_condition(                       │ │
│   │               lambda: self.confirmed or self.cancelled         │ │
│   │           )                                                    │ │
│   │                                                                │ │
│   │           if self.cancelled:                                   │ │
│   │               return "Order cancelled"                         │ │
│   │                                                                │ │
│   │           return "Order completed"                             │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Activities

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ACTIVITIES                                        │
│                                                                      │
│   = Die "ausführenden" Funktionen                                   │
│   = Nicht-deterministischer Code                                    │
│   = API-Calls, DB-Operationen, externe Systeme                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   @activity.defn                                               │ │
│   │   async def process_payment(amount: float) -> PaymentResult:   │ │
│   │       # Hier darf alles passieren:                             │ │
│   │       # - API-Calls                                            │ │
│   │       # - Datenbankzugriffe                                    │ │
│   │       # - Zufallszahlen                                        │ │
│   │       # - Aktuelle Zeit                                        │ │
│   │                                                                │ │
│   │       response = await payment_gateway.charge(amount)          │ │
│   │                                                                │ │
│   │       if response.status == "failed":                          │ │
│   │           raise PaymentError(response.error)                   │ │
│   │                                                                │ │
│   │       return PaymentResult(                                    │ │
│   │           transaction_id=response.id,                          │ │
│   │           success=True                                         │ │
│   │       )                                                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   RETRY POLICIES:                                                    │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   RetryPolicy(                                                 │ │
│   │       initial_interval=timedelta(seconds=1),                   │ │
│   │       maximum_interval=timedelta(minutes=1),                   │ │
│   │       backoff_coefficient=2.0,                                 │ │
│   │       maximum_attempts=5,                                      │ │
│   │       non_retryable_error_types=["PaymentDeclined"]            │ │
│   │   )                                                            │ │
│   │                                                                │ │
│   │   Versuch 1: Nach 1 Sekunde                                   │ │
│   │   Versuch 2: Nach 2 Sekunden                                  │ │
│   │   Versuch 3: Nach 4 Sekunden                                  │ │
│   │   Versuch 4: Nach 8 Sekunden                                  │ │
│   │   Versuch 5: Nach 16 Sekunden                                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Workers

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WORKERS                                           │
│                                                                      │
│   = Prozesse die Workflows und Activities ausführen                 │
│   = Verbinden sich mit Temporal Server                              │
│   = Holen sich Aufgaben aus Task Queues                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                  TEMPORAL SERVER                         │ │ │
│   │   │                                                          │ │ │
│   │   │   Task Queue: "order-processing"                         │ │ │
│   │   │   ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐         │ │ │
│   │   │   │Task 1│ │Task 2│ │Task 3│ │Task 4│ │Task 5│         │ │ │
│   │   │   └──────┘ └──────┘ └──────┘ └──────┘ └──────┘         │ │ │
│   │   │                                                          │ │ │
│   │   └────────────────────────────┬────────────────────────────┘ │ │
│   │                                │                              │ │
│   │                Poll for tasks  │                              │ │
│   │          ┌─────────────────────┼─────────────────────┐       │ │
│   │          │                     │                     │       │ │
│   │          ▼                     ▼                     ▼       │ │
│   │   ┌────────────┐        ┌────────────┐        ┌────────────┐ │ │
│   │   │  Worker 1  │        │  Worker 2  │        │  Worker 3  │ │ │
│   │   │            │        │            │        │            │ │ │
│   │   │ Workflows: │        │ Workflows: │        │ Workflows: │ │ │
│   │   │ - Order    │        │ - Order    │        │ - Order    │ │ │
│   │   │            │        │            │        │            │ │ │
│   │   │ Activities:│        │ Activities:│        │ Activities:│ │ │
│   │   │ - Payment  │        │ - Payment  │        │ - Payment  │ │ │
│   │   │ - Shipping │        │ - Shipping │        │ - Shipping │ │ │
│   │   └────────────┘        └────────────┘        └────────────┘ │ │
│   │                                                              │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Worker sind stateless:                                            │
│   - Können jederzeit neu gestartet werden                          │
│   - Horizontal skalierbar                                          │
│   - Alle verwenden die gleiche Task Queue                          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Signals und Queries

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SIGNALS UND QUERIES                               │
│                                                                      │
│   SIGNALS = Nachrichten an laufende Workflows                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   @workflow.signal                                             │ │
│   │   async def cancel_order(self, reason: str):                   │ │
│   │       self.cancelled = True                                    │ │
│   │       self.cancel_reason = reason                              │ │
│   │                                                                │ │
│   │   # Von außen senden:                                          │ │
│   │   handle = client.get_workflow_handle("order-123")             │ │
│   │   await handle.signal(cancel_order, "Customer requested")      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   QUERIES = Abfragen an laufende Workflows                          │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   @workflow.query                                              │ │
│   │   def get_status(self) -> str:                                 │ │
│   │       return self.current_status                               │ │
│   │                                                                │ │
│   │   # Von außen abfragen:                                        │ │
│   │   handle = client.get_workflow_handle("order-123")             │ │
│   │   status = await handle.query(get_status)                      │ │
│   │   # → "Processing payment"                                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Unterschied:                                                       │
│   - Signal: Ändert den Workflow-Zustand                             │
│   - Query: Liest nur (keine Änderung)                               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### Temporal Server Komponenten

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TEMPORAL SERVER                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                    FRONTEND SERVICE                      │ │ │
│   │   │                                                          │ │ │
│   │   │   - gRPC API Endpoint                                    │ │ │
│   │   │   - Rate Limiting                                        │ │ │
│   │   │   - Request Routing                                      │ │ │
│   │   │   - Autorisierung                                        │ │ │
│   │   │                                                          │ │ │
│   │   └───────────────────────────────────────────────────────────┘ │ │
│   │                              │                                │ │
│   │   ┌──────────────────────────┼──────────────────────────┐    │ │
│   │   │                          │                          │    │ │
│   │   ▼                          ▼                          ▼    │ │
│   │   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐       │ │
│   │   │  HISTORY    │   │  MATCHING   │   │   WORKER    │       │ │
│   │   │  SERVICE    │   │  SERVICE    │   │  SERVICE    │       │ │
│   │   │             │   │             │   │             │       │ │
│   │   │ - Event     │   │ - Task      │   │ - Timer     │       │ │
│   │   │   History   │   │   Queues    │   │   Processing│       │ │
│   │   │ - Workflow  │   │ - Worker    │   │ - Replication       │ │
│   │   │   State     │   │   Dispatch  │   │ - Visibility│       │ │
│   │   │             │   │             │   │             │       │ │
│   │   └──────┬──────┘   └──────┬──────┘   └──────┬──────┘       │ │
│   │          │                 │                 │              │ │
│   │          └─────────────────┼─────────────────┘              │ │
│   │                            │                                │ │
│   │                            ▼                                │ │
│   │   ┌────────────────────────────────────────────────────────┐│ │
│   │   │                    PERSISTENCE                          ││ │
│   │   │                                                         ││ │
│   │   │   PostgreSQL / MySQL / Cassandra                        ││ │
│   │   │   + Elasticsearch (für Visibility)                      ││ │
│   │   │                                                         ││ │
│   │   └────────────────────────────────────────────────────────┘│ │
│   │                                                              │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Gesamtbild

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TEMPORAL GESAMTARCHITEKTUR                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────────┐                                         │ │
│   │   │  APPLICATION    │  1. Start Workflow                      │ │
│   │   │  (API Server)   │─────────────────────┐                   │ │
│   │   └─────────────────┘                     │                   │ │
│   │                                           ▼                   │ │
│   │                              ┌─────────────────────┐          │ │
│   │                              │   TEMPORAL CLIENT   │          │ │
│   │                              └──────────┬──────────┘          │ │
│   │                                         │                     │ │
│   │                                         │ gRPC                │ │
│   │                                         ▼                     │ │
│   │   ┌─────────────────────────────────────────────────────────┐│ │
│   │   │                    TEMPORAL SERVER                       ││ │
│   │   │                                                          ││ │
│   │   │   ┌────────────┐  ┌────────────┐  ┌────────────┐        ││ │
│   │   │   │  Frontend  │  │  History   │  │  Matching  │        ││ │
│   │   │   └────────────┘  └────────────┘  └────────────┘        ││ │
│   │   │                                                          ││ │
│   │   │   ┌──────────────────────────────────────────────────┐  ││ │
│   │   │   │              PostgreSQL / Aurora                  │  ││ │
│   │   │   └──────────────────────────────────────────────────┘  ││ │
│   │   │                                                          ││ │
│   │   └────────────────────────────┬─────────────────────────────┘│ │
│   │                                │                              │ │
│   │                                │ Poll for tasks               │ │
│   │                                │                              │ │
│   │   ┌────────────────────────────┼────────────────────────────┐│ │
│   │   │                            ▼                            ││ │
│   │   │   ┌────────────┐   ┌────────────┐   ┌────────────┐     ││ │
│   │   │   │  Worker 1  │   │  Worker 2  │   │  Worker 3  │     ││ │
│   │   │   │            │   │            │   │            │     ││ │
│   │   │   │ Workflows  │   │ Workflows  │   │ Workflows  │     ││ │
│   │   │   │ Activities │   │ Activities │   │ Activities │     ││ │
│   │   │   └────────────┘   └────────────┘   └────────────┘     ││ │
│   │   │                                                         ││ │
│   │   │              WORKER DEPLOYMENT (auf EKS)               ││ │
│   │   └─────────────────────────────────────────────────────────┘│ │
│   │                                                                │ │
│   │   ┌─────────────────┐                                         │ │
│   │   │   TEMPORAL UI   │  Web UI für Monitoring                  │ │
│   │   │   (Port 8080)   │                                         │ │
│   │   └─────────────────┘                                         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Temporal auf Kubernetes

### Helm Deployment

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TEMPORAL AUF KUBERNETES                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: temporal                         │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                 DEPLOYMENTS                             │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌────────────┐  ┌────────────┐  ┌────────────┐       │  │ │
│   │   │   │  Frontend  │  │  History   │  │  Matching  │       │  │ │
│   │   │   │  Service   │  │  Service   │  │  Service   │       │  │ │
│   │   │   │  (2 Pods)  │  │  (2 Pods)  │  │  (2 Pods)  │       │  │ │
│   │   │   └────────────┘  └────────────┘  └────────────┘       │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌────────────┐  ┌────────────────────────────────┐   │  │ │
│   │   │   │   Worker   │  │          Temporal UI           │   │  │ │
│   │   │   │  Service   │  │           (1 Pod)              │   │  │ │
│   │   │   │  (2 Pods)  │  │                                │   │  │ │
│   │   │   └────────────┘  └────────────────────────────────┘   │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SERVICES                             │  │ │
│   │   │                                                         │  │ │
│   │   │   temporal-frontend:7233  → gRPC API                   │  │ │
│   │   │   temporal-ui:8080        → Web Interface              │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Abhängigkeiten:                                                   │
│   ├── PostgreSQL (Aurora) für Persistence                          │
│   └── (Optional) Elasticsearch für Visibility                      │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Verbindung von Anwendungen

```yaml
# Kubernetes ConfigMap für Worker
apiVersion: v1
kind: ConfigMap
metadata:
  name: temporal-worker-config
data:
  TEMPORAL_HOST: temporal-frontend.temporal.svc.cluster.local
  TEMPORAL_PORT: "7233"
  TEMPORAL_NAMESPACE: "default"
  TEMPORAL_TASK_QUEUE: "my-task-queue"
```

---

## 6. Use Cases

### 6.1 Onboarding-Prozess

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USER ONBOARDING WORKFLOW                          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   def onboarding_workflow(user):                               │ │
│   │       # 1. Willkommens-E-Mail senden                           │ │
│   │       send_welcome_email(user.email)                           │ │
│   │                                                                │ │
│   │       # 2. 1 Tag warten                                        │ │
│   │       sleep(days=1)                                            │ │
│   │                                                                │ │
│   │       # 3. Prüfen ob Profil ausgefüllt                        │ │
│   │       if not check_profile_complete(user):                     │ │
│   │           send_reminder_email(user.email, "profile")           │ │
│   │                                                                │ │
│   │       # 4. 3 Tage warten                                       │ │
│   │       sleep(days=3)                                            │ │
│   │                                                                │ │
│   │       # 5. Feature-Tour anbieten                               │ │
│   │       send_feature_tour(user)                                  │ │
│   │                                                                │ │
│   │       # 6. 7 Tage warten                                       │ │
│   │       sleep(days=7)                                            │ │
│   │                                                                │ │
│   │       # 7. Feedback anfragen                                   │ │
│   │       request_feedback(user)                                   │ │
│   │                                                                │ │
│   │       return "Onboarding complete"                             │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Dieser Workflow läuft über 11 Tage!                               │
│   Temporal "merkt" sich alles, keine Cron-Jobs nötig.               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.2 Saga Pattern (verteilte Transaktionen)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SAGA PATTERN                                      │
│                                                                      │
│   Problem: Verteilte Transaktion über mehrere Services              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   def booking_saga(trip):                                      │ │
│   │       try:                                                     │ │
│   │           # Schritt 1: Flug buchen                             │ │
│   │           flight = book_flight(trip.flight)                    │ │
│   │                                                                │ │
│   │           # Schritt 2: Hotel buchen                            │ │
│   │           hotel = book_hotel(trip.hotel)                       │ │
│   │                                                                │ │
│   │           # Schritt 3: Mietwagen buchen                        │ │
│   │           car = book_car(trip.car)  # FEHLER!                  │ │
│   │                                                                │ │
│   │       except Exception as e:                                   │ │
│   │           # Kompensation: Alles rückgängig machen              │ │
│   │           if hotel:                                            │ │
│   │               cancel_hotel(hotel.id)                           │ │
│   │           if flight:                                           │ │
│   │               cancel_flight(flight.id)                         │ │
│   │           raise                                                │ │
│   │                                                                │ │
│   │       return TripConfirmation(flight, hotel, car)              │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Bei Fehler: Automatische Kompensation aller vorherigen Schritte! │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.3 ETL / Data Pipelines

```
┌─────────────────────────────────────────────────────────────────────┐
│                    DATA PIPELINE                                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   def etl_workflow(date):                                      │ │
│   │       # 1. Daten aus verschiedenen Quellen extrahieren        │ │
│   │       raw_sales = extract_sales_data(date)                     │ │
│   │       raw_customers = extract_customer_data(date)              │ │
│   │       raw_products = extract_product_data(date)                │ │
│   │                                                                │ │
│   │       # 2. Daten transformieren                                │ │
│   │       transformed = transform_data(                            │ │
│   │           raw_sales, raw_customers, raw_products               │ │
│   │       )                                                        │ │
│   │                                                                │ │
│   │       # 3. Daten validieren                                    │ │
│   │       validation = validate_data(transformed)                  │ │
│   │       if not validation.passed:                                │ │
│   │           notify_data_team(validation.errors)                  │ │
│   │           raise ValidationError(validation.errors)             │ │
│   │                                                                │ │
│   │       # 4. In Data Warehouse laden                             │ │
│   │       load_to_warehouse(transformed)                           │ │
│   │                                                                │ │
│   │       # 5. Reports generieren                                  │ │
│   │       generate_daily_report(date)                              │ │
│   │                                                                │ │
│   │       return "ETL completed"                                   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Vorteile:                                                          │
│   - Automatische Retries bei Netzwerkfehlern                        │
│   - Fortschritt sichtbar im UI                                      │
│   - Bei Absturz: Fortsetzung wo es aufgehört hat                   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Workflow-Ablauf

### Temporal Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    TEMPORAL DEPLOYMENT WORKFLOW                          │
│                                                                          │
│   Voraussetzungen:                                                       │
│   ├── Foundation Pipeline abgeschlossen (EKS Cluster)                   │
│   └── Aurora Pipeline abgeschlossen (PostgreSQL verfügbar)              │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider initialisieren                        │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      ├── EKS Cluster Name                                         │ │
│   │      ├── EKS Cluster Endpoint                                     │ │
│   │      └── Aurora Endpoint + Credentials                            │ │
│   │                                                                    │ │
│   │   3. Temporal Schema initialisieren                               │ │
│   │      └── Datenbank-Tabellen erstellen (temporal-sql-tool)         │ │
│   │                                                                    │ │
│   │   4. Temporal Server deployen:                                     │ │
│   │      └── Helm Chart: temporalio/temporal                          │ │
│   │                                                                    │ │
│   │   5. Temporal UI deployen                                          │ │
│   │      └── Web Interface für Monitoring                             │ │
│   │                                                                    │ │
│   │   6. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/temporal/host                                  │ │
│   │      └── /env/riai/temporal/port                                  │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~10-15 Minuten                                   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Activity** | Ausführbare Funktion für externe Operationen |
| **Child Workflow** | Workflow der von anderem Workflow gestartet wird |
| **Determinismus** | Gleicher Input → Gleicher Output (keine Zufälle) |
| **Event History** | Protokoll aller Workflow-Ereignisse |
| **Frontend** | Temporal Service für API-Requests |
| **History** | Temporal Service für Event-Speicherung |
| **Matching** | Temporal Service für Task-Verteilung |
| **Namespace** | Logische Trennung von Workflows |
| **Query** | Nur-Lese-Abfrage an laufenden Workflow |
| **Replay** | Wiederherstellen des Workflow-Zustands aus Events |
| **Retry Policy** | Konfiguration für automatische Wiederholungen |
| **Saga** | Pattern für verteilte Transaktionen mit Kompensation |
| **Signal** | Nachricht die Workflow-Zustand ändert |
| **Task Queue** | Warteschlange für Workflow- und Activity-Tasks |
| **Worker** | Prozess der Workflows/Activities ausführt |
| **Workflow** | Orchestrierender, deterministischer Code |

---

## Weiterführende Dokumentation

- [Temporal Documentation](https://docs.temporal.io/)
- [Temporal UI](https://github.com/temporalio/ui)
- [Temporal Python SDK](https://github.com/temporalio/sdk-python)

---

*Erstellt: März 2026*  
*Modul: `aws/temporal/`*  
*Workflow: `ot_temporal_aws_deployment.yml`*
