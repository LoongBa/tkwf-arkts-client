#Requires -Version 7.0
<#
.SYNOPSIS
  Builds the HarmonyOS merchant example with DevEco's hvigor toolchain.

.DESCRIPTION
  `devecocli build` refuses `examples/merchant_app` because its HAR dependency
  (`file:../../../tkwf_sdk`) escapes the example project root. This script runs
  `hvigorw` directly from the example directory (the supported path) and builds
  entry + ohosTest + local unit tests.
#>
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$appRoot = Join-Path $repoRoot 'examples/merchant_app'

if (-not (Test-Path -LiteralPath $appRoot)) {
  throw "Example project not found: $appRoot"
}

$devecoHome = $env:DEVECO_HOME
if ([string]::IsNullOrWhiteSpace($devecoHome)) {
  $devecoHome = 'F:\_Dev\DevEcoStudio'
}
if (-not (Test-Path -LiteralPath $devecoHome)) {
  throw "DevEco Studio not found. Set DEVECO_HOME (current: $devecoHome)."
}

$sdkHome = Join-Path $devecoHome 'sdk'
if (-not (Test-Path -LiteralPath $sdkHome)) {
  throw "DevEco SDK not found: $sdkHome"
}

$env:DEVECO_SDK_HOME = $sdkHome
$env:PATH = @(
  (Join-Path $devecoHome 'tools\node'),
  (Join-Path $devecoHome 'tools\ohpm\bin'),
  (Join-Path $devecoHome 'tools\hvigor\bin'),
  $env:PATH
) -join ';'

function Invoke-Step {
  param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string[]]$Command
  )
  Write-Host "==> $Name"
  $executable = $Command[0]
  $arguments = @($Command | Select-Object -Skip 1)
  & $executable @arguments
  if ($LASTEXITCODE -ne 0) {
    throw "$Name failed (exit $LASTEXITCODE)"
  }
}

Push-Location -LiteralPath $appRoot
try {
  Invoke-Step 'ohpm install --all' @('ohpm', 'install', '--all')
  Invoke-Step 'build entry' @(
    'hvigorw', 'assembleHap', '--mode', 'module',
    '-p', 'product=default', '-p', 'module=entry@default',
    '-p', 'buildMode=debug', '--no-daemon'
  )
  Invoke-Step 'build entry@ohosTest' @(
    'hvigorw', 'assembleHap', '--mode', 'module',
    '-p', 'product=default', '-p', 'module=entry@ohosTest',
    '-p', 'buildMode=debug', '--no-daemon'
  )
  Invoke-Step 'run local tests' @(
    'hvigorw', 'test', '--mode', 'module',
    '-p', 'module=entry@default', '-p', 'product=default',
    '-p', 'buildMode=debug', '--no-daemon'
  )
  $resultFile = Join-Path $appRoot 'entry\.test\default\intermediates\test\coverage_data\test_result.txt'
  if (Test-Path -LiteralPath $resultFile) {
    $passed = (Select-String -Path $resultFile -Pattern '^result=Success$').Count
    $failed = (Select-String -Path $resultFile -Pattern '^result=(Failure|Error)$').Count
    Write-Host "Tests: success=$passed failure/error=$failed"
  }
}
finally {
  Pop-Location
}
