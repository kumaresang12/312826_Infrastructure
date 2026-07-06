# Prepare a zip file for the env monitoring/email Lambda function, including necessary scripts and utilities.
$scriptRoot = $PSScriptRoot
$tmpDir = Join-Path $scriptRoot "__aws_lambda__\\tmp"
$zipPath = Join-Path $scriptRoot "__aws_lambda__\\aws_lambda.zip"

if (Test-Path $tmpDir) {
  try {
    Remove-Item $tmpDir -Recurse -Force -ErrorAction Stop
  }
  catch {
    $resolvedTmpDir = [System.IO.Path]::GetFullPath($tmpDir)
    cmd /c "rmdir /s /q `"$resolvedTmpDir`"" | Out-Null
  }
}
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null

# Copy component checks from sibling script folders.
$componentFolders = @(
  "aurora",
  "canvas",
  "kafka",
  "keycloak",
  "litellm",
  "milvus",
  "minio",
  "opa",
  "security_api",
  "redis",
  "temporal",
  "utilities",
  "monitoring_lambda"
)

foreach ($folder in $componentFolders) {
  Copy-Item (Join-Path $scriptRoot $folder) $tmpDir -Recurse -Force
}

Get-ChildItem $tmpDir -Recurse -Directory -Filter "__pycache__" |
  Remove-Item -Recurse -Force
Get-ChildItem $tmpDir -Recurse -File -Include *.pyc,*.pyo |
  Remove-Item -Force

# Create a zip file for the env monitoring Lambda function
Compress-Archive -Path (Join-Path $tmpDir "*") -DestinationPath $zipPath -Force