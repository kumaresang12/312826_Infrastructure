# Keycloak-Modul: Identity & Access Management

Diese Dokumentation erklärt das Keycloak-Modul, das eine zentrale Identitätsverwaltung auf Kubernetes bereitstellt. Sie ist für Leser ohne Vorkenntnisse geschrieben.

---

## Inhaltsverzeichnis

1. [Einführung: Was ist Authentifizierung?](#1-einführung-was-ist-authentifizierung)
2. [Keycloak erklärt](#2-keycloak-erklärt)
3. [Kernkonzepte](#3-kernkonzepte)
4. [Authentifizierungsflows](#4-authentifizierungsflows)
5. [Keycloak auf Kubernetes](#5-keycloak-auf-kubernetes)
6. [Integration in Anwendungen](#6-integration-in-anwendungen)
7. [Workflow-Ablauf](#7-workflow-ablauf)
8. [Glossar](#8-glossar)

---

## 1. Einführung: Was ist Authentifizierung?

### Das Problem: Jede Anwendung verwaltet Benutzer selbst

```
┌─────────────────────────────────────────────────────────────────────┐
│                    OHNE ZENTRALE IDENTITÄT                           │
│                                                                      │
│   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐               │
│   │    App 1    │   │    App 2    │   │    App 3    │               │
│   │             │   │             │   │             │               │
│   │ ┌─────────┐ │   │ ┌─────────┐ │   │ ┌─────────┐ │               │
│   │ │  Login  │ │   │ │  Login  │ │   │ │  Login  │ │               │
│   │ │ System  │ │   │ │ System  │ │   │ │ System  │ │               │
│   │ └─────────┘ │   │ └─────────┘ │   │ └─────────┘ │               │
│   │             │   │             │   │             │               │
│   │ ┌─────────┐ │   │ ┌─────────┐ │   │ ┌─────────┐ │               │
│   │ │ Benutzer│ │   │ │ Benutzer│ │   │ │ Benutzer│ │               │
│   │ │  DB     │ │   │ │  DB     │ │   │ │  DB     │ │               │
│   │ └─────────┘ │   │ └─────────┘ │   │ └─────────┘ │               │
│   └─────────────┘   └─────────────┘   └─────────────┘               │
│                                                                      │
│   Probleme:                                                          │
│   ❌ Nutzer braucht 3 verschiedene Passwörter                       │
│   ❌ 3x Login-Code implementieren & warten                          │
│   ❌ Passwort ändern? In 3 Systemen!                                │
│   ❌ Mitarbeiter kündigt? 3x Account sperren!                       │
│   ❌ 2FA einführen? 3x implementieren!                              │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Die Lösung: Zentrale Identitätsverwaltung

```
┌─────────────────────────────────────────────────────────────────────┐
│                    MIT KEYCLOAK                                      │
│                                                                      │
│                    ┌─────────────────────────────┐                  │
│                    │         KEYCLOAK            │                  │
│                    │                             │                  │
│                    │  ┌─────────────────────┐   │                  │
│                    │  │    Benutzer-DB      │   │                  │
│                    │  │                     │   │                  │
│                    │  │  👤 Max             │   │                  │
│                    │  │  👤 Anna            │   │                  │
│                    │  │  👤 Tom             │   │                  │
│                    │  └─────────────────────┘   │                  │
│                    │                             │                  │
│                    │  ┌─────────────────────┐   │                  │
│                    │  │    Ein Login für    │   │                  │
│                    │  │    alle Apps!       │   │                  │
│                    │  └─────────────────────┘   │                  │
│                    │                             │                  │
│                    └──────────┬──────────────────┘                  │
│                               │                                      │
│              ┌────────────────┼────────────────┐                    │
│              │                │                │                    │
│              ▼                ▼                ▼                    │
│   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐              │
│   │    App 1    │   │    App 2    │   │    App 3    │              │
│   │             │   │             │   │             │              │
│   │ "Keycloak,  │   │ "Keycloak,  │   │ "Keycloak,  │              │
│   │  wer ist    │   │  wer ist    │   │  wer ist    │              │
│   │  dieser     │   │  dieser     │   │  dieser     │              │
│   │  Benutzer?" │   │  Benutzer?" │   │  Benutzer?" │              │
│   └─────────────┘   └─────────────┘   └─────────────┘              │
│                                                                      │
│   Vorteile:                                                          │
│   ✅ Single Sign-On (SSO) - einmal einloggen, überall nutzen        │
│   ✅ Eine Benutzerverwaltung für alle Anwendungen                   │
│   ✅ Passwort-Policies zentral definieren                           │
│   ✅ 2FA zentral aktivieren                                         │
│   ✅ Account sperren = überall gesperrt                             │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. Keycloak erklärt

### Was ist Keycloak?

```
┌─────────────────────────────────────────────────────────────────────┐
│                         KEYCLOAK                                     │
│                                                                      │
│   "Open Source Identity and Access Management"                      │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Entwickelt von: Red Hat (jetzt Teil von CNCF)               │ │
│   │   Lizenz: Apache 2.0 (kostenlos)                              │ │
│   │   Bekannte Nutzer: Deutsche Bahn, Bosch, SAP, Zalando         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Was Keycloak macht:                                               │
│                                                                      │
│   ┌─────────────────┐                                               │
│   │ Authentifizierung│  "Wer bist du?"                              │
│   │ (AuthN)          │  → Benutzername + Passwort prüfen           │
│   └─────────────────┘                                               │
│                                                                      │
│   ┌─────────────────┐                                               │
│   │ Autorisierung   │  "Was darfst du?"                             │
│   │ (AuthZ)         │  → Rollen und Berechtigungen prüfen          │
│   └─────────────────┘                                               │
│                                                                      │
│   ┌─────────────────┐                                               │
│   │ SSO             │  "Einmal einloggen, überall nutzen"          │
│   │ (Single Sign-On)│                                               │
│   └─────────────────┘                                               │
│                                                                      │
│   ┌─────────────────┐                                               │
│   │ Social Login    │  "Mit Google/GitHub/Microsoft anmelden"      │
│   │                 │                                               │
│   └─────────────────┘                                               │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Unterstützte Protokolle

```
┌─────────────────────────────────────────────────────────────────────┐
│                    PROTOKOLLE                                        │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     OIDC / OAuth 2.0                          │ │
│   │                                                                │ │
│   │   Der moderne Standard für Web und Mobile                     │ │
│   │                                                                │ │
│   │   - JSON-basiert (leichtgewichtig)                            │ │
│   │   - Access Tokens + Refresh Tokens                            │ │
│   │   - Für SPAs, Mobile Apps, APIs                               │ │
│   │                                                                │ │
│   │   ➜ EMPFOHLEN für neue Anwendungen                            │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                        SAML 2.0                                │ │
│   │                                                                │ │
│   │   Der Enterprise-Standard                                     │ │
│   │                                                                │ │
│   │   - XML-basiert (komplexer)                                   │ │
│   │   - Für Enterprise-Integrationen                              │ │
│   │   - SSO mit Microsoft AD, Salesforce, etc.                    │ │
│   │                                                                │ │
│   │   ➜ Für Legacy-Systeme                                        │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                        LDAP                                    │ │
│   │                                                                │ │
│   │   Verzeichnisdienst-Protokoll                                 │ │
│   │                                                                │ │
│   │   - Keycloak kann LDAP als Benutzer-Backend nutzen            │ │
│   │   - Anbindung an Active Directory möglich                     │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 3. Kernkonzepte

### Realms

```
┌─────────────────────────────────────────────────────────────────────┐
│                    REALMS                                            │
│                                                                      │
│   Ein Realm = Eine isolierte Umgebung mit eigenen:                  │
│   - Benutzern                                                        │
│   - Anwendungen (Clients)                                           │
│   - Rollen                                                          │
│   - Einstellungen                                                    │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                       KEYCLOAK                                 │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │              Realm: "master"                             │ │ │
│   │   │                                                          │ │ │
│   │   │   - Admin-Benutzer für Keycloak selbst                  │ │ │
│   │   │   - Nicht für Anwendungen nutzen!                       │ │ │
│   │   │                                                          │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │              Realm: "riai"                               │ │ │
│   │   │                                                          │ │ │
│   │   │   👤 Benutzer: max, anna, tom                           │ │ │
│   │   │   📱 Clients: webapp, mobile-app, api                   │ │ │
│   │   │   🎭 Rollen: admin, user, viewer                        │ │ │
│   │   │                                                          │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   │   ┌─────────────────────────────────────────────────────────┐ │ │
│   │   │              Realm: "external"                           │ │ │
│   │   │                                                          │ │ │
│   │   │   👤 Externe Partner / Kunden                           │ │ │
│   │   │   📱 Kunden-Portal                                      │ │ │
│   │   │                                                          │ │ │
│   │   └─────────────────────────────────────────────────────────┘ │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Realm-Isolation:                                                   │
│   - Benutzer in "riai" können sich NICHT bei "external" anmelden   │
│   - Komplett getrennte Welten                                       │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Clients (Anwendungen)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    CLIENTS                                           │
│                                                                      │
│   Client = Eine Anwendung die Keycloak zur Authentifizierung nutzt │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                       Realm: "riai"                            │ │
│   │                                                                │ │
│   │   ┌─────────────────┐  ┌─────────────────┐  ┌─────────────┐   │ │
│   │   │ Client:         │  │ Client:         │  │ Client:     │   │ │
│   │   │ "webapp"        │  │ "mobile-app"    │  │ "api"       │   │ │
│   │   │                 │  │                 │  │             │   │ │
│   │   │ Type: Public    │  │ Type: Public    │  │ Type:       │   │ │
│   │   │ (SPA im        │  │ (Native App)    │  │ Confidential│   │ │
│   │   │ Browser)       │  │                 │  │ (Backend)   │   │ │
│   │   │                 │  │                 │  │             │   │ │
│   │   │ Redirect:       │  │ Redirect:       │  │ Client      │   │ │
│   │   │ https://app/    │  │ myapp://        │  │ Secret:     │   │ │
│   │   │ callback        │  │ callback        │  │ xxx-yyy     │   │ │
│   │   │                 │  │                 │  │             │   │ │
│   │   └─────────────────┘  └─────────────────┘  └─────────────┘   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Client-Typen:                                                      │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐   │
│   │ PUBLIC                    │ CONFIDENTIAL                     │   │
│   ├───────────────────────────┼──────────────────────────────────┤   │
│   │ - Kein Secret nötig       │ - Hat ein Secret                 │   │
│   │ - Für Browser/Mobile      │ - Für Backend-Services           │   │
│   │ - Kann Secret nicht       │ - Secret sicher verwahrt        │   │
│   │   sicher speichern        │                                  │   │
│   └───────────────────────────┴──────────────────────────────────┘   │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Rollen und Gruppen

```
┌─────────────────────────────────────────────────────────────────────┐
│                    ROLLEN UND GRUPPEN                                │
│                                                                      │
│   ROLLEN = Was darf jemand tun?                                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Realm-Rollen (gelten überall):                              │ │
│   │   ├── admin        → Voller Zugriff                           │ │
│   │   ├── user         → Normaler Zugriff                         │ │
│   │   └── viewer       → Nur lesen                                │ │
│   │                                                                │ │
│   │   Client-Rollen (nur für eine App):                           │ │
│   │   ├── webapp:order-manager    → Bestellungen verwalten        │ │
│   │   ├── webapp:report-viewer    → Reports ansehen               │ │
│   │   └── api:service-account     → Maschine-zu-Maschine         │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   GRUPPEN = Organisationsstruktur                                   │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   📁 Organisation                                              │ │
│   │   ├── 📁 Development                                          │ │
│   │   │   ├── 👤 Max (→ erbt: developer-role)                     │ │
│   │   │   └── 👤 Anna                                             │ │
│   │   │                                                            │ │
│   │   ├── 📁 Operations                                           │ │
│   │   │   └── 👤 Tom (→ erbt: ops-role)                           │ │
│   │   │                                                            │ │
│   │   └── 📁 Management                                           │ │
│   │       └── 👤 Lisa (→ erbt: admin-role)                        │ │
│   │                                                                │ │
│   │   Gruppen-Rollen werden automatisch vererbt!                  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Authentifizierungsflows

### Authorization Code Flow (Standard für Web)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    AUTHORIZATION CODE FLOW                           │
│                                                                      │
│   Der sicherste Flow für Web-Anwendungen                            │
│                                                                      │
│   ┌────────┐        ┌────────┐        ┌────────┐                   │
│   │ Nutzer │        │  App   │        │Keycloak│                   │
│   └───┬────┘        └───┬────┘        └───┬────┘                   │
│       │                 │                 │                         │
│       │ 1. "Login"      │                 │                         │
│       │────────────────►│                 │                         │
│       │                 │                 │                         │
│       │                 │ 2. Redirect zu  │                         │
│       │◄────────────────│    Keycloak     │                         │
│       │                 │                 │                         │
│       │ 3. Login-Seite anzeigen           │                         │
│       │◄──────────────────────────────────│                         │
│       │                                   │                         │
│       │ 4. Eingabe: Benutzer + Passwort   │                         │
│       │──────────────────────────────────►│                         │
│       │                                   │                         │
│       │ 5. Redirect mit CODE              │                         │
│       │◄──────────────────────────────────│                         │
│       │                 │                 │                         │
│       │ 6. Code an App übergeben          │                         │
│       │────────────────►│                 │                         │
│       │                 │                 │                         │
│       │                 │ 7. Code gegen   │                         │
│       │                 │    Tokens       │                         │
│       │                 │    tauschen     │                         │
│       │                 │────────────────►│                         │
│       │                 │                 │                         │
│       │                 │ 8. Access Token │                         │
│       │                 │    + Refresh    │                         │
│       │                 │    Token        │                         │
│       │                 │◄────────────────│                         │
│       │                 │                 │                         │
│       │ 9. Eingeloggt!  │                 │                         │
│       │◄────────────────│                 │                         │
│       │                 │                 │                         │
│                                                                      │
│   Wichtig:                                                           │
│   - Das Passwort wird NIE an die App gesendet                       │
│   - Nur Keycloak sieht das Passwort                                 │
│   - Token-Austausch passiert Backend-zu-Backend                     │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Access Tokens und ID Tokens

```
┌─────────────────────────────────────────────────────────────────────┐
│                    TOKENS                                            │
│                                                                      │
│   Nach dem Login erhält die App mehrere Tokens:                     │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     ACCESS TOKEN                               │ │
│   │                                                                │ │
│   │   "Was darf dieser Benutzer?"                                 │ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "exp": 1711900800,        // Gültig bis                   │ │
│   │     "sub": "user-123",        // Benutzer-ID                  │ │
│   │     "realm_access": {                                         │ │
│   │       "roles": ["admin", "user"]                             │ │
│   │     },                                                        │ │
│   │     "resource_access": {                                      │ │
│   │       "webapp": {                                             │ │
│   │         "roles": ["order-manager"]                           │ │
│   │       }                                                       │ │
│   │     }                                                         │ │
│   │   }                                                           │ │
│   │                                                                │ │
│   │   → Wird bei API-Anfragen mitgesendet                         │ │
│   │   → Kurzlebig (z.B. 5 Minuten)                               │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     ID TOKEN                                   │ │
│   │                                                                │ │
│   │   "Wer ist dieser Benutzer?"                                  │ │
│   │                                                                │ │
│   │   {                                                            │ │
│   │     "sub": "user-123",                                        │ │
│   │     "name": "Max Mustermann",                                 │ │
│   │     "email": "max@example.com",                               │ │
│   │     "preferred_username": "max"                               │ │
│   │   }                                                           │ │
│   │                                                                │ │
│   │   → Für Anzeige in der UI                                     │ │
│   │   → NICHT für API-Autorisierung verwenden!                   │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                     REFRESH TOKEN                              │ │
│   │                                                                │ │
│   │   "Neuen Access Token holen, ohne neu einzuloggen"            │ │
│   │                                                                │ │
│   │   → Langlebig (z.B. 30 Tage)                                  │ │
│   │   → Wird nur zum Token-Refresh verwendet                      │ │
│   │   → Sollte sicher gespeichert werden (HttpOnly Cookie)       │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Single Sign-On (SSO)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    SINGLE SIGN-ON                                    │
│                                                                      │
│   Einmal einloggen, überall angemeldet sein                         │
│                                                                      │
│       Nutzer                App A              App B           Keycloak
│         │                     │                  │                │
│         │ 1. Öffne App A      │                  │                │
│         │────────────────────►│                  │                │
│         │                     │                  │                │
│         │ 2. → Redirect zu Keycloak              │                │
│         │◄────────────────────│                  │                │
│         │                     │                  │                │
│         │ 3. Login-Seite     │                  │                │
│         │───────────────────────────────────────────────────────►│
│         │                     │                  │                │
│         │ 4. Login (Passwort)│                  │                │
│         │───────────────────────────────────────────────────────►│
│         │                     │                  │                │
│         │ 5. SSO Cookie setzen                                   │
│         │◄───────────────────────────────────────────────────────│
│         │                     │                  │                │
│         │ 6. ✓ App A eingeloggt                  │                │
│         │────────────────────►│                  │                │
│         │                     │                  │                │
│    ─────┼─────────────────────┼──────────────────┼────────────────┼─────
│         │                     │                  │                │
│         │ 7. Öffne App B      │                  │                │
│         │────────────────────────────────────────►│                │
│         │                     │                  │                │
│         │ 8. → Redirect zu Keycloak              │                │
│         │◄───────────────────────────────────────│                │
│         │                     │                  │                │
│         │ 9. SSO Cookie vorhanden!               │                │
│         │───────────────────────────────────────────────────────►│
│         │                     │                  │                │
│         │ 10. KEIN LOGIN NÖTIG!                  │                │
│         │◄───────────────────────────────────────────────────────│
│         │                     │                  │                │
│         │ 11. ✓ App B direkt eingeloggt          │                │
│         │────────────────────────────────────────►│                │
│         │                     │                  │                │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 5. Keycloak auf Kubernetes

### Deployment-Architektur

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KEYCLOAK AUF KUBERNETES                           │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                    NAMESPACE: keycloak                         │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │              DEPLOYMENT: keycloak                       │  │ │
│   │   │                                                         │  │ │
│   │   │   ┌──────────┐  ┌──────────┐  ┌──────────┐            │  │ │
│   │   │   │keycloak-0│  │keycloak-1│  │keycloak-2│            │  │ │
│   │   │   │          │  │          │  │          │            │  │ │
│   │   │   │ Port:    │  │ Port:    │  │ Port:    │            │  │ │
│   │   │   │ 8080     │  │ 8080     │  │ 8080     │            │  │ │
│   │   │   │ (HTTP)   │  │ (HTTP)   │  │ (HTTP)   │            │  │ │
│   │   │   │          │  │          │  │          │            │  │ │
│   │   │   │ 7800     │  │ 7800     │  │ 7800     │            │  │ │
│   │   │   │ (Cluster)│  │ (Cluster)│  │ (Cluster)│            │  │ │
│   │   │   └────┬─────┘  └────┬─────┘  └────┬─────┘            │  │ │
│   │   │        │             │             │                   │  │ │
│   │   │        └─────────────┼─────────────┘                   │  │ │
│   │   │                      │                                 │  │ │
│   │   │              Infinispan Cache (eingebaut)              │  │ │
│   │   │              Session-Replikation                       │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    SERVICES                             │  │ │
│   │   │                                                         │  │ │
│   │   │   keycloak:8080         → HTTP (ClusterIP)             │  │ │
│   │   │   keycloak-headless     → Cluster-Discovery            │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   │   ┌────────────────────────────────────────────────────────┐  │ │
│   │   │                    INGRESS                              │  │ │
│   │   │                                                         │  │ │
│   │   │   https://keycloak.example.com → keycloak:8080         │  │ │
│   │   │   (TLS Termination am Ingress)                         │  │ │
│   │   │                                                         │  │ │
│   │   └────────────────────────────────────────────────────────┘  │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
│   Abhängigkeiten:                                                   │
│   └── PostgreSQL (Aurora) für Benutzerdaten & Konfiguration        │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

### Hochverfügbarkeit

```
┌─────────────────────────────────────────────────────────────────────┐
│                    KEYCLOAK HA                                       │
│                                                                      │
│   Problem: Session-Daten sind im Speicher                           │
│   Lösung: Infinispan synchronisiert Sessions zwischen Pods          │
│                                                                      │
│   ┌───────────────────────────────────────────────────────────────┐ │
│   │                                                                │ │
│   │   Nutzer loggt sich bei Pod 1 ein:                            │ │
│   │                                                                │ │
│   │   ┌──────────────┐                    ┌──────────────┐        │ │
│   │   │  keycloak-0  │       Sync         │  keycloak-1  │        │ │
│   │   │              │◄──────────────────►│              │        │ │
│   │   │  Session:    │   (Infinispan)     │  Session:    │        │ │
│   │   │  user-123    │                    │  user-123    │        │ │
│   │   │              │                    │  (Kopie)     │        │ │
│   │   └──────────────┘                    └──────────────┘        │ │
│   │                                                                │ │
│   │   Pod 1 fällt aus:                                            │ │
│   │                                                                │ │
│   │   ┌──────────────┐                    ┌──────────────┐        │ │
│   │   │  keycloak-0  │                    │  keycloak-1  │        │ │
│   │   │              │                    │              │        │ │
│   │   │     ❌       │                    │  Session:    │        │ │
│   │   │   OFFLINE    │                    │  user-123    │        │ │
│   │   │              │                    │  ✓ AKTIV     │        │ │
│   │   └──────────────┘                    └──────────────┘        │ │
│   │                                                                │ │
│   │   → Nutzer bleibt eingeloggt!                                 │ │
│   │                                                                │ │
│   └───────────────────────────────────────────────────────────────┘ │
│                                                                      │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 6. Integration in Anwendungen

### Backend-Integration (Python)

```python
# Flask mit Keycloak
from flask import Flask, request, jsonify
from functools import wraps
import jwt
import requests

app = Flask(__name__)

KEYCLOAK_URL = "https://keycloak.example.com"
REALM = "riai"

# Keycloak's öffentliche Schlüssel holen
def get_keycloak_public_key():
    url = f"{KEYCLOAK_URL}/realms/{REALM}"
    response = requests.get(url)
    return response.json()["public_key"]

# Decorator für geschützte Routen
def require_auth(roles=None):
    def decorator(f):
        @wraps(f)
        def decorated(*args, **kwargs):
            # Token aus Header holen
            auth_header = request.headers.get("Authorization")
            if not auth_header or not auth_header.startswith("Bearer "):
                return jsonify({"error": "Missing token"}), 401
            
            token = auth_header.split(" ")[1]
            
            try:
                # Token verifizieren
                payload = jwt.decode(
                    token,
                    get_keycloak_public_key(),
                    algorithms=["RS256"]
                )
                
                # Rollen prüfen
                if roles:
                    user_roles = payload.get("realm_access", {}).get("roles", [])
                    if not any(role in user_roles for role in roles):
                        return jsonify({"error": "Insufficient permissions"}), 403
                
                request.user = payload
                return f(*args, **kwargs)
                
            except jwt.ExpiredSignatureError:
                return jsonify({"error": "Token expired"}), 401
        return decorated
    return decorator

@app.route("/api/admin")
@require_auth(roles=["admin"])
def admin_endpoint():
    return jsonify({"message": f"Hello Admin {request.user['name']}"})

@app.route("/api/user")
@require_auth()
def user_endpoint():
    return jsonify({"message": f"Hello {request.user['name']}"})
```

### Frontend-Integration (React)

```javascript
// Mit keycloak-js Adapter
import Keycloak from 'keycloak-js';

const keycloak = new Keycloak({
  url: 'https://keycloak.example.com',
  realm: 'riai',
  clientId: 'webapp'
});

// Initialisierung
keycloak.init({ onLoad: 'login-required' }).then(authenticated => {
  if (authenticated) {
    console.log('Eingeloggt als:', keycloak.tokenParsed.name);
    
    // Access Token für API-Calls
    fetch('/api/data', {
      headers: {
        'Authorization': `Bearer ${keycloak.token}`
      }
    });
  }
});

// Token automatisch refreshen
keycloak.onTokenExpired = () => {
  keycloak.updateToken(30);
};

// Logout
function logout() {
  keycloak.logout();
}
```

---

## 7. Workflow-Ablauf

### Keycloak Deployment Pipeline

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    KEYCLOAK DEPLOYMENT WORKFLOW                          │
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
│   │      ├── Aurora Endpoint + Credentials                            │ │
│   │      └── ALB Ingress Configuration                                │ │
│   │                                                                    │ │
│   │   3. Keycloak Namespace erstellen                                 │ │
│   │      └── kubernetes_namespace                                     │ │
│   │                                                                    │ │
│   │   4. Secrets erstellen                                             │ │
│   │      ├── DB-Credentials                                           │ │
│   │      └── Admin-Passwort                                           │ │
│   │                                                                    │ │
│   │   5. Keycloak deployen:                                            │ │
│   │      └── Helm Chart: codecentric/keycloak                         │ │
│   │                                                                    │ │
│   │   6. Ingress konfigurieren                                        │ │
│   │      └── ALB mit TLS                                              │ │
│   │                                                                    │ │
│   │   7. SSM Parameter schreiben:                                     │ │
│   │      ├── /env/riai/keycloak/url                                   │ │
│   │      ├── /env/riai/keycloak/realm                                 │ │
│   │      └── /env/riai/keycloak/admin-secret (SecureString)           │ │
│   │                                                                    │ │
│   └───────────────────────────────────────────────────────────────────┘ │
│                                                                          │
│   Geschätzte Laufzeit: ~8-10 Minuten                                    │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 8. Glossar

| Begriff | Erklärung |
|---------|-----------|
| **Access Token** | Token für API-Zugriff, enthält Berechtigungen |
| **AuthN** | Authentifizierung – "Wer bist du?" |
| **AuthZ** | Autorisierung – "Was darfst du?" |
| **Client** | Eine Anwendung die Keycloak nutzt |
| **ID Token** | Token mit Benutzerinformationen |
| **LDAP** | Protokoll für Verzeichnisdienste |
| **OAuth 2.0** | Autorisierungsstandard für APIs |
| **OIDC** | OpenID Connect – Authentifizierung über OAuth 2.0 |
| **Realm** | Isolierter Bereich mit eigenen Benutzern/Clients |
| **Refresh Token** | Token zum Erneuern des Access Tokens |
| **SAML** | Enterprise-SSO-Standard (XML-basiert) |
| **SSO** | Single Sign-On – einmal einloggen, überall nutzen |

---

## Weiterführende Dokumentation

- [Keycloak Documentation](https://www.keycloak.org/documentation)
- [Keycloak Admin Guide](https://www.keycloak.org/docs/latest/server_admin/)
- [OAuth 2.0 Specification](https://oauth.net/2/)

---

*Erstellt: März 2026*  
*Modul: `aws/keycloak/`*  
*Workflow: `ot_keycloak_aws_deployment.yml`*
