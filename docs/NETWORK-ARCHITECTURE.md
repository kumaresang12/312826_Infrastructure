# Netzwerk-Architektur: AWS VPC mit Transit Gateway Hub-Spoke

Diese Dokumentation erklärt die Netzwerkarchitektur, die von den Workflows `ot_network_aws_deployment` und `ot_network_hub_configuration` erstellt wird. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist ein Netzwerk in der Cloud?](#1-einführung-was-ist-ein-netzwerk-in-der-cloud)
2. [Die Grundbausteine](#2-die-grundbausteine)
3. [Unsere Architektur im Überblick](#3-unsere-architektur-im-überblick)
4. [Komponenten im Detail](#4-komponenten-im-detail)
5. [Routing: Wie findet der Traffic seinen Weg?](#5-routing-wie-findet-der-traffic-seinen-weg)
6. [Hub-Spoke-Architektur](#6-hub-spoke-architektur)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Sicherheitsaspekte](#8-sicherheitsaspekte)
9. [Glossar](#9-glossar)

---

## 1. Einführung: Was ist ein Netzwerk in der Cloud?

Stellen Sie sich ein Bürogebäude vor:
- Das **Gebäude** selbst ist Ihr **VPC** (Virtual Private Cloud) - ein abgeschlossener, privater Bereich in AWS
- Die **Stockwerke** sind Ihre **Subnets** - Unterteilungen für verschiedene Zwecke
- Die **Eingangstür** ist das **Internet Gateway** - der Weg zum Internet
- Die **Aufzüge** sind die **Route Tables** - sie bestimmen, wohin der Verkehr geht
- Die **Sicherheitskontrollen** sind **Security Groups** - sie prüfen, wer rein darf

In der Cloud bauen wir ein virtuelles Netzwerk, in dem unsere Anwendungen (Container, Datenbanken, etc.) sicher kommunizieren können.

---

## 2. Die Grundbausteine

### 2.1 VPC (Virtual Private Cloud)

```
┌─────────────────────────────────────────────────────────────┐
│                         VPC                                 │
│                   (z.B. 10.112.0.0/21)                      │
│                                                             │
│   Ihr privater, isolierter Netzwerkbereich in AWS          │
│   Hier leben alle Ihre Ressourcen                          │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

**Was ist das?**
- Ein VPC ist wie ein eigenes Rechenzentrum in der Cloud
- Es hat einen **CIDR-Block** (z.B. `10.112.0.0/21`), der festlegt, welche IP-Adressen verfügbar sind
- `/21` bedeutet: 2.048 IP-Adressen stehen zur Verfügung

**Warum brauchen wir das?**
- Isolation: Niemand außerhalb kann Ihre Ressourcen sehen
- Kontrolle: Sie bestimmen, wer rein und raus darf
- Organisation: Strukturierung Ihrer Infrastruktur

---

### 2.2 Subnets (Subnetze)

Subnets unterteilen das VPC in kleinere Bereiche. Wir erstellen **6 Subnets**:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                              VPC (10.112.0.0/21)                        │
│                                                                         │
│  ┌──────────────────────────────┐  ┌──────────────────────────────┐    │
│  │     ÖFFENTLICHE SUBNETS      │  │     ÖFFENTLICHE SUBNETS      │    │
│  │        (Public)              │  │        (Public)              │    │
│  │                              │  │                              │    │
│  │   Subnet 1: 10.112.0.0/24    │  │   Subnet 2: 10.112.1.0/24    │    │
│  │   Availability Zone A        │  │   Availability Zone B        │    │
│  │                              │  │                              │    │
│  │   → Load Balancer            │  │   → Load Balancer            │    │
│  │   → NAT Gateway              │  │   → NAT Gateway              │    │
│  └──────────────────────────────┘  └──────────────────────────────┘    │
│                                                                         │
│  ┌──────────────────────────────┐  ┌──────────────────────────────┐    │
│  │     PRIVATE SUBNETS (EKS)    │  │     PRIVATE SUBNETS (EKS)    │    │
│  │                              │  │                              │    │
│  │   Subnet 3: 10.112.2.0/24    │  │   Subnet 4: 10.112.3.0/24    │    │
│  │   Availability Zone A        │  │   Availability Zone B        │    │
│  │                              │  │                              │    │
│  │   → Kubernetes Worker Nodes  │  │   → Kubernetes Worker Nodes  │    │
│  │   → Container/Pods           │  │   → Container/Pods           │    │
│  └──────────────────────────────┘  └──────────────────────────────┘    │
│                                                                         │
│  ┌──────────────────────────────┐  ┌──────────────────────────────┐    │
│  │     PRIVATE SUBNETS (SQL)    │  │     PRIVATE SUBNETS (SQL)    │    │
│  │                              │  │                              │    │
│  │   Subnet 5: 10.112.4.0/24    │  │   Subnet 6: 10.112.5.0/24    │    │
│  │   Availability Zone A        │  │   Availability Zone B        │    │
│  │                              │  │                              │    │
│  │   → Aurora/RDS Datenbanken   │  │   → Aurora/RDS Datenbanken   │    │
│  │   → Redis Cache              │  │   → Redis Cache              │    │
│  └──────────────────────────────┘  └──────────────────────────────┘    │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

#### Öffentlich vs. Privat

| Typ | Beschreibung | Beispiel-Ressourcen |
|-----|--------------|---------------------|
| **Öffentlich** | Hat direkten Internetzugang. Ressourcen können eine öffentliche IP bekommen. | Load Balancer, NAT Gateways, Bastion Hosts |
| **Privat** | Kein direkter Internetzugang. Nur über NAT Gateway erreichbar. | EKS Worker Nodes, Datenbanken, interne Services |

#### Availability Zones (AZs)

```
                    AWS Region (eu-central-1)
    ┌─────────────────────┬─────────────────────┐
    │   AZ-A              │   AZ-B              │
    │   (eu-central-1a)   │   (eu-central-1b)   │
    │                     │                     │
    │   Rechenzentrum 1   │   Rechenzentrum 2   │
    │                     │                     │
    │   Eigene Stromver-  │   Eigene Stromver-  │
    │   sorgung & Kühlung │   sorgung & Kühlung │
    └─────────────────────┴─────────────────────┘
```

**Warum 2 AZs?**
- **Hochverfügbarkeit**: Fällt ein Rechenzentrum aus, läuft alles im anderen weiter
- **Redundanz**: Daten werden in beiden AZs repliziert
- **Load Balancing**: Traffic wird auf beide verteilt

---

### 2.3 Internet Gateway (IGW)

```
                         ☁️ INTERNET ☁️
                              │
                              │
                    ┌─────────▼─────────┐
                    │  Internet Gateway │
                    │       (IGW)       │
                    │                   │
                    │   Eingangstor     │
                    │   zum Internet    │
                    └─────────┬─────────┘
                              │
                              ▼
                    ┌─────────────────────┐
                    │       VPC           │
                    └─────────────────────┘
```

**Was macht es?**
- Ermöglicht bidirektionale Kommunikation zwischen VPC und Internet
- Ressourcen in öffentlichen Subnets können das Internet erreichen
- Das Internet kann Ressourcen mit öffentlicher IP erreichen

---

### 2.4 NAT Gateway

```
    Private Subnet                NAT Gateway              Internet
    (kein Internet)              (im Public Subnet)
                                       
    ┌──────────────┐            ┌──────────────┐         ┌──────────┐
    │              │            │              │         │          │
    │  EKS Node    │──Request──▶│  NAT Gateway │────────▶│ Internet │
    │  10.112.2.5  │            │  52.1.2.3    │         │          │
    │              │◀─Response──│              │◀────────│          │
    └──────────────┘            └──────────────┘         └──────────┘
                                       
                         Die Antwort kommt zurück,
                         aber niemand von außen
                         kann eine Verbindung
                         initiieren!
```

**Was macht es?**
- Erlaubt privaten Ressourcen, das Internet zu erreichen (z.B. für Updates)
- Versteckt die privaten IP-Adressen hinter einer öffentlichen IP
- **Einbahnstraße**: Nur ausgehende Verbindungen möglich

**Warum 2 NAT Gateways?**
- Eines pro Availability Zone
- Hochverfügbarkeit: Fällt eines aus, funktioniert das andere noch

---

### 2.5 Route Tables (Routing-Tabellen)

Route Tables sind wie Wegweiser. Sie sagen dem Netzwerk: "Wenn du zu dieser Adresse willst, geh diesen Weg."

#### Public Route Table

```
┌────────────────────────────────────────────────────────────┐
│                 PUBLIC ROUTE TABLE                          │
├─────────────────────────┬──────────────────────────────────┤
│     Ziel (Destination)  │     Nächster Schritt (Target)    │
├─────────────────────────┼──────────────────────────────────┤
│     10.112.0.0/21       │     local (innerhalb VPC)        │
│     0.0.0.0/0           │     Internet Gateway             │
│     10.100.0.0/21       │     Transit Gateway (→ Hub)      │
└─────────────────────────┴──────────────────────────────────┘
```

#### Private Route Tables (pro AZ)

```
┌────────────────────────────────────────────────────────────┐
│                 PRIVATE ROUTE TABLE (AZ-A)                  │
├─────────────────────────┬──────────────────────────────────┤
│     Ziel (Destination)  │     Nächster Schritt (Target)    │
├─────────────────────────┼──────────────────────────────────┤
│     10.112.0.0/21       │     local (innerhalb VPC)        │
│     0.0.0.0/0           │     NAT Gateway (AZ-A)           │
│     10.100.0.0/21       │     Transit Gateway (→ Hub)      │
└─────────────────────────┴──────────────────────────────────┘
```

**Wie liest man das?**
- `10.112.0.0/21 → local`: Alles im eigenen VPC bleibt lokal
- `0.0.0.0/0 → IGW/NAT`: Alles andere geht zum Internet
- `10.100.0.0/21 → TGW`: Traffic zum Hub-VPC geht über Transit Gateway

---

## 3. Unsere Architektur im Überblick

```
                              ☁️ INTERNET ☁️
                                    │
                    ┌───────────────┴───────────────┐
                    │       Internet Gateway        │
                    └───────────────┬───────────────┘
                                    │
┌───────────────────────────────────┴──────────────────────────────────────┐
│                          VPC (10.112.0.0/21)                              │
│                                                                           │
│   AZ-A                                         AZ-B                       │
│   ┌─────────────────────┐                     ┌─────────────────────┐    │
│   │  Public Subnet      │                     │  Public Subnet      │    │
│   │  10.112.0.0/24      │                     │  10.112.1.0/24      │    │
│   │                     │                     │                     │    │
│   │  ┌───────────────┐  │                     │  ┌───────────────┐  │    │
│   │  │  NAT Gateway  │  │                     │  │  NAT Gateway  │  │    │
│   │  │  (für AZ-A)   │  │                     │  │  (für AZ-B)   │  │    │
│   │  └───────┬───────┘  │                     │  └───────┬───────┘  │    │
│   └──────────│──────────┘                     └──────────│──────────┘    │
│              │                                           │               │
│   ┌──────────▼──────────┐                     ┌──────────▼──────────┐    │
│   │  Private EKS        │                     │  Private EKS        │    │
│   │  10.112.2.0/24      │                     │  10.112.3.0/24      │    │
│   │                     │                     │                     │    │
│   │  ┌───────────────┐  │                     │  ┌───────────────┐  │    │
│   │  │ EKS Worker    │  │◄────────────────────│  │ EKS Worker    │  │    │
│   │  │ Nodes         │  │    Kommunikation    │  │ Nodes         │  │    │
│   │  └───────────────┘  │                     │  └───────────────┘  │    │
│   └─────────────────────┘                     └─────────────────────┘    │
│                                                                           │
│   ┌─────────────────────┐                     ┌─────────────────────┐    │
│   │  Private SQL        │                     │  Private SQL        │    │
│   │  10.112.4.0/24      │                     │  10.112.5.0/24      │    │
│   │                     │                     │                     │    │
│   │  ┌───────────────┐  │     Replikation     │  ┌───────────────┐  │    │
│   │  │ Aurora        │  │◄───────────────────►│  │ Aurora        │  │    │
│   │  │ Primary       │  │                     │  │ Replica       │  │    │
│   │  └───────────────┘  │                     │  └───────────────┘  │    │
│   └─────────────────────┘                     └─────────────────────┘    │
│                                                                           │
│   ┌──────────────────────────────────────────────────────────────────┐   │
│   │                     TRANSIT GATEWAY                               │   │
│   │                                                                   │   │
│   │   Verbindet dieses VPC mit dem Hub-VPC in einem anderen Account  │   │
│   └───────────────────────────────┬──────────────────────────────────┘   │
│                                   │                                       │
└───────────────────────────────────┼───────────────────────────────────────┘
                                    │
                            TGW Peering
                                    │
                                    ▼
                    ┌───────────────────────────────┐
                    │      HUB TRANSIT GATEWAY      │
                    │      (anderer AWS Account)    │
                    └───────────────────────────────┘
```

---

## 4. Komponenten im Detail

### 4.1 Transit Gateway (TGW)

Der Transit Gateway ist wie ein **zentraler Bahnhof** für Netzwerkverkehr.

```
                        Transit Gateway
                              │
            ┌─────────────────┼─────────────────┐
            │                 │                 │
            ▼                 ▼                 ▼
       ┌─────────┐      ┌─────────┐      ┌─────────┐
       │  VPC A  │      │  VPC B  │      │  VPC C  │
       └─────────┘      └─────────┘      └─────────┘
```

**Ohne Transit Gateway:**
- Jedes VPC müsste mit jedem anderen direkt verbunden werden
- Bei 5 VPCs: 10 Verbindungen nötig
- Bei 10 VPCs: 45 Verbindungen nötig

**Mit Transit Gateway:**
- Jedes VPC verbindet sich nur mit dem TGW
- Bei 5 VPCs: 5 Verbindungen
- Bei 10 VPCs: 10 Verbindungen

### 4.2 Transit Gateway VPC Attachment

```
┌─────────────────────────────────────────────────────────┐
│                          VPC                             │
│                                                          │
│   ┌──────────────────┐      ┌──────────────────┐        │
│   │  Public Subnet   │      │  Public Subnet   │        │
│   │  (AZ-A)          │      │  (AZ-B)          │        │
│   │        │         │      │        │         │        │
│   └────────┼─────────┘      └────────┼─────────┘        │
│            │                         │                   │
│            └────────────┬────────────┘                   │
│                         │                                │
│              ┌──────────▼──────────┐                     │
│              │   VPC Attachment    │                     │
│              │   (Verbindung zum   │                     │
│              │   Transit Gateway)  │                     │
│              └──────────┬──────────┘                     │
│                         │                                │
└─────────────────────────┼────────────────────────────────┘
                          │
                          ▼
              ┌───────────────────────┐
              │    Transit Gateway    │
              └───────────────────────┘
```

Das **VPC Attachment** ist die Verbindung zwischen VPC und Transit Gateway:
- Wird in den **Public Subnets** erstellt (eines pro AZ)
- Ermöglicht bidirektionalen Traffic

### 4.3 Transit Gateway Peering

Verbindet Transit Gateways **über AWS-Account-Grenzen hinweg**:

```
        AWS Account: Development                  AWS Account: Hub
    ┌─────────────────────────────┐         ┌─────────────────────────────┐
    │                             │         │                             │
    │   ┌─────────────────────┐   │         │   ┌─────────────────────┐   │
    │   │    Dev VPC          │   │         │   │    Hub VPC          │   │
    │   │    10.112.0.0/21    │   │         │   │    10.100.0.0/21    │   │
    │   └──────────┬──────────┘   │         │   └──────────┬──────────┘   │
    │              │              │         │              │              │
    │   ┌──────────▼──────────┐   │         │   ┌──────────▼──────────┐   │
    │   │   Dev TGW           │   │         │   │   Hub TGW           │   │
    │   │                     │◄──┼─────────┼──►│                     │   │
    │   │                     │   │ PEERING │   │                     │   │
    │   └─────────────────────┘   │         │   └─────────────────────┘   │
    │                             │         │                             │
    └─────────────────────────────┘         └─────────────────────────────┘
```

**Wichtig:**
- Das Peering muss vom **Hub-Account akzeptiert** werden
- Erst nach Akzeptanz fließt Traffic

---

## 5. Routing: Wie findet der Traffic seinen Weg?

### 5.1 Innerhalb des VPC (lokal)

```
    EKS Node (10.112.2.5)                    Aurora DB (10.112.4.10)
         │                                          ▲
         │ 1. Anfrage an 10.112.4.10                │
         │                                          │
         ▼                                          │
    Route Table prüft:                              │
    10.112.0.0/21 → local                           │
         │                                          │
         │ 2. Ziel ist im VPC!                      │
         │    Direkte Zustellung                    │
         └──────────────────────────────────────────┘
```

### 5.2 Zum Internet (ausgehend)

```
    EKS Node (10.112.2.5)          NAT GW          IGW           Internet
         │                           │              │                │
         │ 1. Anfrage an             │              │                │
         │    8.8.8.8                │              │                │
         ▼                           │              │                │
    Route Table:                     │              │                │
    0.0.0.0/0 → NAT GW               │              │                │
         │                           │              │                │
         │ 2. Zum NAT Gateway        │              │                │
         └──────────────────────────►│              │                │
                                     │ 3. NAT       │                │
                                     │    übersetzt │                │
                                     └─────────────►│                │
                                                    │ 4. Zum Internet│
                                                    └───────────────►│
                                                                     │
         ◄───────────────────────────────────────────────────────────┘
                                    Antwort kommt zurück
```

### 5.3 Zum Hub-VPC (über Transit Gateway)

```
    EKS Node              TGW                TGW Peering            Hub TGW              Hub VPC
    (10.112.2.5)          (lokal)            (Account-übergreifend) (Hub Account)        (10.100.0.0/21)
         │                   │                    │                     │                    │
         │ 1. Anfrage an     │                    │                     │                    │
         │    10.100.0.50    │                    │                     │                    │
         ▼                   │                    │                     │                    │
    Route Table:             │                    │                     │                    │
    10.100.0.0/21 → TGW      │                    │                     │                    │
         │                   │                    │                     │                    │
         │ 2. Zum TGW        │                    │                     │                    │
         └──────────────────►│                    │                     │                    │
                             │ 3. TGW Route Table │                     │                    │
                             │    10.100.0.0/21   │                     │                    │
                             │    → Peering       │                     │                    │
                             └───────────────────►│                     │                    │
                                                  │ 4. Über Peering     │                    │
                                                  │    zum Hub TGW      │                    │
                                                  └────────────────────►│                    │
                                                                        │ 5. Hub TGW Route   │
                                                                        │    10.100.0.0/21   │
                                                                        │    → Hub VPC       │
                                                                        └───────────────────►│
                                                                                             │
         ◄───────────────────────────────────────────────────────────────────────────────────┘
                                              Antwort nimmt gleichen Weg zurück
```

---

## 6. Hub-Spoke-Architektur

Unsere Architektur folgt dem **Hub-Spoke-Muster**:

```
                                    ┌─────────────────────┐
                                    │                     │
                                    │    HUB ACCOUNT      │
                                    │                     │
                                    │  ┌───────────────┐  │
                                    │  │   Hub VPC     │  │
                                    │  │10.100.0.0/21  │  │
           ┌────────────────────────├──│               │──┼────────────────────────┐
           │                        │  │  Shared       │  │                        │
           │                        │  │  Services     │  │                        │
           │                        │  └───────────────┘  │                        │
           │                        │         │           │                        │
           │                        │  ┌──────▼──────┐    │                        │
           │                        │  │  Hub TGW    │    │                        │
           │                        │  └──────┬──────┘    │                        │
           │                        │         │           │                        │
           │                        └─────────┼───────────┘                        │
           │                                  │                                    │
           │           ┌──────────────────────┼──────────────────────┐            │
           │           │                      │                      │            │
    ┌──────▼──────┐    │               ┌──────▼──────┐        ┌──────▼──────┐     │
    │ TGW Peering │    │               │ TGW Peering │        │ TGW Peering │     │
    └──────┬──────┘    │               └──────┬──────┘        └──────┬──────┘     │
           │           │                      │                      │            │
    ┌──────▼──────┐    │               ┌──────▼──────┐        ┌──────▼──────┐     │
    │  Dev TGW    │    │               │  Prod TGW   │        │  Test TGW   │     │
    └──────┬──────┘    │               └──────┬──────┘        └──────┬──────┘     │
           │           │                      │                      │            │
    ┌──────▼──────┐    │               ┌──────▼──────┐        ┌──────▼──────┐     │
    │  Dev VPC    │    │               │  Prod VPC   │        │  Test VPC   │     │
    │10.112.0.0/21│    │               │10.114.0.0/21│        │10.116.0.0/21│     │
    └─────────────┘    │               └─────────────┘        └─────────────┘     │
                       │                                                           │
    DEV ACCOUNT        │               PROD ACCOUNT            TEST ACCOUNT        │
                       │                                                           │
```

### Vorteile dieser Architektur

| Vorteil | Beschreibung |
|---------|--------------|
| **Zentralisierung** | Shared Services (DNS, Logging, etc.) nur einmal im Hub |
| **Skalierbarkeit** | Neue Accounts einfach anbinden |
| **Sicherheit** | Traffic kann zentral im Hub gefiltert werden |
| **Kosteneffizienz** | Gemeinsame Nutzung von Ressourcen |
| **Isolation** | Accounts können sich nicht direkt erreichen |

---

## 7. Workflow-Ablauf

### 7.1 Workflow 1: `ot_network_aws_deployment`

Wird im **Ziel-Account** (z.B. Dev, Prod) ausgeführt:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    ot_network_aws_deployment.yml                             │
│                    (Läuft im Ziel-Account)                                   │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│   ┌────────────────────┐                                                     │
│   │ 1. OpenTofu Init   │  Initialisiert Terraform/OpenTofu                  │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 2. OpenTofu Plan   │  Zeigt geplante Änderungen                          │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 3. OpenTofu Apply  │  Erstellt alle Ressourcen:                          │
│   │                    │                                                     │
│   │   ✓ VPC                                                                  │
│   │   ✓ 6 Subnets (2 public, 4 private)                                     │
│   │   ✓ Internet Gateway                                                     │
│   │   ✓ 2 NAT Gateways + Elastic IPs                                        │
│   │   ✓ Route Tables (1 public, 2 private)                                  │
│   │   ✓ VPC Flow Logs                                                        │
│   │   ✓ Security Group (EKS Control Plane)                                  │
│   │   ✓ Transit Gateway                                                      │
│   │   ✓ TGW VPC Attachment                                                   │
│   │   ✓ TGW Peering Request (an Hub)                                        │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 4. SSM Parameters  │  Schreibt Outputs in SSM Parameter Store:          │
│   │                    │                                                     │
│   │   /env/client/network/vpc_id                                             │
│   │   /env/client/network/vpc_cidr                                           │
│   │   /env/client/network/eks_subnet_ids                                     │
│   │   /env/client/network/transit_gateway_id                                │
│   │   /env/client/network/peering_attachment_id                              │
│   │   ...                                                                    │
│   └────────────────────┘                                                     │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 7.2 Workflow 2: `ot_network_hub_configuration`

Wird **danach** ausgeführt und konfiguriert den **Hub-Account**:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                    ot_network_hub_configuration.yml                          │
│                    (Verbindet mit Hub-Account)                               │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│   ┌────────────────────┐                                                     │
│   │ 1. Load Target     │  Liest SSM Parameter aus Ziel-Account:             │
│   │    Config (SSM)    │  - vpc_id, vpc_cidr                                │
│   │                    │  - transit_gateway_id                               │
│   │                    │  - peering_attachment_id                            │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 2. Load Hub        │  Liest Hub-Konfiguration aus                        │
│   │    Config          │  GitHub Environment:                                │
│   │                    │  - hub_transit_gw_id                                │
│   │                    │  - hub_vpc_cidr                                     │
│   │                    │  - hub_route_table_ids                              │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 3. Accept Peering  │  Im Hub-Account:                                    │
│   │    (Hub Account)   │                                                     │
│   │                    │  - Findet pending Peering Request                   │
│   │                    │  - Akzeptiert die Verbindung                        │
│   │                    │  - Wartet bis Status "available"                    │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 4. Configure Hub   │  Erstellt Routes im Hub-Account:                    │
│   │    Routes          │                                                     │
│   │                    │  - TGW Route: 10.112.0.0/21 → Peering               │
│   │                    │  - VPC Public RT: 10.112.0.0/21 → TGW               │
│   │                    │  - VPC Private RT: 10.112.0.0/21 → TGW              │
│   └─────────┬──────────┘                                                     │
│             │                                                                │
│   ┌─────────▼──────────┐                                                     │
│   │ 5. Configure Local │  Erstellt Routes im Ziel-Account:                   │
│   │    Routes          │                                                     │
│   │    (Target Account)│  - TGW Route: 10.100.0.0/21 → Peering               │
│   │                    │  - VPC Routes: 10.100.0.0/21 → TGW                  │
│   └────────────────────┘                                                     │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 7.3 Zusammenspiel beider Workflows

```
        Zeit ──────────────────────────────────────────────────────────────►
        
        ot_network_aws_deployment              ot_network_hub_configuration
        ────────────────────────               ────────────────────────────
        
             ┌─────────────┐
        t0   │   Init      │
             └──────┬──────┘
                    │
             ┌──────▼──────┐
        t1   │   Plan      │
             └──────┬──────┘
                    │
             ┌──────▼──────┐
        t2   │   Apply     │─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ┐
             │             │   Peering Request gesendet    │
             └──────┬──────┘                               │
                    │                                      │
             ┌──────▼──────┐                               │
        t3   │ SSM Write   │                               │
             └─────────────┘                               │
                                                           │
             ═══════════════                               │
             WORKFLOW ENDE                                 │
                                                           ▼
                                                    ┌─────────────┐
        t4                                          │ Read SSM    │
                                                    └──────┬──────┘
                                                           │
                                                    ┌──────▼──────┐
        t5                                          │ Read Hub    │
                                                    │ Config      │
                                                    └──────┬──────┘
                                                           │
                                                    ┌──────▼──────┐
        t6                                          │ Accept      │
                                                    │ Peering     │──► Verbindung steht!
                                                    └──────┬──────┘
                                                           │
                                                    ┌──────▼──────┐
        t7                                          │ Hub Routes  │──► Traffic fließt!
                                                    └──────┬──────┘
                                                           │
                                                    ┌──────▼──────┐
        t8                                          │ Local       │──► Bidirektional!
                                                    │ Routes      │
                                                    └─────────────┘
                                                    
                                                    ═══════════════
                                                    WORKFLOW ENDE
```

---

## 8. Sicherheitsaspekte

### 8.1 VPC Flow Logs

Alle Netzwerkaktivitäten werden protokolliert:

```
┌─────────────────────────────────────────────────────────────────┐
│                         VPC FLOW LOGS                            │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│   Jedes Paket wird erfasst:                                      │
│                                                                  │
│   - Quell-IP und Ziel-IP                                         │
│   - Quell-Port und Ziel-Port                                     │
│   - Protokoll (TCP, UDP, ICMP)                                   │
│   - Erlaubt oder abgelehnt?                                      │
│   - Zeitstempel                                                  │
│                                                                  │
│   ┌──────────────┐                                               │
│   │   VPC        │────Logs────►  CloudWatch Log Group            │
│   └──────────────┘                                               │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

### 8.2 Security Groups

Kontrollieren den Traffic auf Ressourcen-Ebene:

```
┌─────────────────────────────────────────────────────────────────┐
│              EKS CONTROL PLANE SECURITY GROUP                    │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│   INBOUND (Eingehend):                                           │
│   ┌──────────────────────────────────────────────────────────┐   │
│   │ Port 443 (HTTPS) │ Von: VPC CIDR │ Kubernetes API       │   │
│   └──────────────────────────────────────────────────────────┘   │
│                                                                  │
│   OUTBOUND (Ausgehend):                                          │
│   ┌──────────────────────────────────────────────────────────┐   │
│   │ Alle Ports       │ Zu: 0.0.0.0/0 │ Erlaubt              │   │
│   └──────────────────────────────────────────────────────────┘   │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

### 8.3 Private Subnets

Datenbanken und Worker Nodes sind **nicht** direkt aus dem Internet erreichbar:

```
                              ☁️ INTERNET ☁️
                                    │
                                    │
                                    ▼
                          ┌─────────────────┐
                          │ Internet Gateway│
                          └────────┬────────┘
                                   │
               ┌───────────────────┼───────────────────┐
               │                   │                   │
               │     Public Subnet │                   │
               │         │         │                   │
               │   ┌─────▼─────┐   │                   │
               │   │Load Balancer  │    ✓ Erreichbar │
               │   └─────┬─────┘   │                   │
               │         │         │                   │
               ├─────────┼─────────┤                   │
               │         │         │                   │
               │  Private Subnet   │                   │
               │         │         │                   │
               │   ┌─────▼─────┐   │                   │
               │   │ EKS Nodes │   │    ✗ Nicht direkt │
               │   └─────┬─────┘   │      erreichbar   │
               │         │         │                   │
               │   ┌─────▼─────┐   │                   │
               │   │  Aurora   │   │    ✗ Nicht direkt │
               │   └───────────┘   │      erreichbar   │
               │                   │                   │
               └───────────────────┘                   │
```

---

## 9. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **AZ (Availability Zone)** | Physisch getrennte Rechenzentren innerhalb einer AWS-Region |
| **CIDR** | Notation für IP-Adressbereiche (z.B. 10.0.0.0/24 = 256 Adressen) |
| **OIDC** | OpenID Connect - sichere Authentifizierung ohne statische Credentials |
| **EIP (Elastic IP)** | Feste öffentliche IP-Adresse, die Ressourcen zugewiesen werden kann |
| **IGW (Internet Gateway)** | Verbindet VPC mit dem Internet |
| **NAT Gateway** | Ermöglicht privaten Ressourcen ausgehenden Internetzugang |
| **Route Table** | Definiert Routing-Regeln für Netzwerkverkehr |
| **Security Group** | Virtuelle Firewall für AWS-Ressourcen |
| **SSM (Systems Manager)** | AWS-Dienst zum Speichern von Konfigurationsparametern |
| **Subnet** | Unterteilung eines VPC in kleinere Netzwerksegmente |
| **TGW (Transit Gateway)** | Zentraler Router zum Verbinden mehrerer VPCs |
| **TGW Peering** | Verbindung zwischen Transit Gateways (auch Account-übergreifend) |
| **VPC (Virtual Private Cloud)** | Isolierter, privater Netzwerkbereich in AWS |
| **VPC Attachment** | Verbindung zwischen VPC und Transit Gateway |
| **VPC Flow Logs** | Protokollierung des Netzwerkverkehrs |

---

## Weiterführende Dokumentation

- [AWS VPC Documentation](https://docs.aws.amazon.com/vpc/)
- [Transit Gateway Guide](https://docs.aws.amazon.com/vpc/latest/tgw/)
- [OpenTofu Documentation](https://opentofu.org/docs/)

---

*Erstellt: März 2026*  
*Workflows: `ot_network_aws_deployment.yml`, `ot_network_hub_configuration.yml`*  
*Modul: `aws/network-tofu/`*
