# Foundation-Modul: Amazon EKS & Kubernetes-Infrastruktur

Diese Dokumentation erklärt das Foundation-Modul, das die grundlegende Kubernetes-Infrastruktur auf AWS bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Kubernetes?](#1-einführung-was-ist-kubernetes)
2. [Amazon EKS erklärt](#2-amazon-eks-erklärt)
3. [Komponenten des Foundation-Moduls](#3-komponenten-des-foundation-moduls)
4. [Der EKS-Cluster im Detail](#4-der-eks-cluster-im-detail)
5. [Worker Nodes (Arbeitsknoten)](#5-worker-nodes-arbeitsknoten)
6. [EKS Add-ons](#6-eks-add-ons)
7. [Amazon EFS (Elastic File System)](#7-amazon-efs-elastic-file-system)
8. [Helm & Add-ons](#8-helm--add-ons)
9. [Sicherheitskonzepte](#9-sicherheitskonzepte)
10. [Workflow-Ablauf](#10-workflow-ablauf)
11. [Glossar](#11-glossar)

---

## 1. Einführung: Was ist Kubernetes?

### Das Problem ohne Kubernetes

Stellen Sie sich vor, Sie haben eine Anwendung, die auf einem Server läuft:

```
┌─────────────────────────────────────┐
│           EINZELNER SERVER          │
│                                     │
│   ┌─────────────────────────────┐   │
│   │      Ihre Anwendung         │   │
│   │                             │   │
│   │   - Was passiert bei        │   │
│   │     Server-Ausfall?         │   │
│   │   - Wie skalieren bei       │   │
│   │     mehr Nutzern?           │   │
│   │   - Wie Updates ohne        │   │
│   │     Downtime?               │   │
│   └─────────────────────────────┘   │
│                                     │
└─────────────────────────────────────┘
```

### Die Lösung: Kubernetes

Kubernetes (K8s) ist ein **Container-Orchestrierungssystem**. Es verwaltet Container automatisch über mehrere Server hinweg.

```
                        KUBERNETES CLUSTER
    ┌──────────────────────────────────────────────────────┐
    │                                                      │
    │   ┌─────────┐   ┌─────────┐   ┌─────────┐           │
    │   │ Server 1│   │ Server 2│   │ Server 3│           │
    │   │         │   │         │   │         │           │
    │   │ ┌─────┐ │   │ ┌─────┐ │   │ ┌─────┐ │           │
    │   │ │App A│ │   │ │App A│ │   │ │App B│ │           │
    │   │ └─────┘ │   │ └─────┘ │   │ └─────┘ │           │
    │   │ ┌─────┐ │   │ ┌─────┐ │   │ ┌─────┐ │           │
    │   │ │App B│ │   │ │App C│ │   │ │App C│ │           │
    │   │ └─────┘ │   │ └─────┘ │   │ └─────┘ │           │
    │   └─────────┘   └─────────┘   └─────────┘           │
    │                                                      │
    │   Kubernetes verteilt Container automatisch!         │
    │   - Fällt ein Server aus → Container starten woanders│
    │   - Mehr Last → Mehr Container starten               │
    │   - Updates → Rolling Deployment ohne Downtime       │
    └──────────────────────────────────────────────────────┘
```

### Container vs. Virtuelle Maschinen

```
    VIRTUELLE MASCHINEN                    CONTAINER
    ┌─────────────────────┐               ┌─────────────────────┐
    │    Anwendung A      │               │    Anwendung A      │
    ├─────────────────────┤               ├─────────────────────┤
    │   Gast-OS (Linux)   │               │                     │
    ├─────────────────────┤               │                     │
    │    Anwendung B      │               │    Anwendung B      │
    ├─────────────────────┤               │                     │
    │   Gast-OS (Linux)   │               │                     │
    ├─────────────────────┤               ├─────────────────────┤
    │     Hypervisor      │               │   Container-Engine  │
    ├─────────────────────┤               ├─────────────────────┤
    │    Host-OS          │               │    Host-OS          │
    ├─────────────────────┤               ├─────────────────────┤
    │    Hardware         │               │    Hardware         │
    └─────────────────────┘               └─────────────────────┘
    
    Jede VM braucht eigenes OS            Container teilen sich
    → Mehr Ressourcenverbrauch            das Host-OS
    → Langsamer Startvorgang              → Leichtgewichtig
                                          → Startet in Sekunden
```

---

## 2. Amazon EKS erklärt

### Was ist Amazon EKS?

**EKS** = **E**lastic **K**ubernetes **S**ervice

EKS ist der **managed Kubernetes-Service** von AWS. "Managed" bedeutet: AWS kümmert sich um die schwierigen Teile.

```
┌─────────────────────────────────────────────────────────────────────┐
│                          AMAZON EKS                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────┐     │
│   │                    CONTROL PLANE                           │     │
│   │                  (von AWS verwaltet)                       │     │
│   │                                                            │     │
│   │   ┌──────────────┐  ┌──────────────┐  ┌──────────────┐   │     │
│   │   │ API Server   │  │ Controller   │  │    etcd      │   │     │
│   │   │              │  │ Manager      │  │  (Datenbank) │   │     │
│   │   │ Nimmt        │  │              │  │              │   │     │
│   │   │ Befehle      │  │ Steuert      │  │ Speichert    │   │     │
│   │   │ entgegen     │  │ Cluster-     │  │ Cluster-     │   │     │
│   │   │              │  │ zustand      │  │ zustand      │   │     │
│   │   └──────────────┘  └──────────────┘  └──────────────┘   │     │
│   │                                                            │     │
│   │   ✓ Hochverfügbar (Multi-AZ)                              │     │
│   │   ✓ Automatische Updates                                   │     │
│   │   ✓ Automatische Backups                                   │     │
│   │   ✓ Von AWS gepatcht                                       │     │
│   └───────────────────────────────────────────────────────────┘     │
│                              │                                       │
│                              │ Kommunikation                         │
│                              ▼                                       │
│   ┌───────────────────────────────────────────────────────────┐     │
│   │                     DATA PLANE                             │     │
│   │                  (von Ihnen verwaltet)                     │     │
│   │                                                            │     │
│   │   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐    │     │
│   │   │ Worker Node │   │ Worker Node │   │ Worker Node │    │     │
│   │   │             │   │             │   │             │    │     │
│   │   │  ┌───────┐  │   │  ┌───────┐  │   │  ┌───────┐  │    │     │
│   │   │  │ Pod   │  │   │  │ Pod   │  │   │  │ Pod   │  │    │     │
│   │   │  └───────┘  │   │  └───────┘  │   │  └───────┘  │    │     │
│   │   │  ┌───────┐  │   │  ┌───────┐  │   │  ┌───────┐  │    │     │
│   │   │  │ Pod   │  │   │  │ Pod   │  │   │  │ Pod   │  │    │     │
│   │   │  └───────┘  │   │  └───────┘  │   │  └───────┘  │    │     │
│   │   └─────────────┘   └─────────────┘   └─────────────┘    │     │
│   │                                                            │     │
│   │   Hier laufen Ihre Container (in Pods)                    │     │
│   └───────────────────────────────────────────────────────────┘     │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Warum EKS statt selbst installiertes Kubernetes?

| Aspekt | Selbst installiert | Amazon EKS |
|--------|-------------------|------------|
| **Control Plane Setup** | Tage/Wochen | Minuten |
| **Hochverfügbarkeit** | Manuell konfigurieren | Automatisch |
| **Updates** | Selbst durchführen | AWS übernimmt |
| **Sicherheitspatches** | Selbst überwachen | AWS übernimmt |
| **Monitoring** | Selbst einrichten | CloudWatch integriert |
| **Kosten** | Nur EC2-Kosten | EC2 + $0.10/Stunde für Control Plane |

---

## 3. Komponenten des Foundation-Moduls

Das Foundation-Modul erstellt folgende Ressourcen:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                       FOUNDATION-MODUL                                   │
│                                                                          │
│   ┌─────────────────────────────────────────────────────────────────┐   │
│   │                         EKS CLUSTER                              │   │
│   │                                                                  │   │
│   │   Control Plane + Worker Nodes + Add-ons                        │   │
│   └─────────────────────────────────────────────────────────────────┘   │
│                                                                          │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐   │
│   │    EFS      │  │   Helm      │  │  External   │  │   Cert      │   │
│   │  (Shared    │  │ Controller  │  │    DNS      │  │  Manager    │   │
│   │  Storage)   │  │             │  │             │  │             │   │
│   └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘   │
│                                                                          │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐   │
│   │   Ingress   │  │  Metrics    │  │   AWS LB    │  │  Cluster    │   │
│   │   NGINX     │  │  Server     │  │ Controller  │  │ Autoscaler  │   │
│   └─────────────┘  └─────────────┘  └─────────────┘  └─────────────┘   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 4. Der EKS-Cluster im Detail

### Cluster-Konfiguration

```yaml
# Was wird konfiguriert:

Cluster Name:          devops03-riai-eks
Kubernetes Version:    1.29
Region:                eu-central-1

Endpoint Access:
  - Private:           ✓ (aus dem VPC erreichbar)
  - Public:            ✓ (für kubectl von extern)

Subnets:
  - Private Subnet 1   (für Worker Nodes)
  - Private Subnet 2   (für Worker Nodes)
```

### Der API Server

Der **API Server** ist das "Gehirn" von Kubernetes. Alle Anfragen gehen durch ihn:

```
    ┌──────────────────────────────────────────────────────────────┐
    │                                                              │
    │   kubectl apply -f deployment.yaml                           │
    │        │                                                     │
    │        ▼                                                     │
    │   ┌─────────────────────────────────────────────────────┐   │
    │   │                   API SERVER                         │   │
    │   │                                                      │   │
    │   │  1. Authentifizierung: Wer bist du?                 │   │
    │   │  2. Autorisierung: Darfst du das?                   │   │
    │   │  3. Validierung: Ist die Anfrage korrekt?           │   │
    │   │  4. Speicherung: Schreibe in etcd                   │   │
    │   └─────────────────────────────────────────────────────┘   │
    │        │                                                     │
    │        ▼                                                     │
    │   ┌─────────────────────────────────────────────────────┐   │
    │   │                   CONTROLLER                         │   │
    │   │                                                      │   │
    │   │  "Oh, ein neues Deployment!"                        │   │
    │   │  → Erstelle ReplicaSet                              │   │
    │   │  → Erstelle Pods                                    │   │
    │   │  → Plane auf Nodes                                  │   │
    │   └─────────────────────────────────────────────────────┘   │
    │                                                              │
    └──────────────────────────────────────────────────────────────┘
```

---

## 5. Worker Nodes (Arbeitsknoten)

### Was sind Worker Nodes?

Worker Nodes sind die **EC2-Instanzen**, auf denen Ihre Container tatsächlich laufen.

```
┌─────────────────────────────────────────────────────────────────────┐
│                        WORKER NODE (EC2)                             │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                      KUBELET                                 │   │
│   │                                                              │   │
│   │   - Agent auf jedem Node                                    │   │
│   │   - Kommuniziert mit Control Plane                          │   │
│   │   - Startet/Stoppt Container                                │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                   CONTAINER RUNTIME                          │   │
│   │                     (containerd)                             │   │
│   │                                                              │   │
│   │   - Führt Container aus                                     │   │
│   │   - Verwaltet Images                                        │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   ┌───────────────┐  ┌───────────────┐  ┌───────────────┐          │
│   │     POD       │  │     POD       │  │     POD       │          │
│   │  ┌─────────┐  │  │  ┌─────────┐  │  │  ┌─────────┐  │          │
│   │  │Container│  │  │  │Container│  │  │  │Container│  │          │
│   │  └─────────┘  │  │  │Container│  │  │  └─────────┘  │          │
│   │               │  │  └─────────┘  │  │               │          │
│   └───────────────┘  └───────────────┘  └───────────────┘          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Node Groups (Managed Node Groups)

Eine **Node Group** ist eine Gruppe gleichartiger Worker Nodes:

```
┌─────────────────────────────────────────────────────────────────────┐
│                      NODE GROUP: "default"                           │
│                                                                      │
│   Konfiguration:                                                     │
│   ├── Instance Type:     m5.xlarge (4 vCPU, 16 GB RAM)              │
│   ├── Disk Size:         100 GB                                     │
│   ├── AMI Type:          AL2_x86_64 (Amazon Linux 2)                │
│   ├── Capacity Type:     ON_DEMAND (vs SPOT)                        │
│   │                                                                  │
│   └── Skalierung:                                                   │
│       ├── Minimum:       2 Nodes (immer verfügbar)                  │
│       ├── Desired:       3 Nodes (aktuell gewünscht)                │
│       └── Maximum:       10 Nodes (bei hoher Last)                  │
│                                                                      │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                 │
│   │   Node 1    │  │   Node 2    │  │   Node 3    │                 │
│   │   (AZ-A)    │  │   (AZ-B)    │  │   (AZ-A)    │                 │
│   └─────────────┘  └─────────────┘  └─────────────┘                 │
│                                                                      │
│   Nodes werden automatisch über Availability Zones verteilt!        │
└─────────────────────────────────────────────────────────────────────┘
```

### Pods: Die kleinste Einheit

Ein **Pod** ist die kleinste deploybare Einheit in Kubernetes:

```
┌─────────────────────────────────────────────────────────────────────┐
│                              POD                                     │
│                                                                      │
│   Ein Pod kann einen oder mehrere Container enthalten:              │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                   EINZELNER CONTAINER                        │   │
│   │                                                              │   │
│   │   Typischer Fall: Ein Container pro Pod                     │   │
│   │                                                              │   │
│   │   ┌───────────────────────────────────────────────────────┐ │   │
│   │   │                  nginx:latest                          │ │   │
│   │   │                                                        │ │   │
│   │   │   Image, Ports, Environment Variables, etc.           │ │   │
│   │   └───────────────────────────────────────────────────────┘ │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                    SIDECAR-PATTERN                           │   │
│   │                                                              │   │
│   │   Manchmal: Mehrere Container, die zusammenarbeiten         │   │
│   │                                                              │   │
│   │   ┌────────────────────┐  ┌────────────────────┐            │   │
│   │   │    Haupt-App       │  │    Log-Collector   │            │   │
│   │   │    (nginx)         │  │    (fluentd)       │            │   │
│   │   └────────────────────┘  └────────────────────┘            │   │
│   │                                                              │   │
│   │   Teilen sich: Netzwerk, Speicher, Lifecycle                │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   Jeder Pod bekommt eine eigene IP-Adresse!                         │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. EKS Add-ons

Add-ons sind **System-Komponenten**, die Kubernetes-Funktionalität erweitern:

### CoreDNS

```
┌─────────────────────────────────────────────────────────────────────┐
│                          COREDNS                                     │
│                                                                      │
│   DNS-Server für das Cluster                                        │
│                                                                      │
│   Pod A möchte Pod B erreichen:                                     │
│                                                                      │
│   ┌────────────┐    "Wo ist my-service?"    ┌────────────┐          │
│   │   Pod A    │ ─────────────────────────► │  CoreDNS   │          │
│   └────────────┘                             └────────────┘          │
│                                                     │                │
│                                "10.100.50.25"       │                │
│   ┌────────────┐ ◄──────────────────────────────────┘               │
│   │   Pod A    │                                                     │
│   └─────┬──────┘                                                     │
│         │                                                            │
│         │ Verbindung zu 10.100.50.25                                │
│         ▼                                                            │
│   ┌────────────┐                                                     │
│   │   Pod B    │                                                     │
│   │(my-service)│                                                     │
│   └────────────┘                                                     │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### kube-proxy

```
┌─────────────────────────────────────────────────────────────────────┐
│                         KUBE-PROXY                                   │
│                                                                      │
│   Netzwerk-Proxy auf jedem Node                                     │
│   Ermöglicht Kubernetes Services                                    │
│                                                                      │
│   Service "my-app" hat 3 Pods:                                      │
│                                                                      │
│                    ┌──────────────────────┐                         │
│                    │   Service: my-app    │                         │
│                    │   ClusterIP: 10.0.0.5│                         │
│                    └──────────┬───────────┘                         │
│                               │                                      │
│              ┌────────────────┼────────────────┐                    │
│              │                │                │                     │
│              ▼                ▼                ▼                     │
│        ┌──────────┐    ┌──────────┐    ┌──────────┐                 │
│        │  Pod 1   │    │  Pod 2   │    │  Pod 3   │                 │
│        │10.1.1.10 │    │10.1.2.20 │    │10.1.3.30 │                 │
│        └──────────┘    └──────────┘    └──────────┘                 │
│                                                                      │
│   kube-proxy verteilt Traffic automatisch (Load Balancing)         │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### VPC CNI (Container Network Interface)

```
┌─────────────────────────────────────────────────────────────────────┐
│                         VPC CNI                                      │
│                                                                      │
│   Verbindet Pods direkt mit dem AWS VPC                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                          VPC                                   │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                    Worker Node                          │ │ │
│   │   │                                                         │ │ │
│   │   │   Primary ENI: 10.112.2.10                             │ │ │
│   │   │                                                         │ │ │
│   │   │   Secondary IPs (für Pods):                            │ │ │
│   │   │   ├── 10.112.2.11 → Pod A                              │ │ │
│   │   │   ├── 10.112.2.12 → Pod B                              │ │ │
│   │   │   └── 10.112.2.13 → Pod C                              │ │ │
│   │   │                                                         │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Pods bekommen echte VPC-IP-Adressen!                        │ │
│   │   → Direkte Kommunikation mit anderen AWS-Ressourcen          │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### EBS CSI Driver

```
┌─────────────────────────────────────────────────────────────────────┐
│                       EBS CSI DRIVER                                 │
│                                                                      │
│   Ermöglicht persistenten Speicher für Pods                         │
│                                                                      │
│   Pod mit Datenbank braucht Speicher, der Neustarts überlebt:      │
│                                                                      │
│   ┌────────────────────────────────────────────────────────────┐    │
│   │                          POD                                │    │
│   │                                                             │    │
│   │   ┌───────────────────────────────────────────────────┐    │    │
│   │   │              PostgreSQL Container                  │    │    │
│   │   │                                                    │    │    │
│   │   │   /var/lib/postgresql/data ────────────┐          │    │    │
│   │   └───────────────────────────────────────────────────┘    │    │
│   │                                             │               │    │
│   └─────────────────────────────────────────────│───────────────┘    │
│                                                 │                     │
│                                                 ▼                     │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                    EBS VOLUME (gp3)                          │   │
│   │                                                              │   │
│   │   100 GB persistenter Speicher                              │   │
│   │   - Überlebt Pod-Neustarts                                  │   │
│   │   - Automatische Snapshots möglich                          │   │
│   │   - Verschlüsselt                                           │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Amazon EFS (Elastic File System)

### Was ist EFS?

EFS ist ein **Network File System** – mehrere Pods können gleichzeitig auf die gleichen Dateien zugreifen.

```
┌─────────────────────────────────────────────────────────────────────┐
│                      AMAZON EFS                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     EFS FILE SYSTEM                            │ │
│   │                                                                │ │
│   │   /shared-data                                                 │ │
│   │   ├── /uploads                                                 │ │
│   │   ├── /temp                                                    │ │
│   │   └── /config                                                  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                               │                                      │
│           ┌───────────────────┼───────────────────┐                 │
│           │                   │                   │                  │
│           ▼                   ▼                   ▼                  │
│   ┌─────────────┐     ┌─────────────┐     ┌─────────────┐           │
│   │    Pod 1    │     │    Pod 2    │     │    Pod 3    │           │
│   │   (Node A)  │     │   (Node B)  │     │   (Node A)  │           │
│   │             │     │             │     │             │           │
│   │ /mnt/efs────│─────│─────────────│─────│────/mnt/efs│           │
│   └─────────────┘     └─────────────┘     └─────────────┘           │
│                                                                      │
│   Alle Pods sehen die gleichen Dateien!                             │
│                                                                      │
│   EBS vs EFS:                                                        │
│   ┌─────────────────────────┬─────────────────────────┐             │
│   │         EBS             │          EFS            │              │
│   ├─────────────────────────┼─────────────────────────┤             │
│   │ Ein Pod gleichzeitig    │ Viele Pods gleichzeitig│              │
│   │ An einen Node gebunden  │ Über Nodes verfügbar   │              │
│   │ Block Storage           │ File Storage           │              │
│   │ Günstiger              │ Teurer                  │              │
│   └─────────────────────────┴─────────────────────────┘             │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### EFS Mount Targets

EFS wird über **Mount Targets** in jeder Availability Zone verfügbar gemacht:

```
                         EFS FILE SYSTEM
                              │
            ┌─────────────────┼─────────────────┐
            │                 │                 │
            ▼                 ▼                 ▼
    ┌───────────────┐ ┌───────────────┐ ┌───────────────┐
    │ Mount Target  │ │ Mount Target  │ │ Mount Target  │
    │    AZ-A       │ │    AZ-B       │ │    AZ-C       │
    │ 10.112.2.100 │ │ 10.112.3.100 │ │ 10.112.4.100 │
    └───────────────┘ └───────────────┘ └───────────────┘
            │                 │                 │
            ▼                 ▼                 ▼
    ┌───────────────┐ ┌───────────────┐ ┌───────────────┐
    │  Worker Node  │ │  Worker Node  │ │  Worker Node  │
    │    (AZ-A)     │ │    (AZ-B)     │ │    (AZ-C)     │
    └───────────────┘ └───────────────┘ └───────────────┘
```

---

## 8. Helm & Add-ons

### Was ist Helm?

**Helm** ist der **Paketmanager für Kubernetes** – wie apt für Ubuntu oder npm für Node.js.

```
┌─────────────────────────────────────────────────────────────────────┐
│                          HELM                                        │
│                                                                      │
│   Ohne Helm:                          Mit Helm:                      │
│                                                                      │
│   deployment.yaml                     helm install nginx             │
│   service.yaml                                │                      │
│   configmap.yaml                              ▼                      │
│   secret.yaml                          ┌─────────────────┐          │
│   ingress.yaml                         │   Helm Chart    │          │
│   serviceaccount.yaml                  │                 │          │
│        │                               │   Enthält alle  │          │
│        │                               │   YAML-Files    │          │
│        │ kubectl apply -f ...          │   + Variablen   │          │
│        │ kubectl apply -f ...          │   + Defaults    │          │
│        │ kubectl apply -f ...          └─────────────────┘          │
│        │                                       │                     │
│        ▼                                       ▼                     │
│   ┌─────────────────┐               ┌─────────────────┐             │
│   │   Kubernetes    │               │   Kubernetes    │             │
│   │   Cluster       │               │   Cluster       │             │
│   └─────────────────┘               └─────────────────┘             │
│                                                                      │
│   Mühsam & Fehleranfällig            Einfach & Reproduzierbar       │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Wichtige Helm-Installationen im Foundation-Modul

```
┌─────────────────────────────────────────────────────────────────────┐
│                    HELM ADD-ONS                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  1. INGRESS-NGINX                                              │ │
│   │                                                                │ │
│   │     "Die Eingangstür für HTTP-Traffic"                        │ │
│   │                                                                │ │
│   │     Internet → Load Balancer → Ingress → Service → Pod        │ │
│   │                                                                │ │
│   │     ┌──────────────┐      ┌──────────────┐                    │ │
│   │     │ api.example.com ──► │  API Service │                    │ │
│   │     │ web.example.com ──► │  Web Service │                    │ │
│   │     └──────────────┘      └──────────────┘                    │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  2. EXTERNAL-DNS                                               │ │
│   │                                                                │ │
│   │     Automatische DNS-Einträge in Route53                      │ │
│   │                                                                │ │
│   │     Ingress mit Host: api.example.com                         │ │
│   │              │                                                 │ │
│   │              ▼                                                 │ │
│   │     ExternalDNS erkennt das                                   │ │
│   │              │                                                 │ │
│   │              ▼                                                 │ │
│   │     Route53: api.example.com → Load Balancer IP               │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  3. CERT-MANAGER                                               │ │
│   │                                                                │ │
│   │     Automatische SSL/TLS-Zertifikate (Let's Encrypt)          │ │
│   │                                                                │ │
│   │     1. Ingress braucht HTTPS                                  │ │
│   │     2. Cert-Manager sieht Anforderung                         │ │
│   │     3. Holt Zertifikat von Let's Encrypt                      │ │
│   │     4. Speichert als Kubernetes Secret                        │ │
│   │     5. Ingress verwendet Zertifikat                           │ │
│   │     6. Automatische Erneuerung vor Ablauf                     │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  4. AWS LOAD BALANCER CONTROLLER                               │ │
│   │                                                                │ │
│   │     Erstellt automatisch AWS ALBs/NLBs                        │ │
│   │                                                                │ │
│   │     Kubernetes Service          →   AWS Network Load Balancer │ │
│   │     (type: LoadBalancer)                                       │ │
│   │                                                                │ │
│   │     Kubernetes Ingress          →   AWS Application LB        │ │
│   │     (class: alb)                                               │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  5. CLUSTER AUTOSCALER                                         │ │
│   │                                                                │ │
│   │     Skaliert Worker Nodes automatisch                         │ │
│   │                                                                │ │
│   │     Pods pending?        →   Neue Nodes starten               │ │
│   │     Nodes underutilized? →   Nodes herunterfahren             │ │
│   │                                                                │ │
│   │     ┌─────────────────────────────────────────────────────┐   │ │
│   │     │  Min: 2 Nodes  │  Current: 5  │  Max: 10 Nodes     │   │ │
│   │     └─────────────────────────────────────────────────────┘   │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │  6. METRICS SERVER                                             │ │
│   │                                                                │ │
│   │     Sammelt CPU/Memory-Metriken                               │ │
│   │                                                                │ │
│   │     Ermöglicht:                                                │ │
│   │     - kubectl top nodes                                        │ │
│   │     - kubectl top pods                                         │ │
│   │     - Horizontal Pod Autoscaler (HPA)                          │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 9. Sicherheitskonzepte

### IAM Roles für Service Accounts (IRSA)

Pods können AWS-Ressourcen mit **feingranularen Berechtigungen** nutzen:

```
┌─────────────────────────────────────────────────────────────────────┐
│                    IRSA (IAM Roles for Service Accounts)             │
│                                                                      │
│   Traditionell (unsicher):                                          │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │  Pod mit AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY          │   │
│   │                                                              │   │
│   │  - Secrets in Environment Variables 😟                       │   │
│   │  - Alle Pods gleiche Rechte 😟                               │   │
│   │  - Keys müssen rotiert werden 😟                             │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   Mit IRSA (sicher):                                                │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                                                              │   │
│   │   ┌─────────────────┐      ┌─────────────────────────────┐  │   │
│   │   │  Service Account│ ───► │  IAM Role                   │  │   │
│   │   │  (K8s)          │      │  (AWS)                      │  │   │
│   │   │                 │      │                             │  │   │
│   │   │  Name: my-app   │      │  Policy: Nur S3:GetObject  │  │   │
│   │   │                 │      │  in bucket-xyz             │  │   │
│   │   └─────────────────┘      └─────────────────────────────┘  │   │
│   │          │                                                   │   │
│   │          ▼                                                   │   │
│   │   ┌─────────────────┐                                       │   │
│   │   │      Pod        │                                       │   │
│   │   │                 │                                       │   │
│   │   │  Bekommt auto-  │                                       │   │
│   │   │  matisch temp.  │                                       │   │
│   │   │  AWS Credentials│                                       │   │
│   │   └─────────────────┘                                       │   │
│   │                                                              │   │
│   │  ✓ Keine Secrets nötig                                      │   │
│   │  ✓ Automatische Rotation                                    │   │
│   │  ✓ Least Privilege pro Pod                                  │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Security Groups

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SECURITY GROUPS                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   EKS Control Plane Security Group                            │ │
│   │                                                                │ │
│   │   Inbound:                                                     │ │
│   │   - Port 443 von VPC CIDR                                     │ │
│   │   - Port 443 von VPN CIDR                                     │ │
│   │                                                                │ │
│   │   Outbound:                                                    │ │
│   │   - Alle Ports zu Worker Nodes                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Worker Node Security Group                                   │ │
│   │                                                                │ │
│   │   Inbound:                                                     │ │
│   │   - Alle Ports von anderen Worker Nodes                       │ │
│   │   - Port 443 von Control Plane                                │ │
│   │   - Port 10250 (kubelet) von Control Plane                    │ │
│   │                                                                │ │
│   │   Outbound:                                                    │ │
│   │   - Alles erlaubt (für Updates, ECR, etc.)                    │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 10. Workflow-Ablauf

### Foundation Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    FOUNDATION DEPLOYMENT                                 │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────┐     │
│   │                        PHASE 1                                 │     │
│   │                      (Netzwerk)                                │     │
│   │                                                                │     │
│   │   Muss vorher abgeschlossen sein:                             │     │
│   │   - VPC erstellt                                               │     │
│   │   - Subnets erstellt                                          │     │
│   │   - NAT Gateway erstellt                                       │     │
│   │   - SSM Parameter geschrieben                                  │     │
│   └───────────────────────────────────────────────────────────────┘     │
│                              │                                           │
│                              ▼                                           │
│   ┌───────────────────────────────────────────────────────────────┐     │
│   │                        PHASE 2                                 │     │
│   │                     (Foundation)                               │     │
│   │                                                                │     │
│   │   1. OpenTofu Init                                             │     │
│   │      └── Backend konfigurieren (S3)                           │     │
│   │      └── Provider initialisieren                               │     │
│   │                                                                │     │
│   │   2. OpenTofu Plan                                             │     │
│   │      └── Liest SSM Parameter (VPC, Subnets)                   │     │
│   │      └── Berechnet Ressourcen                                 │     │
│   │                                                                │     │
│   │   3. OpenTofu Apply                                            │     │
│   │      ├── EKS Cluster erstellen (~15 min)                      │     │
│   │      ├── Node Group erstellen (~10 min)                       │     │
│   │      ├── Add-ons installieren                                 │     │
│   │      ├── EFS erstellen + Mount Targets                        │     │
│   │      └── SSM Parameter schreiben                              │     │
│   │                                                                │     │
│   │   4. Helm-Installationen                                       │     │
│   │      ├── ingress-nginx                                         │     │
│   │      ├── external-dns                                          │     │
│   │      ├── cert-manager                                          │     │
│   │      ├── aws-load-balancer-controller                         │     │
│   │      ├── cluster-autoscaler                                   │     │
│   │      └── metrics-server                                        │     │
│   └───────────────────────────────────────────────────────────────┘     │
│                                                                          │
│   Geschätzte Laufzeit: ~25-30 Minuten                                   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### SSM Parameter (Input/Output)

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    SSM PARAMETER FLOW                                    │
│                                                                          │
│   INPUT (von Network-Pipeline):                                          │
│   ┌───────────────────────────────────────────────────────────────┐     │
│   │   /devops03/riai/network/vpc_id           = vpc-0123456789    │     │
│   │   /devops03/riai/network/vpc_cidr         = 10.112.0.0/21     │     │
│   │   /devops03/riai/network/eks_subnet_ids   = subnet-a,subnet-b │     │
│   └───────────────────────────────────────────────────────────────┘     │
│                              │                                           │
│                              ▼                                           │
│                     FOUNDATION PIPELINE                                  │
│                              │                                           │
│                              ▼                                           │
│   OUTPUT (für andere Pipelines):                                         │
│   ┌───────────────────────────────────────────────────────────────┐     │
│   │   /devops03/riai/eks/cluster_name         = devops03-riai-eks │     │
│   │   /devops03/riai/eks/cluster_endpoint     = https://xxx.eks.  │     │
│   │   /devops03/riai/eks/oidc_provider_arn    = arn:aws:iam::...  │     │
│   │   /devops03/riai/efs/file_system_id       = fs-0123456789     │     │
│   │   /devops03/riai/alb/dns_name             = xxx.elb.amazonaws │     │
│   └───────────────────────────────────────────────────────────────┘     │
│                              │                                           │
│                              ▼                                           │
│              Kafka, Aurora, Keycloak, Temporal, etc.                    │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 11. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **API Server** | Zentrale Komponente von Kubernetes, die alle Anfragen verarbeitet |
| **Container** | Leichtgewichtige, isolierte Laufzeitumgebung für Anwendungen |
| **Control Plane** | "Gehirn" von Kubernetes – verwaltet den Cluster-Zustand |
| **CoreDNS** | DNS-Server innerhalb des Kubernetes-Clusters |
| **Data Plane** | Worker Nodes, auf denen Container laufen |
| **Deployment** | Kubernetes-Ressource, die Pods mit gewünschter Anzahl verwaltet |
| **EBS** | Elastic Block Store – persistenter Speicher für einzelne Pods |
| **EFS** | Elastic File System – geteilter Speicher für mehrere Pods |
| **EKS** | Elastic Kubernetes Service – managed Kubernetes von AWS |
| **etcd** | Verteilte Datenbank, die den Cluster-Zustand speichert |
| **Helm** | Paketmanager für Kubernetes |
| **Ingress** | Kubernetes-Ressource für HTTP/HTTPS-Routing |
| **IRSA** | IAM Roles for Service Accounts – sichere AWS-Authentifizierung |
| **Kubelet** | Agent auf jedem Worker Node |
| **kube-proxy** | Netzwerk-Proxy für Kubernetes Services |
| **Namespace** | Virtuelle Cluster innerhalb eines Clusters (Isolation) |
| **Node** | Server in einem Kubernetes-Cluster |
| **Node Group** | Gruppe von identisch konfigurierten Worker Nodes |
| **OIDC** | OpenID Connect – Protokoll für Authentifizierung |
| **Pod** | Kleinste deploybare Einheit in Kubernetes |
| **Service** | Kubernetes-Ressource für stabiles Networking zu Pods |
| **VPC CNI** | AWS Plugin für Pod-Networking im VPC |

---

## Weiterführende Dokumentation

- [Amazon EKS User Guide](https://docs.aws.amazon.com/eks/latest/userguide/)
- [Kubernetes Documentation](https://kubernetes.io/docs/)
- [Helm Documentation](https://helm.sh/docs/)
- [EFS CSI Driver](https://github.com/kubernetes-sigs/aws-efs-csi-driver)

---

*Erstellt: März 2026*  
*Modul: `aws/foundation/`*  
*Workflow: `ot_foundation_aws_deployment.yml`*
