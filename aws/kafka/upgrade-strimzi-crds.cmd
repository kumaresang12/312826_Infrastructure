@echo off
setlocal EnableDelayedExpansion

:: Strimzi-Version – muss mit strimzi_operator_version in variables.tf uebereinstimmen
set STRIMZI_VERSION=0.51.0
set TMPDIR=%TEMP%\strimzi-crds-%STRIMZI_VERSION%
set ARCHIVE_URL=https://github.com/strimzi/strimzi-kafka-operator/releases/download/%STRIMZI_VERSION%/strimzi-%STRIMZI_VERSION%.tar.gz
set ARCHIVE=%TMPDIR%\strimzi-%STRIMZI_VERSION%.tar.gz
set CRD_DIR=%TMPDIR%\strimzi-%STRIMZI_VERSION%\install\cluster-operator

echo ============================================================
echo  Strimzi CRD-Upgrade fuer Version %STRIMZI_VERSION%
echo ============================================================
echo.

:: Voraussetzung: kubectl erreichbar
kubectl version --client >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo FEHLER: kubectl nicht gefunden. Bitte sicherstellen, dass kubectl im PATH liegt.
    exit /b 1
)

:: Voraussetzung: curl und tar verfuegbar (Windows 10 1803+)
curl --version >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo FEHLER: curl nicht gefunden.
    exit /b 1
)
tar --version >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo FEHLER: tar nicht gefunden.
    exit /b 1
)

echo [Vorher] Aktuell servedte KafkaTopic-API-Versionen:
kubectl get crd kafkatopics.kafka.strimzi.io -o jsonpath="{.spec.versions[*].name}" 2>nul
echo.
echo.

echo [1/6] Erstelle temporaeres Verzeichnis...
if not exist "%TMPDIR%" mkdir "%TMPDIR%"

echo [2/6] Lade Strimzi %STRIMZI_VERSION% Release-Archiv herunter...
curl -L --progress-bar -o "%ARCHIVE%" "%ARCHIVE_URL%"
if %ERRORLEVEL% neq 0 (
    echo FEHLER: Download fehlgeschlagen.
    exit /b 1
)

echo [3/6] Entpacke Archiv...
tar -xzf "%ARCHIVE%" -C "%TMPDIR%"
if %ERRORLEVEL% neq 0 (
    echo FEHLER: Entpacken fehlgeschlagen.
    exit /b 1
)

echo [4/6] Wende CRDs auf den Cluster an...
for %%F in (
    040-Crd-kafka.yaml
    041-Crd-kafkaconnect.yaml
    042-Crd-strimzipodset.yaml
    043-Crd-kafkatopic.yaml
    044-Crd-kafkauser.yaml
    045-Crd-kafkanodepool.yaml
    046-Crd-kafkabridge.yaml
    047-Crd-kafkaconnector.yaml
    048-Crd-kafkamirrormaker2.yaml
    049-Crd-kafkarebalance.yaml
) do (
    echo   kubectl apply: %%F
    kubectl apply -f "%CRD_DIR%\%%F"
    if %ERRORLEVEL% neq 0 (
        echo FEHLER: kubectl apply fuer %%F fehlgeschlagen.
        exit /b 1
    )
)

echo.
echo [Aufraeumen] Entferne temporaeres Verzeichnis...
rmdir /s /q "%TMPDIR%"

echo.
echo ============================================================
echo [Nachher] KafkaTopic-API-Versionen:
kubectl get crd kafkatopics.kafka.strimzi.io -o jsonpath="{.spec.versions[*].name}"
echo.
echo.
echo Erwartetes Ergebnis: v1 v1beta2 v1beta1 v1alpha1
echo.

echo [5/6] Broker-Pod neu starten (behebt Zertifikat-Mismatch nach Operator-Neustart)...
kubectl delete pod kafka-cluster-kafka-brokers-0 -n kafka 2>nul
if %ERRORLEVEL% neq 0 (
    echo WARNUNG: Broker-Pod nicht gefunden - moeglicherweise anderen Namen pruefen.
    echo          kubectl get pods -n kafka
) else (
    echo         Warte bis Broker-Pod wieder Running ist (max. 120 Sekunden)...
    kubectl wait pod/kafka-cluster-kafka-brokers-0 -n kafka --for=condition=Ready --timeout=120s
    if %ERRORLEVEL% neq 0 (
        echo WARNUNG: Timeout beim Warten auf Broker-Pod.
    ) else (
        echo         Broker-Pod bereit.
    )
)
echo.

echo [6/6] Entity Operator neu starten um neue CRDs zu aktivieren...
kubectl rollout restart deployment/kafka-cluster-entity-operator -n kafka
if %ERRORLEVEL% neq 0 (
    echo WARNUNG: Rollout-Restart fehlgeschlagen - moeglicherweise noch nicht deployed.
    echo          Bitte nach dem naechsten tofu apply pruefen.
    goto :check
)

echo.
echo [6/6] Warte auf Bereitschaft des Entity Operators (max. 120 Sekunden)...
kubectl rollout status deployment/kafka-cluster-entity-operator -n kafka --timeout=120s
if %ERRORLEVEL% neq 0 (
    echo WARNUNG: Timeout beim Warten auf Entity Operator.
    echo          Details: kubectl describe pod -n kafka -l strimzi.io/name=kafka-cluster-entity-operator
)

:check
echo.
echo [Ergebnis] Topic Operator Pod-Status:
kubectl get pods -n kafka -l strimzi.io/name=kafka-cluster-entity-operator
echo.
echo [Ergebnis] Topic Operator Logs (letzte 10 Zeilen):
kubectl logs -n kafka -l strimzi.io/name=kafka-cluster-entity-operator -c topic-operator --tail=10 2>nul
echo ============================================================

endlocal
