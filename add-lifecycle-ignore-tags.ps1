# PowerShell script to add lifecycle ignore_changes for EnvironmentType tag

$ErrorActionPreference = "Stop"

Write-Host "Adding lifecycle { ignore_changes = [tags[`"EnvironmentType`"]] } to AWS resources..." -ForegroundColor Cyan
Write-Host ""

# Get all .tf files in aws directory
$tfFiles = Get-ChildItem -Path "aws" -Filter "*.tf" -Recurse | Where-Object { 
    $_.Directory.Name -ne ".terraform"
}

$modifiedCount = 0

foreach ($file in $tfFiles) {
    $lines = Get-Content $file.FullName
    $modified = $false
    $newLines = @()
    $i = 0
    
    while ($i -lt $lines.Count) {
        $line = $lines[$i]
        $newLines += $line
        
        # Check if this line contains tags with common_tags
        if ($line -match '^\s*tags\s*=\s*(local\.common_tags|merge\(.*common_tags)') {
            # Look ahead to see if there's already a lifecycle block
            $hasLifecycle = $false
            $j = $i + 1
            
            # Check next few lines for lifecycle block
            while ($j -lt [Math]::Min($i + 10, $lines.Count)) {
                if ($lines[$j] -match '^\s*lifecycle\s*\{') {
                    $hasLifecycle = $true
                    break
                }
                # Stop if we hit another resource or block
                if ($lines[$j] -match '^\s*(resource|data|module|output|variable)\s+"' -or 
                    $lines[$j] -match '^\}') {
                    break
                }
                $j++
            }
            
            # If no lifecycle block found, add one
            if (-not $hasLifecycle) {
                # Find the closing brace of the tags block
                $bracketCount = 0
                $inTags = $true
                $k = $i
                
                while ($k -lt $lines.Count -and $inTags) {
                    if ($lines[$k] -match '\{') { $bracketCount++ }
                    if ($lines[$k] -match '\}') { 
                        $bracketCount--
                        if ($bracketCount -eq 0) {
                            # Found the end of tags block
                            # Add lifecycle block after this line
                            $newLines += ""
                            $newLines += "  lifecycle {"
                            $newLines += "    ignore_changes = ["
                            $newLines += '      tags["EnvironmentType"],'
                            $newLines += "    ]"
                            $newLines += "  }"
                            $modified = $true
                            $inTags = $false
                        }
                    }
                    $k++
                }
            }
        }
        
        # Check if this is a lifecycle block that needs tags["EnvironmentType"] added
        if ($line -match '^\s*lifecycle\s*\{') {
            # Look for ignore_changes in the next few lines
            $j = $i + 1
            $foundIgnoreChanges = $false
            $hasEnvironmentType = $false
            
            while ($j -lt [Math]::Min($i + 20, $lines.Count)) {
                if ($lines[$j] -match '^\s*ignore_changes\s*=\s*\[') {
                    $foundIgnoreChanges = $true
                    # Check if tags["EnvironmentType"] is already there
                    $k = $j
                    while ($k -lt [Math]::Min($j + 10, $lines.Count)) {
                        if ($lines[$k] -match 'tags\["EnvironmentType"\]') {
                            $hasEnvironmentType = $true
                            break
                        }
                        if ($lines[$k] -match '^\s*\]') {
                            break
                        }
                        $k++
                    }
                    break
                }
                if ($lines[$j] -match '^\s*\}') {
                    break
                }
                $j++
            }
            
            # If ignore_changes exists but doesn't have tags["EnvironmentType"], add it
            if ($foundIgnoreChanges -and -not $hasEnvironmentType) {
                # Find the closing ] of ignore_changes
                $j = $i + 1
                while ($j -lt $lines.Count) {
                    if ($lines[$j] -match '^\s*ignore_changes\s*=\s*\[') {
                        # Find the closing bracket
                        $k = $j + 1
                        while ($k -lt $lines.Count) {
                            if ($lines[$k] -match '^\s*\]') {
                                # Insert tags["EnvironmentType"], before the ]
                                $newLines += $lines[$j]
                                for ($m = $j + 1; $m -lt $k; $m++) {
                                    $newLines += $lines[$m]
                                }
                                $newLines += '      tags["EnvironmentType"],'
                                $newLines += $lines[$k]
                                $i = $k
                                $j = $lines.Count  # Exit outer loop
                                $modified = $true
                                break
                            }
                            $k++
                        }
                        break
                    }
                    $j++
                }
            }
        }
        
        $i++
    }
    
    if ($modified) {
        Set-Content -Path $file.FullName -Value $newLines
        Write-Host "✓ Modified: $($file.Name)" -ForegroundColor Green
        $modifiedCount++
    }
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Modified $modifiedCount files" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
