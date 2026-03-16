@echo off
setlocal EnableDelayedExpansion

:: ============================================================
:: Configuration - adjust to match variables.tf
:: ============================================================
:: Must match strimzi_operator_version in variables.tf
set STRIMZI_VERSION=0.51.0
:: Must match kafka_namespace in variables.tf
set KAFKA_NAMESPACE=kafka
:: Must match kafka_cluster_name in variables.tf
set KAFKA_CLUSTER_NAME=kafka-cluster

set TMPDIR=%TEMP%\strimzi-crds-%STRIMZI_VERSION%
set ARCHIVE_URL=https://github.com/strimzi/strimzi-kafka-operator/releases/download/%STRIMZI_VERSION%/strimzi-%STRIMZI_VERSION%.tar.gz
set ARCHIVE=%TMPDIR%\strimzi-%STRIMZI_VERSION%.tar.gz
set CRD_DIR=%TMPDIR%\strimzi-%STRIMZI_VERSION%\install\cluster-operator

echo ============================================================
echo  Strimzi CRD upgrade for version %STRIMZI_VERSION%
echo  Namespace: %KAFKA_NAMESPACE% / Cluster: %KAFKA_CLUSTER_NAME%
echo ============================================================
echo.

:: Prerequisites
kubectl version --client >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo ERROR: kubectl not found. Ensure kubectl is available in PATH.
    exit /b 1
)

curl --version >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo ERROR: curl not found.
    exit /b 1
)
tar --version >nul 2>&1
if %ERRORLEVEL% neq 0 (
    echo ERROR: tar not found.
    exit /b 1
)

echo [Before] Currently served KafkaTopic API versions:
kubectl get crd kafkatopics.kafka.strimzi.io -o jsonpath="{.spec.versions[*].name}" 2>nul
echo.
echo.

echo [1/6] Creating temporary directory...
if not exist "%TMPDIR%" mkdir "%TMPDIR%"

echo [2/6] Downloading Strimzi %STRIMZI_VERSION% release archive...
curl -L --progress-bar -o "%ARCHIVE%" "%ARCHIVE_URL%"
if %ERRORLEVEL% neq 0 (
    echo ERROR: Download failed.
    exit /b 1
)

echo [3/6] Extracting archive...
tar -xzf "%ARCHIVE%" -C "%TMPDIR%"
if %ERRORLEVEL% neq 0 (
    echo ERROR: Extraction failed.
    exit /b 1
)

echo [4/6] Applying CRDs to the cluster...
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
        echo ERROR: kubectl apply failed for %%F.
        exit /b 1
    )
)

echo.
echo [Cleanup] Removing temporary directory...
rmdir /s /q "%TMPDIR%"

echo.
echo ============================================================
echo [After] Currently served KafkaTopic API versions:
kubectl get crd kafkatopics.kafka.strimzi.io -o jsonpath="{.spec.versions[*].name}"
echo.
echo.
echo Expected: v1 v1beta2 v1beta1 v1alpha1
echo.

echo [5/6] Restarting broker pods (fixes certificate mismatch after operator restart)...
kubectl delete pods -n %KAFKA_NAMESPACE% -l strimzi.io/cluster=%KAFKA_CLUSTER_NAME%,strimzi.io/kind=KafkaNodePool --ignore-not-found=true 2>nul
if %ERRORLEVEL% neq 0 (
    echo WARNING: No broker pods found - skipping restart.
    echo          Run: kubectl get pods -n %KAFKA_NAMESPACE%
) else (
    echo         Waiting for broker pods to be ready (max. 180 seconds)...
    kubectl wait pods -n %KAFKA_NAMESPACE% -l strimzi.io/cluster=%KAFKA_CLUSTER_NAME%,strimzi.io/kind=KafkaNodePool --for=condition=Ready --timeout=180s
    if %ERRORLEVEL% neq 0 (
        echo WARNING: Timeout waiting for broker pods.
    ) else (
        echo         Broker pods ready.
    )
)
echo.

echo [6/6] Restarting Entity Operator to activate updated CRDs...
kubectl rollout restart deployment/%KAFKA_CLUSTER_NAME%-entity-operator -n %KAFKA_NAMESPACE%
if %ERRORLEVEL% neq 0 (
    echo WARNING: Rollout restart failed - deployment may not exist yet.
    echo          Check again after the next tofu apply.
    goto :check
)

echo.
echo         Waiting for Entity Operator to be ready (max. 120 seconds)...
kubectl rollout status deployment/%KAFKA_CLUSTER_NAME%-entity-operator -n %KAFKA_NAMESPACE% --timeout=120s
if %ERRORLEVEL% neq 0 (
    echo WARNING: Timeout waiting for Entity Operator.
    echo          Details: kubectl describe pod -n %KAFKA_NAMESPACE% -l strimzi.io/name=%KAFKA_CLUSTER_NAME%-entity-operator
)

:check
echo.
echo [Result] Topic Operator pod status:
kubectl get pods -n %KAFKA_NAMESPACE% -l strimzi.io/name=%KAFKA_CLUSTER_NAME%-entity-operator
echo.
echo [Result] Topic Operator logs (last 10 lines):
kubectl logs -n %KAFKA_NAMESPACE% -l strimzi.io/name=%KAFKA_CLUSTER_NAME%-entity-operator -c topic-operator --tail=10 2>nul
echo ============================================================

endlocal
