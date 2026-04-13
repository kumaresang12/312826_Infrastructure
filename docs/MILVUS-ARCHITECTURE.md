# Milvus-Modul: Vektordatenbank für KI-Anwendungen

Diese Dokumentation erklärt das Milvus-Modul, das eine spezialisierte Datenbank für Vektor-Embeddings auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was sind Vektoren?](#1-einführung-was-sind-vektoren)
2. [Milvus erklärt](#2-milvus-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [Milvus auf Kubernetes](#5-milvus-auf-kubernetes)
6. [Use Cases](#6-use-cases)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Was sind Vektoren?

### Das Problem: Wie findet man ähnliche Dinge?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TRADITIONELLE SUCHE                               │
│                                                                      │
│   Suche: "Hund"                                                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ✅ "Der Hund läuft im Park"                                  │ │
│   │   ✅ "Mein Hund heißt Bello"                                   │ │
│   │   ❌ "Die Katze schläft"                                       │ │
│   │   ❌ "Der Labrador spielt Ball"        ← Auch ein Hund!        │ │
│   │   ❌ "Ein treuer Vierbeiner"           ← Auch ein Hund!        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Problem: Keyword-Suche findet nur exakte Wörter!                  │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Semantische Suche mit Vektoren

```
┌─────────────────────────────────────────────────────────────────────┐
│                    VEKTOR-SUCHE                                      │
│                                                                      │
│   Idee: Text → Zahlen (Vektor) → Ähnlichkeit berechnen             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   "Hund"     →  [0.8, 0.2, 0.9, 0.1, ...]   (1536 Zahlen)     │ │
│   │   "Labrador" →  [0.7, 0.3, 0.85, 0.15, ...] (ähnlich!)        │ │
│   │   "Katze"    →  [0.3, 0.7, 0.2, 0.8, ...]   (anders!)         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    VEKTOR-RAUM (vereinfacht)                   │ │
│   │                                                                │ │
│   │          ▲                                                     │ │
│   │          │                                                     │ │
│   │          │    🐕 Hund                                          │ │
│   │          │    🦮 Labrador    ← Nah beieinander!               │ │
│   │          │    🐩 Pudel                                         │ │
│   │          │                                                     │ │
│   │          │                                                     │ │
│   │          │                       🐱 Katze                      │ │
│   │          │                       🐈 Perser                     │ │
│   │          │                                                     │ │
│   │          └──────────────────────────────────────────────►      │ │
│   │                                                                │ │
│   │   Ähnliche Bedeutung = Nahe im Vektor-Raum                    │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Jetzt findet "Hund" auch: Labrador, Pudel, Vierbeiner, ...       │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Was ist ein Embedding?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    EMBEDDINGS                                        │
│                                                                      │
│   Ein EMBEDDING ist die Umwandlung von "etwas" in Zahlen            │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   TEXT-EMBEDDING (z.B. OpenAI text-embedding-ada-002):        │ │
│   │                                                                │ │
│   │   "Der schnelle braune Fuchs"                                 │ │
│   │       │                                                        │ │
│   │       ▼  (Embedding-Modell)                                   │ │
│   │   [0.023, -0.156, 0.891, ..., 0.042]  (1536 Dimensionen)      │ │
│   │                                                                │ │
│   │                                                                │ │
│   │   BILD-EMBEDDING (z.B. CLIP):                                 │ │
│   │                                                                │ │
│   │   🖼️ Foto eines Hundes                                        │ │
│   │       │                                                        │ │
│   │       ▼  (Vision-Modell)                                      │ │
│   │   [0.512, 0.234, -0.123, ..., 0.891]  (512 Dimensionen)       │ │
│   │                                                                │ │
│   │                                                                │ │
│   │   AUDIO-EMBEDDING:                                             │ │
│   │                                                                │ │
│   │   🎵 Audio-Datei                                               │ │
│   │       │                                                        │ │
│   │       ▼  (Audio-Modell)                                       │ │
│   │   [0.789, -0.456, 0.123, ..., 0.567]                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Die Zahlen erfassen die "Bedeutung" oder "Eigenschaften"          │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. Milvus erklärt

### Was ist Milvus?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         MILVUS                                       │
│                                                                      │
│   "Die Open-Source Vektordatenbank für KI-Anwendungen"              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickelt von: Zilliz                                       │ │
│   │   Lizenz: Apache 2.0 (Open Source)                            │ │
│   │   CNCF: Inkubationsprojekt                                    │ │
│   │   Bekannte Nutzer: eBay, Shopee, Cisco, PayPal                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Was macht Milvus?                                                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. SPEICHERN von Milliarden von Vektoren                    │ │
│   │                                                                │ │
│   │   2. INDEXIEREN für schnelle Suche                            │ │
│   │      - Normale DB: 1 Milliarde Vergleiche = langsam           │ │
│   │      - Milvus: ~100 Vergleiche durch clevere Indizes          │ │
│   │                                                                │ │
│   │   3. SUCHEN nach ähnlichen Vektoren                           │ │
│   │      - "Finde die 10 ähnlichsten zu diesem Vektor"            │ │
│   │      - In Millisekunden!                                       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Warum nicht PostgreSQL mit pgvector?                              │
│                                                                      │
│   ┌────────────────────────┬────────────────────────────────────┐   │
│   │      pgvector          │           Milvus                   │   │
│   ├────────────────────────┼────────────────────────────────────┤   │
│   │ Millionen Vektoren     │ Milliarden Vektoren               │   │
│   │ Einfache Anforderungen │ Hohe Performance nötig             │   │
│   │ Kein extra System      │ Spezialisierte Architektur        │   │
│   │ "Good enough"          │ "Production-ready für KI"          │   │
│   └────────────────────────┴────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Wie funktioniert die Suche?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    NEAREST NEIGHBOR SEARCH                           │
│                                                                      │
│   Ziel: Finde die K nächsten Nachbarn zu einem Query-Vektor        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Query: [0.5, 0.5, ...]  "Finde ähnliche Produkte"           │ │
│   │                                                                │ │
│   │          ▲                                                     │ │
│   │          │      ○ Produkt A                                   │ │
│   │          │   ○ Produkt B                                      │ │
│   │   0.5 ───┼────────✕── Query                                   │ │
│   │          │     ○ Produkt C ← Nächster Nachbar!               │ │
│   │          │                                                     │ │
│   │          │          ○ Produkt D                               │ │
│   │          └──────────────────────────►                          │ │
│   │                     0.5                                        │ │
│   │                                                                │ │
│   │   Distanz berechnen:                                          │ │
│   │   - Produkt A: 0.8 (weit)                                     │ │
│   │   - Produkt B: 0.4 (mittel)                                   │ │
│   │   - Produkt C: 0.1 (nah!)  ← TOP 1                           │ │
│   │   - Produkt D: 0.6 (weit)                                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Distanz-Metriken:                                                 │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │ L2 (Euclidean)  │ Geometrischer Abstand (Standard)          │   │
│   │ IP (Inner Prod) │ Winkel zwischen Vektoren                  │   │
│   │ COSINE          │ Wie IP, aber normalisiert                 │   │
│   └─────────────────────────────────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Collections (wie Tabellen)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    COLLECTIONS                                       │
│                                                                      │
│   Eine Collection = Tabelle für Vektordaten                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                 Collection: "products"                         │ │
│   │                                                                │ │
│   │   Schema:                                                      │ │
│   │   ┌────────────┬───────────────┬────────────────────────────┐ │ │
│   │   │   Feld     │    Typ        │    Beschreibung            │ │ │
│   │   ├────────────┼───────────────┼────────────────────────────┤ │ │
│   │   │   id       │  INT64 (PK)   │ Primärschlüssel           │ │ │
│   │   │   name     │  VARCHAR(200) │ Produktname               │ │ │
│   │   │   category │  VARCHAR(50)  │ Kategorie (Filter)        │ │ │
│   │   │   price    │  FLOAT        │ Preis (Filter)            │ │ │
│   │   │   embedding│  FLOAT_VECTOR │ 1536 Dimensionen          │ │ │
│   │   └────────────┴───────────────┴────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Daten:                                                       │ │
│   │   ┌──────┬─────────────┬──────────┬───────┬───────────────┐   │ │
│   │   │  id  │    name     │ category │ price │   embedding   │   │ │
│   │   ├──────┼─────────────┼──────────┼───────┼───────────────┤   │ │
│   │   │ 1    │ "iPhone 15" │ "phone"  │ 999   │ [0.1,0.2,...] │   │ │
│   │   │ 2    │ "Galaxy S24"│ "phone"  │ 899   │ [0.15,0.18,..]│   │ │
│   │   │ 3    │ "MacBook"   │ "laptop" │ 1999  │ [0.8,0.1,...] │   │ │
│   │   └──────┴─────────────┴──────────┴───────┴───────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Indizes (für schnelle Suche)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    VEKTOR-INDIZES                                    │
│                                                                      │
│   Ohne Index: Jeder Vektor wird verglichen → O(n) = LANGSAM        │
│   Mit Index: Clevere Datenstruktur → ~O(log n) = SCHNELL           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   IVF_FLAT (Inverted File Index)                              │ │
│   │                                                                │ │
│   │   1. Vektoren in Cluster einteilen:                           │ │
│   │                                                                │ │
│   │      ┌───────────────────────────────────────────────────┐    │ │
│   │      │                                                    │    │ │
│   │      │   Cluster 1: ○ ○ ○ ○ ○                            │    │ │
│   │      │   Cluster 2: ● ● ● ●                              │    │ │
│   │      │   Cluster 3: ◆ ◆ ◆ ◆ ◆ ◆                          │    │ │
│   │      │   Cluster 4: ▲ ▲ ▲                                │    │ │
│   │      │                                                    │    │ │
│   │      └───────────────────────────────────────────────────┘    │ │
│   │                                                                │ │
│   │   2. Bei Suche: Nur nächste Cluster durchsuchen               │ │
│   │      → Statt 1 Million nur 10.000 Vergleiche!                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   HNSW (Hierarchical Navigable Small World)                   │ │
│   │                                                                │ │
│   │   - Wie ein "Sprungbrett"-Netzwerk                            │ │
│   │   - Schnellster Index für die meisten Fälle                   │ │
│   │   - Höherer Speicherverbrauch                                 │ │
│   │                                                                │ │
│   │   Layer 2:    A ─────────────── B                             │ │
│   │               │                 │                              │ │
│   │   Layer 1:    A ─── C ─── D ─── B                             │ │
│   │               │     │     │     │                              │ │
│   │   Layer 0:    A─E─F─C─G─H─D─I─J─B                             │ │
│   │                                                                │ │
│   │   Suche springt von oben nach unten, wird immer genauer       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Index-Vergleich:                                                   │
│   ┌────────────┬────────────┬──────────────┬───────────────────┐    │
│   │   Index    │  Geschw.   │   Genauigk.  │   Speicher        │    │
│   ├────────────┼────────────┼──────────────┼───────────────────┤    │
│   │  FLAT      │   Langsam  │    100%      │   Gering          │    │
│   │  IVF_FLAT  │   Schnell  │    ~95%      │   Mittel          │    │
│   │  HNSW      │   Am schn. │    ~98%      │   Hoch            │    │
│   │  IVF_PQ    │   Schnell  │    ~90%      │   Sehr gering     │    │
│   └────────────┴────────────┴──────────────┴───────────────────┘    │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Partitionen und Segmente

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PARTITIONEN                                       │
│                                                                      │
│   Partitionen = Logische Unterteilung für schnellere Suche         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │              Collection: "products"                            │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │  Partition: "electronics"                              │   │ │
│   │   │  → iPhones, Samsung, Laptops, ...                      │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │  Partition: "clothing"                                 │   │ │
│   │   │  → T-Shirts, Hosen, Schuhe, ...                        │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │  Partition: "furniture"                                │   │ │
│   │   │  → Stühle, Tische, Sofas, ...                          │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Suche mit Partition-Filter:                                       │
│   "Finde ähnliche Produkte NUR in 'electronics'"                    │
│   → Durchsucht nur 1/3 der Daten!                                   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### Milvus Distributed

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MILVUS ARCHITEKTUR                                │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     SDKs / Clients                             │ │
│   │   (Python, Java, Go, Node.js)                                  │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                               │                                      │
│                               ▼                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                      PROXY                                     │ │
│   │                                                                │ │
│   │   - Empfängt Anfragen                                         │ │
│   │   - Validiert Requests                                        │ │
│   │   - Load Balancing                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                               │                                      │
│       ┌───────────────────────┼───────────────────────┐             │
│       │                       │                       │             │
│       ▼                       ▼                       ▼             │
│   ┌───────────┐         ┌───────────┐         ┌───────────┐        │
│   │   ROOT    │         │  QUERY    │         │   DATA    │        │
│   │   COORD   │         │  COORD    │         │   COORD   │        │
│   │           │         │           │         │           │        │
│   │ Cluster-  │         │ Query-    │         │ Daten-    │        │
│   │ Management│         │ Verteilung│         │ Verteilung│        │
│   └───────────┘         └───────────┘         └───────────┘        │
│                               │                       │             │
│                               ▼                       ▼             │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     WORKER NODES                               │ │
│   │                                                                │ │
│   │   ┌───────────────┐           ┌───────────────┐               │ │
│   │   │  QUERY NODE   │           │  DATA NODE    │               │ │
│   │   │               │           │               │               │ │
│   │   │ - Suche       │           │ - Insert      │               │ │
│   │   │ - Filter      │           │ - Delete      │               │ │
│   │   │ - Ranking     │           │ - Index Build │               │ │
│   │   └───────────────┘           └───────────────┘               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                               │                                      │
│                               ▼                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                      STORAGE                                   │ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │ │
│   │   │    etcd     │  │    MinIO    │  │   Pulsar    │           │ │
│   │   │  (Metadata) │  │ (Vektor-   │  │  (Message   │           │ │
│   │   │             │  │  speicher) │  │   Queue)    │           │ │
│   │   └─────────────┘  └─────────────┘  └─────────────┘           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Milvus auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MILVUS AUF KUBERNETES                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: milvus                           │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              MILVUS CLUSTER (via Helm)                  │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────────┐  ┌──────────────┐                   │  │ │
│   │   │   │    Proxy     │  │    Proxy     │  (2 Replicas)     │  │ │
│   │   │   │   :19530     │  │   :19530     │                   │  │ │
│   │   │   └──────────────┘  └──────────────┘                   │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────────┐  ┌──────────────┐  ┌──────────────┐ │  │ │
│   │   │   │  Query Node  │  │  Query Node  │  │  Data Node   │ │  │ │
│   │   │   │              │  │              │  │              │ │  │ │
│   │   │   └──────────────┘  └──────────────┘  └──────────────┘ │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────────┐  ┌──────────────┐  ┌──────────────┐ │  │ │
│   │   │   │  Root Coord  │  │  Query Coord │  │  Data Coord  │ │  │ │
│   │   │   └──────────────┘  └──────────────┘  └──────────────┘ │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    ABHÄNGIGKEITEN                       │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌────────────┐  ┌────────────┐  ┌────────────┐       │  │ │
│   │   │   │    etcd    │  │   MinIO    │  │   Pulsar   │       │  │ │
│   │   │   │ (3 Pods)   │  │ (oder S3)  │  │ oder Kafka │       │  │ │
│   │   │   └────────────┘  └────────────┘  └────────────┘       │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SERVICES                             │  │ │
│   │   │                                                         │  │ │
│   │   │   milvus:19530         → gRPC API                      │  │ │
│   │   │   milvus:9091          → Metrics (Prometheus)          │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Verbindung von Anwendungen (Python)

```python
from pymilvus import connections, Collection, FieldSchema, CollectionSchema, DataType

# Verbinden
connections.connect(
    host="milvus.milvus.svc.cluster.local",
    port="19530"
)

# Collection-Schema definieren
fields = [
    FieldSchema(name="id", dtype=DataType.INT64, is_primary=True),
    FieldSchema(name="text", dtype=DataType.VARCHAR, max_length=500),
    FieldSchema(name="embedding", dtype=DataType.FLOAT_VECTOR, dim=1536)
]
schema = CollectionSchema(fields, description="Text-Embeddings")

# Collection erstellen
collection = Collection("documents", schema)

# Index erstellen
index_params = {
    "metric_type": "COSINE",
    "index_type": "HNSW",
    "params": {"M": 16, "efConstruction": 256}
}
collection.create_index("embedding", index_params)

# Daten einfügen
data = [
    [1, 2, 3],  # IDs
    ["Doc 1", "Doc 2", "Doc 3"],  # Texte
    [[0.1, 0.2, ...], [0.3, 0.4, ...], [0.5, 0.6, ...]]  # Embeddings
]
collection.insert(data)

# Suchen
collection.load()
results = collection.search(
    data=[[0.1, 0.2, ...]],  # Query-Embedding
    anns_field="embedding",
    param={"metric_type": "COSINE", "params": {"ef": 64}},
    limit=10,
    output_fields=["text"]
)

for hit in results[0]:
    print(f"ID: {hit.id}, Score: {hit.score}, Text: {hit.entity.get('text')}")
```

---

## 6. Use Cases

### 6.1 RAG (Retrieval Augmented Generation)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    RAG MIT MILVUS                                    │
│                                                                      │
│   "Frage beantworten mit firmeninternen Dokumenten"                 │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   1. INDEXIERUNG (einmalig):                                  │ │
│   │                                                                │ │
│   │   PDF-Dokumente     → Chunks        → Embeddings    → Milvus  │ │
│   │   ┌────────────┐      ┌─────────┐    ┌───────────┐   ┌──────┐ │ │
│   │   │ Handbuch   │ ──►  │Chunk 1  │──► │[0.1,0.2..]│──►│      │ │ │
│   │   │ 100 Seiten │      │Chunk 2  │    │[0.3,0.1..]│   │ Vektor│ │ │
│   │   └────────────┘      │...      │    │...        │   │  DB  │ │ │
│   │                       └─────────┘    └───────────┘   └──────┘ │ │
│   │                                                                │ │
│   │   2. ABFRAGE:                                                  │ │
│   │                                                                │ │
│   │   Frage: "Wie konfiguriere ich SMTP?"                         │ │
│   │          │                                                     │ │
│   │          ▼                                                     │ │
│   │   ┌───────────────┐                                           │ │
│   │   │ Embedding     │ → [0.4, 0.2, ...]                        │ │
│   │   │ Model         │                                           │ │
│   │   └───────────────┘                                           │ │
│   │          │                                                     │ │
│   │          ▼                                                     │ │
│   │   ┌───────────────┐                                           │ │
│   │   │ Milvus Search │ → Top 5 relevante Chunks                 │ │
│   │   └───────────────┘                                           │ │
│   │          │                                                     │ │
│   │          ▼                                                     │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                        LLM                             │   │ │
│   │   │                                                        │   │ │
│   │   │   Prompt:                                              │   │ │
│   │   │   "Beantworte basierend auf diesem Kontext: ..."       │   │ │
│   │   │                                                        │   │ │
│   │   │   Kontext: [Chunk aus Handbuch Seite 42]               │   │ │
│   │   │                                                        │   │ │
│   │   │   Frage: "Wie konfiguriere ich SMTP?"                  │   │ │
│   │   │                                                        │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │          │                                                     │ │
│   │          ▼                                                     │ │
│   │   Antwort: "Um SMTP zu konfigurieren, gehen Sie zu..."        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.2 Ähnliche Produkte finden

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PRODUKTEMPFEHLUNGEN                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Kunde schaut: "Rotes Sommerkleid"                           │ │
│   │                                                                │ │
│   │   ┌─────────────────┐                                         │ │
│   │   │   🔴 Rotes      │                                         │ │
│   │   │   Sommerkleid   │                                         │ │
│   │   │                 │                                         │ │
│   │   │   Embedding:    │                                         │ │
│   │   │   [0.8, 0.2,...]│                                         │ │
│   │   └─────────────────┘                                         │ │
│   │            │                                                   │ │
│   │            ▼ Milvus sucht ähnliche Embeddings                 │ │
│   │                                                                │ │
│   │   "Ähnliche Produkte:"                                        │ │
│   │   ┌───────────┐  ┌───────────┐  ┌───────────┐  ┌───────────┐ │ │
│   │   │ 🟠 Orange │  │ 🔴 Rotes  │  │ 🔴 Rotes  │  │ 🟡 Gelbes │ │ │
│   │   │ Sommer-   │  │ Cocktail- │  │ Abend-    │  │ Sommer-   │ │ │
│   │   │ kleid     │  │ kleid     │  │ kleid     │  │ kleid     │ │ │
│   │   │           │  │           │  │           │  │           │ │ │
│   │   │ Score:0.95│  │ Score:0.92│  │ Score:0.89│  │ Score:0.85│ │ │
│   │   └───────────┘  └───────────┘  └───────────┘  └───────────┘ │ │
│   │                                                                │ │
│   │   Findet ähnliche Produkte nach:                              │ │
│   │   - Farbe                                                     │ │
│   │   - Stil                                                      │ │
│   │   - Material                                                  │ │
│   │   - Anlass                                                    │ │
│   │   OHNE Keywords zu definieren!                                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Workflow-Ablauf

### Milvus Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    MILVUS DEPLOYMENT WORKFLOW                            │
│                                                                          │
│   Voraussetzungen:                                                       │
│   ├── Foundation Pipeline abgeschlossen (EKS Cluster)                   │
│   └── MinIO Pipeline abgeschlossen (oder S3 konfiguriert)               │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider initialisieren                        │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      ├── EKS Cluster Name                                         │ │
│   │      └── MinIO/S3 Endpoint + Credentials                          │ │
│   │                                                                    │ │
│   │   3. Abhängigkeiten deployen:                                     │ │
│   │      ├── etcd Cluster (3 Nodes)                                   │ │
│   │      └── Pulsar (oder Kafka)                                      │ │
│   │                                                                    │ │
│   │   4. Milvus Cluster deployen:                                      │ │
│   │      └── Helm Chart: milvus/milvus                                │ │
│   │                                                                    │ │
│   │   5. Collection erstellen (optional):                              │ │
│   │      └── Default Collections mit Schemas                          │ │
│   │                                                                    │ │
│   │   6. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/milvus/host                                    │ │
│   │      └── /env/riai/milvus/port                                    │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~12-15 Minuten                                   │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **ANN** | Approximate Nearest Neighbor – näherungsweise Suche |
| **Collection** | Tabelle für Vektordaten in Milvus |
| **Dimension** | Anzahl der Zahlen in einem Vektor (z.B. 1536) |
| **Embedding** | Zahlenrepräsentation von Text/Bild/Audio |
| **etcd** | Key-Value Store für Metadaten |
| **HNSW** | Hierarchical Navigable Small World – schneller Index |
| **IVF** | Inverted File Index – cluster-basierter Index |
| **Milvus** | Open-Source Vektordatenbank |
| **Partition** | Logische Unterteilung einer Collection |
| **Query Node** | Knoten der Suchanfragen verarbeitet |
| **RAG** | Retrieval Augmented Generation |
| **Segment** | Physische Speichereinheit |
| **Vector** | Liste von Zahlen die etwas repräsentieren |

---

## Weiterführende Dokumentation

- [Milvus Documentation](https://milvus.io/docs)
- [PyMilvus SDK](https://pymilvus.readthedocs.io/)
- [Milvus Bootcamp (Tutorials)](https://github.com/milvus-io/bootcamp)

---

*Erstellt: März 2026*  
*Modul: `aws/milvus/`*  
*Workflow: `ot_milvus_aws_deployment.yml`*
