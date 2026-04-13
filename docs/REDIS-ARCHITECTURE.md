# Redis-Modul: In-Memory-Datenbank & Cache

Diese Dokumentation erklärt das Redis-Modul, das einen schnellen In-Memory-Cache auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Caching?](#1-einführung-was-ist-caching)
2. [Redis erklärt](#2-redis-erklärt)
3. [Anwendungsfälle](#3-anwendungsfälle)
4. [Datenstrukturen](#4-datenstrukturen)
5. [Redis auf Kubernetes](#5-redis-auf-kubernetes)
6. [Architektur](#6-architektur)
7. [Persistenz](#7-persistenz)
8. [Sicherheit](#8-sicherheit)
9. [Workflow-Ablauf](#9-workflow-ablauf)
10. [Glossar](#10-glossar)

---

## 1. Einführung: Was ist Caching?

### Das Problem ohne Cache

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OHNE CACHE                                        │
│                                                                      │
│   Jede Anfrage geht zur Datenbank:                                  │
│                                                                      │
│   Nutzer A ──► "Zeige Produktdetails" ──► Datenbank ──► 200ms      │
│   Nutzer B ──► "Zeige Produktdetails" ──► Datenbank ──► 200ms      │
│   Nutzer C ──► "Zeige Produktdetails" ──► Datenbank ──► 200ms      │
│   ...                                                                │
│   Nutzer Z ──► "Zeige Produktdetails" ──► Datenbank ──► 200ms      │
│                                                                      │
│   Problem:                                                           │
│   - 26 identische Datenbankabfragen                                 │
│   - Datenbank wird überlastet                                       │
│   - Langsame Antwortzeiten für alle                                 │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Ein Cache

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MIT CACHE                                         │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                         CACHE                                  │ │
│   │                      (im RAM)                                  │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │   "produkt:123" → { name: "Laptop", preis: 999.99 }    │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Nutzer A ──► "Zeige Produktdetails"                               │
│                          │                                           │
│                          ▼                                           │
│             ┌───── Cache prüfen ─────┐                              │
│             │                        │                               │
│         Nicht da?                  Da!                               │
│             │                        │                               │
│             ▼                        ▼                               │
│   ┌─────────────────┐       ┌─────────────────┐                     │
│   │   Datenbank     │       │   Aus Cache     │                     │
│   │     200ms       │       │     < 1ms       │                     │
│   └────────┬────────┘       └─────────────────┘                     │
│            │                                                         │
│            ▼                                                         │
│   In Cache speichern                                                 │
│   für nächste Anfrage                                                │
│                                                                      │
│   Nutzer B bis Z: Sofort aus Cache! (< 1ms)                         │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Warum ist RAM so schnell?

```
┌─────────────────────────────────────────────────────────────────────┐
│                    GESCHWINDIGKEITSVERGLEICH                         │
│                                                                      │
│   Speichertyp          │ Zugriffszeit    │ Faktor                   │
│   ─────────────────────┼─────────────────┼───────────────────────── │
│   L1 CPU Cache         │ 0.5 ns          │ 1x (Referenz)            │
│   L2 CPU Cache         │ 7 ns            │ 14x langsamer            │
│   RAM                  │ 100 ns          │ 200x langsamer           │
│   SSD                  │ 150.000 ns      │ 300.000x langsamer       │
│   HDD                  │ 10.000.000 ns   │ 20.000.000x langsamer    │
│   Netzwerk (LAN)       │ 500.000 ns      │ 1.000.000x langsamer     │
│                                                                      │
│   Redis arbeitet im RAM → Ultra-schnell!                            │
│                                                                      │
│   Typische Antwortzeiten:                                           │
│   - Redis: < 1 Millisekunde                                         │
│   - PostgreSQL: 10-200 Millisekunden                                │
│   - API über Internet: 100-1000 Millisekunden                       │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. Redis erklärt

### Was ist Redis?

**Redis** = **RE**mote **DI**ctionary **S**erver

Redis ist eine **In-Memory-Datenbank**, die Daten primär im RAM speichert.

```
┌─────────────────────────────────────────────────────────────────────┐
│                         REDIS                                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   "Ein super-schneller Key-Value-Store"                       │ │
│   │                                                                │ │
│   │   Key              →    Value                                  │ │
│   │   ───────────────────────────────────────────────────────────  │ │
│   │   "user:1001"      →    "Max Mustermann"                      │ │
│   │   "session:abc"    →    { userId: 1001, loggedIn: true }      │ │
│   │   "counter:visits" →    42                                    │ │
│   │   "cart:1001"      →    ["item1", "item2", "item3"]           │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Eigenschaften:                                                     │
│   ├── Open Source (BSD-Lizenz)                                      │
│   ├── In-Memory (ultra-schnell)                                     │
│   ├── Optional persistent                                           │
│   ├── Unterstützt komplexe Datenstrukturen                         │
│   ├── Single-threaded (aber sehr effizient)                        │
│   └── Pub/Sub für Echtzeit-Messaging                               │
│                                                                      │
│   Bekannte Nutzer: Twitter, GitHub, StackOverflow, Pinterest        │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Redis-Befehle Grundlagen

```bash
# Wert setzen
SET user:1001 "Max Mustermann"

# Wert lesen
GET user:1001
# → "Max Mustermann"

# Wert mit Ablaufzeit setzen (60 Sekunden)
SETEX session:abc 60 "logged-in"

# Prüfen ob Key existiert
EXISTS user:1001
# → 1 (ja)

# Key löschen
DEL user:1001

# Alle Keys mit Muster finden
KEYS user:*
# → ["user:1001", "user:1002", "user:1003"]
```

---

## 3. Anwendungsfälle

### 3.1 Session Storage

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SESSION STORAGE                                   │
│                                                                      │
│   Problem: Wie merkt sich der Server, dass ein Nutzer angemeldet ist?│
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     OHNE REDIS                                 │ │
│   │                                                                │ │
│   │   Nutzer loggt sich auf Server A ein                          │ │
│   │   → Session ist auf Server A gespeichert                      │ │
│   │                                                                │ │
│   │   Nächste Anfrage landet auf Server B                         │ │
│   │   → Server B kennt die Session nicht!                         │ │
│   │   → Nutzer muss sich neu einloggen 😢                         │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     MIT REDIS                                  │ │
│   │                                                                │ │
│   │   ┌─────────────┐     ┌─────────────┐     ┌─────────────┐    │ │
│   │   │  Server A   │     │  Server B   │     │  Server C   │    │ │
│   │   └──────┬──────┘     └──────┬──────┘     └──────┬──────┘    │ │
│   │          │                   │                   │            │ │
│   │          └───────────────────┼───────────────────┘            │ │
│   │                              │                                │ │
│   │                              ▼                                │ │
│   │                       ┌───────────┐                           │ │
│   │                       │   REDIS   │                           │ │
│   │                       │           │                           │ │
│   │                       │ session:  │                           │ │
│   │                       │ abc123 →  │                           │ │
│   │                       │ {user:1}  │                           │ │
│   │                       └───────────┘                           │ │
│   │                                                                │ │
│   │   Alle Server greifen auf der gleichen Session zu!            │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 3.2 Rate Limiting

```
┌─────────────────────────────────────────────────────────────────────┐
│                    RATE LIMITING                                     │
│                                                                      │
│   "Maximal 100 API-Anfragen pro Minute pro Nutzer"                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   # Bei jeder Anfrage:                                         │ │
│   │   INCR api:user:1001:requests                                  │ │
│   │   EXPIRE api:user:1001:requests 60                             │ │
│   │                                                                │ │
│   │   # Prüfen:                                                    │ │
│   │   GET api:user:1001:requests                                   │ │
│   │   → 42                                                         │ │
│   │                                                                │ │
│   │   if (count > 100) {                                           │ │
│   │     return "429 Too Many Requests"                             │ │
│   │   }                                                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Nach 60 Sekunden wird der Zähler automatisch gelöscht!           │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 3.3 Leaderboards & Rankings

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LEADERBOARDS                                      │
│                                                                      │
│   Redis "Sorted Sets" sind perfekt für Rankings:                    │
│                                                                      │
│   # Punkte hinzufügen                                               │
│   ZADD leaderboard 1500 "Spieler:Max"                               │
│   ZADD leaderboard 2000 "Spieler:Anna"                              │
│   ZADD leaderboard 1800 "Spieler:Tom"                               │
│                                                                      │
│   # Top 3 anzeigen                                                  │
│   ZREVRANGE leaderboard 0 2 WITHSCORES                              │
│   → 1) "Spieler:Anna"  2000                                         │
│   → 2) "Spieler:Tom"   1800                                         │
│   → 3) "Spieler:Max"   1500                                         │
│                                                                      │
│   # Rang eines Spielers                                             │
│   ZREVRANK leaderboard "Spieler:Max"                                │
│   → 2 (dritter Platz, 0-basiert)                                    │
│                                                                      │
│   Geschwindigkeit: O(log N) – auch bei Millionen Spielern schnell! │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### 3.4 Message Queue (Pub/Sub)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PUB/SUB MESSAGING                                 │
│                                                                      │
│   Publisher sendet Nachrichten an einen "Channel"                   │
│   Subscriber empfangen alle Nachrichten dieses Channels             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Publisher                      Subscriber                    │ │
│   │   (Benachrichtigungs-            (WebSocket-                   │ │
│   │    Service)                       Server)                      │ │
│   │        │                              ▲                        │ │
│   │        │ PUBLISH                      │ MESSAGE                │ │
│   │        │ "notifications"              │                        │ │
│   │        │ "Neue Nachricht!"            │                        │ │
│   │        │                              │                        │ │
│   │        ▼                              │                        │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                        REDIS                            │  │ │
│   │   │                                                         │  │ │
│   │   │   Channel: "notifications"                              │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐  │  │ │
│   │   │   │Subscriber 1 │   │Subscriber 2 │   │Subscriber 3 │  │  │ │
│   │   │   └─────────────┘   └─────────────┘   └─────────────┘  │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Anwendung: Echtzeit-Benachrichtigungen, Chat-Systeme             │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Datenstrukturen

Redis unterstützt verschiedene Datenstrukturen:

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS DATENSTRUKTUREN                             │
│                                                                      │
│   1. STRING                                                          │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Einfachste Form: Key → Value                                │ │
│   │                                                                │ │
│   │   SET name "Max"                                               │ │
│   │   GET name → "Max"                                             │ │
│   │                                                                │ │
│   │   Auch für Zahlen:                                             │ │
│   │   SET counter 0                                                │ │
│   │   INCR counter → 1                                             │ │
│   │   INCR counter → 2                                             │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. HASH                                                            │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Wie ein Objekt mit Feldern                                  │ │
│   │                                                                │ │
│   │   HSET user:1001 name "Max" email "max@example.com" age 25    │ │
│   │   HGET user:1001 name → "Max"                                  │ │
│   │   HGETALL user:1001 → { name: "Max", email: "...", age: 25 }  │ │
│   │                                                                │ │
│   │   Ideal für: Benutzerprofile, Produktdaten                    │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   3. LIST                                                            │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Geordnete Liste von Werten                                  │ │
│   │                                                                │ │
│   │   LPUSH queue "task1"                                          │ │
│   │   LPUSH queue "task2"                                          │ │
│   │   RPOP queue → "task1" (FIFO Queue)                           │ │
│   │                                                                │ │
│   │   Ideal für: Warteschlangen, Activity Feeds                   │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   4. SET                                                             │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Ungeordnete Menge (keine Duplikate)                         │ │
│   │                                                                │ │
│   │   SADD tags:article:1 "redis" "database" "cache"              │ │
│   │   SMEMBERS tags:article:1 → ["redis", "database", "cache"]    │ │
│   │   SISMEMBER tags:article:1 "redis" → 1 (true)                 │ │
│   │                                                                │ │
│   │   Ideal für: Tags, eindeutige Besucher                        │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   5. SORTED SET (ZSET)                                               │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Wie Set, aber mit Score für Sortierung                      │ │
│   │                                                                │ │
│   │   ZADD scores 100 "Alice" 85 "Bob" 92 "Charlie"               │ │
│   │   ZRANGE scores 0 -1 → ["Bob", "Charlie", "Alice"]            │ │
│   │   ZREVRANGE scores 0 -1 → ["Alice", "Charlie", "Bob"]         │ │
│   │                                                                │ │
│   │   Ideal für: Leaderboards, Time-Series                        │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Redis auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS AUF KUBERNETES                              │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: redis                            │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                 DEPLOYMENT                              │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌─────────────────────────────────────────────────┐  │  │ │
│   │   │   │                    POD                           │  │  │ │
│   │   │   │                                                  │  │  │ │
│   │   │   │   ┌────────────────────────────────────────────┐│  │  │ │
│   │   │   │   │         Container: redis                    ││  │  │ │
│   │   │   │   │                                             ││  │  │ │
│   │   │   │   │   Image: redis:7-alpine                     ││  │  │ │
│   │   │   │   │   Port: 6379                                ││  │  │ │
│   │   │   │   │                                             ││  │  │ │
│   │   │   │   │   Resources:                                ││  │  │ │
│   │   │   │   │   - Memory: 256Mi - 1Gi                     ││  │  │ │
│   │   │   │   │   - CPU: 100m - 500m                        ││  │  │ │
│   │   │   │   │                                             ││  │  │ │
│   │   │   │   │   Volume Mount:                             ││  │  │ │
│   │   │   │   │   /data → PersistentVolumeClaim             ││  │  │ │
│   │   │   │   └────────────────────────────────────────────┘│  │  │ │
│   │   │   │                                                  │  │  │ │
│   │   │   └─────────────────────────────────────────────────┘  │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SERVICE                              │  │ │
│   │   │                                                         │  │ │
│   │   │   Name: redis                                           │  │ │
│   │   │   Type: ClusterIP                                       │  │ │
│   │   │   Port: 6379                                            │  │ │
│   │   │                                                         │  │ │
│   │   │   DNS: redis.redis.svc.cluster.local                   │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Verbindung von Anwendungen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS-VERBINDUNG                                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    APPLICATION POD                             │ │
│   │                                                                │ │
│   │   Environment Variables:                                       │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │ REDIS_HOST = redis.redis.svc.cluster.local              │ │ │
│   │   │ REDIS_PORT = 6379                                       │ │ │
│   │   │ REDIS_PASSWORD = (aus Secret)                           │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Connection String:                                           │ │
│   │   redis://:password@redis.redis.svc.cluster.local:6379       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                              │                                       │
│                              │ Port 6379                             │
│                              ▼                                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    REDIS SERVICE                               │ │
│   │                                                                │ │
│   │   ──► Pod: redis-0                                             │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Architektur

### Standalone vs. Cluster

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS DEPLOYMENT-OPTIONEN                         │
│                                                                      │
│   1. STANDALONE (unser Setup)                                        │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────────────────┐                                 │ │
│   │   │     Redis Master        │                                 │ │
│   │   │                         │                                 │ │
│   │   │   - Einfach             │                                 │ │
│   │   │   - Für Dev/Test        │                                 │ │
│   │   │   - Weniger Overhead    │                                 │ │
│   │   └─────────────────────────┘                                 │ │
│   │                                                                │ │
│   │   Pro: Einfach, günstig                                       │ │
│   │   Con: Kein Failover                                          │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. MASTER-REPLICA (für Produktion)                                │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐   Replikation   ┌─────────────┐            │ │
│   │   │   Master    │ ───────────────► │   Replica   │            │ │
│   │   │  (Schreiben)│                  │   (Lesen)   │            │ │
│   │   └─────────────┘                  └─────────────┘            │ │
│   │                                                                │ │
│   │   Pro: Read-Scaling, Backup                                   │ │
│   │   Con: Manuelles Failover                                     │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   3. REDIS SENTINEL (HA)                                            │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐         ┌─────────────┐                     │ │
│   │   │  Sentinel 1 │         │  Sentinel 2 │                     │ │
│   │   └──────┬──────┘         └──────┬──────┘                     │ │
│   │          │    Überwachen         │                            │ │
│   │          ▼                       ▼                            │ │
│   │   ┌─────────────┐         ┌─────────────┐                     │ │
│   │   │   Master    │ ──────► │   Replica   │                     │ │
│   │   └─────────────┘         └─────────────┘                     │ │
│   │                                                                │ │
│   │   Bei Master-Ausfall: Automatisches Failover!                 │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   4. REDIS CLUSTER (Sharding)                                       │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────┐  ┌─────────┐  ┌─────────┐                       │ │
│   │   │ Node 1  │  │ Node 2  │  │ Node 3  │                       │ │
│   │   │0-5461   │  │5462-10922│ │10923-16383│                     │ │
│   │   └─────────┘  └─────────┘  └─────────┘                       │ │
│   │                                                                │ │
│   │   Daten werden auf mehrere Nodes verteilt (Sharding)          │ │
│   │   → Skaliert über RAM-Limits eines Servers hinaus             │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Persistenz

### RDB vs. AOF

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PERSISTENZ-OPTIONEN                               │
│                                                                      │
│   Redis ist In-Memory, aber kann Daten auf Disk speichern:          │
│                                                                      │
│   1. RDB (Redis Database Backup)                                    │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   "Point-in-Time Snapshots"                                    │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │ Zeit ─────────────────────────────────────────────────►│  │ │
│   │   │                                                         │  │ │
│   │   │   ●───────────────●───────────────●───────────────     │  │ │
│   │   │   │               │               │                     │  │ │
│   │   │ Snapshot      Snapshot      Snapshot                    │  │ │
│   │   │ dump.rdb      dump.rdb      dump.rdb                    │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   Konfiguration:                                               │ │
│   │   save 900 1     # Alle 15 min wenn >= 1 Änderung             │ │
│   │   save 300 10    # Alle 5 min wenn >= 10 Änderungen           │ │
│   │   save 60 10000  # Jede min wenn >= 10000 Änderungen          │ │
│   │                                                                │ │
│   │   Pro: Kompakt, schnelle Wiederherstellung                    │ │
│   │   Con: Datenverlust zwischen Snapshots möglich                │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. AOF (Append Only File)                                         │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   "Schreibt jeden Befehl in eine Datei"                       │ │
│   │                                                                │ │
│   │   appendonly.aof:                                              │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │ SET user:1 "Max"                                        │  │ │
│   │   │ INCR counter                                            │  │ │
│   │   │ LPUSH queue "task1"                                     │  │ │
│   │   │ HSET user:1 email "max@example.com"                     │  │ │
│   │   │ ...                                                     │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   Sync-Optionen:                                               │ │
│   │   - always: Nach jedem Befehl (sicher, langsam)               │ │
│   │   - everysec: Jede Sekunde (Standard, guter Kompromiss)       │ │
│   │   - no: Vom OS gesteuert (schnell, weniger sicher)            │ │
│   │                                                                │ │
│   │   Pro: Minimal Datenverlust (max 1 Sekunde)                   │ │
│   │   Con: Größere Dateien, langsamere Wiederherstellung          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Empfehlung: Beide aktivieren für beste Sicherheit!               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 8. Sicherheit

### Authentifizierung

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS SECURITY                                    │
│                                                                      │
│   1. PASSWORT-AUTHENTIFIZIERUNG                                     │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   redis.conf:                                                  │ │
│   │   requirepass "mein-super-sicheres-passwort"                   │ │
│   │                                                                │ │
│   │   Verbindung:                                                  │ │
│   │   redis-cli -a "mein-super-sicheres-passwort"                  │ │
│   │   # oder                                                        │ │
│   │   redis-cli                                                     │ │
│   │   > AUTH "mein-super-sicheres-passwort"                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   2. NETZWERK-ISOLATION (in Kubernetes)                             │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   - Service: ClusterIP (nur intern erreichbar)                │ │
│   │   - NetworkPolicy: Nur bestimmte Pods dürfen verbinden        │ │
│   │   - Kein NodePort oder LoadBalancer!                          │ │
│   │                                                                │ │
│   │   NetworkPolicy Beispiel:                                      │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │ spec:                                                  │   │ │
│   │   │   podSelector:                                         │   │ │
│   │   │     matchLabels:                                       │   │ │
│   │   │       app: redis                                       │   │ │
│   │   │   ingress:                                             │   │ │
│   │   │     - from:                                            │   │ │
│   │   │         - podSelector:                                 │   │ │
│   │   │             matchLabels:                               │   │ │
│   │   │               needs-redis: "true"                      │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   3. GEFÄHRLICHE BEFEHLE DEAKTIVIEREN                               │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   redis.conf:                                                  │ │
│   │   rename-command FLUSHALL ""   # Komplett deaktivieren        │ │
│   │   rename-command FLUSHDB ""                                    │ │
│   │   rename-command DEBUG ""                                      │ │
│   │   rename-command CONFIG "ADMIN_CONFIG"  # Umbenennen          │ │
│   │                                                                │ │
│   │   Verhindert versehentliches Löschen aller Daten!             │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 9. Workflow-Ablauf

### Redis Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    REDIS DEPLOYMENT WORKFLOW                             │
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
│   │   3. Kubernetes Ressourcen erstellen:                             │ │
│   │      ├── Namespace "redis"                                        │ │
│   │      ├── Secret (Redis-Passwort)                                  │ │
│   │      ├── ConfigMap (redis.conf)                                   │ │
│   │      ├── PersistentVolumeClaim                                    │ │
│   │      ├── Deployment                                               │ │
│   │      └── Service (ClusterIP)                                      │ │
│   │                                                                    │ │
│   │   4. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/redis/host                                     │ │
│   │      ├── /env/riai/redis/port                                     │ │
│   │      └── /env/riai/redis/password (SecureString)                  │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~2-3 Minuten                                     │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Verwendung in anderen Services

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REDIS IN DER ANWENDUNG                            │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   # Python Beispiel                                            │ │
│   │   import redis                                                 │ │
│   │   import os                                                    │ │
│   │                                                                │ │
│   │   r = redis.Redis(                                             │ │
│   │       host=os.getenv('REDIS_HOST'),                            │ │
│   │       port=int(os.getenv('REDIS_PORT', 6379)),                 │ │
│   │       password=os.getenv('REDIS_PASSWORD'),                    │ │
│   │       decode_responses=True                                    │ │
│   │   )                                                            │ │
│   │                                                                │ │
│   │   # Cache setzen                                               │ │
│   │   r.setex('my-key', 3600, 'my-value')  # 1 Stunde TTL         │ │
│   │                                                                │ │
│   │   # Cache lesen                                                │ │
│   │   value = r.get('my-key')                                      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 10. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **AOF** | Append Only File – Persistenzmodus, der jeden Befehl loggt |
| **Cache** | Zwischenspeicher für schnellen Datenzugriff |
| **Cluster** | Mehrere Redis-Nodes mit verteilten Daten (Sharding) |
| **ClusterIP** | Kubernetes Service-Typ nur für cluster-interne Kommunikation |
| **Eviction** | Automatisches Löschen alter Daten bei vollem Speicher |
| **Hash** | Redis-Datenstruktur für Objekte mit Feldern |
| **In-Memory** | Daten werden im RAM gespeichert |
| **Key** | Eindeutiger Bezeichner für einen Wert in Redis |
| **List** | Redis-Datenstruktur für geordnete Listen |
| **Master** | Primäre Redis-Instanz für Schreiboperationen |
| **Pub/Sub** | Publish/Subscribe – Messaging-Pattern |
| **RDB** | Redis Database – Snapshot-basierte Persistenz |
| **Replica** | Kopie des Masters für Leseoperationen |
| **Sentinel** | Redis-Komponente für automatisches Failover |
| **Set** | Redis-Datenstruktur für eindeutige Werte |
| **Sorted Set** | Set mit Score für Sortierung |
| **String** | Einfachste Redis-Datenstruktur (Key-Value) |
| **TTL** | Time To Live – Ablaufzeit für Keys |

---

## Weiterführende Dokumentation

- [Redis Documentation](https://redis.io/docs/)
- [Redis Commands](https://redis.io/commands/)
- [Redis Best Practices](https://redis.io/docs/management/optimization/)

---

*Erstellt: März 2026*  
*Modul: `aws/redis/`*  
*Workflow: `ot_redis_aws_deployment.yml`*
