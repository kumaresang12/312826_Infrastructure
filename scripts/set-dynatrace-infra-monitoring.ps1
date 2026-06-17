# =============================================================================
# Dynatrace - Switch All Hosts Monitoring Mode
# Uses Entities API v2 to list hosts and Settings API v2 to change mode
# Required token scopes: entities.read, settings.write
# =============================================================================

param(
    [string]$ApiUrl,
    [string]$ApiToken,
    [ValidateSet("FULL_STACK", "INFRA_ONLY", "DISCOVERY")]
    [string]$Mode = "INFRA_ONLY"
)

# Resolve parameters from args or environment variables
if (-not $ApiUrl) { $ApiUrl = $env:DYNATRACE_API_URL }
if (-not $ApiToken) { $ApiToken = $env:DYNATRACE_API_TOKEN }

if (-not $ApiUrl -or -not $ApiToken) {
    Write-Host "ERROR: Dynatrace API URL and Token are required." -ForegroundColor Red
    Write-Host "Provide via -ApiUrl/-ApiToken parameters or DYNATRACE_API_URL/DYNATRACE_API_TOKEN env vars."
    exit 1
}

$ApiUrl = $ApiUrl.TrimEnd("/")
$Headers = @{
    "Authorization" = "Api-Token $ApiToken"
    "Content-Type"  = "application/json"
}

Write-Host "Target: $ApiUrl | Mode: $Mode" -ForegroundColor Cyan

# Step 1: Fetch all hosts with pagination
Write-Host "Fetching hosts..." -ForegroundColor Cyan
$hosts = [System.Collections.Generic.List[object]]::new()
$nextPageKey = $null
$entitySelector = [System.Uri]::EscapeDataString('type("HOST")')

do {
    if ($nextPageKey) {
        $url = "$ApiUrl/v2/entities?nextPageKey=$nextPageKey"
    } else {
        $url = "$ApiUrl/v2/entities?entitySelector=$entitySelector&pageSize=500"
    }

    $response = Invoke-RestMethod -Uri $url -Headers $Headers -Method Get
    if ($response.entities) { $hosts.AddRange([object[]]$response.entities) }
    $nextPageKey = $response.nextPageKey
} while ($nextPageKey)

Write-Host "Found $($hosts.Count) hosts" -ForegroundColor Green

if ($hosts.Count -eq 0) {
    Write-Host "No hosts found. Exiting." -ForegroundColor Yellow
    exit 0
}

# Step 2: Switch each host to target monitoring mode
$success = 0
$failed = 0

foreach ($h in $hosts) {
    $payload = ConvertTo-Json -Depth 5 -InputObject @(
        @{
            schemaId = "builtin:host.monitoring.mode"
            scope    = $h.entityId
            value    = @{ monitoringMode = $Mode }
        }
    )

    try {
        $null = Invoke-WebRequest -Uri "$ApiUrl/v2/settings/objects" -Headers $Headers -Method Post -Body $payload -UseBasicParsing
        $success++
        Write-Host "  [OK] $($h.displayName) ($($h.entityId))" -ForegroundColor Green
    }
    catch {
        $failed++
        $detail = $_.ErrorDetails.Message
        if (-not $detail) { $detail = $_.Exception.Message }
        Write-Host "  [FAIL] $($h.displayName) ($($h.entityId)): $detail" -ForegroundColor Red
    }
}

# Step 3: Summary
Write-Host "`n=== SUMMARY ===" -ForegroundColor Cyan
Write-Host "Total: $($hosts.Count) | Success: $success | Failed: $failed"

if ($failed -gt 0) { exit 1 }
