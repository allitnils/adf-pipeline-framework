<#
.SYNOPSIS
    Deploy ADF pipeline artefacts to Azure Data Factory.

.DESCRIPTION
    Reads all JSON artefacts from ./pipelines/ and ./templates/ and deploys them
    to the target ADF instance using the ADF REST API via az cli bearer token.

.PARAMETER ResourceGroupName
    Resource group containing the ADF instance.

.PARAMETER DataFactoryName
    Name of the Azure Data Factory instance.

.PARAMETER SubscriptionId
    Azure subscription ID.

.PARAMETER DryRun
    If specified, validates all JSON artefacts without deploying.

.EXAMPLE
    ./deploy.ps1 -ResourceGroupName "my-rg" -DataFactoryName "my-adf" -SubscriptionId "xxx"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $ResourceGroupName,

    [Parameter(Mandatory)]
    [string] $DataFactoryName,

    [Parameter(Mandatory)]
    [string] $SubscriptionId,

    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AdfApiVersion = '2018-06-01'
$BaseUri = "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.DataFactory/factories/$DataFactoryName"

function Get-AdfBearerToken {
    $tokenResult = az account get-access-token --resource 'https://management.azure.com' --query accessToken -o tsv
    if (-not $tokenResult) { throw "Failed to get Azure access token. Run 'az login' first." }
    return $tokenResult
}

function Invoke-AdfApi {
    param(
        [string] $Method,
        [string] $Path,
        [object] $Body,
        [string] $Token
    )
    $uri = "$BaseUri/$Path`?api-version=$AdfApiVersion"
    $headers = @{ Authorization = "Bearer $Token"; 'Content-Type' = 'application/json' }
    $bodyJson = $Body | ConvertTo-Json -Depth 50 -Compress

    Invoke-RestMethod -Method $Method -Uri $uri -Headers $headers -Body $bodyJson
}

function Deploy-Artefact {
    param(
        [string] $Type,    # 'pipelines', 'linkedservices', 'datasets'
        [string] $Name,
        [object] $Properties,
        [string] $Token
    )
    Write-Host "  Deploying $Type/$Name ... " -NoNewline
    if ($DryRun) {
        Write-Host "[DRY RUN]" -ForegroundColor Yellow
        return
    }
    try {
        Invoke-AdfApi -Method PUT -Path "$Type/$Name" -Body @{ properties = $Properties } -Token $Token | Out-Null
        Write-Host "OK" -ForegroundColor Green
    } catch {
        Write-Host "FAILED" -ForegroundColor Red
        Write-Error "  Error deploying $Type/$Name`: $_"
    }
}

# ─── Main ────────────────────────────────────────────────────────────────────

Write-Host "ADF Pipeline Framework Deployment"
Write-Host "  Factory:          $DataFactoryName"
Write-Host "  Resource Group:   $ResourceGroupName"
Write-Host "  Subscription:     $SubscriptionId"
if ($DryRun) { Write-Host "  Mode:             DRY RUN (no changes will be made)" -ForegroundColor Yellow }
Write-Host ""

$token = Get-AdfBearerToken

# Deploy linked service templates
$templateDir = Join-Path $PSScriptRoot '..' 'templates'
if (Test-Path $templateDir) {
    Write-Host "Deploying linked service templates..."
    Get-ChildItem $templateDir -Filter 'linked_service_*.json' | ForEach-Object {
        $artefact = Get-Content $_.FullName -Raw | ConvertFrom-Json
        Deploy-Artefact -Type 'linkedservices' -Name $artefact.name -Properties $artefact.properties -Token $token
    }

    Write-Host "Deploying dataset templates..."
    Get-ChildItem $templateDir -Filter 'dataset_*.json' | ForEach-Object {
        $artefact = Get-Content $_.FullName -Raw | ConvertFrom-Json
        Deploy-Artefact -Type 'datasets' -Name $artefact.name -Properties $artefact.properties -Token $token
    }
}

# Deploy pipelines (error handler first — others depend on it)
$pipelineDir = Join-Path $PSScriptRoot '..' 'pipelines'
Write-Host "Deploying pipelines..."

$priority = @('pl_error_handler', 'pl_audit_writer')
$allPipelines = Get-ChildItem $pipelineDir -Filter 'pl_*.json' | Sort-Object Name
$ordered = @()
foreach ($name in $priority) {
    $match = $allPipelines | Where-Object { $_.BaseName -eq $name }
    if ($match) { $ordered += $match }
}
$ordered += $allPipelines | Where-Object { $_.BaseName -notin $priority }

foreach ($file in $ordered) {
    $artefact = Get-Content $file.FullName -Raw | ConvertFrom-Json
    Deploy-Artefact -Type 'pipelines' -Name $artefact.name -Properties $artefact.properties -Token $token
}

Write-Host ""
Write-Host "Deployment complete." -ForegroundColor Green
