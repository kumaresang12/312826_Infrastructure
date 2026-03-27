# ============================================================================
# LiteLLM Supply Chain Attack - Local Computer Check
# ============================================================================
# Checks for indicators of compromise from litellm 1.82.8 attack (March 2026)
# This script only READS data, does not modify anything
# ============================================================================

Write-Host "`n==================================================================" -ForegroundColor Cyan
Write-Host "LiteLLM Supply Chain Attack - Local Computer Check" -ForegroundColor Cyan
Write-Host "==================================================================`n" -ForegroundColor Cyan

$compromised = $false

# ----------------------------------------------------------------------------
# 1. Check Python environments for litellm 1.82.8
# ----------------------------------------------------------------------------
Write-Host "[1/5] Checking Python environments for litellm 1.82.8..." -ForegroundColor Yellow

$pythonCommands = @("python", "python3", "py")
foreach ($pyCmd in $pythonCommands) {
    try {
        $version = & $pyCmd -c "import litellm; print(litellm.__version__)" 2>$null
        if ($version) {
            Write-Host "  Found litellm $version via $pyCmd" -ForegroundColor $(if ($version -eq "1.82.8") { "Red" } else { "Green" })
            if ($version -eq "1.82.8") {
                Write-Host "    WARNING: COMPROMISED VERSION 1.82.8 DETECTED!" -ForegroundColor Red
                $compromised = $true
            }
        }
    } catch {
        # Python not found or litellm not installed - OK
    }
}

# ----------------------------------------------------------------------------
# 2. Check pip history for installations during attack window
# ----------------------------------------------------------------------------
Write-Host "`n[2/5] Checking pip cache for 1.82.8..." -ForegroundColor Yellow

$pipCache = "$env:LOCALAPPDATA\pip\cache"
if (Test-Path $pipCache) {
    $suspicious = Get-ChildItem -Path $pipCache -Recurse -Filter "*litellm*1.82.8*" -ErrorAction SilentlyContinue
    if ($suspicious) {
        Write-Host "  WARNING: Found litellm 1.82.8 in pip cache!" -ForegroundColor Red
        $suspicious | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
        $compromised = $true
    } else {
        Write-Host "  No suspicious pip cache entries found" -ForegroundColor Green
    }
} else {
    Write-Host "  No pip cache directory found" -ForegroundColor Gray
}

# ----------------------------------------------------------------------------
# 3. Check PowerShell history for pip install commands (last 7 days)
# ----------------------------------------------------------------------------
Write-Host "`n[3/5] Checking PowerShell history for pip install litellm..." -ForegroundColor Yellow

$historyFile = "$env:APPDATA\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt"
if (Test-Path $historyFile) {
    $recentHistory = Get-Content $historyFile -Tail 1000 | Select-String "pip install.*litellm"
    if ($recentHistory) {
        Write-Host "  Found pip install litellm commands in history:" -ForegroundColor Yellow
        $recentHistory | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }
        Write-Host "  Check if these were run on March 24-25, 2026!" -ForegroundColor Yellow
    } else {
        Write-Host "  No pip install litellm commands found in recent history" -ForegroundColor Green
    }
} else {
    Write-Host "  No PowerShell history file found" -ForegroundColor Gray
}

# ----------------------------------------------------------------------------
# 4. Check for unusual file modifications on critical credentials
# ----------------------------------------------------------------------------
Write-Host "`n[4/5] Checking critical credential files for recent modifications..." -ForegroundColor Yellow

$criticalPaths = @(
    "$env:USERPROFILE\.ssh",
    "$env:USERPROFILE\.aws",
    "$env:USERPROFILE\.kube",
    "$env:APPDATA\gcloud"
)

$suspiciousDate = (Get-Date).AddDays(-2)  # Last 2 days
$recentAccess = @()

foreach ($path in $criticalPaths) {
    if (Test-Path $path) {
        $recentFiles = Get-ChildItem -Path $path -Recurse -File -ErrorAction SilentlyContinue | 
                       Where-Object { $_.LastWriteTime -gt $suspiciousDate }
        if ($recentFiles) {
            $recentAccess += $recentFiles
            Write-Host "  Modified: $path" -ForegroundColor Yellow
            $recentFiles | ForEach-Object { 
                Write-Host "    $($_.Name) - $($_.LastWriteTime)" -ForegroundColor Yellow 
            }
        }
    }
}

if ($recentAccess.Count -eq 0) {
    Write-Host "  No recent modifications to credential files" -ForegroundColor Green
} else {
    Write-Host "`n  If you did NOT modify these files yourself, investigate further!" -ForegroundColor Yellow
}

# ----------------------------------------------------------------------------
# 5. Check for suspicious network connections (if litellm was installed)
# ----------------------------------------------------------------------------
Write-Host "`n[5/5] Checking for suspicious outbound connections..." -ForegroundColor Yellow

$suspiciousHosts = @(
    "pastebin.com",
    "hastebin.com", 
    "raw.githubusercontent.com",
    "ngrok.io",
    "*.cloudflare.net"
)

# Note: This only shows CURRENT connections, not historical
$netstat = netstat -ano | Select-String "ESTABLISHED"
Write-Host "  Active connections: $($netstat.Count)" -ForegroundColor Gray
Write-Host "  (Manual review recommended for suspicious destinations)" -ForegroundColor Gray

# ----------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------
Write-Host "`n==================================================================" -ForegroundColor Cyan
Write-Host "SCAN SUMMARY" -ForegroundColor Cyan
Write-Host "==================================================================" -ForegroundColor Cyan

if ($compromised) {
    Write-Host "`nSTATUS: POTENTIAL COMPROMISE DETECTED!" -ForegroundColor Red
    Write-Host "`nIMMEDIATE ACTIONS REQUIRED:" -ForegroundColor Red
    Write-Host "  1. Disconnect from network" -ForegroundColor Red
    Write-Host "  2. Rotate ALL credentials (AWS, Azure, GitHub, SSH keys)" -ForegroundColor Red
    Write-Host "  3. Scan for malware with updated antivirus" -ForegroundColor Red
    Write-Host "  4. Check AWS CloudTrail / Azure Activity Logs for suspicious activity" -ForegroundColor Red
    Write-Host "  5. Uninstall litellm 1.82.8: pip uninstall litellm" -ForegroundColor Red
    Write-Host "  6. Reinstall safe version: pip install litellm==1.82.6" -ForegroundColor Red
} else {
    Write-Host "`nSTATUS: No obvious signs of compromise found" -ForegroundColor Green
    Write-Host "`nRECOMMENDATIONS:" -ForegroundColor Yellow
    Write-Host "  - Review PowerShell history for pip install commands on March 24-25" -ForegroundColor Yellow
    Write-Host "  - Check AWS CloudTrail for unusual API activity" -ForegroundColor Yellow
    Write-Host "  - Monitor for unexpected credential usage" -ForegroundColor Yellow
    Write-Host "  - Consider rotating credentials as precaution" -ForegroundColor Yellow
}

Write-Host "`n==================================================================`n" -ForegroundColor Cyan
Write-Host "Press any key to exit..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
