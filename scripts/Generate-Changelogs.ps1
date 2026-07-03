#Requires -Version 5.1
<#
.SYNOPSIS
    Generates CHANGELOG.md files for Terraform folders based on git history.

.DESCRIPTION
    This script iterates through specified Terraform folders and generates
    a CHANGELOG.md file for each based on git commit history.

.EXAMPLE
    .\Generate-Changelogs.ps1
    
.EXAMPLE
    .\Generate-Changelogs.ps1 -MaxCommits 50
#>

param(
    [int]$MaxCommits = 100  # Limit commits per folder (0 = unlimited)
)

# ============================================================================
# CONFIGURATION - Edit these constants to control which folders to process
# ============================================================================

# Base path relative to repo root
$BASE_PATH = "aws"

# Folders to generate changelogs for (comment out or remove unwanted ones)
$FOLDERS = @(
    # "artifact-registry"
    "aurora"
    "dynatrace"
    # "ecs"              # No commits
    "foundation"
    # "iam-bootstrap"
    "kafka"
    # "keda"
    "keycloak"
    "litellm"
    "milvus"
    "minio"
    # "network"          # Only 1 commit
    "opa"
    "products"
    "redis"
    "secgov"
    "temporal"
    "timescaledb"
)

# Output filename
$OUTPUT_FILE = "CHANGELOG.md"

# ============================================================================
# SCRIPT LOGIC
# ============================================================================

$RepoRoot = git rev-parse --show-toplevel 2>$null
if (-not $RepoRoot) {
    Write-Error "Not in a git repository!"
    exit 1
}

Push-Location $RepoRoot

$generated = 0
$skipped = 0

foreach ($folder in $FOLDERS) {
    $folderPath = Join-Path $BASE_PATH $folder
    
    if (-not (Test-Path $folderPath -PathType Container)) {
        Write-Warning "Folder not found: $folderPath - skipping"
        $skipped++
        continue
    }
    
    # Build git log command
    $limitArg = if ($MaxCommits -gt 0) { "-n $MaxCommits" } else { "" }
    
    # Get commit count first
    $commitCount = (git log --oneline -- $folderPath 2>$null | Measure-Object -Line).Lines
    
    if ($commitCount -eq 0) {
        Write-Warning "No commits found for: $folderPath - skipping"
        $skipped++
        continue
    }
    
    Write-Host "Processing $folderPath ($commitCount commits)..." -ForegroundColor Cyan
    
    # Generate changelog content
    $header = @"
# Changelog - $folder

> Auto-generated from git history on $(Get-Date -Format "yyyy-MM-dd HH:mm:ss")
> 
> Total commits: $commitCount$(if ($MaxCommits -gt 0 -and $commitCount -gt $MaxCommits) { " (showing last $MaxCommits)" } else { "" })

---

"@

    # Get formatted git log
    if ($MaxCommits -gt 0) {
        $gitLog = git log -n $MaxCommits --pretty=format:"## %ad - %s%n%n- **Commit:** ``%h``%n- **Author:** %an <%ae>%n- **Full message:**%n%n%w(0,2,2)%b%n---" --date=short -- $folderPath 2>$null
    } else {
        $gitLog = git log --pretty=format:"## %ad - %s%n%n- **Commit:** ``%h``%n- **Author:** %an <%ae>%n- **Full message:**%n%n%w(0,2,2)%b%n---" --date=short -- $folderPath 2>$null
    }
    
    # Write to file
    $outputPath = Join-Path $folderPath $OUTPUT_FILE
    $content = $header + ($gitLog -join "`n")
    $content | Out-File -FilePath $outputPath -Encoding utf8
    
    Write-Host "  -> Created: $outputPath" -ForegroundColor Green
    $generated++
}

Pop-Location

Write-Host ""
Write-Host "========================================" -ForegroundColor Yellow
Write-Host "Summary:" -ForegroundColor Yellow
Write-Host "  Generated: $generated changelogs" -ForegroundColor Green
Write-Host "  Skipped:   $skipped folders" -ForegroundColor $(if ($skipped -gt 0) { "Yellow" } else { "Green" })
Write-Host "========================================" -ForegroundColor Yellow
