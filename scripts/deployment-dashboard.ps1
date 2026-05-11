param(
    [string]$Component,    # Filter: show only this component
    [string]$Environment,  # Filter: show only this environment
    [switch]$Extended      # Show full details (run URL, actor, ref)
)

Write-Host "  Fetching tags..." -ForegroundColor DarkGray
$env:GIT_TERMINAL_PROMPT = "0"
git fetch --tags -f 2>$null | Out-Null
$env:GIT_TERMINAL_PROMPT = $null

# Discover components and environments dynamically from existing tags
# Tag format: <component>-<environment>
$allTags = git for-each-ref "refs/tags" --format="%(refname:short)|%(taggerdate:iso-local)|%(*objectname:short)|%(*subject)" 2>$null

$tagData = @{}
$discoveredComponents = @{}
$discoveredEnvs = @{}

foreach ($line in $allTags) {
    $parts = $line -split '\|', 4
    $tagName = $parts[0]
    $rawDate = $parts[1]
    $sha = $parts[2]
    $message = $parts[3]

    if ($tagName -match '\d+\.\d+\.\d+') { continue }
    if ($tagName -match '^(.+)-((?:devops|dev|prod|demo|staging|uat)\d{2})$') {
        $comp = $Matches[1]
        $env = $Matches[2]
        $discoveredComponents[$comp] = $true
        $discoveredEnvs[$env] = $true

        $dateStr = if ($rawDate) {
            try { ([datetime]$rawDate).ToString("yyyy-MM-dd HH:mm") } catch { $rawDate.Substring(0,16) }
        } else { "" }

        $tagData["$comp|$env"] = @{
            Date    = $dateStr
            Sha     = $sha
            Message = $message
            Tag     = $tagName
        }
    }
}

$components = $discoveredComponents.Keys | Sort-Object
$envs = $discoveredEnvs.Keys | Sort-Object

if ($Component) { $components = @($Component) }
if ($Environment) { $envs = @($Environment) }

if (-not $components -or -not $envs) {
    Write-Host "`n  No deployment tags found." -ForegroundColor Yellow
    Write-Host "  Expected format: <component>-<environment> (e.g., aurora-devops03)`n"
    exit 0
}

# In extended mode, fetch annotation bodies for matched tags only
if ($Extended) {
    foreach ($key in $tagData.Keys) {
        $tag = $tagData[$key].Tag
        $body = git tag -l $tag -n99 2>$null | Out-String
        $runUrl = ""; $actor = ""; $ref = ""
        if ($body -match 'Run:\s*(https://\S+)') { $runUrl = $Matches[1] }
        if ($body -match 'Actor:\s*(\S+)') { $actor = $Matches[1] }
        if ($body -match 'Ref:\s*(\S+)') { $ref = $Matches[1] }
        $tagData[$key].RunUrl = $runUrl
        $tagData[$key].Actor = $actor
        $tagData[$key].Ref = $ref
    }
}

Write-Host "`n  RIAI Deployment Dashboard  $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -ForegroundColor Cyan
Write-Host ""

foreach ($env in $envs) {
    if ($envs.Count -gt 1) {
        Write-Host "`n  [$env]" -ForegroundColor Yellow
        Write-Host "  $('-' * 100)"
    }

    if ($Extended) {
        Write-Host ("  {0,-14} {1,-18} {2,-9} {3,-14} {4,-12} {5}" -f "COMPONENT", "DEPLOYED AT", "COMMIT", "ACTOR", "REF", "MESSAGE")
    } else {
        Write-Host ("  {0,-14} {1,-18} {2,-9} {3}" -f "COMPONENT", "DEPLOYED AT", "COMMIT", "MESSAGE")
    }
    Write-Host "  $('-' * 100)"

    foreach ($comp in $components) {
        $key = "$comp|$env"
        if ($tagData.ContainsKey($key)) {
            $d = $tagData[$key]
            if ($Extended) {
                $msg = if ($d.Message.Length -gt 36) { $d.Message.Substring(0,33) + "..." } else { $d.Message }
                Write-Host ("  {0,-14} {1,-18} {2,-9} {3,-14} {4,-12} {5}" -f $comp, $d.Date, $d.Sha, $d.Actor, $d.Ref, $msg) -ForegroundColor Green
                if ($d.RunUrl) {
                    Write-Host "                 $($d.RunUrl)" -ForegroundColor DarkCyan
                }
            } else {
                $msg = if ($d.Message.Length -gt 48) { $d.Message.Substring(0,45) + "..." } else { $d.Message }
                Write-Host ("  {0,-14} {1,-18} {2,-9} {3}" -f $comp, $d.Date, $d.Sha, $msg) -ForegroundColor Green
            }
        } else {
            Write-Host ("  {0,-14} {1}" -f $comp, "-") -ForegroundColor DarkGray
        }
    }
}

Write-Host ""


# Generate markdown file
$repoRoot = git rev-parse --show-toplevel 2>$null
$mdPath = Join-Path $repoRoot "docs/deployment-dashboard.md"

$md = @()
$md += "# RIAI Deployment Dashboard"
$md += ""
$md += "> Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
$md += ""

foreach ($env in $envs) {
    $md += "## $env"
    $md += ""
    if ($Extended) {
        $md += "| Component | Deployed At | Commit | Actor | Ref | Message |"
        $md += "|-----------|-------------|--------|-------|-----|---------|"
    } else {
        $md += "| Component | Deployed At | Commit | Message |"
        $md += "|-----------|-------------|--------|---------|"
    }

    foreach ($comp in $components) {
        $key = "$comp|$env"
        if ($tagData.ContainsKey($key)) {
            $d = $tagData[$key]
            $commitLink = if ($d.Sha) { "``$($d.Sha)``" } else { "-" }
            if ($Extended) {
                $runLink = if ($d.RunUrl) { "[$($d.Date)]($($d.RunUrl))" } else { $d.Date }
                $md += "| $comp | $runLink | $commitLink | $($d.Actor) | $($d.Ref) | $($d.Message) |"
            } else {
                $md += "| $comp | $($d.Date) | $commitLink | $($d.Message) |"
            }
        } else {
            if ($Extended) {
                $md += "| $comp | - | - | - | - | - |"
            } else {
                $md += "| $comp | - | - | - |"
            }
        }
    }
    $md += ""
}

$md | Out-File -FilePath $mdPath -Encoding utf8
Write-Host "`n  Saved to: docs/deployment-dashboard.md" -ForegroundColor DarkGreen
