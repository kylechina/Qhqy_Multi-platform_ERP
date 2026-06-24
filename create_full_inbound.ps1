param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("dgyz", "ms")]
    [string]$Store,

    [Parameter(Mandatory = $true)]
    [string]$InputCsv,

    [string]$ReportsRoot = "",
    [int]$MaxWaitSeconds = 180,
    [int]$PollSeconds = 5,
    [switch]$DryRun,
    [switch]$NoRefresh
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot "lib\MercadoAuth.psm1") -Force

if ([string]::IsNullOrWhiteSpace($ReportsRoot)) {
    $ReportsRoot = Join-Path (Split-Path -Parent $PSScriptRoot) "ML_get_reports"
}

function New-OutputDirectory {
    $dir = Join-Path $PSScriptRoot "outputs"
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir | Out-Null
    }
    return $dir
}

function Read-InboundItems {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "InputCsv not found: $Path"
    }

    $rows = Import-Csv -LiteralPath $Path
    if (-not $rows -or $rows.Count -eq 0) {
        throw "InputCsv has no rows: $Path"
    }
    if ($rows.Count -gt 200) {
        throw "Mercado Libre allows up to 200 different user_product_id values per inbound creation request."
    }

    $items = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    foreach ($row in $rows) {
        $userProductId = [string]$row.user_product_id
        if ([string]::IsNullOrWhiteSpace($userProductId)) {
            throw "CSV column user_product_id is required."
        }
        $userProductId = $userProductId.Trim()
        if ($seen.ContainsKey($userProductId)) {
            throw "Duplicated user_product_id is not allowed by Mercado Libre: $userProductId"
        }
        $seen[$userProductId] = $true

        $quantity = 0
        if (-not [int]::TryParse([string]$row.quantity, [ref]$quantity) -or $quantity -le 0) {
            throw "quantity must be a positive integer for user_product_id: $userProductId"
        }

        $items.Add([ordered]@{
            user_product_id = $userProductId
            quantity = $quantity
        })
    }

    return ,$items
}

function Invoke-MercadoApi {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("GET", "POST")][string]$Method,
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$AccessToken,
        [object]$Body = $null
    )

    $headers = @{
        Authorization = "Bearer $AccessToken"
        Accept = "application/json"
    }

    try {
        if ($null -ne $Body) {
            $json = $Body | ConvertTo-Json -Depth 30
            return Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers -ContentType "application/json" -Body $json
        }

        return Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers
    }
    catch {
        $message = $_.Exception.Message
        if ($_.Exception.Response) {
            $stream = $_.Exception.Response.GetResponseStream()
            if ($stream) {
                $reader = New-Object IO.StreamReader($stream)
                $bodyText = $reader.ReadToEnd()
                if ($bodyText) { $message = "$message`n$bodyText" }
            }
        }
        throw $message
    }
}

function Get-ProcessId {
    param([Parameter(Mandatory = $true)]$Response)

    foreach ($name in @("process_id", "id")) {
        if ($Response.PSObject.Properties.Name -contains $name -and $Response.$name) {
            return [string]$Response.$name
        }
    }

    if ($Response.PSObject.Properties.Name -contains "data" -and $Response.data) {
        foreach ($name in @("process_id", "id")) {
            if ($Response.data.PSObject.Properties.Name -contains $name -and $Response.data.$name) {
                return [string]$Response.data.$name
            }
        }
    }

    return ""
}

function Wait-InboundCreation {
    param(
        [Parameter(Mandatory = $true)][string]$ProcessId,
        [Parameter(Mandatory = $true)][string]$AccessToken,
        [int]$MaxWaitSeconds,
        [int]$PollSeconds
    )

    $deadline = (Get-Date).AddSeconds($MaxWaitSeconds)
    $uri = "https://api.mercadolibre.com/marketplace/fbm/inbounds/process/$ProcessId"
    $last = $null

    while ((Get-Date) -le $deadline) {
        $last = Invoke-MercadoApi -Method GET -Uri $uri -AccessToken $AccessToken
        $status = ""
        if ($last.PSObject.Properties.Name -contains "status") { $status = [string]$last.status }

        Write-Host ("Creation process {0}: {1}" -f $ProcessId, $(if ($status) { $status } else { "received" }))

        if ($status -match "(?i)^(done|finished|success|created|completed)$") { return $last }
        if ($status -match "(?i)^(error|failed|fail|cancelled|canceled)$") { return $last }

        Start-Sleep -Seconds $PollSeconds
    }

    return $last
}

function Select-ResultFields {
    param($CreateResponse, $ProcessResponse)

    $source = if ($ProcessResponse) { $ProcessResponse } else { $CreateResponse }
    $inboundId = ""
    $link = ""
    $status = ""

    foreach ($obj in @($source, $source.data, $source.result)) {
        if (-not $obj) { continue }
        foreach ($name in @("inbound_id", "id")) {
            if ($obj.PSObject.Properties.Name -contains $name -and $obj.$name) { $inboundId = [string]$obj.$name }
        }
        foreach ($name in @("url", "link", "permalink")) {
            if ($obj.PSObject.Properties.Name -contains $name -and $obj.$name) { $link = [string]$obj.$name }
        }
        if ($obj.PSObject.Properties.Name -contains "links" -and $obj.links -and $obj.links.PSObject.Properties.Name -contains "self") {
            $link = [string]$obj.links.self
        }
        if ($obj.PSObject.Properties.Name -contains "status" -and $obj.status) { $status = [string]$obj.status }
    }

    [pscustomobject]@{
        status = $status
        inbound_id = $inboundId
        link = $link
    }
}

$items = Read-InboundItems -Path $InputCsv
$requestBody = [ordered]@{
    items = $items
}

$outDir = New-OutputDirectory
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$requestPath = Join-Path $outDir ("{0}-inbound-request-{1}.json" -f $Store, $stamp)
$requestBody | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $requestPath -Encoding UTF8

if ($DryRun) {
    [pscustomobject]@{
        dry_run = $true
        store = $Store
        item_count = $items.Count
        request_path = $requestPath
        request = $requestBody
    } | ConvertTo-Json -Depth 30
    exit 0
}

$auth = Get-MercadoAccessToken -Store $Store -ReportsRoot $ReportsRoot -NoRefresh:$NoRefresh
Write-Host ("Using store {0}; token refreshed: {1}" -f $Store, $auth.Refreshed)

$createUri = "https://api.mercadolibre.com/marketplace/fbm/inbounds"
$createResponse = Invoke-MercadoApi -Method POST -Uri $createUri -AccessToken $auth.AccessToken -Body $requestBody
$processId = Get-ProcessId -Response $createResponse

$processResponse = $null
if ($processId) {
    $processResponse = Wait-InboundCreation -ProcessId $processId -AccessToken $auth.AccessToken -MaxWaitSeconds $MaxWaitSeconds -PollSeconds $PollSeconds
}
else {
    Write-Warning "Create response did not include process_id. Saving raw response only."
}

$result = Select-ResultFields -CreateResponse $createResponse -ProcessResponse $processResponse
$responsePath = Join-Path $outDir ("{0}-inbound-response-{1}.json" -f $Store, $stamp)

[ordered]@{
    store = $Store
    created_at = (Get-Date).ToString("o")
    item_count = $items.Count
    process_id = $processId
    result = $result
    create_response = $createResponse
    process_response = $processResponse
    request_path = $requestPath
} | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $responsePath -Encoding UTF8

[pscustomobject]@{
    store = $Store
    item_count = $items.Count
    process_id = $processId
    status = $result.status
    inbound_id = $result.inbound_id
    link = $result.link
    response_path = $responsePath
} | ConvertTo-Json -Depth 20
