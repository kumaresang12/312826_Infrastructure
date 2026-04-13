# Aurora-Modul: Amazon Aurora PostgreSQL Datenbank

Diese Dokumentation erklärt das Aurora-Modul, das eine hochverfügbare PostgreSQL-Datenbank auf AWS bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist eine Datenbank?](#1-einführung-was-ist-eine-datenbank)
2. [PostgreSQL erklärt](#2-postgresql-erklärt)
3. [Amazon Aurora: Die Cloud-Datenbank](#3-amazon-aurora-die-cloud-datenbank)
4. [Architektur im Detail](#4-architektur-im-detail)
5. [Hochverfügbarkeit](#5-hochverfügbarkeit)
6. [Sicherheit](#6-sicherheit)
7. [Performance & Skalierung](#7-performance--skalierung)
8. [Backup & Recovery](#8-backup--recovery)
9. [Workflow-Ablauf](#9-workflow-ablauf)
10. [Glossar](#10-glossar)

---

## 1. Einführung: Was ist eine Datenbank?

### Das Problem ohne Datenbank

Stellen Sie sich vor, Sie speichern Kundendaten in Excel-Dateien:

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OHNE DATENBANK                                    │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                    Excel-Dateien                             │   │
│   │                                                              │   │
│   │   Kunden.xlsx        Bestellungen.xlsx    Produkte.xlsx     │   │
│   │                                                              │   │
│   │   Probleme:                                                  │   │
│   │   - Nur einer kann gleichzeitig bearbeiten                  │   │
│   │   - Keine Validierung (Tippfehler)                          │   │
│   │   - Keine Verknüpfungen zwischen Tabellen                   │   │
│   │   - Langsam bei großen Datenmengen                          │   │
│   │   - Kein Backup, keine Versionierung                        │   │
│   │   - Kein Zugriffsschutz                                     │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Eine Datenbank

Eine Datenbank ist ein **System zur organisierten Speicherung von Daten**:

```
┌─────────────────────────────────────────────────────────────────────┐
│                       DATENBANK                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                      DBMS                                      │ │
│   │           (Database Management System)                         │ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │  Tabelle:   │  │  Tabelle:   │  │  Tabelle:   │           │ │
│   │   │  Kunden     │  │ Bestellungen│  │  Produkte   │           │ │
│   │   │             │◄─┼─────────────┼─►│             │           │ │
│   │   │  id         │  │  id         │  │  id         │           │ │
│   │   │  name       │  │  kunde_id   │  │  name       │           │ │
│   │   │  email      │  │  produkt_id │  │  preis      │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   │   Vorteile:                                                    │ │
│   │   ✓ Viele Nutzer gleichzeitig                                 │ │
│   │   ✓ Datenvalidierung                                          │ │
│   │   ✓ Verknüpfungen (Relationen)                                │ │
│   │   ✓ Sehr schnell bei Millionen Datensätzen                    │ │
│   │   ✓ Automatische Backups                                      │ │
│   │   ✓ Rollen & Berechtigungen                                   │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. PostgreSQL erklärt

### Was ist PostgreSQL?

**PostgreSQL** (oft "Postgres" genannt) ist eine **relationale Open-Source-Datenbank** – eine der mächtigsten und beliebtesten weltweit.

```
┌─────────────────────────────────────────────────────────────────────┐
│                      POSTGRESQL                                      │
│                                                                      │
│   Geschichte:                                                        │
│   - 1986 an der UC Berkeley entwickelt                              │
│   - Über 35 Jahre Entwicklung                                       │
│   - Open Source (kostenlos)                                         │
│                                                                      │
│   Bekannte Nutzer:                                                   │
│   - Apple                                                            │
│   - Spotify                                                          │
│   - Instagram                                                        │
│   - Reddit                                                           │
│   - Twitch                                                           │
│                                                                      │
│   Besondere Stärken:                                                 │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │   ✓ ACID-konform (sichere Transaktionen)                    │   │
│   │   ✓ JSON-Unterstützung (NoSQL-Features)                     │   │
│   │   ✓ Erweiterbar (PostGIS, pgvector, etc.)                   │   │
│   │   ✓ Volltextsuche eingebaut                                  │   │
│   │   ✓ Parallele Abfragen                                       │   │
│   │   ✓ Replikation eingebaut                                    │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### SQL-Grundlagen

SQL (**S**tructured **Q**uery **L**anguage) ist die Sprache, mit der man Datenbanken steuert:

```sql
-- Eine Tabelle erstellen
CREATE TABLE kunden (
    id          SERIAL PRIMARY KEY,
    name        VARCHAR(100) NOT NULL,
    email       VARCHAR(255) UNIQUE,
    erstellt_am TIMESTAMP DEFAULT NOW()
);

-- Daten einfügen
INSERT INTO kunden (name, email) 
VALUES ('Max Mustermann', 'max@example.com');

-- Daten abfragen
SELECT * FROM kunden WHERE name LIKE 'Max%';

-- Daten aktualisieren
UPDATE kunden SET email = 'neu@example.com' WHERE id = 1;

-- Daten löschen
DELETE FROM kunden WHERE id = 1;
```

```
┌─────────────────────────────────────────────────────────────────────┐
│                      CRUD OPERATIONEN                                │
│                                                                      │
│   C = CREATE   →   INSERT INTO ... VALUES ...                       │
│   R = READ     →   SELECT ... FROM ... WHERE ...                    │
│   U = UPDATE   →   UPDATE ... SET ... WHERE ...                     │
│   D = DELETE   →   DELETE FROM ... WHERE ...                        │
│                                                                      │
│   Fast alle Anwendungen basieren auf diesen 4 Operationen!         │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Amazon Aurora: Die Cloud-Datenbank

### Was ist Amazon Aurora?

**Aurora** ist Amazons **cloud-native Datenbank**, die mit PostgreSQL (und MySQL) kompatibel ist.

```
┌─────────────────────────────────────────────────────────────────────┐
│                      AMAZON AURORA                                   │
│                                                                      │
│   "Die Geschwindigkeit kommerzieller Datenbanken,                   │
│    zum Preis von Open-Source"                                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   PostgreSQL-kompatibel                                        │ │
│   │   ───────────────────────                                      │ │
│   │                                                                │ │
│   │   Ihre Anwendung denkt, sie spricht mit PostgreSQL            │ │
│   │   → Gleiche Treiber                                            │ │
│   │   → Gleiche SQL-Syntax                                         │ │
│   │   → Keine Code-Änderungen nötig                                │ │
│   │                                                                │ │
│   │   Aber unter der Haube:                                        │ │
│   │   → Cloud-optimierte Storage Engine                            │ │
│   │   → Automatische Skalierung                                    │ │
│   │   → Bis zu 5x schneller als Standard-PostgreSQL               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Aurora vs. Standard PostgreSQL

```
┌─────────────────────────────────────────────────────────────────────┐
│               VERGLEICH: RDS PostgreSQL vs. Aurora                   │
│                                                                      │
│   ┌─────────────────────────┬─────────────────────────────────────┐ │
│   │   RDS PostgreSQL        │   Aurora PostgreSQL                 │ │
│   ├─────────────────────────┼─────────────────────────────────────┤ │
│   │                         │                                     │ │
│   │   Standard PostgreSQL   │   Cloud-optimiert                   │ │
│   │   auf EC2               │                                     │ │
│   │                         │                                     │ │
│   │   ┌─────────────────┐   │   ┌─────────────────┐               │ │
│   │   │   EC2 Instance  │   │   │     Writer      │               │ │
│   │   │   + EBS Storage │   │   │    Instance     │               │ │
│   │   └─────────────────┘   │   └────────┬────────┘               │ │
│   │                         │            │                        │ │
│   │   Storage an EC2        │            ▼                        │ │
│   │   gebunden              │   ┌─────────────────────────────┐   │ │
│   │                         │   │     Aurora Storage Layer    │   │ │
│   │                         │   │                             │   │ │
│   │                         │   │   6 Kopien über 3 AZs       │   │ │
│   │                         │   │   Automatisch skalierend    │   │ │
│   │                         │   │   10 GB → 128 TB            │   │ │
│   │                         │   └─────────────────────────────┘   │ │
│   │                         │                                     │ │
│   │   Max 64 TB Storage     │   Max 128 TB Storage               │ │
│   │   1 Read Replica pro    │   15 Read Replicas                 │ │
│   │   Replikation           │   Millisekunden-Replikation        │ │
│   │                         │                                     │ │
│   └─────────────────────────┴─────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur im Detail

### Aurora Cluster-Architektur

```
┌─────────────────────────────────────────────────────────────────────────┐
│                      AURORA CLUSTER                                      │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        CLUSTER ENDPOINTS                           │ │
│   │                                                                    │ │
│   │   Writer Endpoint:        xxx-cluster.cluster-abc.rds.amazonaws   │ │
│   │   (für INSERT/UPDATE)                                              │ │
│   │                                                                    │ │
│   │   Reader Endpoint:        xxx-cluster.cluster-ro-abc.rds.amazonaws│ │
│   │   (für SELECT, Load Balanced)                                      │ │
│   │                                                                    │ │
│   │   Instance Endpoint:      xxx-instance-1.abc.rds.amazonaws        │ │
│   │   (direkt zu einer Instanz)                                        │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   ┌─────────────────────────────────────────────────────────────────┐   │
│   │                      COMPUTE LAYER                               │   │
│   │                                                                  │   │
│   │   AZ-A                      AZ-B                    AZ-C        │   │
│   │   ┌───────────────┐        ┌───────────────┐       (optional)   │   │
│   │   │    WRITER     │        │    READER     │                    │   │
│   │   │   Instance    │───────►│   Instance    │                    │   │
│   │   │               │ Async  │               │                    │   │
│   │   │  db.r6g.large │ Repli  │  db.r6g.large │                    │   │
│   │   │               │ kation │               │                    │   │
│   │   │  Schreiben &  │        │   Nur Lesen   │                    │   │
│   │   │  Lesen        │        │               │                    │   │
│   │   └───────┬───────┘        └───────┬───────┘                    │   │
│   │           │                        │                            │   │
│   └───────────┼────────────────────────┼────────────────────────────┘   │
│               │                        │                                 │
│               │                        │                                 │
│   ┌───────────┼────────────────────────┼────────────────────────────┐   │
│   │           │    SHARED STORAGE LAYER                            │   │
│   │           ▼                        ▼                            │   │
│   │   ┌─────────────────────────────────────────────────────────┐   │   │
│   │   │                                                          │   │   │
│   │   │                AURORA STORAGE                            │   │   │
│   │   │                                                          │   │   │
│   │   │   ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐ ┌─────┐      │   │   │
│   │   │   │Copy1│ │Copy2│ │Copy3│ │Copy4│ │Copy5│ │Copy6│      │   │   │
│   │   │   │AZ-A │ │AZ-A │ │AZ-B │ │AZ-B │ │AZ-C │ │AZ-C │      │   │   │
│   │   │   └─────┘ └─────┘ └─────┘ └─────┘ └─────┘ └─────┘      │   │   │
│   │   │                                                          │   │   │
│   │   │   6 Kopien der Daten über 3 Availability Zones          │   │   │
│   │   │   → Verlust von 2 Kopien: Lesen weiter möglich          │   │   │
│   │   │   → Verlust von 3 Kopien: Schreiben weiter möglich      │   │   │
│   │   │                                                          │   │   │
│   │   └─────────────────────────────────────────────────────────┘   │   │
│   │                                                                  │   │
│   └──────────────────────────────────────────────────────────────────┘   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Subnet Groups

Aurora muss in **privaten Subnets** platziert werden (kein direkter Internet-Zugang):

```
┌─────────────────────────────────────────────────────────────────────┐
│                      VPC                                             │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │                   DB SUBNET GROUP                            │   │
│   │                                                              │   │
│   │   Aurora kann nur in diesen Subnets platziert werden:       │   │
│   │                                                              │   │
│   │   ┌─────────────────────┐    ┌─────────────────────┐        │   │
│   │   │  Private SQL Subnet │    │  Private SQL Subnet │        │   │
│   │   │       (AZ-A)        │    │       (AZ-B)        │        │   │
│   │   │                     │    │                     │        │   │
│   │   │   10.112.4.0/24     │    │   10.112.5.0/24     │        │   │
│   │   │                     │    │                     │        │   │
│   │   │   ┌─────────────┐   │    │   ┌─────────────┐   │        │   │
│   │   │   │   Aurora    │   │    │   │   Aurora    │   │        │   │
│   │   │   │   Writer    │   │    │   │   Reader    │   │        │   │
│   │   │   └─────────────┘   │    │   └─────────────┘   │        │   │
│   │   └─────────────────────┘    └─────────────────────┘        │   │
│   │                                                              │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
│   Private Subnets = Kein direkter Internetzugang                    │
│   → Zugriff nur aus dem VPC oder über VPN                           │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Hochverfügbarkeit

### Was bedeutet Hochverfügbarkeit?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    HOCHVERFÜGBARKEIT (HA)                            │
│                                                                      │
│   "Das System ist auch bei Ausfällen erreichbar"                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Verfügbarkeit    │   Ausfallzeit pro Jahr                   │ │
│   ├────────────────────┼──────────────────────────────────────────┤ │
│   │   99%              │   3.65 Tage                              │ │
│   │   99.9%            │   8.76 Stunden                           │ │
│   │   99.95%           │   4.38 Stunden                           │ │
│   │   99.99%           │   52.6 Minuten                           │ │
│   │   99.999%          │   5.26 Minuten                           │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Aurora SLA: 99.99% für Multi-AZ Deployments                       │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Automatisches Failover

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AUTOMATISCHES FAILOVER                            │
│                                                                      │
│   NORMALZUSTAND:                                                     │
│   ┌─────────────────────┐        ┌─────────────────────┐            │
│   │   Writer (AZ-A)     │        │   Reader (AZ-B)     │            │
│   │   ✓ Healthy         │───────►│   ✓ Healthy         │            │
│   │   PRIMARY           │ Replik │   STANDBY           │            │
│   └─────────────────────┘        └─────────────────────┘            │
│                                                                      │
│   ═══════════════════════════════════════════════════════════════   │
│                                                                      │
│   AUSFALL DES WRITERS:                                               │
│   ┌─────────────────────┐        ┌─────────────────────┐            │
│   │   Writer (AZ-A)     │        │   Reader (AZ-B)     │            │
│   │   ✗ AUSGEFALLEN     │   ?    │   ✓ Healthy         │            │
│   │                     │        │                     │            │
│   └─────────────────────┘        └─────────────────────┘            │
│                                                                      │
│         AWS erkennt Ausfall (< 30 Sekunden)                         │
│                              │                                       │
│                              ▼                                       │
│                                                                      │
│   NACH FAILOVER:                                                     │
│   ┌─────────────────────┐        ┌─────────────────────┐            │
│   │   (AZ-A)            │        │   Neuer Writer      │            │
│   │   Wird repariert    │◄───────│   (AZ-B)            │            │
│   │   oder ersetzt      │        │   ✓ PRIMARY         │            │
│   └─────────────────────┘        └─────────────────────┘            │
│                                                                      │
│   Failover-Zeit: typisch 30-60 Sekunden                             │
│   → Anwendung muss Verbindung neu aufbauen                          │
│   → Cluster-Endpoint zeigt automatisch auf neuen Writer             │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Sicherheit

### Netzwerk-Sicherheit

```
┌─────────────────────────────────────────────────────────────────────┐
│                    NETZWERK-SICHERHEIT                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    SECURITY GROUP                              │ │
│   │                                                                │ │
│   │   Name: devops03-aurora-sg                                     │ │
│   │                                                                │ │
│   │   INBOUND (Eingehend):                                         │ │
│   │   ┌────────────────────────────────────────────────────────┐   │ │
│   │   │ Port    │ Protokoll │ Quelle           │ Beschreibung │   │ │
│   │   ├─────────┼───────────┼──────────────────┼──────────────┤   │ │
│   │   │ 5432    │ TCP       │ 10.112.0.0/21    │ VPC Traffic  │   │ │
│   │   │ 5432    │ TCP       │ 10.100.0.0/21    │ Hub VPN      │   │ │
│   │   └────────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   OUTBOUND (Ausgehend):                                        │ │
│   │   ┌────────────────────────────────────────────────────────┐   │ │
│   │   │ Port    │ Protokoll │ Ziel             │ Beschreibung │   │ │
│   │   ├─────────┼───────────┼──────────────────┼──────────────┤   │ │
│   │   │ 443     │ TCP       │ 0.0.0.0/0        │ HTTPS        │   │ │
│   │   │ 80      │ TCP       │ 0.0.0.0/0        │ HTTP         │   │ │
│   │   └────────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Port 5432 = Standard-PostgreSQL-Port                              │
│   Nur aus dem VPC und vom VPN erreichbar!                           │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Verschlüsselung

```
┌─────────────────────────────────────────────────────────────────────┐
│                      VERSCHLÜSSELUNG                                 │
│                                                                      │
│   1. VERSCHLÜSSELUNG AT REST (Daten auf Disk)                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Alle Daten werden mit AES-256 verschlüsselt:                │ │
│   │   - Datenbankdaten                                             │ │
│   │   - Automatische Backups                                       │ │
│   │   - Snapshots                                                  │ │
│   │   - Read Replicas                                              │ │
│   │                                                                │ │
│   │   Schlüssel: AWS KMS (Key Management Service)                  │ │
│   │                                                                │ │
│   │   ┌─────────────┐          ┌─────────────┐                    │ │
│   │   │ Unverschlüs-│  KMS Key │ Verschlüs-  │                    │ │
│   │   │ selte Daten │ ────────►│ selte Daten │                    │ │
│   │   └─────────────┘          └─────────────┘                    │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. VERSCHLÜSSELUNG IN TRANSIT (Daten während Übertragung)        │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   SSL/TLS-Verbindung zwischen Anwendung und Datenbank         │ │
│   │                                                                │ │
│   │   ┌───────────┐     SSL/TLS      ┌───────────┐                │ │
│   │   │ Anwendung │ ═══════════════► │  Aurora   │                │ │
│   │   │   (Pod)   │                  │           │                │ │
│   │   └───────────┘                  └───────────┘                │ │
│   │                                                                │ │
│   │   Parameter: ssl_mode = require                                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Secrets Management

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SECRETS MANAGEMENT                                │
│                                                                      │
│   Datenbank-Passwörter werden NICHT im Code gespeichert!           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │              AWS SECRETS MANAGER                               │ │
│   │                                                                │ │
│   │   Secret: devops03-aurora-master-credentials                   │ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "username": "postgres",                                    │ │
│   │     "password": "auto-generiert-und-rotiert",                  │ │
│   │     "host": "xxx.cluster-abc.rds.amazonaws.com",               │ │
│   │     "port": 5432,                                              │ │
│   │     "database": "postgres"                                     │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   Features:                                                    │ │
│   │   ✓ Automatische Rotation (z.B. alle 30 Tage)                 │ │
│   │   ✓ Audit-Logging (wer hat zugegriffen?)                      │ │
│   │   ✓ Versionierung (Rollback möglich)                          │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                              │                                       │
│                              ▼                                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │              ANWENDUNG (z.B. Pod in EKS)                       │ │
│   │                                                                │ │
│   │   # Liest Secret bei Start                                     │ │
│   │   aws secretsmanager get-secret-value \                        │ │
│   │     --secret-id devops03-aurora-master-credentials             │ │
│   │                                                                │ │
│   │   # Verwendet Credentials für Verbindung                       │ │
│   │   psql -h $HOST -U $USERNAME -d $DATABASE                      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Performance & Skalierung

### Instance-Typen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AURORA INSTANCE-TYPEN                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Instance       │ vCPU │ RAM    │ Netzwerk │ Use Case        │ │
│   ├──────────────────┼──────┼────────┼──────────┼─────────────────┤ │
│   │   db.t3.medium   │   2  │  4 GB  │ Moderate │ Development     │ │
│   │   db.t3.large    │   2  │  8 GB  │ Moderate │ Small Prod      │ │
│   │   db.r6g.large   │   2  │ 16 GB  │ 10 Gbps  │ Production      │ │
│   │   db.r6g.xlarge  │   4  │ 32 GB  │ 10 Gbps  │ Production      │ │
│   │   db.r6g.2xlarge │   8  │ 64 GB  │ 10 Gbps  │ High Load       │ │
│   │   db.r6g.4xlarge │  16  │ 128 GB │ 10 Gbps  │ Very High Load  │ │
│   │   db.r6g.8xlarge │  32  │ 256 GB │ 12 Gbps  │ Enterprise      │ │
│   │   db.r6g.16xlarge│  64  │ 512 GB │ 25 Gbps  │ Maximum         │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   r6g = Memory-optimized (Graviton2 ARM-Prozessoren)               │
│   → Bis zu 20% günstiger und 40% bessere Performance               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Read Scaling

```
┌─────────────────────────────────────────────────────────────────────┐
│                    READ SCALING                                      │
│                                                                      │
│   Problem: Viele Lese-Anfragen überlasten den Writer                │
│                                                                      │
│   Lösung: Mehrere Reader für Lese-Traffic                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    ANWENDUNG                                   │ │
│   │                                                                │ │
│   │   Schreiben (INSERT/UPDATE)    Lesen (SELECT)                 │ │
│   │         │                            │                         │ │
│   │         ▼                            ▼                         │ │
│   │   Writer Endpoint              Reader Endpoint                 │ │
│   │         │                            │                         │ │
│   └─────────│────────────────────────────│─────────────────────────┘ │
│             │                            │                           │
│             ▼                            ▼                           │
│   ┌─────────────────┐      ┌─────────────────────────────────────┐  │
│   │     WRITER      │      │         READER FLEET                │  │
│   │                 │      │                                     │  │
│   │  ┌───────────┐  │      │  ┌─────────┐ ┌─────────┐ ┌────────┐│  │
│   │  │ Instance  │  │──────│─►│Reader 1 │ │Reader 2 │ │Reader 3││  │
│   │  └───────────┘  │ Repl │  └─────────┘ └─────────┘ └────────┘│  │
│   │                 │      │                                     │  │
│   │  Alle Schreib-  │      │  Load Balancing über Reader        │  │
│   │  operationen    │      │  → Bis zu 15 Reader möglich        │  │
│   └─────────────────┘      └─────────────────────────────────────┘  │
│                                                                      │
│   Replikationsverzögerung: typisch < 20ms                           │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 8. Backup & Recovery

### Automatische Backups

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AUTOMATISCHE BACKUPS                              │
│                                                                      │
│   Aurora erstellt automatisch:                                       │
│                                                                      │
│   1. KONTINUIERLICHE BACKUPS                                        │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   → Backups passieren automatisch im Hintergrund              │ │
│   │   → Keine Performance-Einbußen                                 │ │
│   │   → Kein Wartungsfenster nötig                                 │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │            TIMELINE                                      │ │ │
│   │   │                                                          │ │ │
│   │   │   ───●───●───●───●───●───●───●───●───●───●──────────►   │ │ │
│   │   │      │   │   │   │   │   │   │   │   │   │              │ │ │
│   │   │      5   4   3   2   1   0   1   2   3   4 Tage        │ │ │
│   │   │      min min min min min ago ago ago ago ago           │ │ │
│   │   │                                                          │ │ │
│   │   │   Point-in-Time Recovery: Beliebiger Zeitpunkt!        │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Aufbewahrung: 1-35 Tage (Standard: 7 Tage)                  │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. MANUELLE SNAPSHOTS                                             │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   → Bleiben unbegrenzt erhalten                               │ │
│   │   → Können zwischen Regionen kopiert werden                   │ │
│   │   → Können mit anderen Accounts geteilt werden                │ │
│   │                                                                │ │
│   │   Beispiel:                                                    │ │
│   │   aws rds create-db-cluster-snapshot \                        │ │
│   │     --db-cluster-identifier my-cluster \                       │ │
│   │     --db-cluster-snapshot-identifier my-snapshot-2026-03-31   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Point-in-Time Recovery

```
┌─────────────────────────────────────────────────────────────────────┐
│                    POINT-IN-TIME RECOVERY                            │
│                                                                      │
│   Szenario: Jemand hat versehentlich alle Kunden gelöscht!         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   10:00   10:15   10:30   10:45   11:00   11:15   11:30      │ │
│   │     │       │       │       │       │       │       │        │ │
│   │     ●───────●───────●───────●───────●───────●───────●        │ │
│   │                             │       │                         │ │
│   │                             │       │                         │ │
│   │                       DELETE *   Problem                      │ │
│   │                       FROM kunden  erkannt                    │ │
│   │                             │                                 │ │
│   │                             │                                 │ │
│   │   Recovery: Stelle Zustand von 10:44 wieder her!             │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Ablauf:                                                            │
│                                                                      │
│   1. Neuen Cluster aus Backup erstellen:                            │
│      aws rds restore-db-cluster-to-point-in-time \                  │
│        --source-db-cluster-identifier original-cluster \            │
│        --target-db-cluster-identifier restored-cluster \            │
│        --restore-to-time 2026-03-31T10:44:00Z                       │
│                                                                      │
│   2. Instance zum neuen Cluster hinzufügen                          │
│                                                                      │
│   3. Daten prüfen und ggf. zurück-migrieren                         │
│                                                                      │
│   Zeit: ~15-30 Minuten für neue Instance                            │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 9. Workflow-Ablauf

### Aurora Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    AURORA DEPLOYMENT WORKFLOW                            │
│                                                                          │
│   Voraussetzungen:                                                       │
│   ├── Network Pipeline abgeschlossen (VPC, Subnets)                     │
│   └── Foundation Pipeline abgeschlossen (EKS Cluster)                   │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        PHASE 1: PLAN                               │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── S3 Backend initialisieren                                │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      ├── VPC ID                                                   │ │
│   │      ├── VPC CIDR                                                 │ │
│   │      └── SQL Subnet IDs                                           │ │
│   │                                                                    │ │
│   │   3. OpenTofu Plan                                                 │ │
│   │      └── Zeigt geplante Ressourcen                                │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                              │                                           │
│                              ▼                                           │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        PHASE 2: APPLY                              │ │
│   │                                                                    │ │
│   │   1. Erstellt:                                                     │ │
│   │      ├── IAM Role für Enhanced Monitoring                         │ │
│   │      ├── DB Subnet Group                                          │ │
│   │      ├── Security Group                                           │ │
│   │      ├── Aurora Cluster                                           │ │
│   │      ├── Writer Instance                                          │ │
│   │      └── Reader Instance (optional)                               │ │
│   │                                                                    │ │
│   │   2. Generiert Master-Passwort (random)                           │ │
│   │                                                                    │ │
│   │   3. Schreibt SSM Parameter:                                      │ │
│   │      ├── /env/riai/aurora/cluster_endpoint                        │ │
│   │      ├── /env/riai/aurora/reader_endpoint                         │ │
│   │      ├── /env/riai/aurora/port                                    │ │
│   │      └── /env/riai/aurora/master_username                         │ │
│   │                                                                    │ │
│   │   4. Speichert Secret in AWS Secrets Manager                      │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~15-20 Minuten                                   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Verbindung von EKS zu Aurora

```
┌─────────────────────────────────────────────────────────────────────┐
│                    VERBINDUNG: EKS → AURORA                          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     EKS CLUSTER                                │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                    POD                                   │ │ │
│   │   │                                                          │ │ │
│   │   │   Environment Variables (aus SSM/Secrets):              │ │ │
│   │   │                                                          │ │ │
│   │   │   DB_HOST = xxx.cluster-abc.rds.amazonaws.com           │ │ │
│   │   │   DB_PORT = 5432                                        │ │ │
│   │   │   DB_NAME = myapp                                       │ │ │
│   │   │   DB_USER = myapp_user                                  │ │ │
│   │   │   DB_PASS = (aus Secrets Manager)                       │ │ │
│   │   │                                                          │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                        │                                       │ │
│   │                        │ Port 5432                             │ │
│   │                        ▼                                       │ │
│   └────────────────────────│───────────────────────────────────────┘ │
│                            │                                         │
│                            │ Security Group erlaubt                  │
│                            │ Traffic aus VPC CIDR                    │
│                            ▼                                         │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                      AURORA                                    │ │
│   │                                                                │ │
│   │   Cluster Endpoint: xxx.cluster-abc.rds.amazonaws.com         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 10. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **ACID** | Atomicity, Consistency, Isolation, Durability – Eigenschaften für sichere Transaktionen |
| **Aurora** | AWS-eigene cloud-native Datenbank-Engine |
| **Cluster** | Gruppe von Datenbank-Instanzen mit geteiltem Storage |
| **Cluster Endpoint** | DNS-Name, der immer auf den Writer zeigt |
| **DB Subnet Group** | Liste von Subnets, in denen Aurora platziert werden kann |
| **Failover** | Automatisches Umschalten auf Standby bei Ausfall |
| **Instance** | Eine Datenbank-Server-Instanz (Compute) |
| **Multi-AZ** | Deployment über mehrere Availability Zones |
| **Point-in-Time Recovery** | Wiederherstellung zu beliebigem Zeitpunkt |
| **PostgreSQL** | Open-Source relationale Datenbank |
| **Read Replica** | Zusätzliche Instanz nur für Lese-Operationen |
| **Reader Endpoint** | DNS-Name mit Load Balancing über alle Reader |
| **Replikation** | Kopieren von Daten vom Writer zu Readern |
| **Snapshot** | Vollständige Kopie der Datenbank zu einem Zeitpunkt |
| **SQL** | Structured Query Language – Datenbanksprache |
| **Storage** | Speicherschicht (bei Aurora getrennt von Compute) |
| **Writer** | Primäre Instanz für Schreib-Operationen |

---

## Weiterführende Dokumentation

- [Amazon Aurora User Guide](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/)
- [PostgreSQL Documentation](https://www.postgresql.org/docs/)
- [Aurora Best Practices](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/Aurora.BestPractices.html)

---

*Erstellt: März 2026*  
*Modul: `aws/aurora/`*  
*Workflow: `ot_aurora_aws_deployment.yml`*
