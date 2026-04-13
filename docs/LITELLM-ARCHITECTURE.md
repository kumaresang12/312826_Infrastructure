# LiteLLM-Modul: LLM API Gateway

Diese Dokumentation erklärt das LiteLLM-Modul, das als einheitliches Gateway für verschiedene KI-Modelle dient. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist ein LLM?](#1-einführung-was-ist-ein-llm)
2. [LiteLLM erklärt](#2-litellm-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Architektur](#4-architektur)
5. [LiteLLM auf Kubernetes](#5-litellm-auf-kubernetes)
6. [Anwendungsfälle](#6-anwendungsfälle)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Sicherheitshinweise](#8-sicherheitshinweise)
9. [Glossar](#9-glossar)

---

## 1. Einführung: Was ist ein LLM?

### Large Language Models

```
┌─────────────────────────────────────────────────────────────────────┐
│                    WAS IST EIN LLM?                                  │
│                                                                      │
│   LLM = Large Language Model                                        │
│   = Große Sprachmodelle wie ChatGPT, Claude, etc.                  │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   User: "Erkläre mir Kubernetes in einfachen Worten"          │ │
│   │         │                                                      │ │
│   │         ▼                                                      │ │
│   │   ┌─────────────────────────────────────────┐                 │ │
│   │   │              LLM (z.B. GPT-4)            │                 │ │
│   │   │                                          │                 │ │
│   │   │   Milliarden Parameter                  │                 │ │
│   │   │   Trainiert auf Internet-Daten          │                 │ │
│   │   │   Versteht + Generiert Text             │                 │ │
│   │   │                                          │                 │ │
│   │   └─────────────────────────────────────────┘                 │ │
│   │         │                                                      │ │
│   │         ▼                                                      │ │
│   │   AI: "Kubernetes ist wie ein intelligenter Manager           │ │
│   │        für Container-Anwendungen. Es sorgt dafür,             │ │
│   │        dass alles läuft und skaliert automatisch..."          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Bekannte LLMs:                                                    │
│   ┌────────────────┬────────────────┬────────────────┐             │
│   │   OpenAI       │   Anthropic    │   Google       │             │
│   │   GPT-4        │   Claude       │   Gemini       │             │
│   │   GPT-3.5      │   Claude-2     │   PaLM         │             │
│   └────────────────┴────────────────┴────────────────┘             │
│                                                                      │
│   ┌────────────────┬────────────────┬────────────────┐             │
│   │   AWS          │   Azure        │   Open Source  │             │
│   │   Bedrock      │   Azure OpenAI │   LLaMA        │             │
│   │   Titan        │                │   Mistral      │             │
│   └────────────────┴────────────────┴────────────────┘             │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Das Problem: Viele APIs, viele Formate

```
┌─────────────────────────────────────────────────────────────────────┐
│                    DAS PROBLEM                                       │
│                                                                      │
│   Jeder LLM-Anbieter hat eine eigene API!                          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   IHRE ANWENDUNG                                               │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   // Für OpenAI:                                     │   │ │
│   │   │   openai.ChatCompletion.create(                      │   │ │
│   │   │     model="gpt-4",                                   │   │ │
│   │   │     messages=[{"role": "user", "content": "..."}]    │   │ │
│   │   │   )                                                   │   │ │
│   │   │                                                       │   │ │
│   │   │   // Für Anthropic:                                  │   │ │
│   │   │   anthropic.completions.create(                      │   │ │
│   │   │     model="claude-2",                                │   │ │
│   │   │     prompt="\n\nHuman: ...\n\nAssistant:"           │   │ │
│   │   │   )                                                   │   │ │
│   │   │                                                       │   │ │
│   │   │   // Für AWS Bedrock:                                │   │ │
│   │   │   bedrock.invoke_model(                              │   │ │
│   │   │     modelId="anthropic.claude-v2",                   │   │ │
│   │   │     body=json.dumps({...})                           │   │ │
│   │   │   )                                                   │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   Problem:                                                     │ │
│   │   ├── 3 verschiedene SDKs                                     │ │
│   │   ├── 3 verschiedene Formate                                  │ │
│   │   ├── 3 verschiedene Authentifizierungen                      │ │
│   │   ├── 3 verschiedene Error-Handlings                          │ │
│   │   └── Modell wechseln = Code ändern!                          │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. LiteLLM erklärt

### Was ist LiteLLM?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         LITELLM                                      │
│                                                                      │
│   LiteLLM = Einheitliches Gateway für alle LLM-Provider            │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   IHRE ANWENDUNG                                               │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   // Einheitliches Format für ALLE Provider!         │   │ │
│   │   │   response = litellm.completion(                     │   │ │
│   │   │     model="gpt-4",          // oder                  │   │ │
│   │   │     model="claude-2",       // oder                  │   │ │
│   │   │     model="bedrock/claude", // etc.                  │   │ │
│   │   │     messages=[...]                                   │   │ │
│   │   │   )                                                   │   │ │
│   │   │                                                       │   │ │
│   │   │   // Modell wechseln = NUR String ändern!            │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   Vorteile:                                                    │ │
│   │   ├── Ein SDK für alle Provider                               │ │
│   │   ├── OpenAI-kompatible API                                   │ │
│   │   ├── Automatisches Retry + Fallback                          │ │
│   │   ├── Kosten-Tracking                                         │ │
│   │   └── Zentrale Authentifizierung                              │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### LiteLLM als Proxy

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LITELLM PROXY                                     │
│                                                                      │
│   LiteLLM kann als eigenständiger Server laufen                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │                     ┌─────────────────┐                        │ │
│   │                     │  Anwendung 1    │                        │ │
│   │                     └────────┬────────┘                        │ │
│   │                              │                                 │ │
│   │                     ┌────────┴────────┐                        │ │
│   │                     │  Anwendung 2    │                        │ │
│   │                     └────────┬────────┘                        │ │
│   │                              │                                 │ │
│   │                              ▼                                 │ │
│   │           ┌─────────────────────────────────────┐             │ │
│   │           │          LITELLM PROXY              │             │ │
│   │           │                                      │             │ │
│   │           │  ┌─────────────────────────────┐   │             │ │
│   │           │  │ OpenAI-kompatible API       │   │             │ │
│   │           │  │ POST /v1/chat/completions   │   │             │ │
│   │           │  └─────────────────────────────┘   │             │ │
│   │           │                                      │             │ │
│   │           │  ┌─────────────────────────────┐   │             │ │
│   │           │  │ Routing + Load Balancing    │   │             │ │
│   │           │  └─────────────────────────────┘   │             │ │
│   │           │                                      │             │ │
│   │           │  ┌─────────────────────────────┐   │             │ │
│   │           │  │ Kosten-Tracking + Logging   │   │             │ │
│   │           │  └─────────────────────────────┘   │             │ │
│   │           │                                      │             │ │
│   │           └──────────────┬──────────────────────┘             │ │
│   │                          │                                     │ │
│   │         ┌────────────────┼────────────────┐                   │ │
│   │         ▼                ▼                ▼                   │ │
│   │   ┌──────────┐    ┌──────────┐    ┌──────────┐               │ │
│   │   │  OpenAI  │    │ Anthropic│    │ Bedrock  │               │ │
│   │   │  GPT-4   │    │  Claude  │    │  Models  │               │ │
│   │   └──────────┘    └──────────┘    └──────────┘               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Virtual Keys

```
┌─────────────────────────────────────────────────────────────────────┐
│                    VIRTUAL KEYS                                      │
│                                                                      │
│   API Keys ohne echte Provider-Credentials                          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   PROBLEM:                                                     │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   Team A braucht GPT-4 Zugang                        │   │ │
│   │   │   Team B braucht GPT-4 Zugang                        │   │ │
│   │   │   Team C braucht GPT-4 Zugang                        │   │ │
│   │   │                                                       │   │ │
│   │   │   → Alle teilen denselben OpenAI API Key?           │   │ │
│   │   │   → Wer hat wie viel verbraucht?                    │   │ │
│   │   │   → Kein Budget-Limit pro Team!                     │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   │   LÖSUNG MIT VIRTUAL KEYS:                                    │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   LiteLLM verwaltet:                                 │   │ │
│   │   │                                                       │   │ │
│   │   │   Virtual Key: sk-team-a-xxx                         │   │ │
│   │   │   ├── Budget: 100$/Monat                             │   │ │
│   │   │   ├── Erlaubte Modelle: gpt-4, gpt-3.5              │   │ │
│   │   │   └── Rate Limit: 100 RPM                           │   │ │
│   │   │                                                       │   │ │
│   │   │   Virtual Key: sk-team-b-xxx                         │   │ │
│   │   │   ├── Budget: 50$/Monat                              │   │ │
│   │   │   ├── Erlaubte Modelle: gpt-3.5 nur                 │   │ │
│   │   │   └── Rate Limit: 50 RPM                            │   │ │
│   │   │                                                       │   │ │
│   │   │   → Echte API Keys bleiben im LiteLLM!              │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Router + Fallback

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ROUTER + FALLBACK                                 │
│                                                                      │
│   Automatisches Failover bei Ausfällen                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Request: model="gpt-4-turbo"                                │ │
│   │         │                                                      │ │
│   │         ▼                                                      │ │
│   │   ┌─────────────────────────────────────────────┐             │ │
│   │   │              LITELLM ROUTER                  │             │ │
│   │   │                                              │             │ │
│   │   │   Model: gpt-4-turbo                        │             │ │
│   │   │   ├── Primary: OpenAI gpt-4-turbo          │             │ │
│   │   │   ├── Fallback 1: Azure gpt-4-turbo        │             │ │
│   │   │   └── Fallback 2: Bedrock claude-3         │             │ │
│   │   │                                              │             │ │
│   │   └─────────────────────────────────────────────┘             │ │
│   │         │                                                      │ │
│   │         ▼                                                      │ │
│   │   1. Versuche OpenAI                                          │ │
│   │      └── ❌ Rate Limit Error                                  │ │
│   │                                                                │ │
│   │   2. Versuche Azure (automatisch!)                            │ │
│   │      └── ❌ Service Unavailable                               │ │
│   │                                                                │ │
│   │   3. Versuche Bedrock (automatisch!)                          │ │
│   │      └── ✅ Erfolg!                                           │ │
│   │                                                                │ │
│   │   Anwendung bemerkt nichts vom Failover!                      │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Load Balancing

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LOAD BALANCING                                    │
│                                                                      │
│   Verteilung der Last auf mehrere Deployments                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Strategie: Round Robin                                      │ │
│   │                                                                │ │
│   │   Request 1 ──► Azure Region: East US                        │ │
│   │   Request 2 ──► Azure Region: West Europe                    │ │
│   │   Request 3 ──► Azure Region: Southeast Asia                 │ │
│   │   Request 4 ──► Azure Region: East US                        │ │
│   │   ...                                                          │ │
│   │                                                                │ │
│   │   Strategie: Least Latency                                    │ │
│   │                                                                │ │
│   │   Request ──► Schnellste verfügbare Region                   │ │
│   │                                                                │ │
│   │   Strategie: Cost-Based                                       │ │
│   │                                                                │ │
│   │   Request ──► Günstigste verfügbare Option                   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Architektur

### Gesamtarchitektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    LITELLM ARCHITEKTUR                               │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    Kubernetes Cluster                          │ │
│   │                                                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                 Ingress Controller                     │   │ │
│   │   │                                                        │   │ │
│   │   │    litellm.example.com/v1/chat/completions            │   │ │
│   │   │                                                        │   │ │
│   │   └───────────────────────────┬───────────────────────────┘   │ │
│   │                               │                                │ │
│   │                               ▼                                │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                  LiteLLM Service                       │   │ │
│   │   │                                                        │   │ │
│   │   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐   │   │ │
│   │   │   │ LiteLLM     │  │ LiteLLM     │  │ LiteLLM     │   │   │ │
│   │   │   │ Pod 1       │  │ Pod 2       │  │ Pod 3       │   │   │ │
│   │   │   │             │  │             │  │             │   │   │ │
│   │   │   │ Port 4000   │  │ Port 4000   │  │ Port 4000   │   │   │ │
│   │   │   └─────────────┘  └─────────────┘  └─────────────┘   │   │ │
│   │   │                                                        │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                               │                                │ │
│   │              ┌────────────────┼────────────────┐              │ │
│   │              │                │                │              │ │
│   │              ▼                ▼                ▼              │ │
│   │   ┌────────────────┐  ┌────────────────┐  ┌────────────────┐ │ │
│   │   │ PostgreSQL     │  │ Redis          │  │ ConfigMap      │ │ │
│   │   │                │  │                │  │                │ │ │
│   │   │ Virtual Keys   │  │ Caching        │  │ config.yaml    │ │ │
│   │   │ Spend Tracking │  │ Rate Limits    │  │ Model Config   │ │ │
│   │   │ Logs           │  │                │  │                │ │ │
│   │   └────────────────┘  └────────────────┘  └────────────────┘ │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                   │                                  │
│           ┌───────────────────────┼───────────────────┐             │
│           │                       │                   │             │
│           ▼                       ▼                   ▼             │
│   ┌────────────────┐   ┌────────────────┐   ┌────────────────┐     │
│   │    OpenAI      │   │   Anthropic    │   │  AWS Bedrock   │     │
│   │    API         │   │   API          │   │                │     │
│   └────────────────┘   └────────────────┘   └────────────────┘     │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Konfiguration

```yaml
# litellm_config.yaml
model_list:
  # OpenAI Modelle
  - model_name: gpt-4
    litellm_params:
      model: gpt-4
      api_key: "os.environ/OPENAI_API_KEY"
  
  # Claude via Anthropic
  - model_name: claude-3-opus
    litellm_params:
      model: anthropic/claude-3-opus-20240229
      api_key: "os.environ/ANTHROPIC_API_KEY"
  
  # Claude via AWS Bedrock
  - model_name: bedrock-claude
    litellm_params:
      model: bedrock/anthropic.claude-3-sonnet
      aws_region_name: eu-central-1
  
  # Fallback-Konfiguration
  - model_name: smart
    litellm_params:
      model: gpt-4
      fallbacks:
        - bedrock/anthropic.claude-3-sonnet
        - azure/gpt-4

# Allgemeine Einstellungen
general_settings:
  master_key: "os.environ/LITELLM_MASTER_KEY"
  database_url: "os.environ/DATABASE_URL"
  
litellm_settings:
  cache: true
  cache_params:
    type: redis
    host: redis-master
    port: 6379
```

---

## 5. LiteLLM auf Kubernetes

### Deployment

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KUBERNETES DEPLOYMENT                             │
│                                                                      │
│   Namespace: litellm                                                │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Deployment: litellm                                         │ │
│   │   ┌───────────────────────────────────────────────────────┐   │ │
│   │   │                                                       │   │ │
│   │   │   Replicas: 3                                        │   │ │
│   │   │                                                       │   │ │
│   │   │   Container: litellm                                 │   │ │
│   │   │   Image: ghcr.io/berriai/litellm:main-stable        │   │ │
│   │   │                                                       │   │ │
│   │   │   ⚠️ WICHTIG: Docker Image verwenden, kein pip!     │   │ │
│   │   │   (Supply-Chain-Sicherheit)                          │   │ │
│   │   │                                                       │   │ │
│   │   │   Ports:                                             │   │ │
│   │   │   └── 4000 (HTTP API)                               │   │ │
│   │   │                                                       │   │ │
│   │   │   Resources:                                         │   │ │
│   │   │   ├── Request: 256Mi RAM, 250m CPU                  │   │ │
│   │   │   └── Limit: 1Gi RAM, 1 CPU                         │   │ │
│   │   │                                                       │   │ │
│   │   │   Environment:                                       │   │ │
│   │   │   ├── DATABASE_URL (PostgreSQL)                     │   │ │
│   │   │   ├── REDIS_HOST                                    │   │ │
│   │   │   ├── LITELLM_MASTER_KEY (Secret)                   │   │ │
│   │   │   ├── OPENAI_API_KEY (Secret)                       │   │ │
│   │   │   └── ANTHROPIC_API_KEY (Secret)                    │   │ │
│   │   │                                                       │   │ │
│   │   └───────────────────────────────────────────────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Service: litellm (ClusterIP)                                │ │
│   │   └── Port: 4000 → Pods:4000                                 │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │   Ingress: litellm                                            │ │
│   │   ├── Host: litellm.internal.example.com                     │ │
│   │   ├── TLS: enabled                                           │ │
│   │   └── Auth: JWT Token                                        │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Anwendungsfälle

### Standardisierte KI-Integration

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE 1: STANDARDISIERUNG                     │
│                                                                      │
│   Alle Anwendungen nutzen dieselbe API                             │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐          │ │
│   │   │ Service A   │  │ Service B   │  │ Service C   │          │ │
│   │   │ (Python)    │  │ (Node.js)   │  │ (Java)      │          │ │
│   │   └──────┬──────┘  └──────┬──────┘  └──────┬──────┘          │ │
│   │          │                │                │                  │ │
│   │          └────────────────┼────────────────┘                  │ │
│   │                           │                                   │ │
│   │                           ▼                                   │ │
│   │                  POST /v1/chat/completions                    │ │
│   │                  (OpenAI-kompatibel)                          │ │
│   │                           │                                   │ │
│   │                           ▼                                   │ │
│   │                    ┌────────────┐                             │ │
│   │                    │  LiteLLM   │                             │ │
│   │                    └────────────┘                             │ │
│   │                                                                │ │
│   │   Vorteil: Jede Sprache mit OpenAI SDK funktioniert!         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Kosten-Kontrolle

```
┌─────────────────────────────────────────────────────────────────────┐
│                    USE CASE 2: KOSTENKONTROLLE                      │
│                                                                      │
│   Budget-Limits pro Team/Projekt                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   LiteLLM Dashboard:                                          │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │                                                         │ │ │
│   │   │   Team         | Budget  | Verbraucht | Status         │ │ │
│   │   │   ─────────────┼─────────┼────────────┼───────         │ │ │
│   │   │   Frontend     | $100    | $45.20     | ✅ OK          │ │ │
│   │   │   Backend      | $200    | $189.50    | ⚠️ 95%         │ │ │
│   │   │   Data Science | $500    | $500.00    | ❌ Limit       │ │ │
│   │   │   Marketing    | $50     | $12.00     | ✅ OK          │ │ │
│   │   │                                                         │ │ │
│   │   │   Gesamt diese Woche: $746.70                          │ │ │
│   │   │                                                         │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   Bei Budget-Überschreitung:                                  │ │
│   │   → Request wird abgelehnt                                    │ │
│   │   → Oder: Fallback auf günstigeres Modell                    │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 7. Workflow-Ablauf

### Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    LITELLM DEPLOYMENT WORKFLOW                           │
│                                                                          │
│   Voraussetzungen:                                                       │
│   ├── Foundation Pipeline (EKS Cluster)                                 │
│   ├── Redis Pipeline (Caching)                                          │
│   └── Aurora Pipeline (PostgreSQL für Virtual Keys)                     │
│                                                                          │
│   ┌───────────────────────────────────────────────────────────────────┐ │
│   │                        DEPLOYMENT STEPS                            │ │
│   │                                                                    │ │
│   │   1. OpenTofu Init                                                 │ │
│   │      └── Backend + Provider                                       │ │
│   │                                                                    │ │
│   │   2. SSM Parameter lesen                                          │ │
│   │      ├── EKS Cluster Endpoint                                     │ │
│   │      ├── Redis Endpoint                                           │ │
│   │      └── PostgreSQL Connection String                             │ │
│   │                                                                    │ │
│   │   3. Secrets erstellen                                            │ │
│   │      ├── litellm-master-key                                       │ │
│   │      ├── openai-api-key                                           │ │
│   │      └── anthropic-api-key                                        │ │
│   │                                                                    │ │
│   │   4. Kubernetes Deployment                                        │ │
│   │      ├── ConfigMap mit config.yaml                                │ │
│   │      ├── 3 Replicas                                               │ │
│   │      └── Image: ghcr.io/berriai/litellm:main-stable              │ │
│   │                                                                    │ │
│   │   5. SSM Parameter schreiben                                      │ │
│   │      └── /env/riai/litellm/endpoint                              │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~5 Minuten                                       │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Sicherheitshinweise

### Supply-Chain-Sicherheit

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ⚠️ SICHERHEITSHINWEISE                            │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   WICHTIG: Docker Image statt pip install                    │ │
│   │                                                                │ │
│   │   ❌ NICHT: pip install litellm                               │ │
│   │   ✅ STATTDESSEN: ghcr.io/berriai/litellm:main-stable        │ │
│   │                                                                │ │
│   │   Grund: Supply-Chain-Angriff März 2026                       │ │
│   │   - PyPI litellm==1.82.8 war ~1h kompromittiert              │ │
│   │   - Container Images sind sicherer kontrolliert              │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Image Tag Empfehlungen:                                     │ │
│   │                                                                │ │
│   │   Entwicklung: main-stable                                    │ │
│   │   - Weniger Mutations-Anfälligkeit als main-latest           │ │
│   │   - ⚠️ Kann sich bei Pod-Restart ändern                      │ │
│   │                                                                │ │
│   │   Produktion: Spezifische Version (z.B. v1.82.6)             │ │
│   │   - Deterministisch                                           │ │
│   │   - Nach Security-Review freigegeben                         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   API Key Sicherheit:                                         │ │
│   │                                                                │ │
│   │   - Provider-Keys nur in LiteLLM, nie in Anwendungen         │ │
│   │   - Virtual Keys mit Budget-Limits für Teams                 │ │
│   │   - Rotation über Kubernetes Secrets                         │ │
│   │   - Audit-Logging aktivieren                                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 9. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **API Gateway** | Zentraler Einstiegspunkt für APIs |
| **Fallback** | Alternative wenn primärer Service ausfällt |
| **LLM** | Large Language Model (Großes Sprachmodell) |
| **Load Balancing** | Lastverteilung auf mehrere Server |
| **Rate Limiting** | Begrenzung der Anfragen pro Zeiteinheit |
| **RPM** | Requests per Minute |
| **Token** | Texteinheit für LLM (ca. 4 Zeichen) |
| **Virtual Key** | Abgeleiteter API Key mit Budget/Limits |

---

## Weiterführende Dokumentation

- [LiteLLM Documentation](https://docs.litellm.ai/)
- [LiteLLM GitHub](https://github.com/BerriAI/litellm)
- [OpenAI API Reference](https://platform.openai.com/docs/api-reference)

---

*Erstellt: März 2026*  
*Modul: `aws/litellm/`*  
*Workflow: `ot_litellm_aws_deployment.yml`*
