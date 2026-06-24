Set-StrictMode -Version Latest

function Resolve-MercadoStoreFiles {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("dgyz", "ms")]
        [string]$Store,

        [string]$ReportsRoot = ""
    )

    if ([string]::IsNullOrWhiteSpace($ReportsRoot)) {
        $ReportsRoot = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "ML_get_reports"
    }

    $root = (Resolve-Path -LiteralPath $ReportsRoot).Path
    switch ($Store) {
        "dgyz" {
            return [pscustomobject]@{
                Store = $Store
                Root = $root
                ConfigFile = Join-Path $root "mercado_app_config_DGYZ.json"
                TokenFile = Join-Path $root "mercado_tokens.json"
            }
        }
        "ms" {
            return [pscustomobject]@{
                Store = $Store
                Root = $root
                ConfigFile = Join-Path $root "mercado_app_config_ms.json"
                TokenFile = Join-Path $root "mercado_tokens_ms.json"
            }
        }
    }
}

function Read-MercadoTokenRecord {
    param([Parameter(Mandatory = $true)][string]$TokenFile)
    if (-not (Test-Path -LiteralPath $TokenFile)) {
        throw "Token file not found: $TokenFile"
    }

    $record = Get-Content -LiteralPath $TokenFile -Raw | ConvertFrom-Json
    if (-not $record.token.access_token) {
        throw "No access_token found in token file: $TokenFile"
    }
    return $record
}

function Test-MercadoTokenNeedsRefresh {
    param([Parameter(Mandatory = $true)]$TokenRecord)

    if (-not $TokenRecord.token.refresh_token) { return $false }
    if (-not $TokenRecord.received_at -or -not $TokenRecord.token.expires_in) { return $true }

    $received = [datetimeoffset]::Parse([string]$TokenRecord.received_at)
    $expiresAt = $received.AddSeconds([double]$TokenRecord.token.expires_in)
    return ([datetimeoffset]::Now -gt $expiresAt.AddMinutes(-10))
}

function Update-MercadoToken {
    param(
        [Parameter(Mandatory = $true)][string]$ConfigFile,
        [Parameter(Mandatory = $true)][string]$TokenFile
    )

    if (-not (Test-Path -LiteralPath $ConfigFile)) {
        throw "Config file not found: $ConfigFile"
    }

    $config = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
    $stored = Read-MercadoTokenRecord -TokenFile $TokenFile

    if (-not $stored.token.refresh_token) {
        throw "No refresh_token found in $TokenFile. Authorize the store again before creating shipments."
    }

    $body = @{
        grant_type = "refresh_token"
        client_id = $config.client_id
        client_secret = $config.client_secret
        refresh_token = $stored.token.refresh_token
    }

    $token = Invoke-RestMethod `
        -Method Post `
        -Uri "https://api.mercadolibre.com/oauth/token" `
        -ContentType "application/x-www-form-urlencoded" `
        -Body $body

    $record = [ordered]@{
        received_at = (Get-Date).ToString("o")
        token = $token
    }

    $record | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $TokenFile -Encoding UTF8
    return ($record | ConvertTo-Json -Depth 20 | ConvertFrom-Json)
}

function Get-MercadoAccessToken {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("dgyz", "ms")]
        [string]$Store,

        [string]$ReportsRoot = "",
        [switch]$NoRefresh
    )

    $files = Resolve-MercadoStoreFiles -Store $Store -ReportsRoot $ReportsRoot
    $record = Read-MercadoTokenRecord -TokenFile $files.TokenFile
    $refreshed = $false

    if (-not $NoRefresh -and (Test-MercadoTokenNeedsRefresh -TokenRecord $record)) {
        $record = Update-MercadoToken -ConfigFile $files.ConfigFile -TokenFile $files.TokenFile
        $refreshed = $true
    }

    return [pscustomobject]@{
        Store = $Store
        AccessToken = [string]$record.token.access_token
        UserId = $record.token.user_id
        Refreshed = $refreshed
        TokenFile = $files.TokenFile
        ConfigFile = $files.ConfigFile
    }
}

Export-ModuleMember -Function Get-MercadoAccessToken, Resolve-MercadoStoreFiles, Update-MercadoToken
