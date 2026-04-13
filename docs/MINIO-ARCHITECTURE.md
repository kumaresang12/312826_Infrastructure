# MinIO-Modul: S3-kompatibler Object Storage

Diese Dokumentation erklärt das MinIO-Modul, das einen S3-kompatiblen Objektspeicher auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Object Storage?](#1-einführung-was-ist-object-storage)
2. [MinIO erklärt](#2-minio-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [MinIO auf Kubernetes](#5-minio-auf-kubernetes)
6. [Use Cases](#6-use-cases)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Was ist Object Storage?

### Die drei Speicher-Typen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SPEICHER-TYPEN                                    │
│                                                                      │
│   1. BLOCK STORAGE (SAN, EBS)                                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌──────┬──────┬──────┬──────┬──────┐                        │ │
│   │   │Block │Block │Block │Block │Block │                        │ │
│   │   │  1   │  2   │  3   │  4   │  5   │                        │ │
│   │   └──────┴──────┴──────┴──────┴──────┘                        │ │
│   │                                                                │ │
│   │   - Wie eine Festplatte                                       │ │
│   │   - Für Datenbanken, VMs                                      │ │
│   │   - Schnell, aber teuer pro GB                               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. FILE STORAGE (NFS, EFS)                                        │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   📁 /home/user/                                               │ │
│   │   ├── 📄 dokument.txt                                          │ │
│   │   ├── 📁 bilder/                                               │ │
│   │   │   ├── 🖼️ foto1.jpg                                        │ │
│   │   │   └── 🖼️ foto2.jpg                                        │ │
│   │   └── 📄 tabelle.xlsx                                          │ │
│   │                                                                │ │
│   │   - Hierarchische Struktur (Ordner)                           │ │
│   │   - Für Shared File Systems                                   │ │
│   │   - Gut für viele kleine Dateien                              │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   3. OBJECT STORAGE (S3, MinIO)                                     │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌──────────────────────────────────────────────────────┐    │ │
│   │   │  Bucket: "my-bucket"                                  │    │ │
│   │   │                                                       │    │ │
│   │   │  ┌───────────────────────────────────────────────┐   │    │ │
│   │   │  │ Key: "images/foto.jpg"                         │   │    │ │
│   │   │  │ Data: [binary data]                            │   │    │ │
│   │   │  │ Metadata: { size: 1MB, type: "image/jpeg" }    │   │    │ │
│   │   │  └───────────────────────────────────────────────┘   │    │ │
│   │   │                                                       │    │ │
│   │   └──────────────────────────────────────────────────────┘    │ │
│   │                                                                │ │
│   │   - Flache Struktur (Bucket + Key)                            │ │
│   │   - HTTP-basierter Zugriff                                    │ │
│   │   - Unbegrenzt skalierbar                                     │ │
│   │   - Günstig pro GB                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Warum Object Storage?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    VORTEILE VON OBJECT STORAGE                       │
│                                                                      │
│   ┌────────────────────────────────────────────────────────────┐    │
│   │                                                             │    │
│   │   1. SKALIERBARKEIT                                         │    │
│   │      - Speichere Petabytes an Daten                        │    │
│   │      - Wächst mit deinen Anforderungen                     │    │
│   │                                                             │    │
│   │   2. KOSTENEFFIZIENZ                                        │    │
│   │      - Günstigste Speicherform pro GB                      │    │
│   │      - Keine Über-Provisionierung nötig                    │    │
│   │                                                             │    │
│   │   3. DURABILITY (Haltbarkeit)                               │    │
│   │      - 99.999999999% (11 Neunen!)                          │    │
│   │      - Daten werden mehrfach repliziert                    │    │
│   │                                                             │    │
│   │   4. HTTP-ZUGRIFF                                           │    │
│   │      - Funktioniert von überall                            │    │
│   │      - Keine speziellen Protokolle nötig                   │    │
│   │                                                             │    │
│   │   5. METADATA                                               │    │
│   │      - Beliebige Key-Value Paare pro Objekt                │    │
│   │      - Durchsuchbar und filterbar                          │    │
│   │                                                             │    │
│   └────────────────────────────────────────────────────────────┘    │
│                                                                      │
│   Ideal für:                                                         │
│   ├── Backups und Archive                                           │
│   ├── Statische Webinhalte (Bilder, Videos)                         │
│   ├── Log-Dateien                                                   │
│   ├── Machine Learning Datasets                                     │
│   └── Data Lakes                                                    │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. MinIO erklärt

### Was ist MinIO?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         MINIO                                        │
│                                                                      │
│   "100% S3-kompatible Object Storage für Kubernetes"                │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickelt von: MinIO Inc.                                  │ │
│   │   Lizenz: GNU AGPL v3 (Open Source)                           │ │
│   │   Geschrieben in: Go                                          │ │
│   │   Bekannte Nutzer: VMware, Nutanix, Red Hat, Splunk           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Warum MinIO statt AWS S3?                                         │
│                                                                      │
│   ┌───────────────────────────┬───────────────────────────────────┐ │
│   │          AWS S3           │            MinIO                   │ │
│   ├───────────────────────────┼───────────────────────────────────┤ │
│   │ In der Cloud              │ On-Premises oder Cloud            │ │
│   │ Pay per Use               │ Eigene Hardware                   │ │
│   │ Managed Service           │ Self-Managed                      │ │
│   │ Latenz: ~10-100ms         │ Latenz: <1ms (lokal)              │ │
│   │ Vendor Lock-In            │ Portabel                          │ │
│   │ Data residency unklar     │ Volle Kontrolle                   │ │
│   └───────────────────────────┴───────────────────────────────────┘ │
│                                                                      │
│   Der Clou: MinIO ist 100% S3-kompatibel!                          │
│   → Gleicher Code funktioniert mit S3 UND MinIO                     │
│   → Einfacher Wechsel zwischen beiden                               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### S3-API Kompatibilität

```
┌─────────────────────────────────────────────────────────────────────┐
│                    S3-KOMPATIBILITÄT                                 │
│                                                                      │
│   MinIO implementiert die AWS S3 API zu 100%:                       │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   # Gleicher Code funktioniert mit beiden!                    │ │
│   │                                                                │ │
│   │   import boto3                                                 │ │
│   │                                                                │ │
│   │   # Für AWS S3:                                                │ │
│   │   client = boto3.client('s3')                                  │ │
│   │                                                                │ │
│   │   # Für MinIO:                                                 │ │
│   │   client = boto3.client('s3',                                  │ │
│   │       endpoint_url='http://minio.local:9000',                  │ │
│   │       aws_access_key_id='minioadmin',                          │ │
│   │       aws_secret_access_key='minioadmin'                       │ │
│   │   )                                                            │ │
│   │                                                                │ │
│   │   # Ab hier: Identischer Code!                                │ │
│   │   client.put_object(Bucket='my-bucket', Key='file.txt', ...)  │ │
│   │   client.get_object(Bucket='my-bucket', Key='file.txt')       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Unterstützte Features:                                            │
│   ✅ Buckets (Create, Delete, List)                                 │
│   ✅ Objects (Put, Get, Delete, Copy)                               │
│   ✅ Multipart Upload (große Dateien)                               │
│   ✅ Presigned URLs (temporäre Links)                               │
│   ✅ Bucket Policies (Zugriffsrechte)                               │
│   ✅ Object Versioning                                              │
│   ✅ Object Locking (WORM)                                          │
│   ✅ Server-Side Encryption                                         │
│   ✅ Bucket Notifications (Events)                                  │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Buckets und Objects

```
┌─────────────────────────────────────────────────────────────────────┐
│                    BUCKETS UND OBJECTS                               │
│                                                                      │
│   BUCKET = Container für Objekte (wie ein Ordner auf höchster Ebene)│
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   MinIO Server                                                 │ │
│   │   │                                                            │ │
│   │   ├── 🪣 Bucket: "images"                                      │ │
│   │   │   ├── 📄 photos/vacation/beach.jpg                        │ │
│   │   │   ├── 📄 photos/vacation/sunset.jpg                       │ │
│   │   │   └── 📄 logos/company-logo.png                           │ │
│   │   │                                                            │ │
│   │   ├── 🪣 Bucket: "backups"                                     │ │
│   │   │   ├── 📄 2024/01/backup-01.tar.gz                         │ │
│   │   │   └── 📄 2024/02/backup-02.tar.gz                         │ │
│   │   │                                                            │ │
│   │   └── 🪣 Bucket: "logs"                                        │ │
│   │       ├── 📄 app/2024-01-15.log                               │ │
│   │       └── 📄 app/2024-01-16.log                               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   OBJECT = Eine Datei + Metadaten                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Object: "photos/vacation/beach.jpg"                         │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │ Data:     [Binary content of image]                    │  │ │
│   │   │ Size:     2.5 MB                                        │  │ │
│   │   │ ETag:     "a1b2c3d4e5f6..."                             │  │ │
│   │   │ Modified: 2024-01-15T10:30:00Z                          │  │ │
│   │   │                                                         │  │ │
│   │   │ User Metadata:                                          │  │ │
│   │   │   x-amz-meta-photographer: "Max"                        │  │ │
│   │   │   x-amz-meta-location: "Mallorca"                       │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Wichtig: Es gibt KEINE echten Ordner!                             │
│   "photos/vacation/beach.jpg" ist EIN Key (String)                  │
│   Die "/" sind nur zur Organisation da                              │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Access Keys und Policies

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ZUGRIFFSKONTROLLE                                 │
│                                                                      │
│   ACCESS KEYS = Benutzername + Passwort für S3-API                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   User: "app-user"                                             │ │
│   │                                                                │ │
│   │   Access Key ID:     AKIAIOSFODNN7EXAMPLE                     │ │
│   │   Secret Access Key: wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY │ │
│   │                                                                │ │
│   │   → Diese Credentials werden in der App konfiguriert          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   BUCKET POLICY = JSON das Zugriffsregeln definiert                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "Version": "2012-10-17",                                   │ │
│   │     "Statement": [                                             │ │
│   │       {                                                        │ │
│   │         "Effect": "Allow",                                     │ │
│   │         "Principal": {"AWS": ["arn:aws:iam::user/app-user"]}, │ │
│   │         "Action": [                                            │ │
│   │           "s3:GetObject",                                      │ │
│   │           "s3:PutObject"                                       │ │
│   │         ],                                                     │ │
│   │         "Resource": ["arn:aws:s3:::my-bucket/*"]              │ │
│   │       }                                                        │ │
│   │     ]                                                          │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   │   → app-user darf Objekte lesen und schreiben                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Presigned URLs

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PRESIGNED URLs                                    │
│                                                                      │
│   "Temporärer, signierter Link zum Zugriff auf ein Objekt"         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Problem:                                                     │ │
│   │   - Objekt ist privat                                         │ │
│   │   - Nutzer soll es trotzdem herunterladen können              │ │
│   │   - Ohne Access Keys zu teilen!                               │ │
│   │                                                                │ │
│   │   Lösung: Presigned URL                                        │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                                                         │  │ │
│   │   │   https://minio.example.com/bucket/report.pdf          │  │ │
│   │   │   ?X-Amz-Algorithm=AWS4-HMAC-SHA256                    │  │ │
│   │   │   &X-Amz-Credential=AKIAIOSFODNN7EXAMPLE...            │  │ │
│   │   │   &X-Amz-Date=20240115T120000Z                         │  │ │
│   │   │   &X-Amz-Expires=3600                                  │  │ │
│   │   │   &X-Amz-Signature=a1b2c3d4e5f6...                     │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   → Link ist 1 Stunde gültig (X-Amz-Expires=3600)             │ │
│   │   → Signatur verhindert Manipulation                          │ │
│   │   → Kann nur für dieses Objekt verwendet werden               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Typischer Ablauf:                                                 │
│                                                                      │
│   ┌──────────┐      ┌──────────┐      ┌──────────┐                 │
│   │  Client  │      │  Backend │      │  MinIO   │                 │
│   └────┬─────┘      └────┬─────┘      └────┬─────┘                 │
│        │                 │                 │                        │
│        │ 1. "URL für    │                 │                        │
│        │    Download"   │                 │                        │
│        │───────────────►│                 │                        │
│        │                 │                 │                        │
│        │                 │ 2. URL         │                        │
│        │                 │    generieren  │                        │
│        │◄────────────────│                │                        │
│        │                 │                │                        │
│        │ 3. Direkt zu MinIO (ohne Backend)                        │
│        │─────────────────────────────────►│                        │
│        │                                  │                        │
│        │◄─────────────────────────────────│                        │
│        │      4. Datei                    │                        │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### MinIO Distributed Mode

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MINIO DISTRIBUTED                                 │
│                                                                      │
│   MinIO kann über mehrere Nodes verteilt werden für:                │
│   - Hohe Verfügbarkeit                                              │
│   - Mehr Speicherplatz                                              │
│   - Bessere Performance                                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌──────────────┐  ┌──────────────┐  ┌──────────────┐        │ │
│   │   │   Node 1     │  │   Node 2     │  │   Node 3     │        │ │
│   │   │              │  │              │  │              │        │ │
│   │   │ ┌──────────┐ │  │ ┌──────────┐ │  │ ┌──────────┐ │        │ │
│   │   │ │  MinIO   │ │  │ │  MinIO   │ │  │ │  MinIO   │ │        │ │
│   │   │ │  Server  │ │  │ │  Server  │ │  │ │  Server  │ │        │ │
│   │   │ └──────────┘ │  │ └──────────┘ │  │ └──────────┘ │        │ │
│   │   │              │  │              │  │              │        │ │
│   │   │ ┌──────────┐ │  │ ┌──────────┐ │  │ ┌──────────┐ │        │ │
│   │   │ │  Disk 1  │ │  │ │  Disk 3  │ │  │ │  Disk 5  │ │        │ │
│   │   │ │  Disk 2  │ │  │ │  Disk 4  │ │  │ │  Disk 6  │ │        │ │
│   │   │ └──────────┘ │  │ └──────────┘ │  │ └──────────┘ │        │ │
│   │   │              │  │              │  │              │        │ │
│   │   └──────────────┘  └──────────────┘  └──────────────┘        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ERASURE CODING:                                                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Datei: report.pdf (100 MB)                                  │ │
│   │                                                                │ │
│   │   Wird aufgeteilt in:                                         │ │
│   │   ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐                  │ │
│   │   │ D1 │ │ D2 │ │ D3 │ │ D4 │ │ P1 │ │ P2 │                  │ │
│   │   │Data│ │Data│ │Data│ │Data│ │Par.│ │Par.│                  │ │
│   │   └────┘ └────┘ └────┘ └────┘ └────┘ └────┘                  │ │
│   │     │      │      │      │      │      │                      │ │
│   │   Node1  Node2  Node3  Node1  Node2  Node3                    │ │
│   │                                                                │ │
│   │   → 4 Daten-Blöcke + 2 Parity-Blöcke                          │ │
│   │   → Bis zu 2 Disks/Nodes können ausfallen!                    │ │
│   │   → Kein RAID nötig!                                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. MinIO auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MINIO AUF KUBERNETES                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: minio                            │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              STATEFULSET: minio                         │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────┐  ┌──────────┐  ┌──────────┐            │  │ │
│   │   │   │ minio-0  │  │ minio-1  │  │ minio-2  │            │  │ │
│   │   │   │          │  │          │  │          │            │  │ │
│   │   │   │ Port:    │  │ Port:    │  │ Port:    │            │  │ │
│   │   │   │ 9000 API │  │ 9000 API │  │ 9000 API │            │  │ │
│   │   │   │ 9001 UI  │  │ 9001 UI  │  │ 9001 UI  │            │  │ │
│   │   │   │          │  │          │  │          │            │  │ │
│   │   │   │ PVC:     │  │ PVC:     │  │ PVC:     │            │  │ │
│   │   │   │ 100Gi    │  │ 100Gi    │  │ 100Gi    │            │  │ │
│   │   │   └──────────┘  └──────────┘  └──────────┘            │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SERVICES                             │  │ │
│   │   │                                                         │  │ │
│   │   │   minio:9000         → S3 API (ClusterIP)              │  │ │
│   │   │   minio-console:9001 → Web UI (ClusterIP)              │  │ │
│   │   │   minio-headless     → StatefulSet Discovery           │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SECRETS                              │  │ │
│   │   │                                                         │  │ │
│   │   │   minio-credentials:                                    │  │ │
│   │   │     root-user: admin                                    │  │ │
│   │   │     root-password: ********                             │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Verbindung von Anwendungen

```python
# Python mit boto3
import boto3
from botocore.client import Config

# MinIO Client erstellen
s3 = boto3.client(
    's3',
    endpoint_url='http://minio.minio.svc.cluster.local:9000',
    aws_access_key_id='minioadmin',
    aws_secret_access_key='minioadmin',
    config=Config(signature_version='s3v4')
)

# Bucket erstellen
s3.create_bucket(Bucket='my-bucket')

# Datei hochladen
s3.upload_file('local-file.pdf', 'my-bucket', 'uploads/file.pdf')

# Datei herunterladen
s3.download_file('my-bucket', 'uploads/file.pdf', 'downloaded.pdf')

# Presigned URL generieren (1 Stunde gültig)
url = s3.generate_presigned_url(
    'get_object',
    Params={'Bucket': 'my-bucket', 'Key': 'uploads/file.pdf'},
    ExpiresIn=3600
)
print(f"Download URL: {url}")

# Alle Objekte im Bucket auflisten
response = s3.list_objects_v2(Bucket='my-bucket', Prefix='uploads/')
for obj in response.get('Contents', []):
    print(f"{obj['Key']} - {obj['Size']} bytes")
```

---

## 6. Use Cases

### 6.1 Backup Storage

```
┌─────────────────────────────────────────────────────────────────────┐
│                    BACKUP MIT MINIO                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   PostgreSQL          Backup Script           MinIO            │ │
│   │   ┌─────────┐         ┌───────────┐         ┌─────────┐       │ │
│   │   │         │         │           │         │         │       │ │
│   │   │   DB    │────────►│ pg_dump   │────────►│ Bucket: │       │ │
│   │   │         │         │           │         │ backups │       │ │
│   │   └─────────┘         └───────────┘         └─────────┘       │ │
│   │                                                                │ │
│   │   Backup-Struktur:                                             │ │
│   │                                                                │ │
│   │   🪣 backups/                                                  │ │
│   │   ├── postgres/                                                │ │
│   │   │   ├── 2024-01-15/backup.sql.gz                            │ │
│   │   │   ├── 2024-01-16/backup.sql.gz                            │ │
│   │   │   └── 2024-01-17/backup.sql.gz                            │ │
│   │   │                                                            │ │
│   │   └── etcd/                                                    │ │
│   │       ├── 2024-01-15/snapshot.db                              │ │
│   │       └── 2024-01-16/snapshot.db                              │ │
│   │                                                                │ │
│   │   Lifecycle Policy:                                            │ │
│   │   - Nach 30 Tagen: → Glacier-ähnlicher Tier                   │ │
│   │   - Nach 365 Tagen: → Löschen                                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.2 ML Model Storage

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ML MODEL REGISTRY                                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   🪣 ml-models/                                                │ │
│   │   │                                                            │ │
│   │   ├── 📁 sentiment-analysis/                                  │ │
│   │   │   ├── v1.0.0/                                             │ │
│   │   │   │   ├── model.onnx (250MB)                              │ │
│   │   │   │   └── metadata.json                                   │ │
│   │   │   ├── v1.1.0/                                             │ │
│   │   │   │   ├── model.onnx (280MB)                              │ │
│   │   │   │   └── metadata.json                                   │ │
│   │   │   └── latest → v1.1.0/                                    │ │
│   │   │                                                            │ │
│   │   └── 📁 image-classification/                                │ │
│   │       ├── v2.0.0/                                             │ │
│   │       │   └── model.pt (1.2GB)                                │ │
│   │       └── latest → v2.0.0/                                    │ │
│   │                                                                │ │
│   │   Training Pipeline:                                           │ │
│   │   ┌──────────┐      ┌──────────┐      ┌──────────┐           │ │
│   │   │  Train   │ ──►  │  Model   │ ──►  │  MinIO   │           │ │
│   │   │  Script  │      │  Export  │      │  Upload  │           │ │
│   │   └──────────┘      └──────────┘      └──────────┘           │ │
│   │                                                                │ │
│   │   Inference:                                                   │ │
│   │   ┌──────────┐      ┌──────────┐      ┌──────────┐           │ │
│   │   │  MinIO   │ ──►  │  Load    │ ──►  │ Predict  │           │ │
│   │   │  Download│      │  Model   │      │          │           │ │
│   │   └──────────┘      └──────────┘      └──────────┘           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Workflow-Ablauf

### MinIO Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    MINIO DEPLOYMENT WORKFLOW                             │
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
│   │   3. Namespace erstellen                                          │ │
│   │      └── kubernetes_namespace "minio"                             │ │
│   │                                                                    │ │
│   │   4. Secrets erstellen                                             │ │
│   │      └── Root Credentials (aus Secrets Manager)                   │ │
│   │                                                                    │ │
│   │   5. MinIO Operator deployen (optional)                           │ │
│   │      └── Helm Chart: minio/operator                               │ │
│   │                                                                    │ │
│   │   6. MinIO Tenant deployen:                                        │ │
│   │      └── Helm Chart: minio/minio                                  │ │
│   │      └── 3 Replicas mit je 100Gi PVC                              │ │
│   │                                                                    │ │
│   │   7. Default Buckets erstellen:                                    │ │
│   │      ├── ml-models                                                │ │
│   │      ├── backups                                                  │ │
│   │      └── artifacts                                                │ │
│   │                                                                    │ │
│   │   8. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/minio/endpoint                                 │ │
│   │      ├── /env/riai/minio/access-key (SecureString)                │ │
│   │      └── /env/riai/minio/secret-key (SecureString)                │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~5-8 Minuten                                     │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Bucket** | Container für Objekte, wie ein Top-Level-Ordner |
| **ETag** | Hash zur Identifikation einer Objektversion |
| **Erasure Coding** | Datenverteilung für Fehlertoleranz ohne RAID |
| **Lifecycle Policy** | Regeln für automatische Objektmigration/Löschung |
| **Multipart Upload** | Hochladen großer Dateien in Teilen |
| **Object** | Eine Datei in MinIO mit Key, Data und Metadata |
| **Presigned URL** | Temporärer, signierter Link für Objektzugriff |
| **S3** | Simple Storage Service – AWS Object Storage Protokoll |
| **Versioning** | Aufbewahrung mehrerer Versionen eines Objekts |
| **WORM** | Write Once Read Many – unveränderlicher Speicher |

---

## Weiterführende Dokumentation

- [MinIO Documentation](https://min.io/docs/minio/kubernetes/upstream/)
- [MinIO Python SDK](https://min.io/docs/minio/linux/developers/python/API.html)
- [S3 API Reference](https://docs.aws.amazon.com/AmazonS3/latest/API/)

---

*Erstellt: März 2026*  
*Modul: `aws/minio/`*  
*Workflow: `ot_minio_aws_deployment.yml`*
