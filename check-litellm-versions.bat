@echo off
setlocal enabledelayedexpansion

echo Scanning all namespaces for litellm installations...
echo.

REM Get all namespaces
for /f "tokens=*" %%n in ('kubectl get namespaces -o jsonpath^="{.items[*].metadata.name}"') do (
    for %%a in (%%n) do (
        set "ns=%%a"
        
        REM Get all deployments in this namespace
        for /f "tokens=*" %%d in ('kubectl get deployments -n !ns! -o jsonpath^="{.items[*].metadata.name}" 2^>nul') do (
            for %%b in (%%d) do (
                set "deploy=%%b"
                
                REM Try pip show first
                kubectl exec -n !ns! deployment/!deploy! -- pip show litellm 2>nul | findstr /C:"Version:" >nul
                if !errorlevel! equ 0 (
                    echo [FOUND] !ns!/!deploy!
                    kubectl exec -n !ns! deployment/!deploy! -- pip show litellm 2>nul | findstr /C:"Version:"
                    echo.
                ) else (
                    REM Try python import
                    kubectl exec -n !ns! deployment/!deploy! -- python -c "import litellm; print('Version: ' + litellm.__version__)" 2>nul | findstr /C:"Version:" >nul
                    if !errorlevel! equ 0 (
                        echo [FOUND] !ns!/!deploy!
                        kubectl exec -n !ns! deployment/!deploy! -- python -c "import litellm; print('Version: ' + litellm.__version__)" 2>nul
                        echo.
                    )
                )
            )
        )
    )
)

echo.
echo Scan complete.
pause
