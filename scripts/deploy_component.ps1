<#
.SYNOPSIS
    Triggers infrastructure pipeline workflows for selected components and environments.

.DESCRIPTION
    Interactive PowerShell script to trigger OT pipeline workflows using GitHub CLI.
    Allows selection of component, environments (multi-select), and stage (plan/apply).
    Triggers all selected environments in parallel without waiting for results.
    Foundation component supports optional EKS node sizing parameters.

.EXAMPLE
    .\Trigger-Pipeline.ps1
    # Interactive mode - prompts for all selections

.EXAMPLE
    .\Trigger-Pipeline.ps1 -Component Aurora -Environments dev01,demo01 -Stage plan
    # Non-interactive mode with all parameters specified

.EXAMPLE
    .\Trigger-Pipeline.ps1 -Component Foundation -Environments dev01 -Stage apply -EksDesiredSize 3 -EksMinSize 2 -EksMaxSize 5
    # Foundation with EKS sizing overrides

.NOTES
    Requires: GitHub CLI (gh) installed and authenticated
    Repository: Must be run from within the 312826_Infrastructure repository directory
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$Component,

    [Parameter(Mandatory = $false)]
    [string[]]$Environments,

    [Parameter(Mandatory = $false)]
    [ValidateSet('plan', 'apply', 'info')]
    [string]$Stage,

    [Parameter(Mandatory = $false)]
    [switch]$SkipAuth,

    # Foundation-specific EKS sizing (optional)
    [Parameter(Mandatory = $false)]
    [string]$EksDesiredSize,

    [Parameter(Mandatory = $false)]
    [string]$EksMinSize,

    [Parameter(Mandatory = $false)]
    [string]$EksMaxSize
)

# =============================================================================
# Configuration
# =============================================================================

# Define extra input groups that can be reused across components
$script:ExtraInputGroups = @{
    'EKSSizing' = @{
        Title = 'EKS Node Sizing (press Enter to skip/use defaults)'
        Fields = @(
            @{ Name = 'eks_desired_size'; Prompt = 'EKS desired node count'; Param = 'EksDesiredSize' }
            @{ Name = 'eks_min_size';     Prompt = 'EKS minimum node count'; Param = 'EksMinSize' }
            @{ Name = 'eks_max_size';     Prompt = 'EKS maximum node count'; Param = 'EksMaxSize' }
        )
    }
}

$script:Components = @{
    'Aurora'      = @{ Workflow = 'ot_aurora_aws_deployment.yml';      Stages = @('plan', 'apply'); ExtraInputs = $null }
    'Foundation'  = @{ Workflow = 'ot_foundation_aws_deployment.yml';  Stages = @('plan', 'apply'); ExtraInputs = 'EKSSizing' }
    'Kafka'       = @{ Workflow = 'ot_kafka_aws_deployment.yml';       Stages = @('plan', 'apply'); ExtraInputs = $null }
    'Keycloak'    = @{ Workflow = 'ot_keycloak_aws_deployment.yml';    Stages = @('plan', 'apply'); ExtraInputs = $null }
    'LiteLLM'     = @{ Workflow = 'ot_litellm_aws_deployment.yml';     Stages = @('plan', 'apply'); ExtraInputs = $null }
    'Milvus'      = @{ Workflow = 'ot_milvus_aws_deployment.yml';      Stages = @('plan', 'apply'); ExtraInputs = $null }
    'MinIO'       = @{ Workflow = 'ot_minio_aws_deployment.yml';       Stages = @('plan', 'apply'); ExtraInputs = $null }
    'OPA'         = @{ Workflow = 'ot_opa_aws_deployment.yml';         Stages = @('plan', 'apply'); ExtraInputs = $null }
    'Products'    = @{ Workflow = 'ot_products_aws_deployment.yml';    Stages = @('info', 'plan', 'apply'); ExtraInputs = $null }
    'Redis'       = @{ Workflow = 'ot_redis_aws_deployment.yml';       Stages = @('plan', 'apply'); ExtraInputs = $null }
    'SecGov'      = @{ Workflow = 'ot_secgov_aws_deployment.yml';      Stages = @('plan', 'apply'); ExtraInputs = $null }
    'Temporal'    = @{ Workflow = 'ot_temporal_aws_deployment.yml';    Stages = @('plan', 'apply'); ExtraInputs = $null }
    'TimescaleDB' = @{ Workflow = 'ot_timescaledb_aws_deployment.yml'; Stages = @('plan', 'apply'); ExtraInputs = $null }
}

$script:EnvironmentTiers = [ordered]@{
    'Sandbox' = @('devops11', 'devops14', 'devops15', 'devops16', 'devops17', 'devops18', 'devops19', 'umpsbx01', 'sbeng01', 'sbeng01', 'sbeng20', 'sbeng30')
    'Development' = @('dev01', 'test01', 'umpdev01')
    'Staging' = @('demo01', 'demo02', 'demo03', 'sec01', 'perf01', 'uat01', 'train')
}

# Flatten all environments for lookup
$script:AllEnvironments = @{}
foreach ($tier in $script:EnvironmentTiers.Keys) {
    foreach ($envName in $script:EnvironmentTiers[$tier]) {
        $script:AllEnvironments[$envName] = $tier
    }
}

# =============================================================================
# Helper Functions
# =============================================================================

function Write-Header {
    param([string]$Text)
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host " $Text" -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host ""
}

function Write-MenuOption {
    param(
        [int]$Index,
        [string]$Text,
        [switch]$Selected
    )
    if ($Selected) {
        Write-Host "  [$Index] " -NoNewline -ForegroundColor Green
        Write-Host "[X] $Text" -ForegroundColor Green
    } else {
        Write-Host "  [$Index] " -NoNewline -ForegroundColor Yellow
        Write-Host "[ ] $Text"
    }
}

function Select-FromMenu {
    <#
    .SYNOPSIS
        Displays an interactive single-select menu. Use Up/Down arrows to navigate, Enter to select.
    #>
    param(
        [string]$Title,
        [string[]]$Options
    )
    
    $currentIdx = 0
    $host.UI.RawUI.FlushInputBuffer()
    
    while ($true) {
        Clear-Host
        Write-Header $Title
        
        for ($i = 0; $i -lt $Options.Count; $i++) {
            if ($i -eq $currentIdx) {
                Write-Host "  > " -NoNewline -ForegroundColor Green
                Write-Host $Options[$i] -ForegroundColor Green
            } else {
                Write-Host "    $($Options[$i])"
            }
        }
        
        Write-Host ""
        Write-Host "  [Up/Down] Navigate  [Enter] Select" -ForegroundColor DarkGray
        
        $key = $host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
        
        switch ($key.VirtualKeyCode) {
            38 { if ($currentIdx -gt 0) { $currentIdx-- } }                    # Up
            40 { if ($currentIdx -lt ($Options.Count - 1)) { $currentIdx++ } } # Down
            13 { return $Options[$currentIdx] }                                 # Enter
        }
    }
}

function Select-MultipleFromMenu {
    <#
    .SYNOPSIS
        Displays an interactive multi-select menu with tier grouping.
        Use Up/Down to navigate, Space to toggle, Enter to confirm.
        Quick keys: A=All, N=None, S=Sandbox, D=Development, T=Staging
    #>
    param(
        [string]$Title
    )
    
    # Build flat list of environments with tier info
    $menuItems = [System.Collections.ArrayList]@()
    foreach ($tier in $script:EnvironmentTiers.Keys) {
        foreach ($envName in $script:EnvironmentTiers[$tier]) {
            [void]$menuItems.Add(@{
                Name     = $envName
                Tier     = $tier
                Selected = $false
            })
        }
    }
    
    $currentIdx = 0
    $host.UI.RawUI.FlushInputBuffer()
    
    while ($true) {
        Clear-Host
        Write-Header $Title
        
        $lastTier = ""
        for ($i = 0; $i -lt $menuItems.Count; $i++) {
            $item = $menuItems[$i]
            
            # Tier header
            if ($item.Tier -ne $lastTier) {
                $tierIcon = switch ($item.Tier) {
                    'Sandbox'     { '[SBX]' }
                    'Development' { '[DEV]' }
                    'Staging'     { '[STG]' }
                }
                Write-Host ""
                Write-Host "  $tierIcon $($item.Tier)" -ForegroundColor Magenta
                $lastTier = $item.Tier
            }
            
            $checkbox = if ($item.Selected) { "[X]" } else { "[ ]" }
            $checkColor = if ($item.Selected) { "Green" } else { "DarkGray" }
            
            if ($i -eq $currentIdx) {
                Write-Host "    > " -NoNewline -ForegroundColor Cyan
                Write-Host $checkbox -NoNewline -ForegroundColor $checkColor
                Write-Host " $($item.Name)" -ForegroundColor Cyan
            } else {
                Write-Host "      " -NoNewline
                Write-Host $checkbox -NoNewline -ForegroundColor $checkColor
                Write-Host " $($item.Name)"
            }
        }
        
        # Selected summary
        $selectedCount = ($menuItems | Where-Object { $_.Selected }).Count
        $selectedNames = ($menuItems | Where-Object { $_.Selected } | ForEach-Object { $_.Name }) -join ", "
        if ($selectedNames.Length -gt 50) { $selectedNames = $selectedNames.Substring(0, 47) + "..." }
        
        Write-Host ""
        Write-Host "  Selected ($selectedCount): " -NoNewline -ForegroundColor $(if ($selectedCount -gt 0) { "Green" } else { "Yellow" })
        Write-Host $selectedNames
        Write-Host ""
        Write-Host "  [Up/Down] Navigate  [Space] Toggle  [Enter] Confirm" -ForegroundColor DarkGray
        Write-Host "  [A]ll  [N]one  [S]andbox  [D]ev  S[T]aging" -ForegroundColor DarkGray
        
        $key = $host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
        
        switch ($key.VirtualKeyCode) {
            38 { if ($currentIdx -gt 0) { $currentIdx-- } }                      # Up
            40 { if ($currentIdx -lt ($menuItems.Count - 1)) { $currentIdx++ } } # Down
            32 { $menuItems[$currentIdx].Selected = -not $menuItems[$currentIdx].Selected } # Space
            13 { return ($menuItems | Where-Object { $_.Selected } | ForEach-Object { $_.Name }) } # Enter
            65 { foreach ($item in $menuItems) { $item.Selected = $true } }      # A
            78 { foreach ($item in $menuItems) { $item.Selected = $false } }     # N
            83 { # S - Toggle Sandbox
                $tierItems = $menuItems | Where-Object { $_.Tier -eq 'Sandbox' }
                $allSelected = ($tierItems | Where-Object { $_.Selected }).Count -eq $tierItems.Count
                foreach ($item in $tierItems) { $item.Selected = -not $allSelected }
            }
            68 { # D - Toggle Development
                $tierItems = $menuItems | Where-Object { $_.Tier -eq 'Development' }
                $allSelected = ($tierItems | Where-Object { $_.Selected }).Count -eq $tierItems.Count
                foreach ($item in $tierItems) { $item.Selected = -not $allSelected }
            }
            84 { # T - Toggle Staging
                $tierItems = $menuItems | Where-Object { $_.Tier -eq 'Staging' }
                $allSelected = ($tierItems | Where-Object { $_.Selected }).Count -eq $tierItems.Count
                foreach ($item in $tierItems) { $item.Selected = -not $allSelected }
            }
        }
    }
}

function Test-GhAuth {
    <#
    .SYNOPSIS
        Checks if GitHub CLI is authenticated.
    #>
    try {
        $null = gh auth status 2>&1
        return $LASTEXITCODE -eq 0
    } catch {
        return $false
    }
}

function Invoke-GhAuth {
    <#
    .SYNOPSIS
        Authenticates with GitHub CLI interactively.
    #>
    Write-Host "Authenticating with GitHub..." -ForegroundColor Yellow
    gh auth login --web --git-protocol https
    
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Authentication failed. Please try again." -ForegroundColor Red
        exit 1
    }
    
    Write-Host "Authentication successful!" -ForegroundColor Green
}

function Invoke-WorkflowTrigger {
    <#
    .SYNOPSIS
        Triggers a workflow for a single environment.
    #>
    param(
        [string]$Workflow,
        [string]$Stage,
        [string]$Environment,
        [hashtable]$ExtraInputs = @{}
    )
    
    Write-Host "  [$Environment] " -NoNewline -ForegroundColor Yellow
    Write-Host "Triggering $Workflow... " -NoNewline
    
    # Build workflow arguments
    $args = @('workflow', 'run', $Workflow, '-f', "environment=$Environment", '-f', "stage=$Stage")
    foreach ($key in $ExtraInputs.Keys) {
        if ($ExtraInputs[$key]) {
            $args += '-f'
            $args += "$key=$($ExtraInputs[$key])"
        }
    }
    
    # Execute gh workflow run
    $result = & gh @args 2>&1
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK]" -ForegroundColor Green
        return $true
    } else {
        Write-Host "[FAILED]" -ForegroundColor Red
        Write-Host "    Error: $result" -ForegroundColor Red
        return $false
    }
}

# =============================================================================
# Main Script
# =============================================================================

# Check GitHub CLI is installed
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "Error: GitHub CLI (gh) is not installed or not in PATH." -ForegroundColor Red
    Write-Host "Install it from: https://cli.github.com/" -ForegroundColor Yellow
    exit 1
}

# Check authentication
if (-not $SkipAuth) {
    if (-not (Test-GhAuth)) {
        Write-Host "GitHub CLI is not authenticated." -ForegroundColor Yellow
        Invoke-GhAuth
    } else {
        Write-Host "GitHub CLI is authenticated." -ForegroundColor Green
    }
}

# Select Component
if (-not $Component) {
    $componentNames = $script:Components.Keys | Sort-Object
    $Component = Select-FromMenu -Title "Select Component" -Options $componentNames
}

# Validate component
if (-not $script:Components.ContainsKey($Component)) {
    Write-Host "Error: Unknown component '$Component'." -ForegroundColor Red
    Write-Host "Valid components: $($script:Components.Keys -join ', ')" -ForegroundColor Yellow
    exit 1
}

$componentConfig = $script:Components[$Component]

# Select Environments
if (-not $Environments -or $Environments.Count -eq 0) {
    $Environments = Select-MultipleFromMenu -Title "Select Environments for $Component"
}

# Validate environments
$invalidEnvs = $Environments | Where-Object { -not $script:AllEnvironments.ContainsKey($_) }
if ($invalidEnvs) {
    Write-Host "Error: Unknown environments: $($invalidEnvs -join ', ')" -ForegroundColor Red
    exit 1
}

if ($Environments.Count -eq 0) {
    Write-Host "Error: No environments selected." -ForegroundColor Red
    exit 1
}

# Select Stage
if (-not $Stage) {
    $Stage = Select-FromMenu -Title "Select Stage" -Options $componentConfig.Stages
}

# Validate stage for this component
if ($Stage -notin $componentConfig.Stages) {
    Write-Host "Error: Stage '$Stage' is not valid for $Component." -ForegroundColor Red
    Write-Host "Valid stages: $($componentConfig.Stages -join ', ')" -ForegroundColor Yellow
    exit 1
}

# Collect extra inputs if component requires them
$extraInputValues = @{}
if ($componentConfig.ExtraInputs) {
    $inputGroup = $script:ExtraInputGroups[$componentConfig.ExtraInputs]
    if ($inputGroup) {
        Write-Host ""
        Write-Host "$($inputGroup.Title):" -ForegroundColor Magenta
        
        foreach ($field in $inputGroup.Fields) {
            # Check if value was provided via script parameter
            $paramValue = Get-Variable -Name $field.Param -ValueOnly -ErrorAction SilentlyContinue
            if (-not $paramValue) {
                $paramValue = Read-Host "  $($field.Prompt)"
            }
            if ($paramValue) {
                $extraInputValues[$field.Name] = $paramValue
            }
        }
    }
}

# Confirmation
Write-Header "Confirm Workflow Trigger"

Write-Host "  Component:    " -NoNewline
Write-Host $Component -ForegroundColor Cyan

Write-Host "  Workflow:     " -NoNewline
Write-Host $componentConfig.Workflow -ForegroundColor Cyan

Write-Host "  Stage:        " -NoNewline
$stageColor = switch ($Stage) {
    'plan'  { 'Yellow' }
    'apply' { 'Green' }
    'info'  { 'Blue' }
}
Write-Host $Stage -ForegroundColor $stageColor

Write-Host "  Environments: " -NoNewline
Write-Host ($Environments -join ', ') -ForegroundColor Cyan

if ($extraInputValues.Count -gt 0) {
    Write-Host "  Extra Inputs: " -NoNewline
    $inputSummary = ($extraInputValues.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '
    Write-Host $inputSummary -ForegroundColor Cyan
}

Write-Host ""
$confirm = Read-Host "Proceed? (Y/n)"
if ($confirm -and $confirm.ToUpper() -ne 'Y') {
    Write-Host "Cancelled." -ForegroundColor Yellow
    exit 0
}

# Trigger the workflow for each environment
Write-Header "Triggering Workflows"

$successCount = 0
$failCount = 0

foreach ($env in $Environments) {
    $result = Invoke-WorkflowTrigger `
        -Workflow $componentConfig.Workflow `
        -Stage $Stage `
        -Environment $env `
        -ExtraInputs $extraInputValues
    
    if ($result) {
        $successCount++
    } else {
        $failCount++
    }
}

Write-Host ""
Write-Host "Results: " -NoNewline
Write-Host "$successCount succeeded" -NoNewline -ForegroundColor Green
if ($failCount -gt 0) {
    Write-Host ", $failCount failed" -ForegroundColor Red
} else {
    Write-Host ""
}

Write-Host ""
Write-Host "Monitor progress at:" -ForegroundColor DarkGray

# Get repo info for URL
$repoUrl = gh repo view --json url -q '.url' 2>$null
if ($repoUrl) {
    Write-Host "  $repoUrl/actions" -ForegroundColor Cyan
} else {
    Write-Host "  Check the GitHub Actions tab in your repository" -ForegroundColor Cyan
}

if ($failCount -gt 0) {
    exit 1
}

Write-Host ""
