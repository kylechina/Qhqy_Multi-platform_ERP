param(
    [int]$Port = 8790,
    [string]$BindAddress = "127.0.0.1",
    [string]$ReportsRoot = (Join-Path (Split-Path -Parent $PSScriptRoot) "ML_get_reports"),
    [string]$WorkerJob = "",
    [string]$LookupWorkerJob = ""
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$PublicDir = Join-Path $PSScriptRoot "public"
$OutputDir = Join-Path $PSScriptRoot "outputs"
$CallbackScript = Join-Path $ReportsRoot "mercado_callback_server.ps1"
$StoreRegistryFile = Join-Path $PSScriptRoot "store_registry.json"
$BrowserSessionsFile = Join-Path $PSScriptRoot "browser_sessions.json"
$BrowserJobsDir = Join-Path $PSScriptRoot "browser_jobs"
$BrowserProfilesDir = Join-Path $PSScriptRoot "browser_profiles"
$AsyncJobsDir = Join-Path $PSScriptRoot "async_jobs"
$StockGridCacheDir = Join-Path $PSScriptRoot "stock_grid_cache"
$LookupResultCacheDir = Join-Path $PSScriptRoot "lookup_result_cache"
$ListingCategoryCacheDir = Join-Path $PSScriptRoot "listing_category_cache"
$MaterialTemplatePath = "D:\OneDrive\Desktop\美客多DGYZ+68658577+三脚架、沙发灯+6.9\美客多DGYZ+68658577 - 贴标明细.xlsx"
$SalesUnitPricePath = "D:\OneDrive\Desktop\美客多-sku销售单价.xlsx"
$ProductPackInfoPath = "D:\OneDrive\QY\产品\产品信息-亮哥6.17.xlsx"
$WalmartLabelSplitterExe = "D:\OneDrive\文档\walmart_shipment_create\LabelSplitterDesktop\bin\Release\net10.0-windows\win-x64\LabelSplitterDesktop.exe"
$WalmartConfigFile = Join-Path $PSScriptRoot "walmart_app_config.json"
$SharedProductDetailsDir = Join-Path $PSScriptRoot "shared_product_details"
$LingxingMcpUrl = "https://openmcp.lingxing.com/mcp-servers/lingxing-mcp/"
$LingxingMcpKey = [string]$env:LINGXING_MCP_KEY
$script:StockGridProductCache = @{}
$script:LookupResultMemoryCache = @{}
$script:InboundDetailsCache = @{}
$script:PlatformCacheSeconds = 21600
$script:StockGridProductCacheSeconds = $script:PlatformCacheSeconds
$script:LookupResultCacheSeconds = $script:PlatformCacheSeconds

$StoreFiles = @{
    dgyz = @{ config = "mercado_app_config_DGYZ.json"; token = "mercado_tokens.json"; label = "美客多-DGYZ" }
    ms = @{ config = "mercado_app_config_ms.json"; token = "mercado_tokens_ms.json"; label = "美客多-MS" }
}

function Initialize-StoreRegistry {
    if (-not (Test-Path -LiteralPath $StoreRegistryFile)) { return }
    try {
        $records = Get-Content -LiteralPath $StoreRegistryFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($record in @($records)) {
            $code = ([string]$record.code).Trim().ToLowerInvariant()
            if (-not $code) { continue }
            $script:StoreFiles[$code] = @{
                config = [string]$(if ($record.config) { $record.config } else { "mercado_app_config_$code.json" })
                token = [string]$(if ($record.token) { $record.token } else { "mercado_tokens_$code.json" })
                label = [string]$(if ($record.label) { $record.label } else { $code.ToUpperInvariant() })
            }
        }
    }
    catch {}
}

function Save-StoreRegistry {
    $records = foreach ($key in ($StoreFiles.Keys | Sort-Object)) {
        [pscustomobject]@{
            code = $key
            config = $StoreFiles[$key].config
            token = $StoreFiles[$key].token
            label = $StoreFiles[$key].label
        }
    }
    $records | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $StoreRegistryFile -Encoding UTF8
}

Initialize-StoreRegistry

function Send-Bytes {
    param($Response, [byte[]]$Bytes, [string]$ContentType = "application/octet-stream", [int]$Status = 200)
    $Response.StatusCode = $Status
    $Response.ContentType = $ContentType
    $Response.ContentLength64 = $Bytes.Length
    $Response.Headers.Add("Access-Control-Allow-Origin", "*")
    $Response.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $Response.OutputStream.Close()
}

function Send-Json {
    param($Response, $Object, [int]$Status = 200)
    $json = $Object | ConvertTo-Json -Depth 50
    Send-Bytes -Response $Response -Bytes ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType "application/json; charset=utf-8" -Status $Status
}

function Send-Text {
    param($Response, [string]$Text, [int]$Status = 200)
    Send-Bytes -Response $Response -Bytes ([Text.Encoding]::UTF8.GetBytes($Text)) -ContentType "text/plain; charset=utf-8" -Status $Status
}

function Get-MimeType {
    param([string]$Path)
    switch ([IO.Path]::GetExtension($Path).ToLowerInvariant()) {
        ".html" { "text/html; charset=utf-8" }
        ".css" { "text/css; charset=utf-8" }
        ".js" { "application/javascript; charset=utf-8" }
        ".json" { "application/json; charset=utf-8" }
        ".pdf" { "application/pdf" }
        ".xlsx" { "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }
        ".txt" { "text/plain; charset=utf-8" }
        default { "application/octet-stream" }
    }
}

function Read-BodyJson {
    param($Request)
    $reader = New-Object IO.StreamReader($Request.InputStream, [Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $text | ConvertFrom-Json
}

function Get-SharedProductDetailsPath {
    param([string]$Platform)
    $key = ([string]$Platform).Trim().ToLowerInvariant()
    if ($key -notin @("mercado", "walmart")) { throw "不支持的商品明细平台：$Platform" }
    if (-not (Test-Path -LiteralPath $SharedProductDetailsDir)) {
        New-Item -ItemType Directory -Path $SharedProductDetailsDir -Force | Out-Null
    }
    Join-Path $SharedProductDetailsDir "$key.json"
}

function Read-SharedProductDetails {
    param([string]$Platform)
    $path = Get-SharedProductDetailsPath $Platform
    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{ platform = $Platform; fileName = ""; headers = @(); rows = @(); updatedAt = $null }
    }
    Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Write-SharedProductDetails {
    param([string]$Platform, $Payload)
    $path = Get-SharedProductDetailsPath $Platform
    $rows = @($Payload.rows)
    if ($rows.Count -gt 100000) { throw "商品明细超过 100000 行，拒绝保存" }
    $record = [ordered]@{
        platform = ([string]$Platform).Trim().ToLowerInvariant()
        fileName = [string]$Payload.fileName
        headers = @($Payload.headers)
        rows = $rows
        updatedAt = (Get-Date).ToString("o")
    }
    $mutex = [Threading.Mutex]::new($false, "MLShipmentSharedProductDetails")
    try {
        if (-not $mutex.WaitOne(30000)) { throw "商品明细正被其他用户保存，请稍后重试" }
        $temp = "$path.$([guid]::NewGuid().ToString('N')).tmp"
        try {
            $record | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $temp -Encoding UTF8
            Move-Item -LiteralPath $temp -Destination $path -Force
        }
        finally {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        }
    }
    finally {
        try { $mutex.ReleaseMutex() } catch {}
        $mutex.Dispose()
    }
    [pscustomobject]$record
}

function Get-Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    if ($Object.PSObject.Properties.Name -contains $Name) { return $Object.$Name }
    return $null
}

function Get-StorePaths {
    param([string]$Store)
    $key = $Store.ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($key)) { throw "Unsupported store: $Store" }
    [pscustomobject]@{
        store = $key
        config_file = Join-Path $ReportsRoot $StoreFiles[$key].config
        token_file = Join-Path $ReportsRoot $StoreFiles[$key].token
    }
}

function Get-StoreLabel {
    param([string]$Store)
    $key = $Store.ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($key)) { return $Store }
    $paths = Get-StorePaths $key
    $config = Read-JsonFile $paths.config_file
    if ($config -and $config.store) { return [string]$config.store }
    $StoreFiles[$key].label
}

function Read-TokenRecord {
    param([string]$TokenFile)
    if (-not (Test-Path -LiteralPath $TokenFile)) { throw "Token file not found: $TokenFile" }
    $record = Get-Content -LiteralPath $TokenFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $record.token.access_token) { throw "No access_token in $TokenFile" }
    $record
}

function Test-NeedsRefresh {
    param($Record)
    if (-not $Record.token.refresh_token) { return $false }
    if (-not $Record.received_at -or -not $Record.token.expires_in) { return $true }
    $received = [datetimeoffset]::Parse([string]$Record.received_at)
    $expires = $received.AddSeconds([double]$Record.token.expires_in)
    [datetimeoffset]::Now -gt $expires.AddMinutes(-10)
}

function Update-Token {
    param([string]$ConfigFile, [string]$TokenFile, $Record)
    $config = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $body = @{
        grant_type = "refresh_token"
        client_id = $config.client_id
        client_secret = $config.client_secret
        refresh_token = $Record.token.refresh_token
    }
    $token = Invoke-RestMethod -Method Post -Uri "https://api.mercadolibre.com/oauth/token" -ContentType "application/x-www-form-urlencoded" -Body $body
    $updated = [ordered]@{ received_at = (Get-Date).ToString("o"); token = $token }
    $updated | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $TokenFile -Encoding UTF8
    $updated | ConvertTo-Json -Depth 20 | ConvertFrom-Json
}

function Get-Auth {
    param([string]$Store)
    $paths = Get-StorePaths $Store
    $record = Read-TokenRecord $paths.token_file
    $refreshed = $false
    if (Test-NeedsRefresh $record) {
        $record = Update-Token -ConfigFile $paths.config_file -TokenFile $paths.token_file -Record $record
        $refreshed = $true
    }
    [pscustomobject]@{
        store = $paths.store
        access_token = [string]$record.token.access_token
        user_id = $record.token.user_id
        refreshed = $refreshed
    }
}

function Get-StoreUserId {
    param([string]$Store)
    $paths = Get-StorePaths $Store
    $record = Read-TokenRecord $paths.token_file
    if ($record -and $record.token -and $record.token.user_id) { return [string]$record.token.user_id }
    return ""
}

function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null }
}

function Read-BrowserSessions {
    $record = Read-JsonFile $BrowserSessionsFile
    if ($record) { return $record }
    [pscustomobject]@{}
}

function Save-BrowserSessions {
    param($Sessions)
    $Sessions | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $BrowserSessionsFile -Encoding UTF8
}

function Get-BrowserSession {
    param([string]$Store)
    $sessions = Read-BrowserSessions
    if ($sessions.PSObject.Properties.Name -contains $Store) { return $sessions.$Store }
    return $null
}

function Test-HasCookieHeader {
    param($Session)
    [bool]($Session -and ($Session.cookie_header -or $Session.cookie_items))
}

function Get-CookieSummary {
    param([string]$CookieHeader)
    if ([string]::IsNullOrWhiteSpace($CookieHeader)) { return "" }
    $names = @($CookieHeader -split ";" | ForEach-Object {
        $part = [string]$_
        if ($part -match "^\s*([^=\s]+)=") { $matches[1] }
    } | Where-Object { $_ } | Select-Object -First 8)
    if (-not $names.Count) { return "" }
    ($names -join ", ") + $(if (($CookieHeader -split ";").Count -gt $names.Count) { "..." } else { "" })
}

function Get-CookieHeaderFromText {
    param([string]$Text)
    $raw = [string]$Text
    if ([string]::IsNullOrWhiteSpace($raw)) { throw "请粘贴 Cookie Header 或 Copy as cURL 内容" }
    $patterns = @(
        "(?is)(?:--cookie|-b)\s+['""]([^'""]+)['""]",
        "(?is)-H\s+['""]Cookie:\s*([^'""]+)['""]",
        "(?im)^\s*Cookie:\s*(.+)$"
    )
    foreach ($pattern in $patterns) {
        $m = [regex]::Match($raw, $pattern)
        if ($m.Success) { return $m.Groups[1].Value.Trim() }
    }
    if ($raw -match "=" -and $raw -match ";") { return $raw.Trim() }
    throw "没有识别到 Cookie。请在 Mercado 后台请求上使用 Copy as cURL，或复制 Request Headers 里的 Cookie 行。"
}

function Save-BackendCookie {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $cookie = Get-CookieHeaderFromText ([string]$Payload.cookie)
    $cookieItems = @()
    if ($Payload.PSObject.Properties.Name -contains "cookies") { $cookieItems = @($Payload.cookies) }
    $sessions = Read-BrowserSessions
    $map = [ordered]@{}
    foreach ($prop in $sessions.PSObject.Properties) { $map[$prop.Name] = $prop.Value }
    $existing = if ($map.Contains($code)) { $map[$code] } else { [pscustomobject]@{} }
    $map[$code] = [ordered]@{
        store = $code
        store_label = Get-StoreLabel $code
        user_id = if ($existing.user_id) { [string]$existing.user_id } else { "" }
        page_url = if ($existing.page_url) { [string]$existing.page_url } else { "" }
        title = if ($existing.title) { [string]$existing.title } else { "" }
        host = "global-selling.mercadolibre.com"
        detected_at = if ($existing.detected_at) { [string]$existing.detected_at } else { "" }
        bound_at = if ($existing.bound_at) { [string]$existing.bound_at } else { "" }
        cookie_header = $cookie
        cookie_items = $cookieItems
        cookie_saved_at = (Get-Date).ToString("o")
        cookie_summary = Get-CookieSummary $cookie
    }
    Save-BrowserSessions ([pscustomobject]$map)
    [pscustomobject]@{ ok = $true; store = $code; cookie_saved_at = $map[$code].cookie_saved_at; cookie_summary = $map[$code].cookie_summary }
}

function New-MercadoWebRequestSession {
    param($BrowserSession)
    $webSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    if ($BrowserSession -and $BrowserSession.cookie_items) {
        foreach ($item in @($BrowserSession.cookie_items)) {
            try {
                $name = [string]$item.name
                $value = [string]$item.value
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                $path = if ($item.path) { [string]$item.path } else { "/" }
                $domain = ([string]$item.domain).Trim()
                if ([string]::IsNullOrWhiteSpace($domain)) { continue }
                $domain = $domain.TrimStart(".")
                $cookie = New-Object System.Net.Cookie($name, $value, $path, $domain)
                if ($item.secure) { $cookie.Secure = $true }
                if ($item.httpOnly) { $cookie.HttpOnly = $true }
                $webSession.Cookies.Add($cookie)
            }
            catch {}
        }
    }
    $webSession
}

function Clear-BackendCookie {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $sessions = Read-BrowserSessions
    $map = [ordered]@{}
    foreach ($prop in $sessions.PSObject.Properties) { $map[$prop.Name] = $prop.Value }
    if ($map.Contains($code)) { $map.Remove($code) }
    Save-BrowserSessions ([pscustomobject]$map)
    [pscustomobject]@{ ok = $true; store = $code; storeLabel = Get-StoreLabel $code }
}

function Test-BackendCookie {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $session = Get-BrowserSession $code
    if (-not (Test-HasCookieHeader $session)) { throw "$(Get-StoreLabel $code) 尚未导入后台 Cookie" }
    $csrf = Get-GlobalSellingCsrfToken -Store $code -Session $session
    [pscustomobject]@{
        ok = $true
        store = $code
        storeLabel = Get-StoreLabel $code
        cookie_saved_at = [string]$session.cookie_saved_at
        cookie_summary = [string]$session.cookie_summary
        csrf = if ($csrf) { "已获取" } else { "未获取" }
    }
}

function Get-StoreDebugPort {
    param([string]$Store)
    $base = 9330
    $keys = @($StoreFiles.Keys | Sort-Object)
    $idx = [array]::IndexOf($keys, $Store)
    if ($idx -lt 0) { $idx = 9 }
    $base + $idx + 1
}

function Find-BrowserExe {
    $candidates = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "$env:ProgramFiles(x86)\Google\Chrome\Application\chrome.exe",
        "$env:LocalAppData\Google\Chrome\Application\chrome.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles(x86)\Microsoft\Edge\Application\msedge.exe"
    )
    foreach ($path in $candidates) {
        if ($path -and (Test-Path -LiteralPath $path)) { return $path }
    }
    throw "未找到 Chrome 或 Edge"
}

function Open-CookieBrowser {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    if (-not (Test-Path -LiteralPath $BrowserProfilesDir)) { New-Item -ItemType Directory -Path $BrowserProfilesDir | Out-Null }
    $profile = Join-Path $BrowserProfilesDir $code
    if (-not (Test-Path -LiteralPath $profile)) { New-Item -ItemType Directory -Path $profile | Out-Null }
    $port = Get-StoreDebugPort $code
    $browser = Find-BrowserExe
    Start-Process -FilePath $browser -ArgumentList @(
        "--remote-debugging-port=$port",
        "--user-data-dir=$profile",
        "--no-first-run",
        "--new-window",
        "https://global-selling.mercadolibre.com/shipping/inbounds"
    ) | Out-Null
    [pscustomobject]@{ ok = $true; store = $code; storeLabel = Get-StoreLabel $code; port = $port; profile = $profile }
}

function Invoke-CdpCommand {
    param([string]$WebSocketUrl, [string]$Method, $Params = $null)
    Add-Type -AssemblyName System.Net.WebSockets.Client
    $ws = [System.Net.WebSockets.ClientWebSocket]::new()
    $ct = [Threading.CancellationToken]::None
    $ws.ConnectAsync([Uri]$WebSocketUrl, $ct).GetAwaiter().GetResult()
    try {
        $payload = [ordered]@{ id = 1; method = $Method }
        if ($null -ne $Params) { $payload.params = $Params }
        $json = $payload | ConvertTo-Json -Depth 20 -Compress
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        $ws.SendAsync([ArraySegment[byte]]::new($bytes), [Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).GetAwaiter().GetResult()
        $buffer = New-Object byte[] 1048576
        $ms = [IO.MemoryStream]::new()
        do {
            $result = $ws.ReceiveAsync([ArraySegment[byte]]::new($buffer), $ct).GetAwaiter().GetResult()
            if ($result.Count -gt 0) { $ms.Write($buffer, 0, $result.Count) }
        } while (-not $result.EndOfMessage)
        $text = [Text.Encoding]::UTF8.GetString($ms.ToArray())
        $obj = $text | ConvertFrom-Json
        if ($obj.error) { throw ($obj.error | ConvertTo-Json -Compress) }
        $obj
    }
    finally {
        try { $ws.CloseAsync([Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "done", $ct).GetAwaiter().GetResult() } catch {}
        $ws.Dispose()
    }
}

function Save-BackendCookieFromBrowser {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $port = Get-StoreDebugPort $code
    $tabs = Invoke-RestMethod -Method Get -Uri "http://127.0.0.1:$port/json/list"
    $tab = @($tabs | Where-Object { $_.url -like "https://global-selling.mercadolibre.com/*" -and $_.webSocketDebuggerUrl } | Select-Object -First 1)
    if (-not $tab) { throw '没有找到该店铺的 Mercado 后台标签页，请先点击“打开Cookie浏览器”并登录/打开后台页面' }
    $reply = Invoke-CdpCommand -WebSocketUrl ([string]$tab.webSocketDebuggerUrl) -Method "Network.getAllCookies"
    $cookies = @($reply.result.cookies | Where-Object { $_.domain -match "mercadolibre\.com$" -or $_.domain -match "global-selling\.mercadolibre\.com$" })
    if (-not $cookies.Count) { throw "没有读取到 Mercado Cookie，请确认浏览器已登录" }
    $cookieHeader = ($cookies | Sort-Object -Property name -Unique | ForEach-Object { "$($_.name)=$($_.value)" }) -join "; "
    Save-BackendCookie ([pscustomobject]@{ code = $code; cookie = $cookieHeader })
}

function Get-AccountSettings {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($code in ($StoreFiles.Keys | Sort-Object)) {
        $paths = Get-StorePaths $code
        $config = Read-JsonFile $paths.config_file
        $tokenRecord = Read-JsonFile $paths.token_file
        $token = if ($tokenRecord -and $tokenRecord.token) { $tokenRecord.token } else { $null }
        $browserSession = Get-BrowserSession $code
        $items.Add([pscustomobject]@{
            code = $code
            store = Get-StoreLabel $code
            config_file = $paths.config_file
            token_file = $paths.token_file
            client_id = if ($config -and $config.client_id) { [string]$config.client_id } else { "" }
            redirect_uri = if ($config -and $config.redirect_uri) { [string]$config.redirect_uri } else { "" }
            has_config = [bool]$config
            has_token = [bool]$token
            has_refresh_token = [bool]($token -and $token.refresh_token)
            user_id = if ($token -and $token.user_id) { [string]$token.user_id } else { "" }
            authorized_at = if ($tokenRecord -and $tokenRecord.received_at) { [string]$tokenRecord.received_at } else { "" }
            status = if (-not $config) { "未配置App" } elseif (-not $token) { "未授权" } elseif (-not $token.refresh_token) { "缺少Refresh Token" } else { "已授权" }
            browser_status = if (Test-HasCookieHeader $browserSession) { "Cookie已导入" } elseif ($browserSession) { "已绑定" } else { "未绑定" }
            browser_bound_at = if ($browserSession -and $browserSession.bound_at) { [string]$browserSession.bound_at } else { "" }
            browser_user_id = if ($browserSession -and $browserSession.user_id) { [string]$browserSession.user_id } else { "" }
            browser_url = if ($browserSession -and $browserSession.page_url) { [string]$browserSession.page_url } else { "" }
            cookie_saved_at = if ($browserSession -and $browserSession.cookie_saved_at) { [string]$browserSession.cookie_saved_at } else { "" }
            cookie_summary = if ($browserSession -and $browserSession.cookie_summary) { [string]$browserSession.cookie_summary } else { "" }
        }) | Out-Null
    }
    $items.ToArray()
}

function Save-AccountConfig {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    $paths = Get-StorePaths $code
    if ([string]::IsNullOrWhiteSpace([string]$Payload.client_id)) { throw "Client ID 不能为空" }
    if ([string]::IsNullOrWhiteSpace([string]$Payload.redirect_uri)) { throw "Redirect URI 不能为空" }
    $existing = Read-JsonFile $paths.config_file
    $clientSecret = [string]$Payload.client_secret
    if ([string]::IsNullOrWhiteSpace($clientSecret) -and $existing -and $existing.client_secret) {
        $clientSecret = [string]$existing.client_secret
    }
    if ([string]::IsNullOrWhiteSpace($clientSecret)) { throw "Client Secret 不能为空" }
    $storeName = [string]$Payload.store
    if ([string]::IsNullOrWhiteSpace($storeName)) { $storeName = Get-StoreLabel $code }
    $script:StoreFiles[$code].label = $storeName
    Save-StoreRegistry
    [ordered]@{
        client_id = [string]$Payload.client_id
        client_secret = $clientSecret
        redirect_uri = [string]$Payload.redirect_uri
        store = $storeName
        updated_at = (Get-Date).ToString("o")
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $paths.config_file -Encoding UTF8
    [pscustomobject]@{ ok = $true; file = $paths.config_file }
}

function Add-AccountStore {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($code)) { throw "店铺代码不能为空" }
    if ($code -notmatch "^[a-z0-9_-]{2,32}$") { throw "店铺代码只能使用 2-32 位字母、数字、下划线或横线" }
    if ($StoreFiles.ContainsKey($code)) { throw "店铺代码已存在：$code" }
    $label = [string]$Payload.store
    if ([string]::IsNullOrWhiteSpace($label)) { $label = $code.ToUpperInvariant() }
    $script:StoreFiles[$code] = @{
        config = "mercado_app_config_$code.json"
        token = "mercado_tokens_$code.json"
        label = $label
    }
    Save-StoreRegistry
    [pscustomobject]@{ ok = $true; code = $code; store = $label }
}

function ConvertTo-Base64Url {
    param([byte[]]$Bytes)
    [Convert]::ToBase64String($Bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
}

function New-PkceState {
    param([string]$Store, $Config, [string]$TokenFile)
    $random = New-Object byte[] 48
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($random) } finally { $rng.Dispose() }
    $verifier = ConvertTo-Base64Url $random
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($verifier)) } finally { $sha.Dispose() }
    $challenge = ConvertTo-Base64Url $hash
    $stateBytes = New-Object byte[] 18
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($stateBytes) } finally { $rng.Dispose() }
    $state = ConvertTo-Base64Url $stateBytes
    $pkceFile = "$TokenFile.pkce.json"

    [ordered]@{
        store = $Store
        state = $state
        code_verifier = $verifier
        code_challenge = $challenge
        code_challenge_method = "S256"
        client_id = [string]$Config.client_id
        redirect_uri = [string]$Config.redirect_uri
        created_at = (Get-Date).ToString("o")
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $pkceFile -Encoding UTF8

    [pscustomobject]@{
        file = $pkceFile
        state = $state
        challenge = $challenge
        method = "S256"
    }
}

function Get-AuthorizationUrl {
    param($Payload)
    $paths = Get-StorePaths ([string]$Payload.code)
    $config = Read-JsonFile $paths.config_file
    if (-not $config -or -not $config.client_id -or -not $config.client_secret -or -not $config.redirect_uri) {
        throw "请先配置 $($Payload.code) 的 Client ID、Client Secret 和 Redirect URI"
    }
    if (-not (Test-Path -LiteralPath $CallbackScript)) { throw "找不到回调服务脚本：$CallbackScript" }

    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -like "*mercado_callback_server.ps1*" } |
        ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } catch {} }

    Start-Process -FilePath "powershell.exe" -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$CallbackScript`"",
        "-Port", "3000",
        "-ConfigFile", "`"$($paths.config_file)`"",
        "-TokenFile", "`"$($paths.token_file)`""
    ) | Out-Null

    $pkce = New-PkceState -Store ([string]$Payload.code) -Config $config -TokenFile $paths.token_file
    $redirect = [Uri]::EscapeDataString([string]$config.redirect_uri)
    $scope = [Uri]::EscapeDataString("offline_access read write")
    $challenge = [Uri]::EscapeDataString($pkce.challenge)
    $state = [Uri]::EscapeDataString($pkce.state)
    $url = "https://global-selling.mercadolibre.com/authorization?response_type=code&client_id=$($config.client_id)&redirect_uri=$redirect&scope=$scope&code_challenge=$challenge&code_challenge_method=$($pkce.method)&state=$state"
    [pscustomobject]@{
        ok = $true
        code = $Payload.code
        store = Get-StoreLabel ([string]$Payload.code)
        callback_port = 3000
        pkce = $true
        url = $url
    }
}

function Get-BrowserBindBookmarklet {
    param($Payload)
    $code = ([string]$Payload.code).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $script = @"
(function(){
var store='$code';
function uid(t){var ps=[/"user_id"\s*:\s*"?(\d+)"?/i,/"userId"\s*:\s*"?(\d+)"?/i,/"callerId"\s*:\s*"?(\d+)"?/i,/"id"\s*:\s*"?(\d{6,})"?/i];for(var i=0;i<ps.length;i++){var m=ps[i].exec(t||'');if(m)return m[1];}return '';}
function msg(t){try{var d=document.createElement('div');d.textContent=t;d.style.cssText='position:fixed;z-index:2147483647;right:16px;top:16px;padding:10px 14px;background:#123026;color:#fff;border-radius:6px;font:14px Arial;box-shadow:0 10px 28px rgba(0,0,0,.22)';document.body.appendChild(d);setTimeout(function(){d.remove()},4200);}catch(e){alert(t);}}
if(!/global-selling\.mercadolibre\.com$/i.test(location.hostname)){alert('请先打开 Mercado Global Selling 后台页面再执行');return;}
var h='';try{h=document.documentElement.innerHTML.slice(0,200000);}catch(e){}
var ck='';try{ck=document.cookie||'';}catch(e){}
var payload={store:store,user_id:uid(h),page_url:location.href,title:document.title||'',host:location.host,detected_at:new Date().toISOString(),cookie:ck};
var body=JSON.stringify(payload);
function done(){msg('绑定成功：'+store+(ck?'，已尝试读取Cookie':'，当前页面Cookie不可读或为空'));}
try{
 if(navigator.sendBeacon){navigator.sendBeacon('http://127.0.0.1:$Port/api/browser-session/bind',new Blob([body],{type:'text/plain'}));done();}
 else{fetch('http://127.0.0.1:$Port/api/browser-session/bind',{method:'POST',headers:{'Content-Type':'text/plain'},body:body,keepalive:true,mode:'no-cors'});done();}
}catch(e){msg('绑定发送失败：'+e.message);}
})();
"@
    $script = ($script -replace "\r?\n", "")
    [pscustomobject]@{
        ok = $true
        code = $code
        store = Get-StoreLabel $code
        bookmarklet = "javascript:$script"
    }
}

function Get-BrowserBindScript {
    param([string]$Store)
    $code = ([string]$Store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { $code = "" }
    $escapedCode = $code.Replace("\", "\\").Replace("'", "\'")
@"
(function(){
  var store = '$escapedCode';
  function pickUserId(text) {
    var patterns = [
      /"user_id"\s*:\s*"?(\d+)"?/i,
      /"userId"\s*:\s*"?(\d+)"?/i,
      /"callerId"\s*:\s*"?(\d+)"?/i,
      /"raw"\s*:\s*\{[^}]*"id"\s*:\s*"?(\d+)"?/i
    ];
    for (var i = 0; i < patterns.length; i++) {
      var match = patterns[i].exec(text || '');
      if (match) return match[1];
    }
    return '';
  }
  function notice(text) {
    try {
      var box = document.createElement('div');
      box.textContent = text;
      box.style.cssText = 'position:fixed;z-index:2147483647;right:18px;top:18px;padding:10px 14px;background:#123026;color:white;border-radius:6px;font:14px Arial,sans-serif;box-shadow:0 10px 28px rgba(0,0,0,.22)';
      document.body.appendChild(box);
      setTimeout(function(){ box.remove(); }, 3200);
    } catch(e) {}
  }
  if (!/global-selling\.mercadolibre\.com$/i.test(location.hostname)) {
    notice('请先在 Mercado Libre Global Selling 后台页面执行绑定脚本');
    return;
  }
  var html = '';
  try { html = document.documentElement.innerHTML.slice(0, 250000); } catch(e) {}
  var payload = {
    store: store,
    page_url: location.href,
    title: document.title || '',
    user_id: pickUserId(html),
    host: location.host,
    detected_at: new Date().toISOString(),
    cookie: (function(){ try { return document.cookie || ''; } catch(e) { return ''; } })()
  };
  var body = JSON.stringify(payload);
  try {
    if (navigator.sendBeacon) {
      navigator.sendBeacon('http://127.0.0.1:$Port/api/browser-session/bind', new Blob([body], { type: 'text/plain' }));
    } else {
      fetch('http://127.0.0.1:$Port/api/browser-session/bind', { method: 'POST', headers: { 'Content-Type': 'text/plain' }, body: body, keepalive: true, mode: 'no-cors' });
    }
    notice('已发送后台登录态绑定' + (payload.cookie ? '，已尝试读取Cookie' : '，当前页面Cookie不可读或为空'));
  } catch (e) {
    notice('绑定发送失败：' + e.message);
  }
})();
"@
}

function Save-BrowserSessionBinding {
    param($Payload)
    $code = ([string]$Payload.store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($code)) { throw "Unsupported store: $code" }
    $sessions = Read-BrowserSessions
    $map = [ordered]@{}
    foreach ($prop in $sessions.PSObject.Properties) { $map[$prop.Name] = $prop.Value }
    $existing = if ($map.Contains($code)) { $map[$code] } else { [pscustomobject]@{} }
    $cookie = [string]$Payload.cookie
    $cookieHeader = if (-not [string]::IsNullOrWhiteSpace($cookie)) { $cookie } elseif ($existing.cookie_header) { [string]$existing.cookie_header } else { "" }
    $cookieSavedAt = if (-not [string]::IsNullOrWhiteSpace($cookie)) { (Get-Date).ToString("o") } elseif ($existing.cookie_saved_at) { [string]$existing.cookie_saved_at } else { "" }
    $map[$code] = [ordered]@{
        store = $code
        store_label = Get-StoreLabel $code
        user_id = [string]$Payload.user_id
        page_url = [string]$Payload.page_url
        title = [string]$Payload.title
        host = [string]$Payload.host
        detected_at = [string]$Payload.detected_at
        bound_at = (Get-Date).ToString("o")
        cookie_header = $cookieHeader
        cookie_saved_at = $cookieSavedAt
        cookie_summary = Get-CookieSummary $cookieHeader
    }
    Save-BrowserSessions ([pscustomobject]$map)
    [pscustomobject]@{ ok = $true; store = $code; user_id = [string]$Payload.user_id }
}

function Save-BrowserSessionBindingFromQuery {
    param($Query)
    $payload = [pscustomobject]@{
        store = [string]$Query["store"]
        user_id = [string]$Query["user_id"]
        page_url = [string]$Query["page_url"]
        title = [string]$Query["title"]
        host = [string]$Query["host"]
        detected_at = (Get-Date).ToString("o")
    }
    Save-BrowserSessionBinding $payload | Out-Null
}

function Send-TransparentPixel {
    param($Response)
    $bytes = [Convert]::FromBase64String("R0lGODlhAQABAPAAAP///wAAACH5BAAAAAAALAAAAAABAAEAAAICRAEAOw==")
    Send-Bytes -Response $Response -Bytes $bytes -ContentType "image/gif"
}

function Get-NextInboundDateId {
    $today = Get-Date
    $daysUntilMonday = (([int][DayOfWeek]::Monday - [int]$today.DayOfWeek + 7) % 7)
    if ($daysUntilMonday -eq 0) { $daysUntilMonday = 7 }
    $from = $today.Date.AddDays($daysUntilMonday)
    $to = $from.AddDays(6)
    "{0}-{1}" -f $from.ToString("yyyyMMdd"), $to.ToString("yyyyMMdd")
}

function Get-TraceabilityDates {
    $estimated = (Get-Date).Date.AddMonths(4)
    $base = $estimated.AddDays(14)
    $daysUntilSunday = (([int][DayOfWeek]::Sunday - [int]$base.DayOfWeek + 7) % 7)
    $arrivalFrom = $base.AddDays($daysUntilSunday)
    $arrivalTo = $arrivalFrom.AddDays(6)
    [pscustomobject]@{
        estimated_date = $estimated.ToString("yyyy-MM-ddT00:00:00.000Z")
        arrival_date_from = $arrivalFrom.ToString("yyyy-MM-ddT00:00:00.000Z")
        arrival_date_to = $arrivalTo.ToString("yyyy-MM-ddT00:00:00.000Z")
    }
}

function Ensure-BrowserJobsDir {
    if (-not (Test-Path -LiteralPath $BrowserJobsDir)) { New-Item -ItemType Directory -Path $BrowserJobsDir | Out-Null }
}

function Get-BrowserJobPath {
    param([string]$JobId)
    Ensure-BrowserJobsDir
    Join-Path $BrowserJobsDir "$JobId.json"
}

function ConvertTo-JsText {
    param([string]$Text)
    ([string]$Text).Replace("\", "\\").Replace("'", "\'").Replace("`r", "").Replace("`n", " ")
}

function Get-BrowserFlowBookmarklet {
    param([string]$JobId)
    $job = ConvertTo-JsText $JobId
    $base = "http://127.0.0.1:$Port"
    $script = @"
(async function(){
const L='$base',J='$job';
function toast(t){try{let d=document.createElement('div');d.textContent=t;d.style.cssText='position:fixed;z-index:2147483647;right:16px;top:16px;max-width:520px;padding:10px 14px;background:#123026;color:#fff;border-radius:6px;font:14px Arial;box-shadow:0 10px 28px rgba(0,0,0,.22)';document.body.appendChild(d);setTimeout(()=>d.remove(),4200)}catch(e){alert(t)}}
async function local(path,obj){try{await fetch(L+path,{method:'POST',headers:{'Content-Type':'text/plain'},body:JSON.stringify(obj),keepalive:true})}catch(e){}}
async function report(stage,data){await local('/api/browser-flow/result',{jobId:J,stage:stage,data:data,at:new Date().toISOString(),page:location.href})}
function filename(res,def){let h=res.headers.get('content-disposition')||'',m=/filename="?([^";]+)"?/i.exec(h);return m?m[1]:def}
async function download(res,name){let b=await res.blob(),a=document.createElement('a');a.href=URL.createObjectURL(b);a.download=name;document.body.appendChild(a);a.click();setTimeout(()=>{URL.revokeObjectURL(a.href);a.remove()},1000)}
async function jfetch(url,opt){let r=await fetch(url,opt);let txt=await r.text(),data=null;try{data=txt?JSON.parse(txt):{}}catch(e){}if(!r.ok)throw new Error((opt&&opt.method||'GET')+' '+url+' '+r.status+' '+txt.slice(0,500));return {r,txt,data:data||{}}}
function findId(text){let m=/inbounds?\/(\d+)/.exec(text||'');return m?m[1]:''}
if(!/global-selling\.mercadolibre\.com$/i.test(location.hostname)){alert('请先打开 Mercado Global Selling 后台页面再执行');return}
toast('开始执行货件任务 '+J);
let job=await (await fetch(L+'/api/browser-flow/job?id='+encodeURIComponent(J))).json();
await report('job_loaded',{store:job.store,groups:job.groups.length});
for(const g of job.groups){
  try{
    toast('创建货件：'+g.shipmentName);
    let units=g.items.map(it=>({id:it.user_product_id,shipmentUnits:Number(it.quantity),fcVirtual:{segment:'totable'},starProduct:false,suggestedQuantity:String(it.quantity),isSuper:false,isStarProduct:false,recommendedQuantity:null,benefitId:'-',stockLevel:'-'}));
    let planBody={estimatedDateId:job.estimatedDateId,planType:'custom',units};
    let p=await jfetch('/stock-management/shipment-planning/api/main/plan-validation',{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify(planBody)});
    let redirect=p.data.redirectUrl||p.data.redirect_url||p.data.data?.redirectUrl||'';
    let planId=(/plans\/(\d+)/.exec(redirect)||[])[1]||p.data.planId||p.data.id||'';
    await report('plan_created',{shipmentName:g.shipmentName,planId,redirect,response:p.data});
    if(!planId)throw new Error('未识别到 planId：'+JSON.stringify(p.data).slice(0,500));
    let ib=await jfetch('/api/shipping/plans/'+planId+'/inbounds',{method:'GET',headers:{'Accept':'application/json, text/plain, */*'}});
    let inboundId=ib.data.inbound_id||ib.data.inboundId||ib.data.id||findId(ib.txt)||findId(JSON.stringify(ib.data));
    if(!inboundId && ib.data.redirectUrl) inboundId=findId(ib.data.redirectUrl);
    await report('inbound_created',{shipmentName:g.shipmentName,planId,inboundId,response:ib.data});
    if(!inboundId)throw new Error('未识别到 inboundId：'+ib.txt.slice(0,500));
    await jfetch('/api/shipping/inbounds/'+inboundId+'/hub-v2/change-inbound-name',{method:'PUT',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({name:g.shipmentName})});
    const trackingId=job.traceability.tracking_id||String(inboundId);
    await jfetch('/shipping/inbounds/'+inboundId+'/cbt/traceability/api/validations',{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({tracking:{id:trackingId,document_type:job.traceability.tracking_doc_type}})});
    await jfetch('/shipping/inbounds/'+inboundId+'/cbt/traceability/api/confirm/'+inboundId,{method:'POST',headers:{'Accept':'application/json, text/plain, */*'}});
    await jfetch('/shipping/inbounds/'+inboundId+'/cbt/traceability/api/save/'+inboundId,{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({...job.traceability,tracking_id:trackingId,inbound_id:Number(inboundId)})});
    await jfetch('/api/shipping/inbounds/'+inboundId+'/labeling/post-condition',{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({clean_errors:true})});
    for(const it of g.items){let lr=await fetch('/api/shipping/inbounds/'+inboundId+'/labeling/inventory/'+encodeURIComponent(it.user_product_id)+'?printer_type=pdf&quantity='+encodeURIComponent(it.quantity)+'&label_size=6_x_4&locale=en-US&source=front&columns=1',{headers:{'Accept':'application/json, text/plain, */*'}});if(!lr.ok)throw new Error('下载产品标签失败 '+lr.status);await download(lr,filename(lr,'Product-labels-'+it.user_product_id+'.pdf'))}
    let vr=await fetch('/api/shipping/inbounds/'+inboundId+'/volumes/volumes',{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({type:'volume',from:1,label_size:'10_x_10',printer_type:'zpl2',quantity:Number(g.boxes||1)})});if(!vr.ok)throw new Error('下载箱标失败 '+vr.status);await download(vr,filename(vr,'Envio-'+inboundId+'-volumes.txt'));
    await jfetch('/api/shipping/inbounds/'+inboundId+'/volumes/volumes',{method:'PUT',headers:{'Content-Type':'application/json','Accept':'application/json, text/plain, */*'},body:JSON.stringify({declared_volumes_quantity:Number(g.boxes||1),declared_pallet_mono_sku_quantity:null,declared_pallet_multi_sku_quantity:null,declared_volumes_pallet_multi_quantity:null,declared_fragile_volumes_quantity:0})});
    await report('done',{shipmentName:g.shipmentName,planId,inboundId});
    toast('完成：'+g.shipmentName+' inbound '+inboundId);
  }catch(e){await report('error',{shipmentName:g.shipmentName,error:String(e.message||e)});toast('失败：'+g.shipmentName+' '+(e.message||e));}
}
})();
"@
    "javascript:" + (($script -replace "\r?\n", " ") -replace "\s{2,}", " ")
}

function New-BrowserFlowJobs {
    param($Payload)
    Ensure-BrowserJobsDir
    $estimatedDateId = if ($Payload.estimatedDateId) { [string]$Payload.estimatedDateId } else { Get-NextInboundDateId }
    $byStore = [ordered]@{}
    foreach ($group in @($Payload.groups)) {
        $store = ([string]$group.store).Trim().ToLowerInvariant()
        if (-not $StoreFiles.ContainsKey($store)) { throw "Unsupported store: $store" }
        if (-not (Get-BrowserSession $store)) { throw "$(Get-StoreLabel $store) 后台登录态未绑定" }
        if (-not $byStore.Contains($store)) { $byStore[$store] = New-Object System.Collections.Generic.List[object] }
        $items = @($group.items | ForEach-Object {
            [ordered]@{ user_product_id = [string]$_.user_product_id; quantity = [int]$_.quantity }
        })
        $boxes = 0
        foreach ($row in @($group.rows)) { $boxes += [int]$(if ($row."箱数") { $row."箱数" } else { 0 }) }
        if ($boxes -le 0 -and $group.boxes) { $boxes = [int]$group.boxes }
        if ($boxes -le 0) { $boxes = 1 }
        $byStore[$store].Add([ordered]@{
            shipmentName = [string]$group.shipmentName
            totalQty = [int]$group.totalQty
            boxes = $boxes
            items = $items
        }) | Out-Null
    }

    $jobs = foreach ($store in $byStore.Keys) {
        $jobId = [guid]::NewGuid().ToString("N")
        $traceDates = Get-TraceabilityDates
        $job = [ordered]@{
            id = $jobId
            store = $store
            storeLabel = Get-StoreLabel $store
            estimatedDateId = $estimatedDateId
            created_at = (Get-Date).ToString("o")
            traceability = [ordered]@{
                estimated_date = $traceDates.estimated_date
                freight_forwarder_id = 1
                tracking_id = ""
                delivery_type = "SF"
                arrival_date_from = $traceDates.arrival_date_from
                arrival_date_to = $traceDates.arrival_date_to
                is_arrived = $false
                inbound_id = 0
                tracking_doc_type = "TID"
            }
            groups = @($byStore[$store].ToArray())
        }
        $job | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath (Get-BrowserJobPath $jobId) -Encoding UTF8
        [pscustomobject]@{ jobId = $jobId; store = $store; storeLabel = Get-StoreLabel $store; groups = $job.groups.Count; script = Get-BrowserFlowBookmarklet $jobId }
    }
    [pscustomobject]@{ ok = $true; jobs = @($jobs) }
}

function Get-BrowserFlowJob {
    param([string]$JobId)
    $path = Get-BrowserJobPath $JobId
    if (-not (Test-Path -LiteralPath $path)) { throw "任务不存在：$JobId" }
    Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Add-BrowserFlowResult {
    param($Payload)
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $path = Join-Path $OutputDir "browser-flow-results.jsonl"
    [ordered]@{ received_at = (Get-Date).ToString("o"); result = $Payload } | ConvertTo-Json -Depth 50 -Compress | Add-Content -LiteralPath $path -Encoding UTF8
    [pscustomobject]@{ ok = $true; file = $path }
}

function Invoke-GlobalSelling {
    param(
        [string]$Store,
        [string]$Path,
        [string]$Method = "GET",
        $Body = $null,
        [string]$Referer = "https://global-selling.mercadolibre.com/shipping/inbounds",
        [string]$OutFile = "",
        [hashtable]$ExtraHeaders = @{}
    )
    $session = Get-BrowserSession $Store
    if (-not (Test-HasCookieHeader $session)) { throw "$(Get-StoreLabel $Store) 尚未导入后台 Cookie/cURL" }
    $uri = if ($Path.StartsWith("http")) { $Path } else { "https://global-selling.mercadolibre.com$Path" }
    $headers = @{
        Accept = "application/json, text/plain, */*"
        Referer = $Referer
        Origin = "https://global-selling.mercadolibre.com"
        "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome Safari/537.36"
    }
    foreach ($key in @($ExtraHeaders.Keys)) {
        $headers[$key] = [string]$ExtraHeaders[$key]
    }
    $webSession = $null
    if ($session.cookie_items) {
        $webSession = New-MercadoWebRequestSession $session
    }
    else {
        $headers.Cookie = [string]$session.cookie_header
    }
    if ($Method -ne "GET") {
        $csrf = Get-GlobalSellingCsrfToken -Store $Store -Session $session
        if ($csrf) { $headers["x-csrf-token"] = $csrf }
    }
    $params = @{
        Method = $Method
        Uri = $uri
        Headers = $headers
        UseBasicParsing = $true
        MaximumRedirection = 5
        TimeoutSec = 20
    }
    if ($webSession) { $params.WebSession = $webSession }
    if ($null -ne $Body) {
        $params.ContentType = "application/json"
        $params.Body = ($Body | ConvertTo-Json -Depth 50 -Compress)
    }
    if ($OutFile) { $params.OutFile = $OutFile; $params.PassThru = $true }
    try {
        return Invoke-WebRequest @params
    }
    catch {
        $details = ""
        try { if ($_.ErrorDetails.Message) { $details = $_.ErrorDetails.Message } } catch {}
        throw "Global Selling $Method $uri failed: $($_.Exception.Message) $details"
    }
}

function Get-GlobalSellingCsrfToken {
    param([string]$Store, $Session)
    if ($Session.csrf_token -and $Session.csrf_saved_at) { return [string]$Session.csrf_token }

    $uri = "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans"
    $headers = @{
        Accept = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome Safari/537.36"
    }
    $params = @{
        Method = "Get"
        Uri = $uri
        Headers = $headers
        UseBasicParsing = $true
        MaximumRedirection = 5
    }
    if ($Session.cookie_items) { $params.WebSession = New-MercadoWebRequestSession $Session }
    else { $headers.Cookie = [string]$Session.cookie_header }
    $res = Invoke-WebRequest @params
    $html = [string]$res.Content
    if ($html -match "auth-login-frontend|/login|login\.mercadolibre") {
        throw "$(Get-StoreLabel $Store) 后台 Cookie 不完整或已失效：当前 Cookie 打开的是登录页。请用 Chrome 扩展 ML Cookie Binder 在已登录浏览器里重新绑定 Cookie。"
    }

    $token = ""
    if ($html -match 'csrfToken["'']?\s*[:=]\s*["'']([^"'']+)') { $token = $matches[1] }
    elseif ($html -match '"csrfToken"\s*:\s*"([^"]+)"') { $token = $matches[1] }
    elseif ($html -match 'name="csrf-token"\s+content="([^"]+)"') { $token = $matches[1] }
    if (-not $token) { throw "$(Get-StoreLabel $Store) 未能从后台页面提取 CSRF token，请重新绑定 Cookie 后再试。" }

    $sessions = Read-BrowserSessions
    $map = [ordered]@{}
    foreach ($prop in $sessions.PSObject.Properties) { $map[$prop.Name] = $prop.Value }
    $existing = if ($map.Contains($Store)) { $map[$Store] } else { [pscustomobject]@{} }
    $map[$Store] = [ordered]@{}
    foreach ($prop in $existing.PSObject.Properties) { $map[$Store][$prop.Name] = $prop.Value }
    $map[$Store]["csrf_token"] = $token
    $map[$Store]["csrf_saved_at"] = (Get-Date).ToString("o")
    Save-BrowserSessions ([pscustomobject]$map)
    $token
}

function ConvertFrom-ResponseJson {
    param($Response)
    $text = [string]$Response.Content
    if ([string]::IsNullOrWhiteSpace($text)) { return [pscustomobject]@{} }
    try { return $text | ConvertFrom-Json } catch { return [pscustomobject]@{ raw = $text } }
}

function Get-ContentDispositionFileName {
    param($Response, [string]$Fallback)
    $value = [string]$Response.Headers["Content-Disposition"]
    if ($value -match 'filename="?([^";]+)"?') { return $matches[1] }
    $Fallback
}

function Get-SafeFileName {
    param([string]$Name)
    $value = [string]$Name
    foreach ($char in [IO.Path]::GetInvalidFileNameChars()) {
        $value = $value.Replace([string]$char, "-")
    }
    $value.Trim()
}

function Get-SafeFolderName {
    param([string]$Name)
    $value = Get-SafeFileName $Name
    foreach ($char in [IO.Path]::GetInvalidPathChars()) {
        $value = $value.Replace([string]$char, "-")
    }
    $value.Trim()
}

function New-UniqueDirectory {
    param([string]$Root, [string]$BaseName)
    $folder = Join-Path $Root $BaseName
    if (-not (Test-Path -LiteralPath $folder)) {
        New-Item -ItemType Directory -Path $folder | Out-Null
        return $folder
    }
    for ($i = 2; $i -lt 1000; $i++) {
        $candidate = Join-Path $Root ("{0}-{1}" -f $BaseName, $i)
        if (-not (Test-Path -LiteralPath $candidate)) {
            New-Item -ItemType Directory -Path $candidate | Out-Null
            return $candidate
        }
    }
    throw "无法创建唯一输出目录：$BaseName"
}

function Get-MaterialTemplateFile {
    if (Test-Path -LiteralPath $MaterialTemplatePath) { return $MaterialTemplatePath }
    $fallback = Join-Path $PSScriptRoot "贴标明细模板.xlsx"
    if (Test-Path -LiteralPath $fallback) { return $fallback }
    throw "未找到贴标明细模板：$MaterialTemplatePath"
}

function Normalize-SkuKey {
    param([string]$Sku)
    ([string]$Sku).Trim().ToUpperInvariant()
}

function Normalize-StoreKey {
    param([string]$Store)
    ([string]$Store).Trim().ToUpperInvariant()
}

function Convert-ExcelColumnToIndex {
    param([string]$Letters)
    $result = 0
    foreach ($ch in ([string]$Letters).ToUpperInvariant().ToCharArray()) {
        if ($ch -lt 'A' -or $ch -gt 'Z') { continue }
        $result = ($result * 26) + ([int][char]$ch - [int][char]'A' + 1)
    }
    [Math]::Max(0, $result - 1)
}

function Get-ZipEntryText {
    param($Zip, [string]$Name)
    $entry = $Zip.GetEntry($Name)
    if (-not $entry) { return "" }
    $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::UTF8)
    try { return $reader.ReadToEnd() }
    finally { $reader.Dispose() }
}

function Read-XlsxRows {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
    $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Read)
    try {
        $shared = @()
        $sharedText = Get-ZipEntryText $zip "xl/sharedStrings.xml"
        if ($sharedText) {
            [xml]$sharedXml = $sharedText
            foreach ($si in @($sharedXml.sst.si)) {
                $parts = New-Object System.Collections.Generic.List[string]
                foreach ($node in $si.ChildNodes) {
                    if ($node.LocalName -eq "t") { $parts.Add([string]$node.InnerText) | Out-Null }
                    elseif ($node.LocalName -eq "r") {
                        foreach ($child in $node.ChildNodes) {
                            if ($child.LocalName -eq "t") { $parts.Add([string]$child.InnerText) | Out-Null }
                        }
                    }
                }
                $shared += [string]::Join("", $parts)
            }
        }

        $sheetPath = "xl/worksheets/sheet1.xml"
        $workbookText = Get-ZipEntryText $zip "xl/workbook.xml"
        $relsText = Get-ZipEntryText $zip "xl/_rels/workbook.xml.rels"
        if ($workbookText -and $relsText) {
            [xml]$wbXml = $workbookText
            [xml]$relsXml = $relsText
            $firstSheet = @($wbXml.workbook.sheets.sheet)[0]
            $rid = $firstSheet.GetAttribute("id", "http://schemas.openxmlformats.org/officeDocument/2006/relationships")
            if ($rid) {
                foreach ($rel in @($relsXml.Relationships.Relationship)) {
                    if ([string]$rel.Id -eq $rid -and [string]$rel.Target) {
                        $target = ([string]$rel.Target).TrimStart("/")
                        if ($target -notmatch "^xl/") { $target = "xl/$target" }
                        $sheetPath = $target.Replace("\", "/")
                        break
                    }
                }
            }
        }

        $sheetText = Get-ZipEntryText $zip $sheetPath
        if (-not $sheetText) { return @() }
        [xml]$sheetXml = $sheetText
        $rows = New-Object System.Collections.Generic.List[object]
        foreach ($row in @($sheetXml.worksheet.sheetData.row)) {
            $values = New-Object System.Collections.Generic.List[string]
            foreach ($cell in @($row.c)) {
                $ref = [string]$cell.r
                $letters = ([regex]::Match($ref, "^[A-Z]+")).Value
                $index = Convert-ExcelColumnToIndex $letters
                while ($values.Count -le $index) { $values.Add("") | Out-Null }
                $type = [string]$cell.t
                $value = ""
                if ($type -eq "s") {
                    $sharedIndex = [int]([string]$cell.v)
                    if ($sharedIndex -ge 0 -and $sharedIndex -lt $shared.Count) { $value = [string]$shared[$sharedIndex] }
                }
                elseif ($type -eq "inlineStr") {
                    $value = [string]$cell.is.t
                }
                else {
                    $value = [string]$cell.v
                }
                $values[$index] = $value
            }
            $rows.Add($values.ToArray()) | Out-Null
        }
        return $rows.ToArray()
    }
    finally {
        $zip.Dispose()
        $fs.Dispose()
    }
}

function Import-SalesUnitPriceMap {
    if (-not (Test-Path -LiteralPath $SalesUnitPricePath)) {
        return [pscustomobject]@{ bySku = @{}; byStoreSku = @{} }
    }
    $bySku = @{}
    $byStoreSku = @{}
    try {
        $rows = @(Read-XlsxRows -Path $SalesUnitPricePath)
        if ($rows.Count -lt 2) { return [pscustomobject]@{ bySku = $bySku; byStoreSku = $byStoreSku } }
        $headers = @{}
        for ($c = 0; $c -lt $rows[0].Count; $c++) {
            $name = ([string]$rows[0][$c]).Trim()
            if ($name) { $headers[$name] = $c }
        }
        $storeCol = if ($headers.ContainsKey("店铺")) { [int]$headers["店铺"] } elseif ($headers.ContainsKey("店铺名")) { [int]$headers["店铺名"] } else { -1 }
        $skuCol = if ($headers.ContainsKey("SKU")) { [int]$headers["SKU"] } elseif ($headers.ContainsKey("领星SKU")) { [int]$headers["领星SKU"] } else { -1 }
        $priceCol = -1
        foreach ($name in @("销售单价USD", "销售单价", "美金单价", "USD单价")) {
            if ($headers.ContainsKey($name)) { $priceCol = [int]$headers[$name]; break }
        }
        if ($skuCol -lt 0 -or $priceCol -lt 0) { return [pscustomobject]@{ bySku = $bySku; byStoreSku = $byStoreSku } }
        for ($r = 1; $r -lt $rows.Count; $r++) {
            $row = $rows[$r]
            $sku = Normalize-SkuKey ([string]$(if ($skuCol -lt $row.Count) { $row[$skuCol] } else { "" }))
            if (-not $sku) { continue }
            $price = ([string]$(if ($priceCol -lt $row.Count) { $row[$priceCol] } else { "" })).Trim()
            if (-not $price) { continue }
            $store = if ($storeCol -ge 0 -and $storeCol -lt $row.Count) { Normalize-StoreKey ([string]$row[$storeCol]) } else { "" }
            if (-not $bySku.ContainsKey($sku)) { $bySku[$sku] = $price }
            if ($store) { $byStoreSku["$store|$sku"] = $price }
        }
    }
    catch {
        return [pscustomobject]@{ bySku = $bySku; byStoreSku = $byStoreSku }
    }
    [pscustomobject]@{ bySku = $bySku; byStoreSku = $byStoreSku }
}

function Get-SalesUnitPrice {
    param([string]$StoreLabel, [string]$Sku)
    $skuKey = Normalize-SkuKey $Sku
    if (-not $skuKey) { return "" }
    if (-not $script:SalesUnitPriceMap) { $script:SalesUnitPriceMap = Import-SalesUnitPriceMap }
    $storeKey = Normalize-StoreKey $StoreLabel
    if ($storeKey) {
        $compound = "$storeKey|$skuKey"
        if ($script:SalesUnitPriceMap.byStoreSku.ContainsKey($compound)) { return [string]$script:SalesUnitPriceMap.byStoreSku[$compound] }
    }
    if ($script:SalesUnitPriceMap.bySku.ContainsKey($skuKey)) { return [string]$script:SalesUnitPriceMap.bySku[$skuKey] }
    ""
}

function Import-ProductPackQtyMap {
    $map = @{}
    if (-not (Test-Path -LiteralPath $ProductPackInfoPath)) { return $map }
    try {
        $rows = @(Read-XlsxRows -Path $ProductPackInfoPath)
        if ($rows.Count -lt 2) { return $map }
        $headers = @{}
        for ($c = 0; $c -lt $rows[0].Count; $c++) {
            $name = ([string]$rows[0][$c]).Trim()
            if ($name) { $headers[$name] = $c }
        }
        $skuCol = if ($headers.ContainsKey("*SKU")) { [int]$headers["*SKU"] } elseif ($headers.ContainsKey("SKU")) { [int]$headers["SKU"] } elseif ($headers.ContainsKey("领星SKU")) { [int]$headers["领星SKU"] } else { 0 }
        $packCol = if ($headers.ContainsKey("单箱数量(pcs)")) { [int]$headers["单箱数量(pcs)"] } elseif ($headers.ContainsKey("单箱数量")) { [int]$headers["单箱数量"] } else { 18 }
        for ($r = 1; $r -lt $rows.Count; $r++) {
            $row = $rows[$r]
            $sku = Normalize-SkuKey ([string]$(if ($skuCol -lt $row.Count) { $row[$skuCol] } else { "" }))
            if (-not $sku) { continue }
            $pack = To-Number $(if ($packCol -lt $row.Count) { $row[$packCol] } else { "" })
            if ($pack -gt 0 -and -not $map.ContainsKey($sku)) { $map[$sku] = [int]$pack }
        }
    }
    catch {}
    $map
}

function Get-ProductPackQty {
    param([string]$Sku)
    $skuKey = Normalize-SkuKey $Sku
    if (-not $skuKey) { return 0 }
    if (-not $script:ProductPackQtyMap) { $script:ProductPackQtyMap = Import-ProductPackQtyMap }
    if ($script:ProductPackQtyMap.ContainsKey($skuKey)) { return [int]$script:ProductPackQtyMap[$skuKey] }
    0
}

function Get-MaterialBoxCount {
    param($Item)
    $packQty = [int](To-Number (Get-NamedValue $Item @("packQty", "boxSpec", "箱规")))
    if ($packQty -le 0) { $packQty = Get-ProductPackQty ([string]$Item.sku) }
    if ($packQty -gt 0) {
        return [int][Math]::Ceiling(([double](To-Number $Item.quantity)) / [double]$packQty)
    }
    $existing = [int](To-Number $Item.boxes)
    if ($existing -gt 0) { return $existing }
    0
}

function Get-MercadoProductEnrichment {
    param($Payload)
    $headers = @($Payload.headers)
    $rows = @($Payload.rows)
    $salesMap = Import-SalesUnitPriceMap
    $packMap = Import-ProductPackQtyMap
    [pscustomobject]@{
        ok = $true
        sales = $salesMap
        packQty = $packMap
    }
}

function Normalize-MaterialHeader {
    param([string]$Text)
    ([string]$Text).ToLowerInvariant() -replace "[\s`r`n（）()：:]", ""
}

function Get-MaterialHeaderMap {
    param($Worksheet)
    $keys = @("店铺名", "领星SKU", "领星产品名称", "箱数", "数量", "MLCODE", "内盒标签图", "外箱标签", "外箱标编号流水号", "美金单价", "原币", "美客多仓库代码", "美客多地址", "预计上架时间", "销售链接")
    $bestRow = 1
    $bestScore = -1
    $bestMap = @{}
    for ($row = 1; $row -le 12; $row++) {
        $map = @{}
        $score = 0
        for ($col = 1; $col -le 40; $col++) {
            $text = [string]$Worksheet.Cells.Item($row, $col).Text
            if ([string]::IsNullOrWhiteSpace($text)) { continue }
            $norm = Normalize-MaterialHeader $text
            $map[$norm] = $col
            foreach ($key in $keys) {
                if ($norm -eq (Normalize-MaterialHeader $key) -or $norm.Contains((Normalize-MaterialHeader $key))) {
                    $score++
                    break
                }
            }
        }
        if ($score -gt $bestScore) {
            $bestScore = $score
            $bestRow = $row
            $bestMap = $map
        }
    }
    [pscustomobject]@{ row = $bestRow; columns = $bestMap }
}

function Get-MaterialColumn {
    param([hashtable]$Columns, [string[]]$Names)
    foreach ($name in $Names) {
        $norm = Normalize-MaterialHeader $name
        if ($Columns.ContainsKey($norm)) { return [int]$Columns[$norm] }
        foreach ($key in @($Columns.Keys)) {
            if ($key.Contains($norm) -or $norm.Contains($key)) { return [int]$Columns[$key] }
        }
    }
    0
}

function Set-MaterialCell {
    param($Worksheet, [hashtable]$Columns, [int]$Row, [string[]]$Names, $Value)
    $col = Get-MaterialColumn -Columns $Columns -Names $Names
    if ($col -le 0) { return }
    $Worksheet.Cells.Item($Row, $col).Value2 = [string]$Value
}

function Get-NamedValue {
    param($Object, [string[]]$Names)
    if ($null -eq $Object) { return $null }
    foreach ($name in $Names) {
        if ($Object.PSObject.Properties.Name -contains $name) {
            $value = $Object.$name
            if ($null -ne $value -and [string]$value -ne "") { return $value }
        }
    }
    return $null
}

function Get-ObjectPathValue {
    param($Object, [string]$Path)
    $current = $Object
    foreach ($part in $Path.Split(".")) {
        if ($null -eq $current) { return $null }
        if ($current.PSObject.Properties.Name -notcontains $part) { return $null }
        $current = $current.$part
    }
    $current
}

function Convert-MaterialValueToText {
    param($Value)
    if ($null -eq $Value) { return "" }
    if ($Value -is [string] -or $Value.GetType().IsPrimitive) { return [string]$Value }
    try { return ($Value | ConvertTo-Json -Depth 6 -Compress) } catch { return [string]$Value }
}

function Find-RecursivePropertyText {
    param($Object, [string[]]$NamePatterns)
    if ($null -eq $Object) { return "" }
    if ($Object -is [System.Collections.IEnumerable] -and -not ($Object -is [string])) {
        foreach ($item in @($Object)) {
            $found = Find-RecursivePropertyText -Object $item -NamePatterns $NamePatterns
            if ($found) { return $found }
        }
        return ""
    }
    if (-not $Object.PSObject) { return "" }
    foreach ($prop in @($Object.PSObject.Properties)) {
        $propName = ([string]$prop.Name).ToLowerInvariant()
        foreach ($pattern in $NamePatterns) {
            if ($propName -match $pattern) {
                $text = Convert-MaterialValueToText $prop.Value
                if ($text -and $text -ne "{}" -and $text -ne "[]") { return $text }
            }
        }
    }
    foreach ($prop in @($Object.PSObject.Properties)) {
        $found = Find-RecursivePropertyText -Object $prop.Value -NamePatterns $NamePatterns
        if ($found) { return $found }
    }
    ""
}

function Format-MaterialAddressText {
    param([string]$Text)
    $raw = ([string]$Text).Trim()
    if (-not $raw) { return "" }
    if ($raw.StartsWith("{")) {
        try {
            $obj = $raw | ConvertFrom-Json
            $parts = New-Object System.Collections.Generic.List[string]
            foreach ($name in @("address_line", "street_name")) {
                if ($obj.PSObject.Properties.Name -contains $name -and $obj.$name) {
                    $value = [string]$obj.$name
                    if (-not ($parts -contains $value) -and -not ($parts.Count -and $parts[0].Contains($value))) { $parts.Add($value) | Out-Null }
                }
            }
            if ($obj.neighborhood -and $obj.neighborhood.name) { $parts.Add([string]$obj.neighborhood.name) | Out-Null }
            if ($obj.city -and $obj.city.name) { $parts.Add([string]$obj.city.name) | Out-Null }
            if ($obj.state -and $obj.state.name) { $parts.Add([string]$obj.state.name) | Out-Null }
            if ($obj.zip_code) { $parts.Add("ZIP CODE: $($obj.zip_code)") | Out-Null }
            if ($parts.Count) { return ($parts.ToArray() -join ", ") }
        }
        catch {}
    }
    $raw
}

function Get-MaterialWarehouseInfo {
    param([string]$Store, [string]$InboundId, $Traceability)
    $code = Find-RecursivePropertyText -Object $Traceability -NamePatterns @("warehouse.*code", "facility.*id", "center.*id", "^code$", "^id$")
    $address = Find-RecursivePropertyText -Object $Traceability -NamePatterns @("address", "direccion", "warehouse.*name")
    try {
        foreach ($pagePath in @("/shipping/inbounds/$InboundId/hub-v2", "/shipping/inbounds/$InboundId/details")) {
            $pageRes = Invoke-GlobalSelling -Store $Store -Method "GET" -Path $pagePath -Referer "https://global-selling.mercadolibre.com/shipping/inbounds"
            $html = [string]$pageRes.Content
            $text = [Net.WebUtility]::HtmlDecode(($html -replace "<script[\s\S]*?</script>", " " -replace "<style[\s\S]*?</style>", " " -replace "<[^>]+>", "`n"))
            $text = ($text -replace "[`r`n`t]+", "`n" -replace "[ ]{2,}", " ").Trim()
            $m = [regex]::Match($text, "You\s+must\s+take\s+your\s+shipment\s+to\s+(.+?)\s+((?:Vialidad\s+Cola|Av\.\s*Lic\.\s*Arturo\s+Montiel\s+Rojas).+?(?:ZIP\s*CODE:\s*\d+|$))", "IgnoreCase")
            if ($m.Success) {
                if (-not $code) { $code = $m.Groups[1].Value.Trim() }
                if (-not $address) { $address = $m.Groups[2].Value.Trim() }
                break
            }
        }
    }
    catch {}
    try {
        $hubRes = Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/api/shipping/inbounds/$InboundId/hub-v2" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
        $hub = ConvertFrom-ResponseJson $hubRes
        if (-not $code) { $code = Find-RecursivePropertyText -Object $hub -NamePatterns @("warehouse.*code", "facility.*id", "center.*id", "destination.*id", "^code$") }
        if (-not $address) { $address = Find-RecursivePropertyText -Object $hub -NamePatterns @("address", "direccion", "warehouse.*name", "destination.*name") }
    }
    catch {}
    $address = Format-MaterialAddressText $address
    $normalizedAddress = ([string]$address).ToLowerInvariant() -replace "[`r`n`t]+", " " -replace "\s+", " "
    $isMxcd03Address = (
        ($normalizedAddress -match "vialidad\s+cola\s+de\s+caballo" -and $normalizedAddress -match "rancho\s+nuevo\s+la\s+virgen" -and $normalizedAddress -match "cuautitlan" -and $normalizedAddress -match "54800") -or
        ($normalizedAddress -match "arturo\s+montiel\s+rojas" -and $normalizedAddress -match "terremoto" -and $normalizedAddress -match "hacienda\s+las\s+arboledas" -and $normalizedAddress -match "san\s+juan" -and $normalizedAddress -match "cuautitlan" -and $normalizedAddress -match "54800")
    )
    if ($isMxcd03Address) {
        $code = "MXRC03"
    }
    elseif (-not $code -and $address -match "Vialidad Cola de Caballo" -and $address -match "Rancho Nuevo la Virgen") {
        $code = "Danhos Cuautitlán"
    }
    [pscustomobject]@{ code = $code; address = $address }
}

function Find-PriceNode {
    param($Object)
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IEnumerable] -and -not ($Object -is [string])) {
        foreach ($item in @($Object)) {
            $found = Find-PriceNode $item
            if ($found) { return $found }
        }
        return $null
    }
    if (-not $Object.PSObject) { return $null }
    $price = Get-NamedValue $Object @("price", "unit_price", "amount", "value")
    $currency = Get-NamedValue $Object @("currency_id", "currency", "currencyId")
    if ($price -and (To-Number $price) -gt 0) {
        return [pscustomobject]@{ price = (To-Number $price); currency = [string]$currency }
    }
    foreach ($prop in @($Object.PSObject.Properties)) {
        if ([string]$prop.Name -match "price|amount|sale") {
            $found = Find-PriceNode $prop.Value
            if ($found) { return $found }
        }
    }
    foreach ($prop in @($Object.PSObject.Properties)) {
        $found = Find-PriceNode $prop.Value
        if ($found) { return $found }
    }
    $null
}

function Get-ListingPriceInfo {
    param([string]$Store, [string]$ListingId)
    $id = ([string]$ListingId).Trim()
    if (-not $id) { return [pscustomobject]@{ usd = ""; local = ""; currency = "" } }
    if (-not $script:ListingPriceCache) { $script:ListingPriceCache = @{} }
    $key = "$Store|$id"
    if ($script:ListingPriceCache.ContainsKey($key)) { return $script:ListingPriceCache[$key] }
    $result = [pscustomobject]@{ usd = ""; local = ""; currency = "" }
    try {
        $auth = Get-Auth $Store
        $candidates = @(
            @{ uri = "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($id))"; auth = $true },
            @{ uri = "https://api.mercadolibre.com/marketplace/items/$([Uri]::EscapeDataString($id))"; auth = $true },
            @{ uri = "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($id))"; auth = $false }
        )
        foreach ($candidate in $candidates) {
            try {
                $item = if ($candidate.auth) {
                    Invoke-MlApi -Auth $auth -Uri $candidate.uri
                }
                else {
                    Invoke-RestMethod -Method Get -Uri $candidate.uri -Headers @{ Accept = "application/json" }
                }
                $node = Find-PriceNode $item
                if (-not $node) { continue }
                $price = [double]$node.price
                $currency = [string]$node.currency
                if (-not $currency -and $id.StartsWith("MLM")) { $currency = "MXN" }
                if ($price -gt 0) {
                    if ($currency -eq "USD") {
                        $result = [pscustomobject]@{ usd = ("{0:N2}" -f $price); local = ("{0:N2}" -f ($price * 18.6)); currency = $currency }
                    }
                    else {
                        $result = [pscustomobject]@{ usd = ("{0:N2}" -f ($price / 18.6)); local = ("{0:N2}" -f $price); currency = $(if ($currency) { $currency } else { "MXN" }) }
                    }
                    break
                }
            }
            catch {}
        }
    }
    catch {}
    $script:ListingPriceCache[$key] = $result
    $result
}

function Get-Code128BPatterns {
    param([string]$Text)
    $patterns = @(
        "212222","222122","222221","121223","121322","131222","122213","122312","132212","221213",
        "221312","231212","112232","122132","122231","113222","123122","123221","223211","221132",
        "221231","213212","223112","312131","311222","321122","321221","312212","322112","322211",
        "212123","212321","232121","111323","131123","131321","112313","132113","132311","211313",
        "231113","231311","112133","112331","132131","113123","113321","133121","313121","211331",
        "231131","213113","213311","213131","311123","311321","331121","312113","312311","332111",
        "314111","221411","431111","111224","111422","121124","121421","141122","141221","112214",
        "112412","122114","122411","142112","142211","241211","221114","413111","241112","134111",
        "111242","121142","121241","114212","124112","124211","411212","421112","421211","212141",
        "214121","412121","111143","111341","131141","114113","114311","411113","411311","113141",
        "114131","311141","411131","211412","211214","211232","2331112"
    )
    $codes = New-Object System.Collections.Generic.List[int]
    $codes.Add(104) | Out-Null
    foreach ($ch in [char[]]$Text) {
        $code = [int][char]$ch
        if ($code -lt 32 -or $code -gt 126) { throw "条码只支持 ASCII：$ch" }
        $codes.Add($code - 32) | Out-Null
    }
    $checksum = $codes[0]
    for ($i = 1; $i -lt $codes.Count; $i++) { $checksum += $codes[$i] * $i }
    $codes.Add($checksum % 103) | Out-Null
    $codes.Add(106) | Out-Null
    @($codes | ForEach-Object { $patterns[$_] })
}

function Get-AsciiLabelLines {
    param([string]$Text, [int]$MaxChars, [int]$MaxLines)
    $words = (([string]$Text) -replace "[^\x20-\x7E]", "") -split "\s+" | Where-Object { $_ }
    $lines = New-Object System.Collections.Generic.List[string]
    $line = ""
    foreach ($word in $words) {
        $candidate = if ($line) { "$line $word" } else { $word }
        if ($candidate.Length -le $MaxChars) {
            $line = $candidate
        }
        else {
            if ($line) { $lines.Add($line) | Out-Null }
            $line = if ($word.Length -gt $MaxChars) { $word.Substring(0, $MaxChars) } else { $word }
        }
        if ($lines.Count -ge $MaxLines) { break }
    }
    if ($line -and $lines.Count -lt $MaxLines) { $lines.Add($line) | Out-Null }
    $lines.ToArray()
}

function Get-SkuLabelFooter {
    param([string]$StoreLabel, [string]$TitleCn)
    $store = ([string]$StoreLabel).Trim()
    $name = ([string]$TitleCn).Trim()
    if ($store -and $name) { return "$store-$name" }
    if ($store) { return $store }
    $name
}

function New-SkuLabelImage {
    param([string]$Mlcode, [string]$Sku, [string]$Title, [string]$Path, [string]$StoreLabel = "", [string]$TitleCn = "")
    Add-Type -AssemblyName System.Drawing
    $width = 720
    $height = 480
    $bmp = New-Object Drawing.Bitmap -ArgumentList $width, $height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.Clear([Drawing.Color]::White)
    $pen = New-Object Drawing.Pen -ArgumentList ([Drawing.Color]::FromArgb(120, 120, 120)), 2
    $g.DrawRectangle($pen, 2, 2, $width - 4, $height - 4)
    $black = New-Object Drawing.SolidBrush ([Drawing.Color]::Black)
    $patterns = Get-Code128BPatterns $Mlcode
    $moduleCount = 0
    foreach ($pattern in $patterns) {
        foreach ($digit in [char[]]$pattern) { $moduleCount += [int]::Parse([string]$digit) }
    }
    $barcodeWidth = $width * 0.82
    $moduleWidth = $barcodeWidth / $moduleCount
    $barcodeHeight = 126
    $x = ($width - $barcodeWidth) / 2
    $barcodeY = 24
    $isBlack = $true
    foreach ($pattern in $patterns) {
        foreach ($digit in [char[]]$pattern) {
            $barWidth = [int][Math]::Max(1, [Math]::Round([int]::Parse([string]$digit) * $moduleWidth))
            if ($isBlack) { $g.FillRectangle($black, [float]$x, [float]$barcodeY, [float]$barWidth, [float]$barcodeHeight) }
            $x += ([int]::Parse([string]$digit) * $moduleWidth)
            $isBlack = -not $isBlack
        }
    }
    $fontCode = New-Object Drawing.Font -ArgumentList "Arial", 46, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
    $fontText = New-Object Drawing.Font -ArgumentList "Arial", 37, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
    $fontSku = New-Object Drawing.Font -ArgumentList "Arial", 36, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
    $fontFooter = New-Object Drawing.Font -ArgumentList "Microsoft YaHei", 28, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
    $center = New-Object Drawing.StringFormat
    $center.Alignment = [Drawing.StringAlignment]::Center
    $g.DrawString($Mlcode, $fontCode, $black, (New-Object Drawing.RectangleF -ArgumentList 0, 160, $width, 58), $center)
    $titleText = [string]$Title
    $lines = Get-AsciiLabelLines -Text $titleText -MaxChars 35 -MaxLines 2
    $textY = 236
    foreach ($line in $lines) {
        $g.DrawString($line, $fontText, $black, (New-Object Drawing.RectangleF -ArgumentList 52, $textY, ($width - 104), 38))
        $textY += 38
    }
    $g.DrawString("SKU: $Sku", $fontSku, $black, (New-Object Drawing.RectangleF -ArgumentList 52, 334, ($width - 104), 42))
    $footer = Get-SkuLabelFooter -StoreLabel $StoreLabel -TitleCn $TitleCn
    if ($footer) {
        $g.DrawString($footer, $fontFooter, $black, (New-Object Drawing.RectangleF -ArgumentList 52, 382, ($width - 104), 92))
    }
    $bmp.Save($Path, [Drawing.Imaging.ImageFormat]::Jpeg)
    $center.Dispose(); $fontFooter.Dispose(); $fontSku.Dispose(); $fontText.Dispose(); $fontCode.Dispose(); $black.Dispose(); $pen.Dispose(); $g.Dispose(); $bmp.Dispose()
}

function Write-AsciiBytes {
    param([IO.MemoryStream]$Stream, [string]$Text)
    $bytes = [Text.Encoding]::ASCII.GetBytes($Text)
    $Stream.Write($bytes, 0, $bytes.Length)
}

function New-PdfFromJpeg {
    param([string]$JpegPath, [string]$PdfPath)
    Add-Type -AssemblyName System.Drawing
    $img = [Drawing.Image]::FromFile($JpegPath)
    $w = $img.Width
    $h = $img.Height
    $img.Dispose()
    $jpg = [IO.File]::ReadAllBytes($JpegPath)
    $pageW = 170.08
    $pageH = 113.39
    $content = "q $pageW 0 0 $pageH 0 0 cm /Im0 Do Q"
    $ms = New-Object IO.MemoryStream
    $offsets = New-Object System.Collections.Generic.List[int]
    Write-AsciiBytes $ms "%PDF-1.4`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "1 0 obj`n<< /Type /Catalog /Pages 2 0 R >>`nendobj`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "2 0 obj`n<< /Type /Pages /Kids [3 0 R] /Count 1 >>`nendobj`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "3 0 obj`n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageW $pageH] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>`nendobj`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "4 0 obj`n<< /Type /XObject /Subtype /Image /Width $w /Height $h /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length $($jpg.Length) >>`nstream`n"
    $ms.Write($jpg, 0, $jpg.Length)
    Write-AsciiBytes $ms "`nendstream`nendobj`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "5 0 obj`n<< /Length $($content.Length) >>`nstream`n$content`nendstream`nendobj`n"
    $xref = [int]$ms.Position
    Write-AsciiBytes $ms "xref`n0 6`n0000000000 65535 f `n"
    foreach ($offset in $offsets) { Write-AsciiBytes $ms ("{0:0000000000} 00000 n `n" -f $offset) }
    Write-AsciiBytes $ms "trailer`n<< /Size 6 /Root 1 0 R >>`nstartxref`n$xref`n%%EOF"
    [IO.File]::WriteAllBytes($PdfPath, $ms.ToArray())
    $ms.Dispose()
}

function New-PdfFromJpegs {
    param([string[]]$JpegPaths, [string]$PdfPath, [double]$PageWidth = 288, [double]$PageHeight = 288)
    Add-Type -AssemblyName System.Drawing
    $validPaths = @($JpegPaths | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
    if (-not $validPaths.Count) { throw "没有可合并的图片" }

    $images = New-Object System.Collections.Generic.List[object]
    foreach ($path in $validPaths) {
        $img = [Drawing.Image]::FromFile($path)
        try {
            $images.Add([pscustomobject]@{
                path = $path
                width = $img.Width
                height = $img.Height
                bytes = [IO.File]::ReadAllBytes($path)
            }) | Out-Null
        }
        finally {
            $img.Dispose()
        }
    }

    $pageWidthText = $PageWidth.ToString("0.##", [Globalization.CultureInfo]::InvariantCulture)
    $pageHeightText = $PageHeight.ToString("0.##", [Globalization.CultureInfo]::InvariantCulture)
    $ms = New-Object IO.MemoryStream
    $offsets = New-Object System.Collections.Generic.List[int]
    Write-AsciiBytes $ms "%PDF-1.4`n"

    $objectCount = 2 + ($images.Count * 3)
    $kids = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $images.Count; $i++) {
        $kids.Add(("{0} 0 R" -f (3 + ($i * 3)))) | Out-Null
    }

    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms "1 0 obj`n<< /Type /Catalog /Pages 2 0 R >>`nendobj`n"
    $offsets.Add([int]$ms.Position) | Out-Null
    Write-AsciiBytes $ms ("2 0 obj`n<< /Type /Pages /Kids [{0}] /Count {1} >>`nendobj`n" -f ([string]::Join(" ", $kids)), $images.Count)

    for ($i = 0; $i -lt $images.Count; $i++) {
        $pageObj = 3 + ($i * 3)
        $imageObj = $pageObj + 1
        $contentObj = $pageObj + 2
        $imageName = "Im$i"
        $img = $images[$i]
        $content = "q $pageWidthText 0 0 $pageHeightText 0 0 cm /$imageName Do Q"

        $offsets.Add([int]$ms.Position) | Out-Null
        Write-AsciiBytes $ms "$pageObj 0 obj`n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pageWidthText $pageHeightText] /Resources << /XObject << /$imageName $imageObj 0 R >> >> /Contents $contentObj 0 R >>`nendobj`n"

        $offsets.Add([int]$ms.Position) | Out-Null
        Write-AsciiBytes $ms "$imageObj 0 obj`n<< /Type /XObject /Subtype /Image /Width $($img.width) /Height $($img.height) /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length $($img.bytes.Length) >>`nstream`n"
        $ms.Write($img.bytes, 0, $img.bytes.Length)
        Write-AsciiBytes $ms "`nendstream`nendobj`n"

        $offsets.Add([int]$ms.Position) | Out-Null
        Write-AsciiBytes $ms "$contentObj 0 obj`n<< /Length $($content.Length) >>`nstream`n$content`nendstream`nendobj`n"
    }

    $xref = [int]$ms.Position
    Write-AsciiBytes $ms ("xref`n0 {0}`n0000000000 65535 f `n" -f ($objectCount + 1))
    foreach ($offset in $offsets) { Write-AsciiBytes $ms ("{0:0000000000} 00000 n `n" -f $offset) }
    Write-AsciiBytes $ms "trailer`n<< /Size $($objectCount + 1) /Root 1 0 R >>`nstartxref`n$xref`n%%EOF"
    [IO.File]::WriteAllBytes($PdfPath, $ms.ToArray())
    $ms.Dispose()
}

function Convert-ZplLabelsToMergedPdf {
    param([string[]]$Labels, [string]$PdfFile)
    if (-not $Labels -or -not $Labels.Count) { return "" }
    Add-Type -AssemblyName System.Drawing
    $tempDir = Join-Path $OutputDir ("labelary_merge_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    $jpgs = New-Object System.Collections.Generic.List[string]
    try {
        for ($i = 0; $i -lt $Labels.Count; $i++) {
            $png = Join-Path $tempDir ("label-{0:D4}.png" -f ($i + 1))
            $jpg = Join-Path $tempDir ("label-{0:D4}.jpg" -f ($i + 1))
            Invoke-WebRequest `
                -Method Post `
                -Uri "https://api.labelary.com/v1/printers/8dpmm/labels/4x4/0/" `
                -Headers @{ Accept = "image/png" } `
                -ContentType "application/x-www-form-urlencoded" `
                -Body ([Text.Encoding]::UTF8.GetBytes([string]$Labels[$i])) `
                -OutFile $png `
                -UseBasicParsing `
                -TimeoutSec 12 | Out-Null
            if (-not ((Test-Path -LiteralPath $png) -and (Get-Item -LiteralPath $png).Length -gt 100)) { throw "第 $($i + 1) 张箱标渲染失败" }
            $img = [Drawing.Image]::FromFile($png)
            try {
                $bmp = New-Object Drawing.Bitmap -ArgumentList $img.Width, $img.Height
                $g = [Drawing.Graphics]::FromImage($bmp)
                try {
                    $g.Clear([Drawing.Color]::White)
                    $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
                    $bmp.Save($jpg, [Drawing.Imaging.ImageFormat]::Jpeg)
                }
                finally {
                    $g.Dispose()
                    $bmp.Dispose()
                }
            }
            finally {
                $img.Dispose()
            }
            $jpgs.Add($jpg) | Out-Null
        }
        if (Test-Path -LiteralPath $PdfFile) { Remove-Item -LiteralPath $PdfFile -Force }
        New-PdfFromJpegs -JpegPaths $jpgs.ToArray() -PdfPath $PdfFile -PageWidth 288 -PageHeight 288
        if ((Test-Path -LiteralPath $PdfFile) -and (Get-Item -LiteralPath $PdfFile).Length -gt 100) { return $PdfFile }
    }
    catch {
        if (Test-Path -LiteralPath $PdfFile) { Remove-Item -LiteralPath $PdfFile -Force -ErrorAction SilentlyContinue }
    }
    finally {
        if (Test-Path -LiteralPath $tempDir) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    return ""
}

function Get-MaterialItems {
    param($Shipment)
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($entry in @($Shipment.labelItems)) {
        $mlcode = [string](Get-NamedValue $entry @("mlcode", "user_product_id"))
        $sku = [string](Get-NamedValue $entry @("sku", "SKU"))
        if (-not $mlcode -and -not $sku) { continue }
        $quantity = To-Number (Get-NamedValue $entry @("quantity", "qty", "数量"))
        if ($quantity -le 0) {
            foreach ($raw in @($Shipment.items)) {
                if ([string](Get-NamedValue $raw @("user_product_id", "mlcode")) -eq $mlcode) {
                    $quantity = To-Number (Get-NamedValue $raw @("quantity", "shipmentUnits"))
                    break
                }
            }
        }
        $items.Add([pscustomobject]@{
            mlcode = $mlcode
            sku = $sku
            title = [string](Get-NamedValue $entry @("title", "productName", "产品名称"))
            titleCn = [string](Get-NamedValue $entry @("titleCn", "chineseTitle", "产品名称中文", "产品名称"))
            listingId = [string](Get-NamedValue $entry @("listingId", "listingNumber", "listing_id"))
            quantity = $quantity
            boxes = [int](To-Number (Get-NamedValue $entry @("boxes", "boxCount", "箱数")))
            packQty = [int](To-Number (Get-NamedValue $entry @("packQty", "boxSpec", "箱规")))
            salesPrice = [string](Get-NamedValue $entry @("salesPrice", "销售单价", "销售单价USD", "美金单价"))
            size = [string](Get-NamedValue $entry @("size"))
            dimensions = [string](Get-NamedValue $entry @("dimensions"))
            weight = [string](Get-NamedValue $entry @("weight"))
        }) | Out-Null
    }
    if (-not $items.Count) {
        foreach ($entry in @($Shipment.items)) {
            $mlcode = [string](Get-NamedValue $entry @("user_product_id", "mlcode", "id"))
            if (-not $mlcode) { continue }
            $items.Add([pscustomobject]@{
                mlcode = $mlcode
                sku = [string](Get-NamedValue $entry @("sku", "SKU"))
                title = [string](Get-NamedValue $entry @("title"))
                titleCn = [string](Get-NamedValue $entry @("titleCn", "产品名称"))
                listingId = [string](Get-NamedValue $entry @("listingId", "listingNumber"))
                quantity = To-Number (Get-NamedValue $entry @("quantity", "shipmentUnits"))
                boxes = 0
                packQty = [int](To-Number (Get-NamedValue $entry @("packQty", "boxSpec", "箱规")))
                salesPrice = [string](Get-NamedValue $entry @("salesPrice", "销售单价", "销售单价USD", "美金单价"))
                size = ""
                dimensions = ""
                weight = ""
            }) | Out-Null
        }
    }
    foreach ($item in $items.ToArray()) {
        $boxCount = Get-MaterialBoxCount $item
        $item.boxes = $boxCount
        if (-not (To-Number $item.packQty)) {
            $packQty = Get-ProductPackQty ([string]$item.sku)
            if ($packQty -gt 0) { $item | Add-Member -NotePropertyName packQty -NotePropertyValue $packQty -Force }
        }
    }
    $items.ToArray()
}

function Normalize-ProductDetailHeader {
    param([string]$Text)
    ([string]$Text).Trim().ToLowerInvariant() -replace "[\s()（）\[\]【】_：:\-]", ""
}

function Add-MercadoProductChineseNames {
    param([object[]]$Items, [string]$StoreLabel)
    $details = Read-SharedProductDetails "mercado"
    $headers = @($details.headers)
    if (-not $headers.Count -or -not @($details.rows).Count) { return }

    function Find-DetailColumn([string[]]$Names) {
        $targets = @($Names | ForEach-Object { Normalize-ProductDetailHeader $_ })
        for ($index = 0; $index -lt $headers.Count; $index++) {
            if ($targets -contains (Normalize-ProductDetailHeader ([string]$headers[$index]))) { return $index }
        }
        return -1
    }

    $skuColumns = @(
        (Find-DetailColumn @("平台SKU")),
        (Find-DetailColumn @("领星SKU")),
        (Find-DetailColumn @("旧SKU")),
        (Find-DetailColumn @("SKU")),
        (Find-DetailColumn @("seller_sku")),
        (Find-DetailColumn @("MSKU"))
    ) | Where-Object { $_ -ge 0 } | Select-Object -Unique
    $nameColumn = Find-DetailColumn @("产品品名(SKU)", "产品名称(SKU)", "产品品名", "产品名称", "领星产品名称", "标题")
    $storeColumn = Find-DetailColumn @("店铺（手动）", "店铺", "店铺名")
    if (-not $skuColumns.Count -or $nameColumn -lt 0) { return }

    $wantedStore = Normalize-SkuKey $StoreLabel
    $nameMap = @{}
    foreach ($row in @($details.rows)) {
        $values = @($row.values)
        if ($nameColumn -ge $values.Count) { continue }
        $name = ([string]$values[$nameColumn]).Trim()
        if (-not $name) { continue }
        $rowStore = if ($storeColumn -ge 0 -and $storeColumn -lt $values.Count) { Normalize-SkuKey ([string]$values[$storeColumn]) } else { "" }
        foreach ($column in $skuColumns) {
            if ($column -ge $values.Count) { continue }
            $skuKey = Normalize-SkuKey ([string]$values[$column])
            if (-not $skuKey) { continue }
            if (-not $nameMap.ContainsKey($skuKey) -or ($wantedStore -and $rowStore -eq $wantedStore)) {
                $nameMap[$skuKey] = [pscustomobject]@{ name = $name; store = $rowStore }
            }
        }
    }

    foreach ($item in @($Items)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$item.titleCn)) { continue }
        $skuKey = Normalize-SkuKey ([string]$item.sku)
        if ($skuKey -and $nameMap.ContainsKey($skuKey)) {
            $item.titleCn = [string]$nameMap[$skuKey].name
        }
    }
}

function Export-MaterialExcel {
    param(
        [string]$ExcelFile,
        [object[]]$Items,
        [string]$StoreLabel,
        [string]$InboundId,
        [string]$WarehouseCode,
        [string]$WarehouseAddress,
        [string]$StoreUserId,
        [datetime]$ListingDate
    )
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    function X([string]$v) { [Security.SecurityElement]::Escape([string]$v) }
    function Add-ZipText($zip, [string]$name, [string]$text) {
        $entry = $zip.CreateEntry($name)
        $stream = $entry.Open()
        $bytes = [Text.Encoding]::UTF8.GetBytes($text)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Dispose()
    }
    function Add-ZipFile($zip, [string]$name, [string]$file) {
        if (-not (Test-Path -LiteralPath $file)) { return }
        $entry = $zip.CreateEntry($name)
        $out = $entry.Open()
        $bytes = [IO.File]::ReadAllBytes($file)
        $out.Write($bytes, 0, $bytes.Length)
        $out.Dispose()
    }
    $headers = @("店铺名","领星SKU","领星产品名称","箱数","数量","ML CODE`n(内盒条码)","内盒标签图","外箱标签","外箱标编号（流水号）","美金单价","原币","色标","是否需要贴`n超重标签","店铺号","美客多仓库代码","美客多地址","预计上架时间","销售链接")
    $rows = New-Object System.Collections.Generic.List[object]
    $serialStart = 1
    foreach ($item in @($Items)) {
        $boxCount = [int]$item.boxes
        $serialEnd = if ($boxCount -gt 0) { $serialStart + $boxCount - 1 } else { $serialStart - 1 }
        $serialText = if ($boxCount -gt 0) { "{0}-{1}~{0}-{2}" -f $InboundId, $serialStart, $serialEnd } else { "" }
        $usdPrice = [string]$item.salesPrice
        if (-not $usdPrice) { $usdPrice = Get-SalesUnitPrice -StoreLabel $StoreLabel -Sku ([string]$item.sku) }
        $mxnPrice = ""
        $usdNumber = To-Number $usdPrice
        if ($usdNumber -gt 0) { $mxnPrice = "{0:N2}" -f ($usdNumber * 18.6) }
        $rows.Add([pscustomobject]@{
            values = @(
                $StoreLabel,
                [string]$item.sku,
                [string]$(if ($item.titleCn) { $item.titleCn } else { $item.title }),
                $boxCount,
                $item.quantity,
                [string]$item.mlcode,
                "",
                $InboundId,
                $serialText,
                $usdPrice,
                $mxnPrice,
                "",
                "",
                $StoreUserId,
                $WarehouseCode,
                $WarehouseAddress,
                $ListingDate.ToString("yyyy-MM-dd"),
                $(if ($item.listingId) { "https://articulo.mercadolibre.com.mx/$($item.listingId)" } else { "" })
            )
            image = [string]$item.labelImage
        }) | Out-Null
        if ($boxCount -gt 0) { $serialStart = $serialEnd + 1 }
    }
    if (Test-Path -LiteralPath $ExcelFile) { Remove-Item -LiteralPath $ExcelFile -Force }
    $fs = [IO.File]::Open($ExcelFile, [IO.FileMode]::CreateNew)
    $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    try {
        Add-ZipText $zip "[Content_Types].xml" '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="jpg" ContentType="image/jpeg"/><Default Extension="jpeg" ContentType="image/jpeg"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/drawings/drawing1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/></Types>'
        Add-ZipText $zip "_rels/.rels" '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
        Add-ZipText $zip "xl/workbook.xml" '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="贴标明细" sheetId="1" r:id="rId1"/></sheets></workbook>'
        Add-ZipText $zip "xl/_rels/workbook.xml.rels" '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'
        Add-ZipText $zip "xl/styles.xml" '<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E2F3"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"><color rgb="FFB7D7C2"/></left><right style="thin"><color rgb="FFB7D7C2"/></right><top style="thin"><color rgb="FFB7D7C2"/></top><bottom style="thin"><color rgb="FFB7D7C2"/></bottom><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/><xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'
        $cols = '<cols><col min="1" max="1" width="14" customWidth="1"/><col min="2" max="2" width="18" customWidth="1"/><col min="3" max="3" width="36" customWidth="1"/><col min="4" max="6" width="12" customWidth="1"/><col min="7" max="7" width="34" customWidth="1"/><col min="8" max="9" width="22" customWidth="1"/><col min="10" max="15" width="14" customWidth="1"/><col min="16" max="16" width="30" customWidth="1"/><col min="17" max="18" width="18" customWidth="1"/></cols>'
        $sheetRows = New-Object System.Text.StringBuilder
        [void]$sheetRows.Append('<row r="1" ht="34" customHeight="1">')
        for ($c = 0; $c -lt $headers.Count; $c++) {
            $cell = "{0}1" -f ([char](65 + $c))
            [void]$sheetRows.Append("<c r=`"$cell`" t=`"inlineStr`" s=`"1`"><is><t>$(X $headers[$c])</t></is></c>")
        }
        [void]$sheetRows.Append('</row>')
        for ($r = 0; $r -lt $rows.Count; $r++) {
            $excelRow = $r + 2
            [void]$sheetRows.Append("<row r=`"$excelRow`" ht=`"112`" customHeight=`"1`">")
            $values = $rows[$r].values
            for ($c = 0; $c -lt $headers.Count; $c++) {
                $cell = "{0}{1}" -f ([char](65 + $c)), $excelRow
                [void]$sheetRows.Append("<c r=`"$cell`" t=`"inlineStr`" s=`"2`"><is><t>$(X $values[$c])</t></is></c>")
            }
            [void]$sheetRows.Append('</row>')
        }
        $drawingTag = if ($rows.Count -gt 0) { '<drawing r:id="rId1"/>' } else { '' }
        Add-ZipText $zip "xl/worksheets/sheet1.xml" "<?xml version=`"1.0`" encoding=`"UTF-8`"?><worksheet xmlns=`"http://schemas.openxmlformats.org/spreadsheetml/2006/main`" xmlns:r=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships`">$cols<sheetData>$sheetRows</sheetData>$drawingTag</worksheet>"
        Add-ZipText $zip "xl/worksheets/_rels/sheet1.xml.rels" '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing1.xml"/></Relationships>'
        $drawing = New-Object System.Text.StringBuilder
        [void]$drawing.Append('<?xml version="1.0" encoding="UTF-8"?><xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
        $rels = New-Object System.Text.StringBuilder
        [void]$rels.Append('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">')
        $imageIndex = 1
        for ($r = 0; $r -lt $rows.Count; $r++) {
            if (-not (Test-Path -LiteralPath $rows[$r].image)) { continue }
            $relId = "rId$imageIndex"
            Add-ZipFile $zip "xl/media/image$imageIndex.jpg" $rows[$r].image
            [void]$rels.Append("<Relationship Id=`"$relId`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image`" Target=`"../media/image$imageIndex.jpg`"/>")
            $row0 = $r + 1
            $row1 = $r + 2
            [void]$drawing.Append("<xdr:twoCellAnchor editAs=`"oneCell`"><xdr:from><xdr:col>6</xdr:col><xdr:colOff>70000</xdr:colOff><xdr:row>$row0</xdr:row><xdr:rowOff>70000</xdr:rowOff></xdr:from><xdr:to><xdr:col>7</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>$row1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to><xdr:pic><xdr:nvPicPr><xdr:cNvPr id=`"$imageIndex`" name=`"label$imageIndex`"/><xdr:cNvPicPr/></xdr:nvPicPr><xdr:blipFill><a:blip r:embed=`"$relId`"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill><xdr:spPr><a:prstGeom prst=`"rect`"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:twoCellAnchor>")
            $imageIndex++
        }
        [void]$drawing.Append('</xdr:wsDr>')
        [void]$rels.Append('</Relationships>')
        Add-ZipText $zip "xl/drawings/drawing1.xml" $drawing.ToString()
        Add-ZipText $zip "xl/drawings/_rels/drawing1.xml.rels" $rels.ToString()
    }
    finally {
        $zip.Dispose()
        $fs.Dispose()
    }
}

function Export-ShipmentMaterials {
    param($Payload)
    $materialsRoot = Join-Path $OutputDir "materials"
    if (-not (Test-Path -LiteralPath $materialsRoot)) { New-Item -ItemType Directory -Path $materialsRoot | Out-Null }
    $template = Get-MaterialTemplateFile
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($shipment in @($Payload.shipments)) {
        $store = ([string]$shipment.store).Trim().ToLowerInvariant()
        if (-not $StoreFiles.ContainsKey($store)) { throw "Unsupported store: $store" }
        $storeLabel = if ($shipment.storeLabel) { [string]$shipment.storeLabel } else { Get-StoreLabel $store }
        $storeClean = $storeLabel.Replace("-", "")
        $inboundId = [string]$shipment.inboundId
        if (-not $inboundId) { throw "货件缺少 inboundId，无法导出发货材料" }
        $boxes = [int](To-Number $shipment.boxes)
        $items = @(Get-MaterialItems $shipment)
        Add-MercadoProductChineseNames -Items $items -StoreLabel $storeLabel
        $itemBoxes = 0
        foreach ($item in $items) { $itemBoxes += [int](To-Number $item.boxes) }
        if ($itemBoxes -gt 0) { $boxes = $itemBoxes }
        if ($boxes -le 0) { $boxes = Get-InboundBoxCountFromHub -Store $store -InboundId $inboundId }
        $dateStamp = (Get-Date).ToString("yyyyMMdd")
        $folderName = Get-SafeFolderName ("$storeClean+$inboundId+$boxes`箱+$dateStamp")
        $folder = New-UniqueDirectory -Root $materialsRoot -BaseName $folderName

        foreach ($item in $items) {
            $item | Add-Member -NotePropertyName store -NotePropertyValue $store -Force
            $labelBase = Get-SafeFileName ("{0}-{1}-{2}" -f $storeClean, $item.mlcode, $item.sku)
            $jpg = Join-Path $folder ("$labelBase.jpg")
            $pdf = Join-Path $folder ("$labelBase.PDF")
            New-SkuLabelImage -Mlcode $item.mlcode -Sku $item.sku -Title $(if ($item.title) { $item.title } else { $item.titleCn }) -Path $jpg -StoreLabel $storeLabel -TitleCn $item.titleCn
            New-PdfFromJpeg -JpegPath $jpg -PdfPath $pdf
            $item | Add-Member -NotePropertyName labelImage -NotePropertyValue $jpg -Force
            $item | Add-Member -NotePropertyName labelPdf -NotePropertyValue $pdf -Force
        }

        $boxPdfs = New-Object System.Collections.Generic.List[string]
        foreach ($file in @($shipment.files)) {
            if ([string]$file.type -eq "volume_label_pdf" -and (Test-Path -LiteralPath ([string]$file.file))) {
                try {
                    if ((Get-PdfPageCount ([string]$file.file)) -eq $boxes) { $boxPdfs.Add([string]$file.file) | Out-Null }
                }
                catch {}
            }
        }
        if ($boxPdfs.Count -ne 1) {
            $boxPdfs.Clear()
            $download = Download-ManagedBoxLabels ([pscustomobject]@{ store = $store; inboundId = $inboundId; boxes = $boxes })
            $boxes = [int]$download.boxes
            foreach ($file in @($download.files)) {
                if ([string]$file.type -eq "volume_label_pdf" -and (Test-Path -LiteralPath ([string]$file.file))) {
                    $boxPdfs.Add([string]$file.file) | Out-Null
                }
            }
        }
        if ($boxPdfs.Count -ne 1) { throw "外箱标没有生成完整的单一 PDF 文件" }
        $destBoxPdf = Join-Path $folder (Get-SafeFileName ("$storeClean+$inboundId+$boxes`箱-外箱标.pdf"))
        Copy-Item -LiteralPath $boxPdfs[0] -Destination $destBoxPdf -Force

        $listingDate = (Get-Date).Date.AddMonths(3)
        $incomingListingDate = [string]$shipment.listingDate
        if (-not [string]::IsNullOrWhiteSpace($incomingListingDate)) {
            $parsedListingDate = Get-Date
            if ([datetime]::TryParse($incomingListingDate, [ref]$parsedListingDate)) {
                $listingDate = $parsedListingDate.Date
            }
        }
        $warehouse = Get-MaterialWarehouseInfo -Store $store -InboundId $inboundId -Traceability $shipment.traceability
        $storeUserId = Get-StoreUserId $store
        $excelFile = Join-Path $folder (Get-SafeFileName ("$storeClean+$inboundId - 贴标明细.xlsx"))
        Copy-Item -LiteralPath $template -Destination $excelFile -Force
        Export-MaterialExcel -ExcelFile $excelFile -Items $items -StoreLabel $storeLabel -InboundId $inboundId -WarehouseCode $warehouse.code -WarehouseAddress $warehouse.address -StoreUserId $storeUserId -ListingDate $listingDate
        foreach ($item in $items) {
            if ($item.labelImage -and (Test-Path -LiteralPath $item.labelImage)) {
                Remove-Item -LiteralPath $item.labelImage -Force
            }
        }
        $zipFile = "$folder.zip"
        if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force }
        Compress-Archive -Path (Join-Path $folder "*") -DestinationPath $zipFile -Force

        $results.Add([pscustomobject]@{
            ok = $true
            store = $store
            storeLabel = $storeLabel
            inboundId = $inboundId
            boxes = $boxes
            folder = $folder
            skuLabels = @($items | ForEach-Object { $_.labelPdf })
            boxLabel = $destBoxPdf
            detailExcel = $excelFile
            zipFile = $zipFile
        }) | Out-Null
    }
    [pscustomobject]@{ ok = $true; folders = $results.ToArray() }
}

function Open-MaterialsFolder {
    param($Payload)
    $raw = [string]$Payload.path
    if ([string]::IsNullOrWhiteSpace($raw)) { throw "目录路径不能为空" }
    $materialsRoot = [IO.Path]::GetFullPath((Join-Path $OutputDir "materials"))
    $folder = if ([IO.Path]::IsPathRooted($raw)) { [IO.Path]::GetFullPath($raw) } else { [IO.Path]::GetFullPath((Join-Path $materialsRoot $raw)) }
    $rootWithSlash = $materialsRoot.TrimEnd("\", "/") + [IO.Path]::DirectorySeparatorChar
    if (-not $folder.StartsWith($rootWithSlash, [StringComparison]::OrdinalIgnoreCase)) { throw "只能打开 outputs/materials 下的目录" }
    if (-not (Test-Path -LiteralPath $folder)) { throw "目录不存在：$folder" }
    Start-Process -FilePath explorer.exe -ArgumentList @($folder) | Out-Null
    [pscustomobject]@{ ok = $true; folder = $folder }
}

function ConvertFrom-Base64File {
    param([string]$Base64, [string]$Path)
    if ([string]::IsNullOrWhiteSpace($Base64)) { throw "上传文件内容为空" }
    $clean = [string]$Base64
    if ($clean.Contains(",")) { $clean = $clean.Split(",", 2)[1] }
    [IO.File]::WriteAllBytes($Path, [Convert]::FromBase64String($clean))
}

function Invoke-WalmartLabelSplit {
    param($Payload)
    if (-not (Test-Path -LiteralPath $WalmartLabelSplitterExe)) {
        throw "未找到沃尔玛箱唛拆分程序：$WalmartLabelSplitterExe"
    }
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $root = Join-Path $OutputDir "walmart-label-split"
    if (-not (Test-Path -LiteralPath $root)) { New-Item -ItemType Directory -Path $root | Out-Null }

    $runId = Get-Date -Format "yyyyMMdd-HHmmss"
    $runDir = New-UniqueDirectory -Root $root -BaseName $runId
    $uploadDir = Join-Path $runDir "_uploads"
    $resultDir = Join-Path $runDir "拆分结果"
    New-Item -ItemType Directory -Path $uploadDir, $resultDir | Out-Null

    $excelExt = [IO.Path]::GetExtension([string]$Payload.excelName)
    if ([string]::IsNullOrWhiteSpace($excelExt)) { $excelExt = ".xlsx" }
    $pdfExt = [IO.Path]::GetExtension([string]$Payload.pdfName)
    if ([string]::IsNullOrWhiteSpace($pdfExt)) { $pdfExt = ".pdf" }
    $excelPath = Join-Path $uploadDir ("labels$excelExt")
    $pdfPath = Join-Path $uploadDir ("source$pdfExt")
    ConvertFrom-Base64File -Base64 ([string]$Payload.excelBase64) -Path $excelPath
    ConvertFrom-Base64File -Base64 ([string]$Payload.pdfBase64) -Path $pdfPath

    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $WalmartLabelSplitterExe
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    foreach ($arg in @("--split", $excelPath, $pdfPath, $resultDir)) { [void]$psi.ArgumentList.Add($arg) }
    $process = [Diagnostics.Process]::Start($psi)
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "拆分程序执行失败：$stderr $stdout"
    }

    $files = @(Get-ChildItem -LiteralPath $resultDir -Filter "*.pdf" -File | Sort-Object Name)
    if (-not $files.Count) { throw "拆分完成但没有生成 PDF，请检查 Excel 第 C 列产品名称、第 F 列箱数，以及 PDF 页数是否足够" }
    $zipFile = Join-Path $runDir ("Walmart-箱唛拆分-$runId.zip")
    if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force }
    Compress-Archive -Path (Join-Path $resultDir "*") -DestinationPath $zipFile -Force

    [pscustomobject]@{
        ok = $true
        runId = $runId
        folder = $resultDir
        zipFile = $zipFile
        fileCount = $files.Count
        totalPages = ""
        unusedPages = ""
        files = @($files | ForEach-Object { [pscustomobject]@{ name = $_.Name; file = $_.FullName; bytes = $_.Length } })
    }
}

function Get-WalmartConfig {
    $config = $null
    if (Test-Path -LiteralPath $WalmartConfigFile) {
        $config = Get-Content -LiteralPath $WalmartConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $clientId = if ($config -and $config.client_id) { [string]$config.client_id } else { [string]$env:WALMART_CLIENT_ID }
    $clientSecret = if ($config -and $config.client_secret) { [string]$config.client_secret } else { [string]$env:WALMART_CLIENT_SECRET }
    $baseUrl = if ($config -and $config.base_url) { [string]$config.base_url } elseif ($env:WALMART_BASE_URL) { [string]$env:WALMART_BASE_URL } else { "https://marketplace.walmartapis.com" }
    if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($clientSecret)) {
        throw "未配置沃尔玛 API 凭证。请在 $WalmartConfigFile 写入 client_id/client_secret/base_url，或设置 WALMART_CLIENT_ID / WALMART_CLIENT_SECRET。"
    }
    [pscustomobject]@{
        client_id = $clientId
        client_secret = $clientSecret
        base_url = $baseUrl.TrimEnd("/")
        sandbox = [bool]($config -and $config.sandbox)
    }
}

function Mask-SecretText {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return "" }
    if ($Value.Length -le 8) { return ("*" * $Value.Length) }
    return "$($Value.Substring(0, 4))****$($Value.Substring($Value.Length - 4))"
}

function Get-WalmartAuthStatus {
    try {
        $config = Get-WalmartConfig
        $updated = ""
        $source = "environment"
        if (Test-Path -LiteralPath $WalmartConfigFile) {
            $source = Split-Path -Leaf $WalmartConfigFile
            $updated = (Get-Item -LiteralPath $WalmartConfigFile).LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
        }
        [pscustomobject]@{
            configured = $true
            client_id_masked = (Mask-SecretText $config.client_id)
            environment = if ($config.sandbox -or $config.base_url -match "sandbox") { "Sandbox" } else { "Production" }
            base_url = $config.base_url
            source = $source
            updated_at = $updated
        }
    }
    catch {
        [pscustomobject]@{
            configured = $false
            client_id_masked = ""
            environment = ""
            base_url = ""
            source = ""
            updated_at = ""
            error = $_.Exception.Message
        }
    }
}

function Test-WalmartAuth {
    $config = Get-WalmartConfig
    $token = Get-WalmartAccessToken -Config $config
    $status = Get-WalmartAuthStatus
    $status | Add-Member -NotePropertyName token_ok -NotePropertyValue ([bool]$token) -Force
    $status | Add-Member -NotePropertyName checked_at -NotePropertyValue (Get-Date).ToString("yyyy-MM-dd HH:mm:ss") -Force
    $status
}

function Get-WalmartAccessToken {
    param($Config)
    $basicText = "$($Config.client_id):$($Config.client_secret)"
    $basic = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($basicText))
    $headers = @{
        Authorization = "Basic $basic"
        "WM_QOS.CORRELATION_ID" = [guid]::NewGuid().ToString()
        "WM_SVC.NAME" = "Walmart Marketplace"
        Accept = "application/json"
    }
    $token = Invoke-RestMethod `
        -Method Post `
        -Uri "$($Config.base_url)/v3/token" `
        -Headers $headers `
        -ContentType "application/x-www-form-urlencoded" `
        -Body "grant_type=client_credentials"
    if (-not $token.access_token) { throw "沃尔玛 token 响应缺少 access_token：$($token | ConvertTo-Json -Depth 10 -Compress)" }
    [string]$token.access_token
}

function Invoke-WalmartApi {
    param(
        [string]$Method,
        [string]$Path,
        $Body = $null
    )
    $config = Get-WalmartConfig
    $token = Get-WalmartAccessToken -Config $config
    $headers = @{
        "WM_SEC.ACCESS_TOKEN" = $token
        "WM_QOS.CORRELATION_ID" = [guid]::NewGuid().ToString()
        "WM_SVC.NAME" = "Walmart Marketplace"
        Accept = "application/json"
    }
    if ($config.sandbox) { $headers["WM_SANDBOX"] = "v2" }
    $uri = "$($config.base_url)$Path"
    try {
        if ($null -ne $Body) {
            $json = $Body | ConvertTo-Json -Depth 50 -Compress
            return Invoke-RestMethod -Method $Method -Uri $uri -Headers $headers -ContentType "application/json" -Body $json
        }
        return Invoke-RestMethod -Method $Method -Uri $uri -Headers $headers
    }
    catch {
        $detail = $_.Exception.Message
        try {
            if ($_.Exception.Response -and $_.Exception.Response.GetResponseStream()) {
                $reader = [IO.StreamReader]::new($_.Exception.Response.GetResponseStream())
                $bodyText = $reader.ReadToEnd()
                if ($bodyText) { $detail = "$detail $bodyText" }
            }
        }
        catch {}
        throw "Walmart API $Method $uri failed: $detail"
    }
}

function Format-WalmartExpectedDeliveryDate {
    param([string]$DateText)
    if ([string]::IsNullOrWhiteSpace($DateText)) { throw "预计到仓日期不能为空" }
    $date = [datetime]::MinValue
    if (-not [datetime]::TryParse($DateText, [ref]$date)) {
        throw "预计到仓日期格式不正确：$DateText"
    }
    $utcDate = [datetime]::SpecifyKind($date.Date, [DateTimeKind]::Utc)
    return $utcDate.ToString("yyyy-MM-ddTHH:mm:ss.fffZ", [Globalization.CultureInfo]::InvariantCulture)
}

function Normalize-WalmartCountryCode {
    param([string]$Country)
    if ([string]::IsNullOrWhiteSpace($Country)) { return "US" }
    $value = $Country.Trim().ToUpperInvariant()
    if ($value -in @("USA", "UNITED STATES", "UNITED STATES OF AMERICA")) { return "US" }
    return $value
}

function New-WalmartInboundShipmentBody {
    param($Shipment, $ReturnAddress, [string]$ExpectedDeliveryDate)
    $deliveryDate = Format-WalmartExpectedDeliveryDate -DateText $ExpectedDeliveryDate
    foreach ($field in @("address1", "city", "state", "postalCode")) {
        if ([string]::IsNullOrWhiteSpace([string]$ReturnAddress.$field)) { throw "退货地址缺少 $field" }
    }
    $items = foreach ($item in @($Shipment.items)) {
        if ([string]::IsNullOrWhiteSpace([string]$item.sku)) { throw "货件 $($Shipment.shipmentName) 存在空平台 SKU" }
        $quantity = [int](To-Number $item.quantity)
        if ($quantity -le 0) { throw "货件 $($Shipment.shipmentName) 的 $($item.sku) 数量必须大于 0" }
        $packQty = [int](To-Number $item.packQty)
        if ($packQty -le 0) { $packQty = $quantity }
        $entry = [ordered]@{
            sku = [string]$item.sku
            itemDesc = [string]$item.productName
            itemQty = $quantity
            vendorPackQty = $packQty
            innerPackQty = $packQty
            expectedDeliveryDate = $deliveryDate
            nonSortItem = $true
        }
        if ($item.productId) {
            $entry.productId = [string]$item.productId
            $entry.productType = if ($item.productIdType) { [string]$item.productIdType } else { "GTIN" }
        }
        $entry
    }
    [ordered]@{
        inboundOrderId = [string]$Shipment.shipmentName
        inboundServices = [ordered]@{
            inventoryTransferService = "N"
        }
        returnAddress = [ordered]@{
            addressLine1 = [string]$ReturnAddress.address1
            city = [string]$ReturnAddress.city
            stateCode = ([string]$ReturnAddress.state).Trim().ToUpperInvariant()
            countryCode = Normalize-WalmartCountryCode -Country ([string]$ReturnAddress.country)
            postalCode = [string]$ReturnAddress.postalCode
        }
        orderItems = @($items)
    }
}

function New-WalmartInboundShipments {
    param($Payload)
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($shipment in @($Payload.shipments)) {
        try {
            $body = New-WalmartInboundShipmentBody -Shipment $shipment -ReturnAddress $Payload.returnAddress -ExpectedDeliveryDate ([string]$Payload.expectedDeliveryDate)
            $response = Invoke-WalmartApi -Method "Post" -Path "/v3/fulfillment/inbound-shipments" -Body $body
            $results.Add([pscustomobject]@{ shipmentName = [string]$shipment.shipmentName; ok = $true; request = $body; response = $response }) | Out-Null
        }
        catch {
            $results.Add([pscustomobject]@{ shipmentName = [string]$shipment.shipmentName; ok = $false; error = $_.Exception.Message }) | Out-Null
        }
    }
    [pscustomobject]@{ results = $results.ToArray() }
}

function Convert-ZplVolumeLabelToPdf {
    param([string]$ZplFile)
    $pdfs = @(Convert-ZplVolumeLabelToPdfs -ZplFile $ZplFile)
    if ($pdfs.Count) { return [string]$pdfs[0] }
    return ""
}

function Import-PdfSharp {
    if ($script:PdfSharpLoaded) { return }
    $dll = Join-Path $PSScriptRoot "lib\PdfSharp.dll"
    if (-not (Test-Path -LiteralPath $dll)) { throw "缺少 PDF 合并组件：$dll" }
    Add-Type -Path $dll
    $script:PdfSharpLoaded = $true
}

function Get-PdfPageCount {
    param([string]$PdfFile)
    Import-PdfSharp
    if (-not (Test-Path -LiteralPath $PdfFile)) { return 0 }
    $document = [PdfSharp.Pdf.IO.PdfReader]::Open($PdfFile, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::Import)
    try { return [int]$document.PageCount }
    finally { $document.Close(); $document.Dispose() }
}

function Merge-PdfFiles {
    param([string[]]$InputFiles, [string]$OutputFile)
    Import-PdfSharp
    $files = @($InputFiles | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
    if (-not $files.Count) { throw "没有可合并的 PDF 文件" }
    $output = New-Object PdfSharp.Pdf.PdfDocument
    try {
        foreach ($file in $files) {
            $input = [PdfSharp.Pdf.IO.PdfReader]::Open($file, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::Import)
            try {
                for ($i = 0; $i -lt $input.PageCount; $i++) { $output.AddPage($input.Pages[$i]) | Out-Null }
            }
            finally { $input.Close(); $input.Dispose() }
        }
        if (Test-Path -LiteralPath $OutputFile) { Remove-Item -LiteralPath $OutputFile -Force }
        $output.Save($OutputFile)
    }
    finally { $output.Close(); $output.Dispose() }
    $OutputFile
}

function Convert-ZplVolumeLabelToPdfs {
    param([string]$ZplFile, [int]$ChunkSize = 40, [int]$ExpectedCount = 0)
    if (-not (Test-Path -LiteralPath $ZplFile)) { return "" }
    $pdfFile = [IO.Path]::ChangeExtension($ZplFile, ".pdf")
    $zpl = Get-Content -LiteralPath $ZplFile -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($zpl)) { return "" }
    $labels = @([regex]::Matches($zpl, "(?s)\^XA.*?\^XZ") | ForEach-Object { $_.Value })
    if (-not $labels.Count) { $labels = @($zpl) }
    if ($ExpectedCount -gt 0 -and $labels.Count -ne $ExpectedCount) {
        throw "外箱标原始数据不完整：应有 $ExpectedCount 箱，后台返回 $($labels.Count) 张标签"
    }
    if ($ExpectedCount -gt 0) {
        $sequence = @($labels | ForEach-Object {
            $match = [regex]::Match([string]$_, '"id"\s*:\s*"[^"/]+/(\d+)"')
            if ($match.Success) { [int]$match.Groups[1].Value }
        })
        if ($sequence.Count -eq $labels.Count) {
            $actual = @($sequence | Sort-Object -Unique)
            $missing = @(1..$ExpectedCount | Where-Object { $_ -notin $actual })
            if ($actual.Count -ne $ExpectedCount -or $missing.Count) {
                $missingText = if ($missing.Count) { [string]::Join("、", $missing) } else { "存在重复箱号" }
                throw "外箱标箱号不连续：$missingText"
            }
            $orderedLabels = New-Object System.Collections.Generic.List[string]
            foreach ($boxNumber in 1..$ExpectedCount) {
                $index = [Array]::IndexOf([int[]]$sequence, [int]$boxNumber)
                $orderedLabels.Add([string]$labels[$index]) | Out-Null
            }
            $labels = $orderedLabels.ToArray()
        }
    }
    $tempDir = Join-Path ([IO.Path]::GetDirectoryName($pdfFile)) ("box_pdf_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    $parts = New-Object System.Collections.Generic.List[string]
    try {
        $chunkTotal = [int][Math]::Ceiling($labels.Count / [double]$ChunkSize)
        for ($start = 0; $start -lt $labels.Count; $start += $ChunkSize) {
            $end = [Math]::Min($start + $ChunkSize - 1, $labels.Count - 1)
            $expectedPages = $end - $start + 1
            $partNumber = [int]($start / $ChunkSize) + 1
            $targetPdf = Join-Path $tempDir ("part-{0:D3}.pdf" -f $partNumber)
            $chunk = [string]::Join("`n`n", $labels[$start..$end])
            $converted = $false
            $lastError = ""
            for ($attempt = 1; $attempt -le 3 -and -not $converted; $attempt++) {
                if (Test-Path -LiteralPath $targetPdf) { Remove-Item -LiteralPath $targetPdf -Force }
                try {
                    Invoke-WebRequest `
                        -Method Post `
                        -Uri "https://api.labelary.com/v1/printers/8dpmm/labels/4x4/" `
                        -Headers @{ Accept = "application/pdf" } `
                        -ContentType "application/x-www-form-urlencoded" `
                        -Body ([Text.Encoding]::UTF8.GetBytes($chunk)) `
                        -OutFile $targetPdf `
                        -UseBasicParsing `
                        -TimeoutSec 35 | Out-Null
                    $actualPages = Get-PdfPageCount $targetPdf
                    if ($actualPages -ne $expectedPages) { throw "应有 $expectedPages 页，实际 $actualPages 页" }
                    $converted = $true
                }
                catch {
                    $lastError = $_.Exception.Message
                    if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
                }
            }
            if (-not $converted) { throw "外箱标第 $partNumber/$chunkTotal 批转换失败：$lastError" }
            $parts.Add($targetPdf) | Out-Null
        }

        Merge-PdfFiles -InputFiles $parts.ToArray() -OutputFile $pdfFile | Out-Null
        $mergedPages = Get-PdfPageCount $pdfFile
        if ($mergedPages -ne $labels.Count) {
            if (Test-Path -LiteralPath $pdfFile) { Remove-Item -LiteralPath $pdfFile -Force }
            throw "外箱标完整性校验失败：应有 $($labels.Count) 页，合并后为 $mergedPages 页"
        }
        return @($pdfFile)
    }
    finally {
        if (Test-Path -LiteralPath $tempDir) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-OutputFileForDownload {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { throw "文件路径不能为空" }
    $root = [IO.Path]::GetFullPath($OutputDir)
    $raw = [Uri]::UnescapeDataString([string]$Path)
    if ($raw -match '^/([A-Za-z]:[\\/].+)$') { $raw = $matches[1] }
    $file = if ([IO.Path]::IsPathRooted($raw)) { [IO.Path]::GetFullPath($raw) } else { [IO.Path]::GetFullPath((Join-Path $OutputDir $raw)) }
    $rootWithSlash = $root.TrimEnd("\", "/") + [IO.Path]::DirectorySeparatorChar
    if (-not $file.StartsWith($rootWithSlash, [StringComparison]::OrdinalIgnoreCase)) {
        $file = [IO.Path]::GetFullPath((Join-Path $OutputDir ([IO.Path]::GetFileName($raw))))
    }
    if (-not $file.StartsWith($rootWithSlash, [StringComparison]::OrdinalIgnoreCase)) { throw "只能下载 outputs 目录下的文件" }
    if (-not (Test-Path -LiteralPath $file)) { throw "文件不存在：$file" }
    $file
}

function Get-RequestQueryValue {
    param($Request, [string]$Name)
    $rawUrl = [string]$Request.RawUrl
    $match = [regex]::Match($rawUrl, "(?:\?|&)$([regex]::Escape($Name))=([^&]*)")
    if ($match.Success) {
        $encoded = $match.Groups[1].Value.Replace("+", "%20")
        return [System.Net.WebUtility]::UrlDecode($encoded)
    }
    return [string]$Request.QueryString[$Name]
}

function Get-IdFromText {
    param([string]$Text, [string]$Pattern)
    $m = [regex]::Match([string]$Text, $Pattern)
    if ($m.Success) { return $m.Groups[1].Value }
    ""
}

function Get-FirstNumericId {
    param($Value)
    if ($null -eq $Value) { return "" }
    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        foreach ($entry in @($Value)) {
            $id = Get-FirstNumericId $entry
            if ($id) { return $id }
        }
        return ""
    }
    $text = [string]$Value
    $match = [regex]::Match($text, "\d+")
    if ($match.Success) { return $match.Value }
    ""
}

function Get-InboundRecordsFromResponse {
    param($Json, [string]$Text)
    $records = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $addRecord = {
        param([string]$Id, $Source)
        $cleanId = Get-FirstNumericId $Id
        if (-not $cleanId -or $seen.ContainsKey($cleanId)) { return }
        $seen[$cleanId] = $true
        $boxes = ""
        $quantity = ""
        try {
            foreach ($name in @("declared_volumes_quantity", "volumes", "boxes", "volume_quantity")) {
                if ($Source -and $Source.PSObject.Properties[$name] -and $Source.$name) {
                    $boxes = Get-FirstNumericId $Source.$name
                    break
                }
            }
            foreach ($name in @("units_count", "declared_units", "quantity", "total_units")) {
                if ($Source -and $Source.PSObject.Properties[$name] -and $Source.$name) {
                    $quantity = Get-FirstNumericId $Source.$name
                    break
                }
            }
        }
        catch {}
        $records.Add([pscustomobject]@{ inboundId = $cleanId; boxes = $boxes; quantity = $quantity }) | Out-Null
    }
    $visit = {
        param($Node)
        if ($null -eq $Node) { return }
        if ($Node -is [System.Collections.IEnumerable] -and -not ($Node -is [string])) {
            foreach ($entry in @($Node)) { & $visit $entry }
            return
        }
        try {
            $props = $Node.PSObject.Properties
            foreach ($idName in @("inbound_id", "inboundId", "id")) {
                if ($props[$idName]) {
                    $idValue = $Node.$idName
                    if ($idValue -is [System.Collections.IEnumerable] -and -not ($idValue -is [string])) {
                        foreach ($entry in @($idValue)) { & $addRecord ([string]$entry) $Node }
                    }
                    else {
                        & $addRecord ([string]$idValue) $Node
                    }
                    break
                }
            }
            foreach ($name in @("results", "inbounds", "shipments", "data", "items")) {
                if ($props[$name]) { & $visit $Node.$name }
            }
        }
        catch {}
    }
    & $visit $Json
    if (-not $records.Count) {
        foreach ($match in [regex]::Matches([string]$Text, "inbounds/(\d+)")) {
            & $addRecord $match.Groups[1].Value $null
        }
    }
    $records.ToArray()
}

function New-InboundViaWebSession {
    param([string]$Store, $Group, [string]$EstimatedDateId)
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $shipmentName = [string]$Group.shipmentName
    $items = @($Group.items | ForEach-Object {
        [ordered]@{
            id = [string]$_.user_product_id
            shipmentUnits = [int]$_.quantity
            fcVirtual = [ordered]@{ segment = "totable" }
            starProduct = $false
            suggestedQuantity = [string]$_.quantity
            isSuper = $false
            isStarProduct = $false
            recommendedQuantity = $null
            benefitId = "-"
            stockLevel = "-"
        }
    })
    $planBody = [ordered]@{ estimatedDateId = $EstimatedDateId; planType = "custom"; units = $items }
    $planRes = Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/stock-management/shipment-planning/api/main/plan-validation" -Body $planBody -Referer "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans"
    $planJson = ConvertFrom-ResponseJson $planRes
    $planText = [string]$planRes.Content
    if (-not ($planJson.redirectUrl -or $planJson.redirect_url -or $planJson.planId -or $planJson.id) -and [string]$planJson.validationTypeAlert -eq "STAR_PRODUCTS" -and $planJson.createPlanBody) {
        $planRes = Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/stock-management/shipment-planning/api/main/plan-create" -Body $planJson.createPlanBody -Referer "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans"
        $planJson = ConvertFrom-ResponseJson $planRes
        $planText = [string]$planRes.Content
    }
    $redirect = if ($planJson.redirectUrl) { [string]$planJson.redirectUrl } elseif ($planJson.redirect_url) { [string]$planJson.redirect_url } else { "" }
    $planId = if ($planJson.planId) { [string]$planJson.planId } elseif ($planJson.id) { [string]$planJson.id } else { Get-IdFromText "$redirect`n$planText" "plans/(\d+)" }
    if (-not $planId) {
        if ($planJson.validationTypeAlert) {
            $title = if ($planJson.title) { [string]$planJson.title } else { [string]$planJson.validationTypeAlert }
            $subTitle = if ($planJson.subTitle) { [string]$planJson.subTitle } elseif ($planJson.description) { [string]$planJson.description } else { "" }
            throw "后台要求人工确认：$title $subTitle"
        }
        throw "未识别到 planId：$($planText.Substring(0, [Math]::Min(500, $planText.Length)))"
    }

    Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/shipping/plans/$planId/preview" -Referer "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans" | Out-Null
    Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/api/shipping/plans/$planId/status" -Referer "https://global-selling.mercadolibre.com/shipping/plans/$planId/inbounds" | Out-Null
    Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/api/shipping/plans/$planId/preview/confirm-placements" -Referer "https://global-selling.mercadolibre.com/shipping/plans/$planId/inbounds" | Out-Null

    $inbRes = $null
    $lastInboundError = ""
    for ($attempt = 1; $attempt -le 8; $attempt++) {
        try {
            Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/api/shipping/plans/$planId/status" -Referer "https://global-selling.mercadolibre.com/shipping/plans/$planId/inbounds" | Out-Null
            $inbRes = Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/api/shipping/plans/$planId/inbounds" -Referer "https://global-selling.mercadolibre.com/shipping/plans/$planId/inbounds"
            break
        }
        catch {
            $lastInboundError = $_.Exception.Message
            Start-Sleep -Milliseconds 900
        }
    }
    if (-not $inbRes) { throw "已创建 plan $planId，但未生成 inbound：$lastInboundError" }
    $inbJson = ConvertFrom-ResponseJson $inbRes
    $inbText = [string]$inbRes.Content
    $inboundRecords = @(Get-InboundRecordsFromResponse -Json $inbJson -Text $inbText)
    $inboundId = if ($inboundRecords.Count) { [string]$inboundRecords[0].inboundId } else { Get-IdFromText $inbText "inbounds/(\d+)" }
    if (-not $inboundId) { throw "未识别到 inboundId：$($inbText.Substring(0, [Math]::Min(500, $inbText.Length)))" }
    $inboundIds = @($inboundRecords | ForEach-Object { [string]$_.inboundId })

    $nameWarning = ""
    if (@($inboundIds).Count -gt 1) {
        $nameWarning = "后台为该计划返回多个 inbound：$($inboundIds -join ', ')；当前先使用 $inboundId 继续预生成。"
    }
    try {
        Invoke-GlobalSelling -Store $Store -Method "PUT" -Path "/api/shipping/inbounds/$inboundId/hub-v2/change-inbound-name" -Body ([ordered]@{ name = $shipmentName }) -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/hub-v2" | Out-Null
    }
    catch {
        $renameWarning = "货件已预生成，但后台改名接口未成功：$([string]$_.Exception.Message)"
        $nameWarning = if ($nameWarning) { "$nameWarning $renameWarning" } else { $renameWarning }
    }

    $trackingId = $inboundId
    $traceDates = Get-TraceabilityDates
    $traceability = [ordered]@{
        estimated_date = $traceDates.estimated_date
        freight_forwarder_id = 1
        tracking_id = $trackingId
        delivery_type = "SF"
        arrival_date_from = $traceDates.arrival_date_from
        arrival_date_to = $traceDates.arrival_date_to
        is_arrived = $false
        inbound_id = [int64]$inboundId
        tracking_doc_type = "TID"
    }
    Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/validations" -Body ([ordered]@{ tracking = [ordered]@{ id = $trackingId; document_type = "TID" } }) -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null
    Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/confirm/$inboundId" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null
    Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/save/$inboundId" -Body $traceability -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null

    $boxes = [int]$(if ($Group.boxes) { $Group.boxes } else { 1 })
    if ($boxes -le 0) { $boxes = 1 }
    [pscustomobject]@{ store = $Store; shipmentName = $shipmentName; planId = $planId; inboundId = $inboundId; inboundIds = $inboundIds; inbounds = $inboundRecords; boxes = $boxes; traceability = $traceability; files = @(); status = "pre_generated"; warning = $nameWarning }
}

function Complete-InboundViaWebSession {
    param($Payload)
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $store = ([string]$Payload.store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($store)) { throw "Unsupported store: $store" }
    $inboundId = [string]$Payload.inboundId
    if ([string]::IsNullOrWhiteSpace($inboundId)) { throw "inboundId 不能为空" }
    $shipmentName = [string]$Payload.shipmentName
    $boxes = [int]$(if ($Payload.boxes) { $Payload.boxes } else { 0 })
    if ($boxes -le 0) {
        try {
            $detailRes = Invoke-GlobalSelling -Store $store -Method "GET" -Path "/api/shipping/inbounds/$inboundId/hub-v2" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/hub-v2"
            $detail = ConvertFrom-ResponseJson $detailRes
            foreach ($step in @($detail.steps)) {
                if ([string]$step.id -eq "volumes" -and $step.volumes_quantities) {
                    foreach ($name in @("package", "multi_sku", "mono_sku")) {
                        $prop = $step.volumes_quantities.PSObject.Properties[$name]
                        $value = if ($prop -and $null -ne $prop.Value) { [int]$prop.Value } else { 0 }
                        if ($value -gt 0) { $boxes += $value }
                    }
                }
            }
        }
        catch {}
    }
    if ($boxes -le 0) { $boxes = 1 }

    $traceDates = Get-TraceabilityDates
    $incomingTrace = $Payload.traceability
    $trackingId = if ($incomingTrace.tracking_id) { [string]$incomingTrace.tracking_id } else { $inboundId }
    $traceability = [ordered]@{
        estimated_date = if ($incomingTrace.estimated_date) { [string]$incomingTrace.estimated_date } else { $traceDates.estimated_date }
        freight_forwarder_id = if ($incomingTrace.freight_forwarder_id) { [int]$incomingTrace.freight_forwarder_id } else { 1 }
        tracking_id = $trackingId
        delivery_type = if ($incomingTrace.delivery_type) { [string]$incomingTrace.delivery_type } else { "SF" }
        arrival_date_from = if ($incomingTrace.arrival_date_from) { [string]$incomingTrace.arrival_date_from } else { $traceDates.arrival_date_from }
        arrival_date_to = if ($incomingTrace.arrival_date_to) { [string]$incomingTrace.arrival_date_to } else { $traceDates.arrival_date_to }
        is_arrived = $false
        inbound_id = [int64]$inboundId
        tracking_doc_type = if ($incomingTrace.tracking_doc_type) { [string]$incomingTrace.tracking_doc_type } else { "TID" }
    }
    Invoke-GlobalSelling -Store $store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/validations" -Body ([ordered]@{ tracking = [ordered]@{ id = $trackingId; document_type = $traceability.tracking_doc_type } }) -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null
    Invoke-GlobalSelling -Store $store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/confirm/$inboundId" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null
    Invoke-GlobalSelling -Store $store -Method "POST" -Path "/shipping/inbounds/$inboundId/cbt/traceability/api/save/$inboundId" -Body $traceability -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/cbt/traceability" | Out-Null
    $files = New-Object System.Collections.Generic.List[object]
    Invoke-GlobalSelling -Store $store -Method "GET" -Path "/shipping/inbounds/$inboundId/labeling" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/hub-v2" | Out-Null
    Invoke-GlobalSelling `
        -Store $store `
        -Method "POST" `
        -Path "/api/shipping/inbounds/$inboundId/labeling/post-condition" `
        -Body ([ordered]@{ clean_errors = $true }) `
        -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/labeling" `
        -ExtraHeaders @{ "x-shipping-interaction-step" = "post-condition-labeling" } | Out-Null
    foreach ($item in @($Payload.items)) {
        $mlcode = [string]$item.user_product_id
        $qty = [int]$item.quantity
        if ([string]::IsNullOrWhiteSpace($mlcode) -or $qty -le 0) { continue }
        $fallback = "Product-labels-$mlcode.pdf"
        $tmp = Join-Path $OutputDir ("{0}-{1}-{2}" -f $store, $inboundId, $fallback)
        $res = Invoke-GlobalSelling -Store $store -Method "GET" -Path "/api/shipping/inbounds/$inboundId/labeling/inventory/$([Uri]::EscapeDataString($mlcode))?printer_type=pdf&quantity=$qty&label_size=6_x_4&locale=en-US&source=front&columns=1" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/labeling" -OutFile $tmp
        $files.Add([pscustomobject]@{ type = "backend_product_label"; mlcode = $mlcode; file = $tmp; content_type = [string]$res.Headers["Content-Type"] }) | Out-Null
    }
    Invoke-GlobalSelling `
        -Store $store `
        -Method "POST" `
        -Path "/api/shipping/inbounds/$inboundId/labeling/post-condition" `
        -Body ([ordered]@{ clean_errors = $true }) `
        -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/labeling" `
        -ExtraHeaders @{ "x-shipping-interaction-step" = "post-condition-labeling" } | Out-Null

    $boxBaseName = Get-SafeFileName ("{0}-{1}-{2}箱" -f (Get-StoreLabel $store), $inboundId, $boxes)
    $boxFile = Join-Path $OutputDir ("$boxBaseName.txt")
    $volRes = Invoke-GlobalSelling -Store $store -Method "POST" -Path "/api/shipping/inbounds/$inboundId/volumes/volumes" -Body ([ordered]@{ type = "volume"; from = 1; label_size = "10_x_10"; printer_type = "zpl2"; quantity = $boxes }) -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/volumes" -OutFile $boxFile
    $files.Add([pscustomobject]@{ type = "volume_label"; file = $boxFile; content_type = [string]$volRes.Headers["Content-Type"] }) | Out-Null
    $boxPdfs = @(Convert-ZplVolumeLabelToPdfs -ZplFile $boxFile -ExpectedCount $boxes)
    foreach ($boxPdf in $boxPdfs) {
        if ($boxPdf) {
            $files.Add([pscustomobject]@{ type = "volume_label_pdf"; file = $boxPdf; source = $boxFile; content_type = "application/pdf" }) | Out-Null
        }
    }
    Invoke-GlobalSelling -Store $store -Method "PUT" -Path "/api/shipping/inbounds/$inboundId/volumes/volumes" -Body ([ordered]@{ declared_volumes_quantity = $boxes; declared_pallet_mono_sku_quantity = $null; declared_pallet_multi_sku_quantity = $null; declared_volumes_pallet_multi_quantity = $null; declared_fragile_volumes_quantity = 0 }) -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/volumes" | Out-Null

    [pscustomobject]@{ store = $store; shipmentName = $shipmentName; inboundId = $inboundId; boxes = $boxes; traceability = $traceability; files = $files.ToArray(); status = "completed" }
}

function Download-ManagedBoxLabels {
    param($Payload)
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $store = ([string]$Payload.store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($store)) { throw "Unsupported store: $store" }
    $inboundId = [string]$Payload.inboundId
    if ([string]::IsNullOrWhiteSpace($inboundId)) { throw "inboundId 不能为空" }
    $boxes = [int]$(if ($Payload.boxes) { $Payload.boxes } else { 1 })
    if ($boxes -le 0) { $boxes = Get-InboundBoxCountFromHub -Store $store -InboundId $inboundId }
    if ($boxes -le 0) { $boxes = 1 }

    $boxBaseName = Get-SafeFileName ("{0}-{1}-{2}箱" -f (Get-StoreLabel $store), $inboundId, $boxes)
    $boxFile = Join-Path $OutputDir ("$boxBaseName.txt")
    $res = Invoke-GlobalSelling `
        -Store $store `
        -Method "POST" `
        -Path "/api/shipping/inbounds/$inboundId/volumes/volumes" `
        -Body ([ordered]@{ type = "volume"; from = 1; label_size = "10_x_10"; printer_type = "zpl2"; quantity = $boxes }) `
        -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/volumes" `
        -OutFile $boxFile
    $pdfs = @(Convert-ZplVolumeLabelToPdfs -ZplFile $boxFile -ExpectedCount $boxes)
    if (-not $pdfs.Count) { throw "箱标 ZPL 已下载，但 PDF 转换失败。请稍后重试，或检查网络是否能访问 Labelary 转换服务。" }
    $files = New-Object System.Collections.Generic.List[object]
    $files.Add([pscustomobject]@{ type = "volume_label"; file = $boxFile; content_type = [string]$res.Headers["Content-Type"] }) | Out-Null
    foreach ($pdf in $pdfs) {
        $files.Add([pscustomobject]@{ type = "volume_label_pdf"; file = $pdf; source = $boxFile; content_type = "application/pdf" }) | Out-Null
    }
    [pscustomobject]@{
        ok = $true
        store = $store
        storeLabel = Get-StoreLabel $store
        inboundId = $inboundId
        boxes = $boxes
        files = $files.ToArray()
    }
}

function Cancel-ManagedInbound {
    param($Payload)
    $store = ([string]$Payload.store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($store)) { throw "Unsupported store: $store" }
    $inboundId = [string]$Payload.inboundId
    if ([string]::IsNullOrWhiteSpace($inboundId)) { throw "inboundId 不能为空" }
    $referer = "https://global-selling.mercadolibre.com/shipping/inbounds/$inboundId/hub-v2"
    $penaltyCharge = $null
    try {
        $penaltyRes = Invoke-GlobalSelling -Store $store -Method "GET" -Path "/api/shipping/inbounds/$inboundId/flow/penalty/simulation" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds"
        $penaltyData = ConvertFrom-ResponseJson $penaltyRes
        if ($penaltyData -and $penaltyData.PSObject.Properties["charge_to_pay"]) {
            $penaltyCharge = $penaltyData.charge_to_pay
        }
    }
    catch {}

    try {
        Invoke-GlobalSelling -Store $store -Method "GET" -Path "/api/shipping/inbounds/lock-status" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds" | Out-Null
    }
    catch {}

    $cancelBody = [ordered]@{ displayed_penalty_charge = $penaltyCharge }
    $legacyBody = [ordered]@{ reason = "seller_cancelled"; inbound_id = [int64]$inboundId }
    $candidates = @(
        @{ method = "PUT"; path = "/api/shipping/inbounds/$inboundId/flow/units/cancel"; body = $cancelBody; headers = @{ "x-app-page-name" = "inbound" } },
        @{ method = "POST"; path = "/api/shipping/inbounds/$inboundId/cancel"; body = $legacyBody; headers = @{} },
        @{ method = "POST"; path = "/api/shipping/inbounds/$inboundId/cancellation"; body = $legacyBody; headers = @{} },
        @{ method = "POST"; path = "/api/shipping/inbounds/$inboundId/cancelation"; body = $legacyBody; headers = @{} },
        @{ method = "POST"; path = "/api/shipping/inbounds/$inboundId/hub-v2/cancel"; body = $legacyBody; headers = @{} },
        @{ method = "DELETE"; path = "/api/shipping/inbounds/$inboundId"; body = $null }
    )
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($candidate in $candidates) {
        try {
            $extraHeaders = @{}
            if ($candidate.ContainsKey("headers") -and $candidate.headers) { $extraHeaders = $candidate.headers }
            $res = Invoke-GlobalSelling -Store $store -Method $candidate.method -Path $candidate.path -Body $candidate.body -Referer $referer -ExtraHeaders $extraHeaders
            $data = ConvertFrom-ResponseJson $res
            return [pscustomobject]@{
                ok = $true
                store = $store
                storeLabel = Get-StoreLabel $store
                inboundId = $inboundId
                endpoint = $candidate.path
                penaltyCharge = $penaltyCharge
                result = $data
            }
        }
        catch {
            $errors.Add("$($candidate.method) $($candidate.path)：$([string]$_.Exception.Message)") | Out-Null
        }
    }
    throw "未能取消货件，已尝试后台取消接口但均失败：$($errors -join '；')"
}

function Get-ManagedInbounds {
    param(
        [string]$Store,
        [string]$Query = "",
        [string]$Status = "",
        [int]$Page = 1,
        [int]$Limit = 20
    )
    $storeKey = ([string]$Store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($storeKey)) { throw "Unsupported store: $Store" }
    if ($Page -lt 1) { $Page = 1 }
    if ($Limit -lt 1 -or $Limit -gt 100) { $Limit = 20 }
    $offset = ($Page - 1) * $Limit
    $params = [ordered]@{
        query = [string]$Query
        page = [string]$Page
        status = [string]$Status
        orders = ""
        offset = [string]$offset
        limit = [string]$Limit
    }
    $queryString = ($params.GetEnumerator() | ForEach-Object {
        "{0}={1}" -f [Uri]::EscapeDataString([string]$_.Key), [Uri]::EscapeDataString([string]$_.Value)
    }) -join "&"
    $res = Invoke-GlobalSelling -Store $storeKey -Method "GET" -Path "/api/shipping/inbounds/search?$queryString" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds"
    $data = ConvertFrom-ResponseJson $res
    $filteredResults = @($data.results | Where-Object {
        $statusText = ([string]$(if ($_.status) { $_.status } elseif ($_.inbound_status) { $_.inbound_status } else { "" })).Trim().ToLowerInvariant()
        -not ($statusText -eq "closed_ok" -or $statusText.StartsWith("closed_") -or $statusText -match "completed|finished|done|cancelled|canceled|expired|已完成|完结|已过期|已取消|closed")
    })
    [pscustomobject]@{
        ok = $true
        store = $storeKey
        storeLabel = Get-StoreLabel $storeKey
        query = $Query
        status = $Status
        page = $Page
        limit = $Limit
        paging = $data.paging
        results = $filteredResults
        available_filters = @($data.available_filters)
        raw = $data
    }
}

function Get-InboundBoxCountFromHub {
    param([string]$Store, [string]$InboundId)
    try {
        $hubRes = Invoke-GlobalSelling -Store $Store -Method "GET" -Path "/api/shipping/inbounds/$InboundId/hub-v2" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
        $hub = ConvertFrom-ResponseJson $hubRes
        $boxes = 0
        foreach ($step in @($hub.steps)) {
            if ([string]$step.id -ne "volumes" -or -not $step.volumes_quantities) { continue }
            foreach ($name in @("package", "multi_sku", "mono_sku", "declared", "total")) {
                $prop = $step.volumes_quantities.PSObject.Properties[$name]
                if ($prop) { $boxes += [int](To-Number $prop.Value) }
            }
        }
        if ($boxes -gt 0) { return $boxes }
        foreach ($name in @("declared_volumes_quantity", "volumes_count", "volume_quantity", "boxes", "volumes")) {
            $prop = $hub.PSObject.Properties[$name]
            if ($prop) {
                $value = [int](To-Number $prop.Value)
                if ($value -gt 0) { return $value }
            }
        }
    }
    catch {}
    return 0
}

function Get-ManagedInboundDetails {
    param([string]$Store, [string]$InboundId)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant()
    if (-not $StoreFiles.ContainsKey($storeKey)) { throw "Unsupported store: $Store" }
    if ([string]::IsNullOrWhiteSpace($InboundId)) { throw "inboundId 不能为空" }
    $cacheKey = "$storeKey`:$InboundId"
    $cached = $script:InboundDetailsCache[$cacheKey]
    if ($cached -and ((Get-Date) - $cached.savedAt).TotalMinutes -lt 5) { return $cached.value }
    $paths = @(
        @{
            path = "/shipping/inbounds/$InboundId/details"
            referer = "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
            source = "detail-page"
        },
        @{
            path = "/api/shipping/inbounds/$InboundId/hub-v2"
            referer = "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
            source = "hub-v2"
        },
        @{
            path = "/api/shipping/inbounds/$InboundId/hub-v2/labels/preparation-instructions?locale=en-US"
            referer = "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
            source = "preparation-instructions"
        },
        @{
            path = "/api/shipping/inbounds/$InboundId/details"
            referer = "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
            source = "details"
        }
    )
    $errors = New-Object System.Collections.Generic.List[string]
    try {
        $htmlRes = Invoke-GlobalSelling -Store $storeKey -Method "GET" -Path "/shipping/inbounds/$InboundId/details" -Referer "https://global-selling.mercadolibre.com/shipping/inbounds/$InboundId/hub-v2"
        $html = [string]$htmlRes.Content
        $items = @(ConvertFrom-InboundDetailsHtml -Store $storeKey -Html $html)
        if ($items.Count -gt 0) {
            $boxes = Get-InboundBoxCountFromHub -Store $storeKey -InboundId $InboundId
            $result = [pscustomobject]@{
                ok = $true
                store = $storeKey
                storeLabel = Get-StoreLabel $storeKey
                inboundId = $InboundId
                source = "details-html"
                boxes = $boxes
                detail = [pscustomobject]@{ items = $items; boxes = $boxes }
            }
            $script:InboundDetailsCache[$cacheKey] = [pscustomobject]@{ savedAt = Get-Date; value = $result }
            return $result
        }
        $errors.Add("详情页未解析到 SKU 商品行") | Out-Null
    }
    catch {
        $errors.Add("接口 details-html 失败：$([string]$_.Exception.Message)") | Out-Null
    }
    foreach ($candidate in $paths) {
        try {
            $res = Invoke-GlobalSelling -Store $storeKey -Method "GET" -Path $candidate.path -Referer $candidate.referer
            $data = ConvertFrom-ResponseJson $res
            if (-not ($data.PSObject.Properties.Name -contains "raw")) {
                $boxes = Get-InboundBoxCountFromHub -Store $storeKey -InboundId $InboundId
                if ($boxes -gt 0 -and -not ($data.PSObject.Properties.Name -contains "boxes")) {
                    $data | Add-Member -NotePropertyName "boxes" -NotePropertyValue $boxes -Force
                }
                $result = [pscustomobject]@{
                    ok = $true
                    store = $storeKey
                    storeLabel = Get-StoreLabel $storeKey
                    inboundId = $InboundId
                    source = $candidate.source
                    boxes = $boxes
                    detail = $data
                }
                $script:InboundDetailsCache[$cacheKey] = [pscustomobject]@{ savedAt = Get-Date; value = $result }
                return $result
            }
            $sample = if ($data.raw) { ([string]$data.raw).Substring(0, [Math]::Min(120, ([string]$data.raw).Length)) } else { "" }
            $errors.Add("接口 $($candidate.source) 返回非 JSON $sample") | Out-Null
        }
        catch {
            $errors.Add("接口 $($candidate.source) 失败：$([string]$_.Exception.Message)") | Out-Null
        }
    }
    throw "未能获取货件明细：$($errors -join '；')"
}

function New-WebSessionInbounds {
    param($Payload)
    $estimatedDateId = if ($Payload.estimatedDateId) { [string]$Payload.estimatedDateId } else { Get-NextInboundDateId }
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($group in @($Payload.groups)) {
        $store = ([string]$group.store).Trim().ToLowerInvariant()
        try { $results.Add([pscustomobject]@{ shipmentName = [string]$group.shipmentName; result = New-InboundViaWebSession -Store $store -Group $group -EstimatedDateId $estimatedDateId }) | Out-Null }
        catch { $results.Add([pscustomobject]@{ shipmentName = [string]$group.shipmentName; error = $_.Exception.Message }) | Out-Null }
    }
    [pscustomobject]@{ ok = $true; estimatedDateId = $estimatedDateId; results = $results.ToArray() }
}

function Invoke-MlApi {
    param(
        $Auth,
        [string]$Uri,
        [string]$Method = "GET",
        $Body = $null
    )
    $headers = @{ Authorization = "Bearer $($Auth.access_token)"; Accept = "application/json" }
    for ($try = 1; $try -le 3; $try++) {
        try {
            if ($null -ne $Body) {
                $json = $Body | ConvertTo-Json -Depth 30
                return Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers -ContentType "application/json" -Body $json
            }
            return Invoke-RestMethod -Method $Method -Uri $Uri -Headers $headers
        }
        catch {
            $statusCode = 0
            try { $statusCode = [int]$_.Exception.Response.StatusCode } catch {}
            if ($try -lt 3 -and ($statusCode -eq 429 -or $statusCode -eq 408 -or $statusCode -ge 500)) {
                $delay = 2 * $try
                try {
                    $retryAfter = $_.Exception.Response.Headers["Retry-After"]
                    if ($retryAfter) { $delay = [Math]::Max($delay, [int]$retryAfter) }
                }
                catch {}
                Start-Sleep -Seconds $delay
                continue
            }
            $responseText = ""
            try {
                if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $responseText = [string]$_.ErrorDetails.Message }
            }
            catch {}
            try {
                if (-not $responseText) {
                    $stream = $_.Exception.Response.GetResponseStream()
                    if ($stream) {
                    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
                    $responseText = $reader.ReadToEnd()
                    }
                }
            }
            catch {}
            if ($responseText) {
                throw "Mercado API $Method $Uri returned $statusCode`: $responseText"
            }
            throw
        }
    }
}

function Invoke-LingxingMcpTool {
    param([string]$Name, $Arguments)
    if ([string]::IsNullOrWhiteSpace($LingxingMcpKey)) { throw "未配置领星 MCP Key" }
    $headers = @{
        "X-Mcp-Key" = $LingxingMcpKey
        "Accept" = "application/json, text/event-stream"
        "Content-Type" = "application/json"
    }
    $body = @{
        jsonrpc = "2.0"
        id = [int]((Get-Date).Ticks % 1000000000)
        method = "tools/call"
        params = @{
            name = $Name
            arguments = $Arguments
        }
    } | ConvertTo-Json -Depth 50
    $res = Invoke-RestMethod -Method Post -Uri $LingxingMcpUrl -Headers $headers -Body $body -TimeoutSec 45
    if ($res.error) { throw "领星 MCP 调用失败：$($res.error.message)" }
    $text = [string](@($res.result.content | Where-Object { $_.text } | Select-Object -First 1).text)
    if (-not $text) { return $res.result }
    $payload = $text | ConvertFrom-Json
    if ($payload.data -and $payload.data.msg -and ([string]$payload.data.msg -match "暂无|权限|开启权限")) {
        throw [string]$payload.data.msg
    }
    if ($payload.code -ne 0) { throw "领星返回错误：$($payload.message)" }
    $payload
}

function Get-LingxingMcpTools {
    if ([string]::IsNullOrWhiteSpace($LingxingMcpKey)) { throw "未配置领星 MCP Key" }
    $headers = @{
        "X-Mcp-Key" = $LingxingMcpKey
        "Accept" = "application/json, text/event-stream"
        "Content-Type" = "application/json"
    }
    $body = @{
        jsonrpc = "2.0"
        id = [int]((Get-Date).Ticks % 1000000000)
        method = "tools/list"
    } | ConvertTo-Json -Depth 20
    $res = Invoke-RestMethod -Method Post -Uri $LingxingMcpUrl -Headers $headers -Body $body -TimeoutSec 45
    if ($res.error) { throw "领星 MCP 工具列表读取失败：$($res.error.message)" }
    @($res.result.tools)
}

function Get-NestedProp {
    param($Object, [string[]]$Names)
    if ($null -eq $Object) { return $null }
    foreach ($name in $Names) {
        if ($Object.PSObject.Properties.Name -contains $name -and $null -ne $Object.$name -and [string]$Object.$name -ne "") {
            return $Object.$name
        }
    }
    foreach ($prop in @($Object.PSObject.Properties)) {
        $value = $prop.Value
        if ($null -eq $value -or $value -is [string] -or $value -is [ValueType]) { continue }
        if ($value -is [System.Collections.IEnumerable]) {
            foreach ($item in @($value)) {
                if ($item -is [string] -or $item -is [ValueType]) { continue }
                $found = Get-NestedProp -Object $item -Names $Names
                if ($found) { return $found }
            }
        }
        else {
            $found = Get-NestedProp -Object $value -Names $Names
            if ($found) { return $found }
        }
    }
    $null
}

function Get-NestedArrayProp {
    param($Object, [string[]]$Names)
    foreach ($name in $Names) {
        $value = Get-NestedProp -Object $Object -Names @($name)
        if ($value -and $value -is [System.Collections.IEnumerable] -and -not ($value -is [string])) { return @($value) }
    }
    @()
}

function Get-LingxingRowsFromPayload {
    param($Payload)
    foreach ($name in @("list", "rows", "data", "items", "records")) {
        $value = Get-NestedProp -Object $Payload.data -Names @($name)
        if ($value -and $value -is [System.Collections.IEnumerable] -and -not ($value -is [string])) { return @($value) }
    }
    if ($Payload.data -and ($Payload.data.PSObject.Properties.Name -contains "total")) { return @() }
    @($Payload.data)
}

function Get-LingxingProductBySku {
    param([string]$Sku)
    $tools = @(Get-LingxingMcpTools)
    $candidates = @($tools | Where-Object {
        $name = [string]$_.name
        $desc = [string]$_.description
        $text = "$name $desc"
        $isProductManage = $text -match "产品详情|产品管理|商品管理|产品资料|商品资料|本地产品|本地SKU|品名/SKU|SKU资料|SKU 信息|product.*detail|product.*manage|product.*list"
        $isForbiddenScope = $name -eq "erp_listing" -or $text -match "Listing|刊登|广告|FBA库存|产品表现|ASIN"
        $isProductManage -and -not $isForbiddenScope
    })
    if ($candidates.Count -eq 0) {
        throw "当前领星 MCP 没有暴露产品详情/SKU资料读取工具。本模块不会调用 erp_listing。请在领星 MCP 或 OpenAPI 中开放查询本地产品详情/批量查询本地产品详情能力后重试。"
    }

    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($tool in $candidates) {
        $schema = $tool.inputSchema
        $props = if ($schema -and $schema.properties) { $schema.properties.PSObject.Properties.Name } else { @() }
        $arguments = @{}
        foreach ($name in @("offset", "page_offset")) { if ($props -contains $name) { $arguments[$name] = 0 } }
        foreach ($name in @("length", "limit", "page_size", "pageSize")) { if ($props -contains $name) { $arguments[$name] = 10 } }
        foreach ($name in @("page", "current_page")) { if ($props -contains $name) { $arguments[$name] = 1 } }
        if ($props -contains "exact_search") { $arguments["exact_search"] = "1" }
        if ($props -contains "search_field") { $arguments["search_field"] = "sku" }
        if ($props -contains "search_value") { $arguments["search_value"] = @($Sku) }
        elseif ($props -contains "sku") { $arguments["sku"] = $Sku }
        elseif ($props -contains "local_sku") { $arguments["local_sku"] = $Sku }
        elseif ($props -contains "keyword") { $arguments["keyword"] = $Sku }
        elseif ($props -contains "search") { $arguments["search"] = $Sku }
        try {
            $payload = Invoke-LingxingMcpTool -Name ([string]$tool.name) -Arguments $arguments
            $rows = @(Get-LingxingRowsFromPayload $payload)
            $matched = @($rows | Where-Object {
                $value = Get-NestedProp -Object $_ -Names @("local_sku", "sku", "msku", "seller_sku", "领星SKU", "品名/SKU")
                $value -and ([string]$value).Trim().ToUpperInvariant() -eq $Sku.Trim().ToUpperInvariant()
            })
            if ($matched.Count -gt 0) { return $matched[0] }
            if ($rows.Count -gt 0) { return $rows[0] }
        }
        catch { $errors.Add("$($tool.name)：$($_.Exception.Message)") | Out-Null }
    }
    if ($errors.Count) { throw ($errors -join "；") }
    throw "领星没有找到 SKU：$Sku"
}

function Get-ImageUrlsFromProduct {
    param($Product)
    $urls = New-Object System.Collections.Generic.List[string]
    foreach ($name in @("image_url", "main_image", "pic_url", "picture_url", "img_url", "small_image_url")) {
        $value = Get-NestedProp -Object $Product -Names @($name)
        if ($value -and [string]$value -match "^https?://") { $urls.Add([string]$value) | Out-Null }
    }
    foreach ($arrayName in @("images", "image_list", "pic_list", "pictures")) {
        foreach ($item in @(Get-NestedArrayProp -Object $Product -Names @($arrayName))) {
            if ($item -is [string] -and $item -match "^https?://") { $urls.Add([string]$item) | Out-Null; continue }
            $value = Get-NestedProp -Object $item -Names @("url", "image_url", "src")
            if ($value -and [string]$value -match "^https?://") { $urls.Add([string]$value) | Out-Null }
        }
    }
    @($urls | Select-Object -Unique | Select-Object -First 12)
}

function Find-MercadoCategory {
    param($Auth, [string]$SiteId, [string]$Title)
    if ([string]::IsNullOrWhiteSpace($Title)) { return "" }
    try {
        $q = [Uri]::EscapeDataString($Title)
        $res = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/sites/$SiteId/domain_discovery/search?limit=1&q=$q"
        $first = @($res) | Select-Object -First 1
        if ($first.category_id) { return [string]$first.category_id }
    }
    catch {}
    ""
}

function Invoke-MercadoPublicApi {
    param([string]$Uri)
    Invoke-RestMethod -Method "GET" -Uri $Uri -Headers @{ Accept = "application/json" }
}

function Search-MercadoCategories {
    param([string]$SiteId = "MLM", [string]$Query = "", [int]$Limit = 8)
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $limitValue = [Math]::Min([Math]::Max($Limit, 1), 20)
    if ([string]::IsNullOrWhiteSpace($Query)) {
        return [pscustomobject]@{ ok = $true; siteId = $site; query = $Query; categories = @() }
    }
    $q = [Uri]::EscapeDataString($Query)
    $raw = Invoke-MercadoPublicApi -Uri "https://api.mercadolibre.com/sites/$site/domain_discovery/search?limit=$limitValue&q=$q"
    $rows = if ($raw.PSObject.Properties.Name -contains "value") { @($raw.value) } else { @($raw) }
    $categories = @($rows | ForEach-Object {
        [pscustomobject]@{
            categoryId = [string]$_.category_id
            categoryName = [string]$_.category_name
            domainId = [string]$_.domain_id
            domainName = [string]$_.domain_name
        }
    })
    [pscustomobject]@{ ok = $true; siteId = $site; query = $Query; categories = $categories }
}

function Get-MercadoCategoryAttributes {
    param([string]$CategoryId)
    $category = ([string]$CategoryId).Trim().ToUpperInvariant()
    if (-not $category) { throw "缺少类目 ID" }
    $raw = Invoke-MercadoPublicApi -Uri "https://api.mercadolibre.com/categories/$([Uri]::EscapeDataString($category))/attributes"
    $attrs = if ($raw.PSObject.Properties.Name -contains "value") { @($raw.value) } else { @($raw) }
    $required = @($attrs | Where-Object {
        $tags = $_.tags
        $tags -and ($tags.required -eq $true -or $tags.catalog_required -eq $true -or $tags.conditional_required -eq $true)
    } | ForEach-Object {
        [pscustomobject]@{
            id = [string]$_.id
            name = [string]$_.name
            valueType = [string]$_.value_type
            required = [bool]$_.tags.required
            catalogRequired = [bool]$_.tags.catalog_required
            conditionalRequired = [bool]$_.tags.conditional_required
            values = @($_.values | Select-Object -First 30 | ForEach-Object { [pscustomobject]@{ id = [string]$_.id; name = [string]$_.name } })
        }
    })
    [pscustomobject]@{
        ok = $true
        categoryId = $category
        required = $required
        attributes = @($attrs | ForEach-Object {
            [pscustomobject]@{
                id = [string]$_.id
                name = [string]$_.name
                valueType = [string]$_.value_type
                required = [bool]$_.tags.required
                catalogRequired = [bool]$_.tags.catalog_required
                conditionalRequired = [bool]$_.tags.conditional_required
            }
        })
    }
}

function ConvertTo-ExcelColumnName {
    param([int]$Index)
    $name = ""
    $n = $Index
    while ($n -gt 0) {
        $n--
        $name = [char](65 + ($n % 26)) + $name
        $n = [Math]::Floor($n / 26)
    }
    $name
}

function Escape-XmlText {
    param([string]$Text)
    [System.Security.SecurityElement]::Escape([string]$Text)
}

function New-XlsxInlineCellXml {
    param([int]$Row, [int]$Column, [string]$Value)
    $ref = "$(ConvertTo-ExcelColumnName $Column)$Row"
    $text = Escape-XmlText $Value
    "<c r=`"$ref`" t=`"inlineStr`"><is><t>$text</t></is></c>"
}

function New-XlsxSheetXml {
    param(
        [object[]]$Rows,
        [string]$Dimension = "",
        [string]$DataValidationFormula = "",
        [string]$DataValidationRange = ""
    )
    $rowXml = New-Object System.Collections.Generic.List[string]
    for ($r = 0; $r -lt $Rows.Count; $r++) {
        $values = @($Rows[$r])
        $cells = New-Object System.Collections.Generic.List[string]
        for ($c = 0; $c -lt $values.Count; $c++) {
            $value = [string]$values[$c]
            if ($value -ne "") { $cells.Add((New-XlsxInlineCellXml -Row ($r + 1) -Column ($c + 1) -Value $value)) | Out-Null }
        }
        $rowXml.Add("<row r=`"$($r + 1)`">$($cells -join '')</row>") | Out-Null
    }
    if (-not $Dimension) {
        $lastCol = 1
        foreach ($row in $Rows) { $lastCol = [Math]::Max($lastCol, @($row).Count) }
        $Dimension = "A1:$(ConvertTo-ExcelColumnName $lastCol)$([Math]::Max(1, $Rows.Count))"
    }
    $validationXml = ""
    if ($DataValidationFormula -and $DataValidationRange) {
        $formula = Escape-XmlText $DataValidationFormula
        $validationXml = "<dataValidations count=`"1`"><dataValidation type=`"list`" allowBlank=`"1`" showErrorMessage=`"1`" sqref=`"$DataValidationRange`"><formula1>$formula</formula1></dataValidation></dataValidations>"
    }
    @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <dimension ref="$Dimension"/>
  <sheetViews><sheetView workbookViewId="0"/></sheetViews>
  <sheetFormatPr defaultRowHeight="18"/>
  <sheetData>
    $($rowXml -join "`n    ")
  </sheetData>
  $validationXml
</worksheet>
"@
}

function Add-ZipTextEntry {
    param($Archive, [string]$Name, [string]$Text)
    $entry = $Archive.CreateEntry($Name, [System.IO.Compression.CompressionLevel]::Optimal)
    $stream = $entry.Open()
    try {
        $writer = New-Object System.IO.StreamWriter($stream, (New-Object System.Text.UTF8Encoding($false)))
        try { $writer.Write($Text) } finally { $writer.Dispose() }
    }
    finally { $stream.Dispose() }
}

function Get-ListingCategoryCachePath {
    param([string]$SiteId)
    if (-not (Test-Path -LiteralPath $ListingCategoryCacheDir)) {
        New-Item -ItemType Directory -Path $ListingCategoryCacheDir -Force | Out-Null
    }
    Join-Path $ListingCategoryCacheDir "$($SiteId.ToUpperInvariant()).json"
}

function Get-ListingCategorySyncPath {
    param([string]$SiteId)
    if (-not (Test-Path -LiteralPath $ListingCategoryCacheDir)) {
        New-Item -ItemType Directory -Path $ListingCategoryCacheDir -Force | Out-Null
    }
    Join-Path $ListingCategoryCacheDir "$($SiteId.ToUpperInvariant()).sync.json"
}

function Read-ListingCategoryCache {
    param([string]$SiteId = "MLM")
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $path = Get-ListingCategoryCachePath -SiteId $site
    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{ siteId = $site; updatedAt = $null; categories = @() }
    }
    try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) }
    catch { return [pscustomobject]@{ siteId = $site; updatedAt = $null; categories = @() } }
}

function Get-ListingCategoryCacheStatus {
    param([string]$SiteId = "MLM")
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $cache = Read-ListingCategoryCache -SiteId $site
    $syncPath = Get-ListingCategorySyncPath -SiteId $site
    $sync = $null
    if (Test-Path -LiteralPath $syncPath) {
        try { $sync = Get-Content -LiteralPath $syncPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
    }
    if ($sync -and $sync.status -eq "running") {
        try {
            $syncUpdated = [datetime]$sync.updatedAt
            if (((Get-Date) - $syncUpdated).TotalMinutes -gt 5) {
                $sync.status = "stopped"
                $sync.message = "同步进程已停止，可重新启动"
                $sync | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $syncPath -Encoding UTF8
            }
        }
        catch {}
    }
    [pscustomobject]@{
        ok = $true
        siteId = $site
        count = @($cache.categories).Count
        updatedAt = $cache.updatedAt
        sync = $sync
    }
}

function Start-MercadoCategoryCacheSync {
    param([string]$Store = "dgyz", [string]$SiteId = "MLM")
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $syncPath = Get-ListingCategorySyncPath -SiteId $site
    if (Test-Path -LiteralPath $syncPath) {
        try {
            $existing = Get-Content -LiteralPath $syncPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($existing.status -eq "running") {
                $updated = [datetime]$existing.updatedAt
                $runningJobs = @(Get-Job | Where-Object { $_.State -eq "Running" -and $_.Name -like "mercado-category-$site*" })
                if ($runningJobs.Count -gt 0 -and ((Get-Date) - $updated).TotalMinutes -lt 5) {
                    return [pscustomobject]@{ ok = $true; siteId = $site; started = $false; sync = $existing }
                }
            }
        }
        catch {}
    }
    $auth = Get-Auth $Store
    $accessToken = [string]$auth.access_token
    $cachePath = Get-ListingCategoryCachePath -SiteId $site
    $rootDir = $ListingCategoryCacheDir
    $job = Start-Job -Name "mercado-category-$site" -ArgumentList $site, $accessToken, $cachePath, $syncPath, $rootDir -ScriptBlock {
        param($SiteId, $AccessToken, $CachePath, $SyncPath, $RootDir)
        $ErrorActionPreference = "Stop"
        if (-not (Test-Path -LiteralPath $RootDir)) { New-Item -ItemType Directory -Path $RootDir -Force | Out-Null }
        function Write-State {
            param($Status, $Count, $Visited, $Pending, $Message)
            [ordered]@{
                status = $Status
                siteId = $SiteId
                count = $Count
                visited = $Visited
                pending = $Pending
                message = $Message
                updatedAt = (Get-Date).ToString("o")
            } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $SyncPath -Encoding UTF8
        }
        function Write-CategoryCache {
            param($Rows)
            [ordered]@{
                siteId = $SiteId
                updatedAt = (Get-Date).ToString("o")
                partial = $true
                categories = @($Rows)
            } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $CachePath -Encoding UTF8
        }
        function Invoke-CategoryApi {
            param([string]$Uri)
            $headers = @{ Authorization = "Bearer $AccessToken"; Accept = "application/json" }
            for ($try = 1; $try -le 4; $try++) {
                try { return Invoke-RestMethod -Method GET -Uri $Uri -Headers $headers }
                catch {
                    $statusCode = 0
                    try { $statusCode = [int]$_.Exception.Response.StatusCode } catch {}
                    if ($try -lt 4 -and ($statusCode -eq 429 -or $statusCode -eq 408 -or $statusCode -ge 500)) {
                        Start-Sleep -Seconds ([Math]::Min(10, 2 * $try))
                        continue
                    }
                    throw
                }
            }
        }
        try {
            Write-State "running" 0 0 0 "读取顶级类目"
            $topRaw = Invoke-CategoryApi "https://api.mercadolibre.com/sites/$SiteId/categories"
            $top = if ($topRaw.PSObject.Properties.Name -contains "value") { @($topRaw.value) } else { @($topRaw) }
            $queue = New-Object System.Collections.Queue
            foreach ($item in $top) { if ($item.id) { $queue.Enqueue([string]$item.id) } }
            $seen = @{}
            $rows = New-Object System.Collections.Generic.List[object]
            $visited = 0
            while ($queue.Count -gt 0) {
                $id = [string]$queue.Dequeue()
                if (-not $id -or $seen.ContainsKey($id)) { continue }
                $seen[$id] = $true
                $visited++
                if ($visited % 25 -eq 1) { Write-State "running" $rows.Count $visited $queue.Count "同步中：$id" }
                try { $detail = Invoke-CategoryApi "https://api.mercadolibre.com/categories/$([Uri]::EscapeDataString($id))" }
                catch { continue }
                $children = @($detail.children_categories)
                if ($children.Count -gt 0) {
                    foreach ($child in $children) { if ($child.id -and -not $seen.ContainsKey([string]$child.id)) { $queue.Enqueue([string]$child.id) } }
                    continue
                }
                $path = @($detail.path_from_root | ForEach-Object { [string]$_.name }) | Where-Object { $_ }
                $pathText = if ($path.Count) { $path -join " > " } else { [string]$detail.name }
                $rows.Add([pscustomobject]@{
                    categoryId = [string]$detail.id
                    categoryName = [string]$detail.name
                    path = $pathText
                    label = "$($detail.id) | $pathText"
                }) | Out-Null
                if ($rows.Count % 200 -eq 0) { Write-CategoryCache $rows.ToArray() }
            }
            $record = [ordered]@{ siteId = $SiteId; updatedAt = (Get-Date).ToString("o"); partial = $false; categories = $rows.ToArray() }
            $record | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $CachePath -Encoding UTF8
            Write-State "done" $rows.Count $visited 0 "同步完成"
        }
        catch {
            Write-State "error" 0 0 0 $_.Exception.Message
        }
    }
    [pscustomobject]@{
        ok = $true
        siteId = $site
        started = $true
        jobId = $job.Id
        sync = (Get-ListingCategoryCacheStatus -SiteId $site).sync
    }
}

function Add-MercadoCategoryNode {
    param($Auth, [string]$CategoryId, [string[]]$ParentNames, [System.Collections.Generic.List[object]]$Rows, [int]$MaxCategories)
    if ($Rows.Count -ge $MaxCategories) { return }
    try {
        $detail = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/categories/$([Uri]::EscapeDataString($CategoryId))"
    }
    catch { return }
    $name = [string]$detail.name
    $path = @($ParentNames + @($name)) | Where-Object { $_ }
    $children = @($detail.children_categories)
    if ($children.Count -eq 0) {
        $Rows.Add([pscustomobject]@{
            categoryId = [string]$detail.id
            categoryName = $name
            path = ($path -join " > ")
            label = "$($detail.id) | $($path -join ' > ')"
        }) | Out-Null
        return
    }
    foreach ($child in $children) {
        if ($Rows.Count -ge $MaxCategories) { break }
        Add-MercadoCategoryNode -Auth $Auth -CategoryId ([string]$child.id) -ParentNames $path -Rows $Rows -MaxCategories $MaxCategories
    }
}

function Get-MercadoCategoryTree {
    param([string]$Store = "dgyz", [string]$SiteId = "MLM", [int]$MaxCategories = 5000)
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $cache = Read-ListingCategoryCache -SiteId $site
    [pscustomobject]@{ ok = $true; siteId = $site; source = "cache"; updatedAt = $cache.updatedAt; categories = @($cache.categories | Select-Object -First $MaxCategories) }
}

function Get-ListingTemplateCategories {
    param([string]$SiteId = "MLM", [int]$MaxCategories = 300)
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    $rows = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $add = {
        param([string]$Id, [string]$Name, [string]$Path)
        if (-not $Id) { return }
        $key = $Id.ToUpperInvariant()
        if ($seen.ContainsKey($key)) { return }
        $seen[$key] = $true
        $pathText = if ($Path) { $Path } else { $Name }
        $rows.Add([pscustomobject]@{
            categoryId = $key
            categoryName = $Name
            path = $pathText
            label = "$key | $pathText"
        }) | Out-Null
    }
    & $add "MLM189886" "Patinetas" "Juegos y Juguetes > Patines y Patinetas > Patinetas"
    & $add "MLM69640" "Patinetas Completas" "Deportes y Fitness > Skateboard > Patinetas Completas"
    & $add "MLM194450" "Patinetas para Dedos" "Juegos y Juguetes > Patines y Patinetas > Patinetas para Dedos"
    $cachePath = Get-ListingCategoryCachePath -SiteId $site
    if (Test-Path -LiteralPath $cachePath) {
        try {
            $cached = Get-Content -LiteralPath $cachePath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($cat in @($cached.categories)) {
                if ($rows.Count -ge $MaxCategories) { break }
                & $add ([string]$cat.categoryId) ([string]$cat.categoryName) ([string]$cat.path)
            }
        }
        catch {}
    }
    [pscustomobject]@{ ok = $true; siteId = $site; source = "template_fast"; updatedAt = (Get-Date).ToString("o"); categories = $rows.ToArray() }
}

function New-ListingTemplateWorkbookBytes {
    param([string]$Store = "dgyz", [string]$SiteId = "MLM", [int]$MaxCategories = 5000)
    $categoryData = Get-ListingTemplateCategories -SiteId $SiteId -MaxCategories ([Math]::Min($MaxCategories, 300))
    $headers = @("SKU", "标题", "类目ID", "价格", "币种", "数量", "成色", "上架类型", "品牌", "型号", "图片URL", "描述", "长cm", "宽cm", "高cm", "重量kg", "属性:COLOR", "属性:MATERIAL")
    $mainRows = @(
        $headers,
        @("SP-DEMO-001", "Titulo en español, máximo 60 caracteres", "MLM189886 | Juegos y Juguetes > Patines y Patinetas > Patinetas", "49.99", "USD", "10", "new", "gold_special", "Generic", "Modelo demo", "https://example.com/image1.jpg;https://example.com/image2.jpg", "Descripción del producto en español.", "55", "15", "30", "2.4", "Negro", "Plástico")
    )
    $categoryRows = New-Object System.Collections.Generic.List[object]
    $categoryRows.Add(@("类目ID", "类目名称", "完整路径", "下拉显示")) | Out-Null
    foreach ($cat in @($categoryData.categories)) {
        $categoryRows.Add(@([string]$cat.categoryId, [string]$cat.categoryName, [string]$cat.path, [string]$cat.label)) | Out-Null
    }
    $lastCategoryRow = [Math]::Max(2, $categoryRows.Count)
    $validationFormula = "'类目表'!" + '$D$2:$D$' + $lastCategoryRow
    $sheet1 = New-XlsxSheetXml -Rows $mainRows -DataValidationFormula $validationFormula -DataValidationRange "C2:C5000"
    $sheet2 = New-XlsxSheetXml -Rows $categoryRows.ToArray()
    $memory = New-Object System.IO.MemoryStream
    $archive = New-Object System.IO.Compression.ZipArchive($memory, [System.IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        Add-ZipTextEntry $archive "[Content_Types].xml" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>
'@
        Add-ZipTextEntry $archive "_rels/.rels" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>
'@
        Add-ZipTextEntry $archive "xl/workbook.xml" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="美客多上架模板" sheetId="1" r:id="rId1"/>
    <sheet name="类目表" sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>
'@
        Add-ZipTextEntry $archive "xl/_rels/workbook.xml.rels" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>
'@
        Add-ZipTextEntry $archive "xl/styles.xml" @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
  <fills count="1"><fill><patternFill patternType="none"/></fill></fills>
  <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
'@
        Add-ZipTextEntry $archive "xl/worksheets/sheet1.xml" $sheet1
        Add-ZipTextEntry $archive "xl/worksheets/sheet2.xml" $sheet2
    }
    finally {
        $archive.Dispose()
    }
    $bytes = $memory.ToArray()
    $memory.Dispose()
    $bytes
}

function New-ListingDraftFromRow {
    param($Auth, $Row, [string]$SiteId, $DefaultQuantity, [double]$DefaultPrice)
    $sku = ([string]$Row.sku).Trim()
    if (-not $sku) { throw "缺少 SKU" }
    $title = ([string]$Row.title).Trim()
    if (-not $title) { $title = $sku }
    $categoryId = ([string]$Row.categoryId).Trim()
    if ($categoryId -match "\bML[A-Z]\d+\b") { $categoryId = $matches[0].ToUpperInvariant() }
    if (-not $categoryId) { $categoryId = Find-MercadoCategory -Auth $Auth -SiteId $SiteId -Title $title }
    $price = To-Number $Row.price
    if (-not $price -and $DefaultPrice -gt 0) { $price = $DefaultPrice }
    $qty = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$Row.quantity)) { $qty = [int]([Math]::Max(0, (To-Number $Row.quantity))) }
    elseif (-not [string]::IsNullOrWhiteSpace([string]$DefaultQuantity)) { $qty = [int]([Math]::Max(0, (To-Number $DefaultQuantity))) }
    $brand = ([string]$Row.brand).Trim()
    if (-not $brand) { $brand = "Generic" }
    $model = ([string]$Row.model).Trim()
    $description = ([string]$Row.description).Trim()
    if (-not $description) { $description = $title }
    $currency = ([string]$Row.currencyId).Trim().ToUpperInvariant()
    if (-not $currency) { $currency = "USD" }
    $listingType = ([string]$Row.listingTypeId).Trim()
    if (-not $listingType) { $listingType = "gold_special" }
    $condition = ([string]$Row.condition).Trim()
    if (-not $condition) { $condition = "new" }
    $length = To-Number $Row.length
    $width = To-Number $Row.width
    $height = To-Number $Row.height
    $weight = To-Number $Row.weight
    $imageText = [string]$Row.images
    $images = @($imageText -split "[\r\n,;；]+" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match "^https?://" } | Select-Object -Unique -First 12)
    $attributes = New-Object System.Collections.Generic.List[object]
    $attributes.Add([ordered]@{ id = "SELLER_SKU"; value_name = $sku }) | Out-Null
    $attributes.Add([ordered]@{ id = "BRAND"; value_name = $brand }) | Out-Null
    if ($model) { $attributes.Add([ordered]@{ id = "MODEL"; value_name = $model }) | Out-Null }
    if ($length) { $attributes.Add([ordered]@{ id = "PACKAGE_LENGTH"; value_name = "$length cm" }) | Out-Null }
    if ($width) { $attributes.Add([ordered]@{ id = "PACKAGE_WIDTH"; value_name = "$width cm" }) | Out-Null }
    if ($height) { $attributes.Add([ordered]@{ id = "PACKAGE_HEIGHT"; value_name = "$height cm" }) | Out-Null }
    if ($weight) { $attributes.Add([ordered]@{ id = "PACKAGE_WEIGHT"; value_name = "$weight kg" }) | Out-Null }
    foreach ($attr in @($Row.attributes)) {
        $id = ([string]$attr.id).Trim()
        $value = ([string]$attr.value).Trim()
        if ($id -and $value -and $id -notin @("SELLER_SKU", "BRAND", "MODEL", "PACKAGE_LENGTH", "PACKAGE_WIDTH", "PACKAGE_HEIGHT", "PACKAGE_WEIGHT")) {
            $attributes.Add([ordered]@{ id = $id; value_name = $value }) | Out-Null
        }
    }
    $draft = [ordered]@{
        site_id = $SiteId
        title = $title
        category_id = $categoryId
        price = $price
        currency_id = $currency
        buying_mode = "buy_it_now"
        condition = $condition
        listing_type_id = $listingType
        pictures = @($images | ForEach-Object { [ordered]@{ source = $_ } })
        attributes = $attributes.ToArray()
        description = [ordered]@{ plain_text = $description }
        sites_to_sell = @([ordered]@{ site_id = $SiteId })
    }
    if ($null -ne $qty) { $draft["available_quantity"] = $qty }
    [pscustomobject]@{
        sku = $sku
        title = $title
        categoryId = $categoryId
        price = $price
        quantity = $(if ($null -ne $qty) { $qty } else { $null })
        imageCount = $images.Count
        dimensions = if ($length -or $width -or $height) { "$length x $width x $height cm" } else { "" }
        weight = if ($weight) { "$weight kg" } else { "" }
        draft = $draft
    }
}

function New-ListingDraftFromLingxing {
    param($Auth, [string]$Sku, [string]$SiteId, $DefaultQuantity, [double]$DefaultPrice)
    $product = Get-LingxingProductBySku -Sku $Sku
    $englishTitle = [string](Get-NestedProp -Object $product -Names @("title_en", "product_name_en", "english_name", "item_name", "product_name", "name", "title"))
    $cnTitle = [string](Get-NestedProp -Object $product -Names @("product_name_cn", "cn_name", "local_name", "commodity_name", "product_name", "name"))
    if (-not $englishTitle) { $englishTitle = $Sku }
    $description = [string](Get-NestedProp -Object $product -Names @("description_en", "description", "desc", "content", "product_desc"))
    if (-not $description) { $description = $englishTitle }
    $brand = [string](Get-NestedProp -Object $product -Names @("brand_name", "brand", "brand_en"))
    if (-not $brand) { $brand = "Generic" }
    $model = [string](Get-NestedProp -Object $product -Names @("model", "model_no", "product_model"))
    $price = To-Number (Get-NestedProp -Object $product -Names @("price_usd", "usd_price", "sale_price", "price", "unit_price"))
    if (-not $price -and $DefaultPrice -gt 0) { $price = $DefaultPrice }
    $qty = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$DefaultQuantity)) { $qty = [int]([Math]::Max(0, (To-Number $DefaultQuantity))) }
    $length = To-Number (Get-NestedProp -Object $product -Names @("package_length", "pack_length", "length", "long"))
    $width = To-Number (Get-NestedProp -Object $product -Names @("package_width", "pack_width", "width"))
    $height = To-Number (Get-NestedProp -Object $product -Names @("package_height", "pack_height", "height"))
    $weight = To-Number (Get-NestedProp -Object $product -Names @("package_weight", "pack_weight", "weight", "gross_weight"))
    $images = @(Get-ImageUrlsFromProduct $product)
    $categoryId = [string](Get-NestedProp -Object $product -Names @("ml_category_id", "category_id", "mercado_category_id"))
    if (-not $categoryId) { $categoryId = Find-MercadoCategory -Auth $Auth -SiteId $SiteId -Title $englishTitle }
    $attributes = New-Object System.Collections.Generic.List[object]
    $attributes.Add([ordered]@{ id = "SELLER_SKU"; value_name = $Sku }) | Out-Null
    $attributes.Add([ordered]@{ id = "BRAND"; value_name = $brand }) | Out-Null
    if ($model) { $attributes.Add([ordered]@{ id = "MODEL"; value_name = $model }) | Out-Null }
    if ($length) { $attributes.Add([ordered]@{ id = "PACKAGE_LENGTH"; value_name = "$length cm" }) | Out-Null }
    if ($width) { $attributes.Add([ordered]@{ id = "PACKAGE_WIDTH"; value_name = "$width cm" }) | Out-Null }
    if ($height) { $attributes.Add([ordered]@{ id = "PACKAGE_HEIGHT"; value_name = "$height cm" }) | Out-Null }
    if ($weight) { $attributes.Add([ordered]@{ id = "PACKAGE_WEIGHT"; value_name = "$weight kg" }) | Out-Null }
    $draft = [ordered]@{
        site_id = $SiteId
        title = $englishTitle
        category_id = $categoryId
        price = $price
        currency_id = "USD"
        buying_mode = "buy_it_now"
        condition = "new"
        listing_type_id = "gold_special"
        pictures = @($images | ForEach-Object { [ordered]@{ source = $_ } })
        attributes = $attributes.ToArray()
        description = [ordered]@{ plain_text = $description }
        sites_to_sell = @([ordered]@{ site_id = $SiteId })
    }
    if ($null -ne $qty) { $draft["available_quantity"] = $qty }
    [pscustomobject]@{
        sku = $Sku
        title = $englishTitle
        cnTitle = $cnTitle
        categoryId = $categoryId
        price = $price
        quantity = $(if ($null -ne $qty) { $qty } else { $null })
        imageCount = $images.Count
        dimensions = if ($length -or $width -or $height) { "$length x $width x $height cm" } else { "" }
        weight = if ($weight) { "$weight kg" } else { "" }
        draft = $draft
    }
}

function New-ListingDrafts {
    param($Payload)
    $store = if ($Payload.store) { [string]$Payload.store } else { "dgyz" }
    $siteId = if ($Payload.siteId) { [string]$Payload.siteId } else { "MLM" }
    $auth = Get-Auth $store
    $results = New-Object System.Collections.Generic.List[object]
    $rowPayloads = @($Payload.rows)
    if ($rowPayloads.Count -gt 0) {
        foreach ($row in $rowPayloads) {
            $skuText = ([string]$row.sku).Trim()
            if (-not $skuText) { continue }
            try {
                $hasManualDetail = $row.title -or $row.categoryId -or $row.price -or $row.images -or $row.brand -or $row.model
                if ($hasManualDetail) {
                    $results.Add((New-ListingDraftFromRow -Auth $auth -Row $row -SiteId $siteId -DefaultQuantity $Payload.defaultQuantity -DefaultPrice ([double](To-Number $Payload.defaultPrice)))) | Out-Null
                }
                else {
                    $results.Add((New-ListingDraftFromLingxing -Auth $auth -Sku $skuText -SiteId $siteId -DefaultQuantity $Payload.defaultQuantity -DefaultPrice ([double](To-Number $Payload.defaultPrice)))) | Out-Null
                }
            }
            catch {
                $results.Add([pscustomobject]@{ sku = $skuText; error = $_.Exception.Message }) | Out-Null
            }
        }
        return [pscustomobject]@{ ok = $true; store = $store; siteId = $siteId; results = $results.ToArray() }
    }
    foreach ($sku in @($Payload.skus)) {
        $text = ([string]$sku).Trim()
        if (-not $text) { continue }
        try {
            $results.Add((New-ListingDraftFromLingxing -Auth $auth -Sku $text -SiteId $siteId -DefaultQuantity $Payload.defaultQuantity -DefaultPrice ([double](To-Number $Payload.defaultPrice)))) | Out-Null
        }
        catch {
            $results.Add([pscustomobject]@{ sku = $text; error = $_.Exception.Message }) | Out-Null
        }
    }
    [pscustomobject]@{ ok = $true; store = $store; siteId = $siteId; results = $results.ToArray() }
}

function Publish-ListingDrafts {
    param($Payload)
    $store = if ($Payload.store) { [string]$Payload.store } else { "dgyz" }
    $auth = Get-Auth $store
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($row in @($Payload.rows)) {
        $sku = [string]$row.sku
        try {
            $draft = $row.draft
            if (-not $draft) { throw "缺少上架草稿" }
            $description = $draft.description
            $draft.PSObject.Properties.Remove("description")
            $created = Invoke-MlApi -Auth $auth -Uri "https://api.mercadolibre.com/global/items" -Method "POST" -Body $draft
            $itemId = [string]$created.id
            if ($itemId -and $description -and $description.plain_text) {
                try { Invoke-MlApi -Auth $auth -Uri "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($itemId))/description" -Method "POST" -Body $description | Out-Null } catch {}
            }
            $results.Add([pscustomobject]@{ sku = $sku; itemId = $itemId; permalink = [string]$created.permalink; raw = $created }) | Out-Null
        }
        catch {
            $results.Add([pscustomobject]@{ sku = $sku; error = $_.Exception.Message }) | Out-Null
        }
    }
    [pscustomobject]@{ ok = $true; store = $store; results = $results.ToArray() }
}

function Get-ListingSellerSku {
    param($Item)
    foreach ($value in @((Get-Prop $Item "seller_custom_field"), (Get-Prop $Item "seller_sku"))) {
        if (-not [string]::IsNullOrWhiteSpace([string]$value)) { return [string]$value }
    }
    foreach ($attr in @($Item.attributes)) {
        if ($attr.id -in @("SELLER_SKU", "SKU") -and -not [string]::IsNullOrWhiteSpace([string]$attr.value_name)) {
            return [string]$attr.value_name
        }
    }
    foreach ($variation in @($Item.variations)) {
        foreach ($value in @((Get-Prop $variation "seller_custom_field"), (Get-Prop $variation "seller_sku"))) {
            if (-not [string]::IsNullOrWhiteSpace([string]$value)) { return [string]$value }
        }
    }
    ""
}

function New-MercadoListingSummary {
    param($Item, [string]$ParentId = "")
    $pkg = Get-PackageInfo $Item
    [pscustomobject]@{
        id = [string]$Item.id
        parentId = $ParentId
        title = [string]$Item.title
        sku = Get-ListingSellerSku $Item
        price = To-Number $Item.price
        currencyId = [string]$Item.currency_id
        quantity = [int](To-Number $Item.available_quantity)
        soldQuantity = [int](To-Number $Item.sold_quantity)
        status = [string]$Item.status
        categoryId = [string]$Item.category_id
        listingTypeId = [string]$Item.listing_type_id
        logisticType = [string]$(if ($Item.shipping -and $Item.shipping.logistic_type) { $Item.shipping.logistic_type } else { "" })
        permalink = [string]$Item.permalink
        thumbnail = [string]$Item.thumbnail
        mlcode = [string]$(if ($Item.user_product_id) { $Item.user_product_id } else { $Item.inventory_id })
        package = $pkg
    }
}

function Get-MercadoMarketplaceChildItem {
    param($Auth, $ParentItem, [string]$SiteId = "MLM")
    $site = if ($SiteId) { $SiteId.Trim().ToUpperInvariant() } else { "MLM" }
    if (-not $ParentItem) { return $null }
    $parentId = [string]$ParentItem.id
    if (-not ($parentId -like "CBT*")) { return $ParentItem }
    if (-not $ParentItem.marketplace_items) {
        try {
            $mp = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($parentId))/marketplace_items"
            $ParentItem | Add-Member -NotePropertyName marketplace_items -NotePropertyValue $mp.marketplace_items -Force
        }
        catch {}
    }
    foreach ($mp in @($ParentItem.marketplace_items)) {
        $childId = [string]$mp.item_id
        if (-not $childId) { continue }
        if ($mp.site_id -and ([string]$mp.site_id).ToUpperInvariant() -ne $site) { continue }
        try { return (Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/marketplace/items/$([Uri]::EscapeDataString($childId))") }
        catch {}
    }
    return $null
}

function Get-MercadoListings {
    param([string]$Store, [string]$Query, [int]$Limit)
    if ($Limit -le 0) { $Limit = 30 }
    if ($Limit -gt 100) { $Limit = 100 }
    $storeCode = if ($Store) { $Store } else { "dgyz" }
    $auth = Get-Auth $storeCode
    $ids = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Query)) {
        if ($Query -match "^(CBT|ML[A-Z])\d+$") {
            $ids.Add($Query.ToUpperInvariant()) | Out-Null
        }
        else {
            $found = Search-ItemIds -Auth $auth -Sku $Query
            foreach ($id in @($found.ids)) { if ($id -and -not $ids.Contains($id)) { $ids.Add($id) } }
        }
    }
    else {
        $searchLimit = [Math]::Min(200, [Math]::Max($Limit * 5, $Limit))
        foreach ($endpoint in @(
            "https://api.mercadolibre.com/marketplace/users/$($auth.user_id)/items/search?limit=$searchLimit&offset=0",
            "https://api.mercadolibre.com/users/$($auth.user_id)/items/search?limit=$searchLimit&offset=0"
        )) {
            try {
                $res = Invoke-MlApi -Auth $auth -Uri $endpoint
                foreach ($result in @($res.results)) {
                    $id = if ($result -is [string]) { $result } else { [string]$result.id }
                    if ($id -and -not $ids.Contains($id)) { $ids.Add($id) }
                }
                if ($ids.Count -gt 0) { break }
            }
            catch {}
        }
    }
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($id in @($ids)) {
        if ($items.Count -ge $Limit) { break }
        try {
            $item = Get-ItemDetail -Auth $auth -Id $id
            $displayItem = Get-MercadoMarketplaceChildItem -Auth $auth -ParentItem $item -SiteId "MLM"
            if (-not $displayItem) {
                if ([string]$item.id -like "CBT*" -and [string]$item.status -eq "closed") { continue }
                $displayItem = $item
            }
            $parentId = if ([string]$displayItem.id -ne [string]$item.id) { [string]$item.id } else { "" }
            $items.Add((New-MercadoListingSummary -Item $displayItem -ParentId $parentId)) | Out-Null
        }
        catch { $items.Add([pscustomobject]@{ id = [string]$id; error = $_.Exception.Message }) | Out-Null }
    }
    [pscustomobject]@{ ok = $true; store = $storeCode; query = $Query; count = $items.Count; items = $items.ToArray() }
}

function To-Number {
    param($Value)
    $text = ([string]$Value) -replace ",", ""
    $text = $text -replace "[^\d\.-]", ""
    $n = 0.0
    if ([double]::TryParse($text, [ref]$n)) { return $n }
    0.0
}

function Get-AttrValue {
    param($Item, [string]$Id)
    foreach ($groupName in @("attributes", "sale_terms")) {
        foreach ($attr in @((Get-Prop $Item $groupName))) {
            if ($attr.id -eq $Id) {
                if ($attr.value_name) { return [string]$attr.value_name }
                if ($attr.value_struct -and $attr.value_struct.number) { return [string]$attr.value_struct.number }
                if ($attr.value_id) { return [string]$attr.value_id }
            }
        }
    }
    ""
}

function Get-PackageInfo {
    param($Item)
    $h = To-Number (Get-AttrValue $Item "PACKAGE_HEIGHT")
    $l = To-Number (Get-AttrValue $Item "PACKAGE_LENGTH")
    $w = To-Number (Get-AttrValue $Item "PACKAGE_WIDTH")
    $weightRaw = To-Number (Get-AttrValue $Item "PACKAGE_WEIGHT")
    $kg = if ($weightRaw -gt 50) { $weightRaw / 1000.0 } else { $weightRaw }
    $dims = @($h, $l, $w) | Sort-Object
    $size = "超大件"
    $code = "extra_large"
    if ($kg -gt 0 -and $kg -lt 18 -and $dims[0] -le 12 -and $dims[1] -le 15 -and $dims[2] -le 25) { $size = "小件"; $code = "small" }
    elseif ($kg -gt 0 -and $kg -lt 18 -and $dims[0] -le 28 -and $dims[1] -le 36 -and $dims[2] -le 51) { $size = "中件"; $code = "medium" }
    elseif ($kg -gt 0 -and $kg -lt 18 -and $dims[0] -le 50 -and $dims[1] -le 60 -and $dims[2] -le 60) { $size = "大件"; $code = "large" }

    $lengthText = if ($l) { [string]$l } else { "-" }
    $widthText = if ($w) { [string]$w } else { "-" }
    $heightText = if ($h) { [string]$h } else { "-" }
    $dimensionsText = if ($l -or $w -or $h) { "{0} x {1} x {2} cm" -f $lengthText, $widthText, $heightText } else { "" }

    [pscustomobject]@{
        size = $size
        sizeCode = $code
        dimensions = $dimensionsText
        weight = if ($kg) { "{0} kg" -f ([math]::Round($kg, 2)) } else { "" }
        raw = [pscustomobject]@{
            height = Get-AttrValue $Item "PACKAGE_HEIGHT"
            length = Get-AttrValue $Item "PACKAGE_LENGTH"
            width = Get-AttrValue $Item "PACKAGE_WIDTH"
            weight = Get-AttrValue $Item "PACKAGE_WEIGHT"
        }
    }
}

function Get-MatchingVariation {
    param($Item, [string]$Sku)
    $target = $Sku.Trim().ToUpperInvariant()
    foreach ($variation in @($Item.variations)) {
        $values = New-Object System.Collections.Generic.List[string]
        foreach ($v in @($variation.seller_custom_field, $variation.seller_sku)) {
            if ($v) { $values.Add(([string]$v).Trim().ToUpperInvariant()) }
        }
        foreach ($attr in @($variation.attributes)) {
            if ($attr.value_name) { $values.Add(([string]$attr.value_name).Trim().ToUpperInvariant()) }
        }
        if ($values -contains $target) { return $variation }
    }
    $null
}

function New-ItemCandidate {
    param($Item, [string]$Sku)
    $variation = Get-MatchingVariation -Item $Item -Sku $Sku
    $pkg = Get-PackageInfo $Item
    $marketplaceListing = ""
    foreach ($mp in @($Item.marketplace_items)) {
        if ($mp.item_id) {
            $marketplaceListing = [string]$mp.item_id
            break
        }
    }
    [pscustomobject]@{
        listingNumber = [string]$(if ($marketplaceListing) { $marketplaceListing } else { $Item.id })
        parentListing = [string]$Item.id
        marketplaceListing = $marketplaceListing
        mlcode = [string]$(if ($Item.user_product_id) { $Item.user_product_id } elseif ($variation -and $variation.user_product_id) { $variation.user_product_id } else { $Item.inventory_id })
        inventoryId = [string]$Item.inventory_id
        title = [string]$Item.title
        sellerSku = [string]$(if ($Item.seller_custom_field) { $Item.seller_custom_field } elseif ($variation -and $variation.seller_custom_field) { $variation.seller_custom_field } else { $variation.seller_sku })
        status = [string]$Item.status
        logisticType = [string]$(if ($Item.shipping -and $Item.shipping.logistic_type) { $Item.shipping.logistic_type } else { "" })
        permalink = [string]$Item.permalink
        package = $pkg
        attributes = [pscustomobject]@{
            brand = Get-AttrValue $Item "BRAND"
            model = Get-AttrValue $Item "MODEL"
            gtin = Get-AttrValue $Item "GTIN"
            package_height = $pkg.raw.height
            package_length = $pkg.raw.length
            package_width = $pkg.raw.width
            package_weight = $pkg.raw.weight
        }
    }
}

function Get-StockInfo {
    param($Auth, [string]$InventoryId, [string]$SellerId)
    if ([string]::IsNullOrWhiteSpace($InventoryId) -or [string]::IsNullOrWhiteSpace($SellerId)) {
        return [pscustomobject]@{ total = 0; available = 0; notAvailable = 0 }
    }
    try {
        $stock = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/marketplace/inventories/$([Uri]::EscapeDataString($InventoryId))/stock/fulfillment?seller_id=$SellerId&include_attributes=conditions"
        return [pscustomobject]@{
            total = To-Number $stock.total
            available = To-Number $stock.available_quantity
            notAvailable = To-Number $stock.not_available_quantity
        }
    }
    catch {
        return [pscustomobject]@{ total = 0; available = 0; notAvailable = 0; error = $_.Exception.Message }
    }
}

function New-ListingRecord {
    param($Item)
    [pscustomobject]@{
        listingNumber = [string]$Item.id
        title = [string]$Item.title
        sales30 = To-Number $Item.sold_quantity
        status = [string]$Item.status
    }
}

function Get-GridCell {
    param($Product, [string]$Reference)
    foreach ($cell in @($Product.cells)) {
        if ([string]$cell.reference -eq $Reference) { return $cell }
    }
    $null
}

function Get-StockGridSkuValues {
    param($Product)
    $values = New-Object System.Collections.Generic.List[string]
    $detail = Get-GridCell -Product $Product -Reference "product-detail"
    foreach ($extra in @($detail.identifiers.extras)) {
        if ([string]$extra.label -ne "SKU") { continue }
        foreach ($value in @($extra.values)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$value)) { $values.Add(([string]$value).Trim()) }
        }
    }
    $values.ToArray()
}

function Test-StockGridSkuExact {
    param($Product, [string]$Sku)
    $target = $Sku.Trim().ToUpperInvariant()
    foreach ($value in (Get-StockGridSkuValues $Product)) {
        if ($value.Trim().ToUpperInvariant() -eq $target) { return $true }
    }
    return $false
}

function Get-TextNumber {
    param($Value)
    $text = [string]$Value
    if ($text -match "[-+]?\d+(?:[,.]\d+)?") { return To-Number $matches[0] }
    0
}

function Get-StockGridSizeInfo {
    param($DetailCell)
    $label = [string]$DetailCell.segmentation.size.label
    $code = $label.Trim().ToLowerInvariant()
    $name = switch ($code) {
        "small" { "小件" }
        "medium" { "中件" }
        "large" { "大件" }
        "extra_large" { "超大件" }
        default { if ($label) { $label } else { "-" } }
    }
    $dimensions = ""
    $weight = ""
    foreach ($feature in @($DetailCell.segmentation.size.tooltip.features)) {
        $text = [string]$feature
        if ($text -match "Measures\s+(.+?)\.$") { $dimensions = $matches[1] }
        elseif ($text -match "Weighs\s+(.+?)\.$") { $weight = $matches[1] }
    }
    [pscustomobject]@{
        size = $name
        sizeCode = $(if ($code) { $code } else { "" })
        dimensions = $dimensions
        weight = $weight
        raw = [pscustomobject]@{
            height = ""
            length = ""
            width = ""
            weight = $weight
        }
    }
}

function New-StockGridCandidate {
    param($Auth, $Product, [string]$Sku, [switch]$SkipListingDetail)
    $detail = Get-GridCell -Product $Product -Reference "product-detail"
    if (-not $detail) { return $null }
    $inventoryId = [string]$(if ($detail.identifiers.inventoryId) { $detail.identifiers.inventoryId } else { $Product.id })
    if ([string]::IsNullOrWhiteSpace($inventoryId)) { return $null }

    $listingId = [string]$detail.identifiers.itemId
    if ([string]::IsNullOrWhiteSpace($listingId)) {
        foreach ($extra in @($detail.identifiers.extras)) {
            if ([string]$extra.label -eq "Listings with this product") {
                $raw = [string](@($extra.values) | Select-Object -First 1)
                if ($raw -match "(\d+)") { $listingId = "MLM$($matches[1])" }
            }
        }
    }

    $salesCell = Get-GridCell -Product $Product -Reference "sales"
    $sales30 = 0
    if ($salesCell -and @($salesCell.texts).Count -gt 0) {
        $sales30 = Get-TextNumber ([string]$salesCell.texts[0].text)
    }
    $stockCell = Get-GridCell -Product $Product -Reference "stock-level"
    $availableCell = Get-GridCell -Product $Product -Reference "suitable-wfa"
    $available = 0
    if ($availableCell -and $availableCell.info -and @($availableCell.info.features).Count -gt 0) {
        foreach ($row in @($availableCell.info.features)) {
            if (@($row).Count -ge 2 -and [string]$row[0].text -eq "Suitable") {
                $available = Get-TextNumber ([string]$row[1].text)
            }
        }
    }
    if (-not $available -and $stockCell.stock) { $available = To-Number $stockCell.stock.value }
    $total = if ($stockCell.stock) { To-Number $stockCell.stock.value } else { $available }

    $listingTitle = [string]$detail.title
    $listingStatus = ""
    if ($listingId -and -not $SkipListingDetail) {
        try {
            $listingItem = Get-ItemDetail -Auth $Auth -Id $listingId
            if ($listingItem.title) { $listingTitle = [string]$listingItem.title }
            if ($listingItem.status) { $listingStatus = [string]$listingItem.status }
        }
        catch {}
    }
    if (-not $listingStatus) { $listingStatus = "active" }

    $pkg = Get-StockGridSizeInfo -DetailCell $detail
    [pscustomobject]@{
        source = "global_selling_stock"
        mlcode = $inventoryId
        inventoryId = $inventoryId
        sellerSku = $Sku
        available = $available
        notAvailable = 0
        total = $total
        status = $listingStatus
        logisticType = "fulfillment"
        permalink = [string]$detail.permalink
        package = $pkg
        attributes = [pscustomobject]@{
            gtin = ""
            package_height = $pkg.raw.height
            package_length = $pkg.raw.length
            package_width = $pkg.raw.width
            package_weight = $pkg.raw.weight
        }
        listings = @([pscustomobject]@{
            listingNumber = $listingId
            title = $listingTitle
            sales30 = $sales30
            status = $listingStatus
        })
    }
}

function Search-StockGridCandidates {
    param($Auth, [string]$Store, [string]$Sku)
    $candidates = @()
    $seen = @{}
    $offset = 0
    $limit = 50
    do {
        $res = Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/stock-management/shipment-planning/api/main/grid?offset=$offset&weekFrom=0" -Body ([ordered]@{ products = @() }) -Referer "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans"
        $data = ConvertFrom-ResponseJson $res
        $products = @($data.gridSection.products)
        foreach ($product in $products) {
            if (-not (Test-StockGridSkuExact -Product $product -Sku $Sku)) { continue }
            $candidate = New-StockGridCandidate -Auth $Auth -Product $product -Sku $Sku
            if (-not $candidate -or [string]::IsNullOrWhiteSpace([string]$candidate.mlcode)) { continue }
            if ($seen.ContainsKey($candidate.mlcode)) { continue }
            $seen[$candidate.mlcode] = $true
            $candidates += $candidate
        }
        $total = To-Number $data.gridSection.pagination.total
        if (-not $total) { $total = $products.Count }
        $offset += $limit
    } while ($candidates.Count -eq 0 -and $products.Count -gt 0 -and $offset -lt $total -and $offset -lt 500)
    $candidates
}

function Get-StockGridCacheFile {
    param([string]$Store)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant() -replace "[^a-z0-9_-]", "_"
    Join-Path $StockGridCacheDir "$storeKey.json"
}

function ConvertTo-StockGridEntryList {
    param([hashtable]$Map)
    @($Map.Keys | ForEach-Object {
        [pscustomobject]@{
            mlcode = [string]$_
            product = $Map[$_]
        }
    })
}

function ConvertFrom-StockGridEntryList {
    param($Entries)
    $map = @{}
    foreach ($entry in @($Entries)) {
        $mlcode = [string]$entry.mlcode
        if ($mlcode -and $entry.product) { $map[$mlcode] = $entry.product }
    }
    $map
}

function Read-StockGridDiskCache {
    param([string]$Store)
    $file = Get-StockGridCacheFile -Store $Store
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    try {
        $raw = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
        $savedAt = [datetime]$raw.savedAt
        $ageSeconds = ((Get-Date) - $savedAt).TotalSeconds
        $map = ConvertFrom-StockGridEntryList $raw.entries
        [pscustomobject]@{
            savedAt = $savedAt
            map = $map
            fresh = $ageSeconds -lt $script:StockGridProductCacheSeconds
            ageSeconds = $ageSeconds
        }
    }
    catch {
        return $null
    }
}

function Write-StockGridDiskCache {
    param([string]$Store, [datetime]$SavedAt, [hashtable]$Map)
    try {
        if (-not (Test-Path -LiteralPath $StockGridCacheDir)) { New-Item -ItemType Directory -Path $StockGridCacheDir | Out-Null }
        [ordered]@{
            store = ([string]$Store).Trim().ToLowerInvariant()
            savedAt = $SavedAt.ToString("o")
            entries = @(ConvertTo-StockGridEntryList $Map)
        } | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath (Get-StockGridCacheFile -Store $Store) -Encoding UTF8
    }
    catch {}
}

function Get-StockGridProductMap {
    param([string]$Store)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant()
    $cached = $script:StockGridProductCache[$storeKey]
    if ($cached) {
        $ageSeconds = ((Get-Date) - $cached.savedAt).TotalSeconds
        if ($ageSeconds -lt $script:StockGridProductCacheSeconds) {
            return $cached.map
        }
    }
    $diskCache = Read-StockGridDiskCache -Store $Store
    if ($diskCache -and $diskCache.fresh) {
        $script:StockGridProductCache[$storeKey] = [pscustomobject]@{ savedAt = $diskCache.savedAt; map = $diskCache.map }
        return $diskCache.map
    }
    $map = @{}
    $offset = 0
    $limit = 50
    do {
        $res = Invoke-GlobalSelling -Store $Store -Method "POST" -Path "/stock-management/shipment-planning/api/main/grid?offset=$offset&weekFrom=0" -Body ([ordered]@{ products = @() }) -Referer "https://global-selling.mercadolibre.com/listings/list/shipment_planning/plans"
        $data = ConvertFrom-ResponseJson $res
        $products = @($data.gridSection.products)
        foreach ($product in $products) {
            $detail = Get-GridCell -Product $product -Reference "product-detail"
            $mlcode = [string]$(if ($detail.identifiers.inventoryId) { $detail.identifiers.inventoryId } else { $product.id })
            if (-not [string]::IsNullOrWhiteSpace($mlcode) -and -not $map.ContainsKey($mlcode)) {
                $map[$mlcode] = $product
            }
        }
        $total = To-Number $data.gridSection.pagination.total
        if (-not $total) { $total = $products.Count }
        $offset += $limit
    } while ($products.Count -gt 0 -and $offset -lt $total -and $offset -lt 500)
    $savedAt = Get-Date
    $script:StockGridProductCache[$storeKey] = [pscustomobject]@{ savedAt = $savedAt; map = $map }
    Write-StockGridDiskCache -Store $Store -SavedAt $savedAt -Map $map
    $map
}

function Get-StockGridCacheInfo {
    param([string]$Store)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant()
    $cached = $script:StockGridProductCache[$storeKey]
    if (-not $cached) {
        $diskCache = Read-StockGridDiskCache -Store $Store
        if ($diskCache) {
            $cached = [pscustomobject]@{ savedAt = $diskCache.savedAt; map = $diskCache.map }
            if ($diskCache.fresh) { $script:StockGridProductCache[$storeKey] = $cached }
        }
    }
    if (-not $cached) {
        return [pscustomobject]@{ exists = $false; fresh = $false; ageSeconds = $null; expiresInSeconds = 0; count = 0 }
    }
    $ageSeconds = [Math]::Round(((Get-Date) - $cached.savedAt).TotalSeconds, 1)
    $expiresIn = [Math]::Max(0, [Math]::Round($script:StockGridProductCacheSeconds - $ageSeconds, 1))
    [pscustomobject]@{
        exists = $true
        fresh = $ageSeconds -lt $script:StockGridProductCacheSeconds
        ageSeconds = $ageSeconds
        expiresInSeconds = $expiresIn
        count = @($cached.map.Keys).Count
    }
}

function Get-StockGridCandidatesForSkus {
    param($Auth, [string]$Store, [string[]]$Skus)
    $targets = @{}
    foreach ($sku in @($Skus)) {
        $key = ([string]$sku).Trim().ToUpperInvariant()
        if ($key) { $targets[$key] = $true }
    }
    $result = @{}
    if (-not $targets.Count) { return $result }
    $productMap = Get-StockGridProductMap -Store $Store
    foreach ($product in @($productMap.Values)) {
        foreach ($skuValue in @(Get-StockGridSkuValues $product)) {
            $key = ([string]$skuValue).Trim().ToUpperInvariant()
            if (-not $targets.ContainsKey($key)) { continue }
            $candidate = New-StockGridCandidate -Auth $Auth -Product $product -Sku $skuValue -SkipListingDetail
            if (-not $candidate -or [string]::IsNullOrWhiteSpace([string]$candidate.mlcode)) { continue }
            if (-not $result.ContainsKey($key)) { $result[$key] = New-Object System.Collections.Generic.List[object] }
            $existingCandidates = ConvertTo-SafeArray $result[$key]
            if (-not @($existingCandidates | Where-Object { [string]$_.mlcode -eq [string]$candidate.mlcode }).Count) {
                $result[$key].Add($candidate) | Out-Null
            }
        }
    }
    $result
}

function ConvertTo-SafeArray {
    param($Value)
    if ($null -eq $Value) { return @() }
    if ($Value -is [string]) { return @($Value) }
    if ($Value -is [System.Collections.IEnumerable]) {
        return @($Value | ForEach-Object { $_ })
    }
    return @($Value)
}

function Get-CacheKeyHash {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join "")
    }
    finally {
        $sha.Dispose()
    }
}

function Get-LookupResultCacheFile {
    param([string]$Store, [string]$Sku)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant() -replace "[^a-z0-9_-]", "_"
    $skuKey = ([string]$Sku).Trim().ToUpperInvariant()
    $hash = Get-CacheKeyHash "$storeKey|$skuKey"
    Join-Path $LookupResultCacheDir "$storeKey-$hash.json"
}

function Get-LookupResultMemoryKey {
    param([string]$Store, [string]$Sku)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant() -replace "[^a-z0-9_-]", "_"
    $skuKey = ([string]$Sku).Trim().ToUpperInvariant()
    "$storeKey|$skuKey"
}

function Read-LookupResultDiskCache {
    param([string]$Store, [string]$Sku)
    $memoryKey = Get-LookupResultMemoryKey -Store $Store -Sku $Sku
    $memory = $script:LookupResultMemoryCache[$memoryKey]
    if ($memory) {
        $ageSeconds = ((Get-Date) - $memory.savedAt).TotalSeconds
        if ($ageSeconds -lt $script:LookupResultCacheSeconds) {
            return [pscustomobject]@{ fresh = $true; ageSeconds = $ageSeconds; result = $memory.result }
        }
        try { $script:LookupResultMemoryCache.Remove($memoryKey) } catch {}
    }
    $file = Get-LookupResultCacheFile -Store $Store -Sku $Sku
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    try {
        $raw = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
        $savedAt = [datetime]$raw.savedAt
        $ageSeconds = ((Get-Date) - $savedAt).TotalSeconds
        if ($ageSeconds -ge $script:LookupResultCacheSeconds) {
            return [pscustomobject]@{ fresh = $false; ageSeconds = $ageSeconds; result = $raw.result }
        }
        $script:LookupResultMemoryCache[$memoryKey] = [pscustomobject]@{ savedAt = $savedAt; result = $raw.result }
        [pscustomobject]@{ fresh = $true; ageSeconds = $ageSeconds; result = $raw.result }
    }
    catch {
        return $null
    }
}

function Write-LookupResultDiskCache {
    param([string]$Store, [string]$Sku, $Result)
    if (-not $Result -or $Result.error) { return }
    try {
        $memoryKey = Get-LookupResultMemoryKey -Store $Store -Sku $Sku
        $script:LookupResultMemoryCache[$memoryKey] = [pscustomobject]@{ savedAt = (Get-Date); result = $Result }
        if (-not (Test-Path -LiteralPath $LookupResultCacheDir)) { New-Item -ItemType Directory -Path $LookupResultCacheDir | Out-Null }
        [ordered]@{
            store = ([string]$Store).Trim().ToLowerInvariant()
            sku = ([string]$Sku).Trim()
            savedAt = (Get-Date).ToString("o")
            result = $Result
        } | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath (Get-LookupResultCacheFile -Store $Store -Sku $Sku) -Encoding UTF8
    }
    catch {}
}

function Clear-StorePlatformCache {
    param([string]$Store)
    $storeKey = ([string]$Store).Trim().ToLowerInvariant() -replace "[^a-z0-9_-]", "_"
    try { $script:StockGridProductCache.Remove($storeKey) } catch {}
    try {
        foreach ($key in @($script:LookupResultMemoryCache.Keys)) {
            if ([string]$key -like "$storeKey|*") { $script:LookupResultMemoryCache.Remove($key) }
        }
    } catch {}
    try { Remove-Item -LiteralPath (Get-StockGridCacheFile -Store $Store) -Force -ErrorAction SilentlyContinue } catch {}
    try {
        if (Test-Path -LiteralPath $LookupResultCacheDir) {
            Get-ChildItem -LiteralPath $LookupResultCacheDir -Filter "$storeKey-*.json" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    catch {}
}

function Match-SkuBatchFromLookupCache {
    param($Rows)
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($row in @($Rows)) {
        $store = ([string]$row.store).Trim().ToLowerInvariant()
        $sku = ([string]$row.sku).Trim()
        $cached = Read-LookupResultDiskCache -Store $store -Sku $sku
        if ($cached -and $cached.fresh -and $cached.result) {
            $results.Add($cached.result) | Out-Null
        }
        elseif ($cached -and $cached.result) {
            $result = $cached.result
            try {
                $result | Add-Member -NotePropertyName source -NotePropertyValue "lookup_cache_stale" -Force
                $result | Add-Member -NotePropertyName stale -NotePropertyValue $true -Force
                $result | Add-Member -NotePropertyName cacheAgeSeconds -NotePropertyValue ([Math]::Round([double]$cached.ageSeconds, 1)) -Force
            } catch {}
            $results.Add($result) | Out-Null
        }
        else {
            $results.Add([pscustomobject]@{
                store = $store
                sku = $sku
                source = "lookup_cache_miss"
                candidates = @()
                attempts = @([pscustomobject]@{ endpoint = "local-cache"; ok = $false; message = "缓存未命中或已过期，请先同步平台数据" })
            }) | Out-Null
        }
    }
    $results.ToArray()
}

function Get-PlatformCacheStatus {
    $stores = @()
    foreach ($store in @($StoreFiles.Keys)) {
        $storeKey = ([string]$store).Trim().ToLowerInvariant() -replace "[^a-z0-9_-]", "_"
        $lookupFiles = @()
        if (Test-Path -LiteralPath $LookupResultCacheDir) {
            $lookupFiles = @(Get-ChildItem -LiteralPath $LookupResultCacheDir -Filter "$storeKey-*.json" -ErrorAction SilentlyContinue)
        }
        $latest = $null
        if ($lookupFiles.Count) {
            $latest = @($lookupFiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1)[0].LastWriteTime
        }
        $ageSeconds = if ($latest) { ((Get-Date) - $latest).TotalSeconds } else { $null }
        $stores += [pscustomobject]@{
            store = $store
            label = Get-StoreLabel $store
            count = $lookupFiles.Count
            updatedAt = if ($latest) { $latest.ToString("o") } else { "" }
            fresh = ($latest -and $ageSeconds -lt $script:PlatformCacheSeconds)
            ageSeconds = $ageSeconds
            expiresInSeconds = if ($latest) { [Math]::Max(0, [Math]::Round($script:PlatformCacheSeconds - $ageSeconds, 1)) } else { 0 }
        }
    }
    [pscustomobject]@{ ok = $true; cacheHours = 6; stores = @($stores) }
}

function Sync-PlatformLookupCache {
    param($Payload, [string]$ProgressJobFile = "")
    $stores = @($Payload.stores | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() } | Where-Object { $_ })
    if (-not $stores.Count) { $stores = @($StoreFiles.Keys) }
    $stores = @($stores | Select-Object -Unique)
    $totalStores = $stores.Count
    $completedStores = 0
    $totalSkuWritten = 0
    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $totalStores -Completed 0 -Running 0 -Queued $totalStores -Message "开始同步平台数据缓存，有效期 6 小时"
    foreach ($store in $stores) {
        if (-not $StoreFiles.ContainsKey($store)) {
            Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $totalStores -Completed $completedStores -Running 0 -Queued ($totalStores - $completedStores) -Message "$store 店铺不存在，跳过"
            continue
        }
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $totalStores -Completed $completedStores -Running 1 -Queued ($totalStores - $completedStores - 1) -Message "$store 开始刷新平台数据"
        Clear-StorePlatformCache -Store $store
        $auth = Get-Auth $store
        $productMap = Get-StockGridProductMap -Store $store
        $bySku = @{}
        foreach ($product in @($productMap.Values)) {
            foreach ($skuValue in @(Get-StockGridSkuValues $product)) {
                $sku = ([string]$skuValue).Trim()
                if (-not $sku) { continue }
                $key = $sku.ToUpperInvariant()
                $candidate = New-StockGridCandidate -Auth $auth -Product $product -Sku $sku -SkipListingDetail
                if (-not $candidate -or [string]::IsNullOrWhiteSpace([string]$candidate.mlcode)) { continue }
                if (-not $bySku.ContainsKey($key)) { $bySku[$key] = New-Object System.Collections.Generic.List[object] }
                $existing = ConvertTo-SafeArray $bySku[$key]
                if (-not @($existing | Where-Object { [string]$_.mlcode -eq [string]$candidate.mlcode }).Count) {
                    $bySku[$key].Add($candidate) | Out-Null
                }
            }
        }
        $written = 0
        foreach ($key in @($bySku.Keys)) {
            $candidates = @(Merge-MlCodeCandidates (ConvertTo-SafeArray $bySku[$key]))
            if (-not $candidates.Count) { continue }
            $sku = [string]$key
            $result = [pscustomobject]@{
                store = $store
                sku = $sku
                userId = $auth.user_id
                refreshed = $auth.refreshed
                source = "platform_cache"
                candidates = $candidates
                attempts = @([pscustomobject]@{ endpoint = "global-selling:stock-grid-platform-cache"; ok = $true })
            }
            Write-LookupResultDiskCache -Store $store -Sku $sku -Result $result
            $written++
        }
        $totalSkuWritten += $written
        $completedStores++
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $totalStores -Completed $completedStores -Running 0 -Queued ($totalStores - $completedStores) -Message "$store 平台缓存刷新完成：$written 个 SKU"
    }
    [pscustomobject]@{ ok = $true; stores = $stores; skuCount = $totalSkuWritten; cacheHours = 6 }
}

function Update-LookupBatchProgress {
    param(
        [string]$JobFile,
        [int]$Total,
        [int]$Completed,
        [int]$Running,
        [int]$Queued,
        [string]$Message = ""
    )
    if ([string]::IsNullOrWhiteSpace($JobFile)) { return }
    try {
        $job = Read-AsyncJobFile $JobFile
        $logs = @()
        if ($job.progress -and $job.progress.logs) { $logs = @($job.progress.logs) }
        if (-not [string]::IsNullOrWhiteSpace($Message)) {
            $logs += [pscustomobject]@{
                at = (Get-Date).ToString("HH:mm:ss")
                text = $Message
            }
            if ($logs.Count -gt 300) { $logs = @($logs | Select-Object -Last 300) }
        }
        $job | Add-Member -NotePropertyName progress -NotePropertyValue ([pscustomobject]@{
            total = $Total
            completed = $Completed
            running = $Running
            queued = $Queued
            updatedAt = (Get-Date).ToString("o")
            logs = @($logs)
        }) -Force
        $job | Add-Member -NotePropertyName updatedAt -NotePropertyValue (Get-Date).ToString("o") -Force
        Write-AsyncJobFile -JobFile $JobFile -Object $job
    }
    catch {}
}

function Invoke-LookupWorkerJob {
    param([string]$JobFile)
    $payload = Read-AsyncJobFile $JobFile
    $payload.status = "running"
    $payload | Add-Member -NotePropertyName startedAt -NotePropertyValue (Get-Date).ToString("o") -Force
    Write-AsyncJobFile -JobFile $JobFile -Object $payload
    try {
        $row = $payload.row
        $result = Lookup-Sku -Store ([string]$row.store) -Sku ([string]$row.sku)
        $payload = Read-AsyncJobFile $JobFile
        $payload.status = "completed"
        $payload | Add-Member -NotePropertyName finishedAt -NotePropertyValue (Get-Date).ToString("o") -Force
        $payload | Add-Member -NotePropertyName result -NotePropertyValue $result -Force
        $payload | Add-Member -NotePropertyName error -NotePropertyValue $null -Force
        Write-AsyncJobFile -JobFile $JobFile -Object $payload
    }
    catch {
        $payload = Read-AsyncJobFile $JobFile
        $payload.status = "failed"
        $payload | Add-Member -NotePropertyName finishedAt -NotePropertyValue (Get-Date).ToString("o") -Force
        $payload | Add-Member -NotePropertyName result -NotePropertyValue $null -Force
        $payload | Add-Member -NotePropertyName error -NotePropertyValue $_.Exception.Message -Force
        Write-AsyncJobFile -JobFile $JobFile -Object $payload
    }
}

function Lookup-SkuBatch {
    param($Rows, [string]$ProgressJobFile = "", [int]$Throttle = 4)
    $inputRows = @($Rows)
    $results = New-Object 'object[]' $inputRows.Count
    $pendingRows = New-Object System.Collections.Generic.List[object]
    $completed = 0
    $gridByStore = @{}
    $startedAt = Get-Date
    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed 0 -Running 0 -Queued $inputRows.Count -Message "开始同步 $($inputRows.Count) 个 SKU，先检查同步结果缓存"

    for ($i = 0; $i -lt $inputRows.Count; $i++) {
        $row = $inputRows[$i]
        $store = ([string]$row.store).Trim().ToLowerInvariant()
        $sku = ([string]$row.sku).Trim()
        $cachedResult = Read-LookupResultDiskCache -Store $store -Sku $sku
        if ($cachedResult -and $cachedResult.fresh -and $cachedResult.result) {
            $results[$i] = $cachedResult.result
            $completed++
            $minutesLeft = [Math]::Round(([double]($script:LookupResultCacheSeconds - $cachedResult.ageSeconds)) / 60, 0)
            Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued ($inputRows.Count - $completed) -Message "$sku 使用同步结果缓存（约 $minutesLeft 分钟后过期）"
            continue
        }
        $pendingRows.Add([pscustomobject]@{ index = $i; row = $row; store = $store; sku = $sku }) | Out-Null
    }

    if ($pendingRows.Count -eq 0) {
        $elapsedCached = [Math]::Round(((Get-Date) - $startedAt).TotalSeconds, 1)
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $inputRows.Count -Running 0 -Queued 0 -Message "全部命中同步结果缓存，用时 $elapsedCached 秒"
        return @($results)
    }

    $useGridBatch = $pendingRows.Count -gt 3
    if ($useGridBatch) {
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$($pendingRows.Count) 个 SKU 未命中同步结果缓存，读取后台库存批量数据"
        foreach ($group in @($pendingRows | Group-Object { ([string]$_.store).Trim().ToLowerInvariant() })) {
            $store = [string]$group.Name
            try {
                $auth = Get-Auth $store
                $skus = @($group.Group | ForEach-Object { [string]$_.sku } | Where-Object { $_ } | Select-Object -Unique)
                $cacheInfo = Get-StockGridCacheInfo -Store $store
                if ($cacheInfo.fresh) {
                    $minutesLeft = [Math]::Round(([double]$cacheInfo.expiresInSeconds) / 60, 0)
                    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$store 使用后台库存缓存（$($cacheInfo.count) 条，约 $minutesLeft 分钟后过期）"
                }
                elseif ($cacheInfo.exists) {
                    $ageMinutes = [Math]::Round(([double]$cacheInfo.ageSeconds) / 60, 0)
                    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$store 后台库存缓存已过期（约 $ageMinutes 分钟前），重新读取"
                }
                else {
                    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$store 没有后台库存缓存，开始读取"
                }
                $gridByStore[$store] = Get-StockGridCandidatesForSkus -Auth $auth -Store $store -Skus $skus
                $afterCacheInfo = Get-StockGridCacheInfo -Store $store
                Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$store 后台库存批量数据就绪（缓存 $($afterCacheInfo.count) 条，有效期 2 小时）"
            }
            catch {
                $gridByStore[$store] = @{}
                Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$store 后台库存批量读取失败，转官方 API：$($_.Exception.Message)"
            }
        }
    }
    else {
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $pendingRows.Count -Message "$($pendingRows.Count) 个 SKU 未命中同步结果缓存，跳过后台库存批量读取，直接官方 API"
    }
    $fallbackRows = New-Object System.Collections.Generic.List[object]
    foreach ($pending in (ConvertTo-SafeArray $pendingRows)) {
        $row = $pending.row
        $store = [string]$pending.store
        $sku = [string]$pending.sku
        $index = [int]$pending.index
        $key = $sku.ToUpperInvariant()
        $grid = $gridByStore[$store]
        $gridCandidates = @()
        if ($grid -and $grid.ContainsKey($key)) {
            $gridCandidates = ConvertTo-SafeArray $grid[$key]
        }
        if ($gridCandidates.Count -gt 0) {
            $gridResult = [pscustomobject]@{
                store = $store
                sku = $sku
                source = "global_selling_stock_batch"
                candidates = @(Merge-MlCodeCandidates $gridCandidates)
                attempts = @([pscustomobject]@{ endpoint = "global-selling:stock-grid-batch"; ok = $true })
            }
            $results[$index] = $gridResult
            Write-LookupResultDiskCache -Store $store -Sku $sku -Result $gridResult
            $completed++
            Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued ($inputRows.Count - $completed) -Message "$sku 后台批量命中，已写入同步结果缓存"
            continue
        }
        $fallbackRows.Add([pscustomobject]@{ index = $index; store = $store; sku = $sku }) | Out-Null
    }

    if ($fallbackRows.Count -gt 0) {
        if (-not (Test-Path -LiteralPath $AsyncJobsDir)) { New-Item -ItemType Directory -Path $AsyncJobsDir | Out-Null }
        $active = New-Object System.Collections.Generic.List[object]
        $next = 0
        $throttleCount = [Math]::Max(1, [Math]::Min([int]$Throttle, 6))
        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running 0 -Queued $fallbackRows.Count -Message "$($fallbackRows.Count) 个 SKU 转官方 API，并发 $throttleCount 个"
        while ($next -lt $fallbackRows.Count -or $active.Count -gt 0) {
            while ($next -lt $fallbackRows.Count -and $active.Count -lt $throttleCount) {
                $task = $fallbackRows[$next]
                $workerId = [guid]::NewGuid().ToString("N")
                $workerFile = Join-Path $AsyncJobsDir "lookup-$workerId.json"
                Write-AsyncJobFile -JobFile $workerFile -Object ([ordered]@{
                    id = $workerId
                    type = "lookup_worker"
                    status = "queued"
                    row = [ordered]@{ store = $task.store; sku = $task.sku }
                    result = $null
                    error = $null
                })
                $proc = Start-Process -FilePath powershell.exe -WindowStyle Hidden -PassThru -ArgumentList @(
                    "-NoProfile",
                    "-ExecutionPolicy", "Bypass",
                    "-File", $PSCommandPath,
                    "-ReportsRoot", $ReportsRoot,
                    "-LookupWorkerJob", $workerFile
                )
                $active.Add([pscustomobject]@{ process = $proc; file = $workerFile; index = [int]$task.index; store = [string]$task.store; sku = [string]$task.sku }) | Out-Null
                $next++
                Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $completed -Running $active.Count -Queued ($fallbackRows.Count - $next) -Message "$($task.sku) 开始官方 API 查询"
            }
            Start-Sleep -Milliseconds 400
            for ($j = $active.Count - 1; $j -ge 0; $j--) {
                $task = $active[$j]
                if (-not $task.process.HasExited) { continue }
                try {
                    $worker = Read-AsyncJobFile $task.file
                    if ($worker.status -eq "completed" -and $worker.result) {
                        $results[[int]$task.index] = $worker.result
                        Write-LookupResultDiskCache -Store $task.store -Sku $task.sku -Result $worker.result
                        $count = @($worker.result.candidates).Count
                        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed ($completed + 1) -Running ($active.Count - 1) -Queued ($fallbackRows.Count - $next) -Message "$($task.sku) 官方 API 完成，候选 $count 个，已写入同步结果缓存"
                    }
                    else {
                        $msg = if ($worker.error) { [string]$worker.error } else { "官方 API 查询失败" }
                        $results[[int]$task.index] = [pscustomobject]@{ store = $task.store; sku = $task.sku; error = $msg }
                        Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed ($completed + 1) -Running ($active.Count - 1) -Queued ($fallbackRows.Count - $next) -Message "$($task.sku) 官方 API 失败：$msg"
                    }
                }
                catch {
                    $results[[int]$task.index] = [pscustomobject]@{ store = $task.store; sku = $task.sku; error = $_.Exception.Message }
                    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed ($completed + 1) -Running ($active.Count - 1) -Queued ($fallbackRows.Count - $next) -Message "$($task.sku) 官方 API 失败：$($_.Exception.Message)"
                }
                try { Remove-Item -LiteralPath $task.file -Force -ErrorAction SilentlyContinue } catch {}
                $active.RemoveAt($j)
                $completed++
            }
        }
    }
    $elapsed = [Math]::Round(((Get-Date) - $startedAt).TotalSeconds, 1)
    Update-LookupBatchProgress -JobFile $ProgressJobFile -Total $inputRows.Count -Completed $inputRows.Count -Running 0 -Queued 0 -Message "同步完成，用时 $elapsed 秒"
    @($results)
}

function ConvertFrom-InboundDetailsHtml {
    param([string]$Store, [string]$Html)
    $items = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrWhiteSpace($Html) -or $Html -notmatch "unit-row") { return $items.ToArray() }
    $stockMap = @{}
    try { $stockMap = Get-StockGridProductMap -Store $Store } catch {}
    $rows = [regex]::Matches($Html, '(?is)<tr class="andes-table__row".*?</tr>')
    foreach ($match in $rows) {
        $rowHtml = $match.Value
        if ($rowHtml -notmatch "unit-row") { continue }
        $mlcode = ""
        if ($rowHtml -match '(?is)<p>\s*ML Code:\s*</p>\s*</dt>\s*<dd[^>]*>\s*<p>\s*([^<]+)\s*</p>') {
            $mlcode = [System.Net.WebUtility]::HtmlDecode($matches[1]).Trim()
        }
        if (-not $mlcode) { continue }
        $title = ""
        if ($rowHtml -match '(?is)<h5[^>]*class="[^"]*unit-row__title[^"]*"[^>]*title="([^"]*)"') {
            $title = [System.Net.WebUtility]::HtmlDecode($matches[1]).Trim()
        }
        elseif ($rowHtml -match '(?is)<img[^>]*alt="([^"]*)"') {
            $title = [System.Net.WebUtility]::HtmlDecode($matches[1]).Trim()
        }
        $qty = ""
        if ($rowHtml -match '(?is)inbound-table__second-column"[^>]*aria-label="([^"]*?)\s+units"') {
            $qty = [string][int](To-Number $matches[1])
        }
        elseif ($rowHtml -match '(?is)inbound-table__second-column.*?>(\d+)\s*u\.') {
            $qty = [string][int](To-Number $matches[1])
        }
        $sku = ""
        $size = ""
        $dimensions = ""
        $weight = ""
        if ($stockMap.ContainsKey($mlcode)) {
            $product = $stockMap[$mlcode]
            $detail = Get-GridCell -Product $product -Reference "product-detail"
            $sku = [string](@(Get-StockGridSkuValues $product) | Select-Object -First 1)
            if (-not $title -and $detail.title) { $title = [string]$detail.title }
            $pkg = Get-StockGridSizeInfo -DetailCell $detail
            $size = [string]$pkg.size
            $dimensions = [string]$pkg.dimensions
            $weight = [string]$pkg.weight
        }
        $items.Add([pscustomobject]@{
            mlcode = $mlcode
            sku = $sku
            quantity = $qty
            title = $title
            size = $size
            dimensions = $dimensions
            weight = $weight
        }) | Out-Null
    }
    $items.ToArray()
}

function New-MlCodeCandidate {
    param($Auth, $ChildItem, $ParentItem, [string]$Sku)
    $pkg = Get-PackageInfo $ChildItem
    if (-not $pkg.dimensions -and $ParentItem) { $pkg = Get-PackageInfo $ParentItem }
    $stock = Get-StockInfo -Auth $Auth -InventoryId ([string]$ChildItem.inventory_id) -SellerId ([string]$ChildItem.seller_id)
    $listingRecord = New-ListingRecord $ChildItem
    $inventoryId = [string]$ChildItem.inventory_id
    $status = [string]$ChildItem.status
    $logisticType = ""
    if ($ChildItem.shipping -and $ChildItem.shipping.logistic_type) { $logisticType = [string]$ChildItem.shipping.logistic_type }
    $available = To-Number (Get-Prop $stock "available")
    $notAvailable = To-Number (Get-Prop $stock "notAvailable")
    $total = To-Number (Get-Prop $stock "total")
    $gtin = Get-AttrValue $ChildItem "GTIN"
    if (-not $gtin -and $ParentItem) { $gtin = Get-AttrValue $ParentItem "GTIN" }
    $attrs = [pscustomobject]@{
        gtin = $gtin
        package_height = [string]$pkg.raw.height
        package_length = [string]$pkg.raw.length
        package_width = [string]$pkg.raw.width
        package_weight = [string]$pkg.raw.weight
    }
    $record = [ordered]@{}
    $record["source"] = "api"
    $record["mlcode"] = $inventoryId
    $record["inventoryId"] = $inventoryId
    $record["sellerSku"] = $Sku
    $record["available"] = $available
    $record["notAvailable"] = $notAvailable
    $record["total"] = $total
    $record["status"] = $status
    $record["logisticType"] = $logisticType
    $record["package"] = $pkg
    $record["attributes"] = $attrs
    $record["listings"] = @($listingRecord)
    [pscustomobject]$record
}

function Search-ItemIds {
    param($Auth, [string]$Sku)
    $q = [Uri]::EscapeDataString($Sku)
    $endpoints = @(
        "https://api.mercadolibre.com/marketplace/users/$($Auth.user_id)/items/search?seller_sku=$q",
        "https://api.mercadolibre.com/users/$($Auth.user_id)/items/search?seller_sku=$q",
        "https://api.mercadolibre.com/marketplace/users/$($Auth.user_id)/items/search?seller_custom_field=$q",
        "https://api.mercadolibre.com/users/$($Auth.user_id)/items/search?seller_custom_field=$q"
    )
    $ids = New-Object System.Collections.Generic.List[string]
    $attempts = New-Object System.Collections.Generic.List[object]
    $matchedBy = ""
    foreach ($endpoint in $endpoints) {
        try {
            $data = Invoke-MlApi -Auth $Auth -Uri $endpoint
            foreach ($result in @($data.results)) {
                $id = if ($result -is [string]) { $result } else { [string]$result.id }
                if ($id -and -not $ids.Contains($id)) { $ids.Add($id) }
            }
            $attempts.Add([pscustomobject]@{ endpoint = $endpoint; ok = $true; count = @($data.results).Count })
            if (@($data.results).Count -gt 0) { $matchedBy = if ($endpoint -like "*seller_sku=*") { "seller_sku" } else { "seller_custom_field" } }
        }
        catch {
            $attempts.Add([pscustomobject]@{ endpoint = $endpoint; ok = $false; message = $_.Exception.Message })
        }
        if ($ids.Count -gt 0) { break }
    }
    [pscustomobject]@{ ids = $ids.ToArray(); attempts = $attempts.ToArray(); matchedBy = $matchedBy }
}

function Get-ItemSkuValues {
    param($Item)
    $values = New-Object System.Collections.Generic.List[string]
    foreach ($field in @("seller_sku", "seller_custom_field")) {
        $value = Get-Prop $Item $field
        if (-not [string]::IsNullOrWhiteSpace([string]$value)) { $values.Add(([string]$value).Trim()) }
    }
    foreach ($attr in @($Item.attributes)) {
        if ($attr.id -in @("SELLER_SKU", "SKU") -and -not [string]::IsNullOrWhiteSpace([string]$attr.value_name)) {
            $values.Add(([string]$attr.value_name).Trim())
        }
    }
    foreach ($variation in @($Item.variations)) {
        foreach ($field in @("seller_sku", "seller_custom_field")) {
            $value = Get-Prop $variation $field
            if (-not [string]::IsNullOrWhiteSpace([string]$value)) { $values.Add(([string]$value).Trim()) }
        }
        foreach ($attr in @($variation.attributes)) {
            if ($attr.id -in @("SELLER_SKU", "SKU") -and -not [string]::IsNullOrWhiteSpace([string]$attr.value_name)) {
                $values.Add(([string]$attr.value_name).Trim())
            }
        }
    }
    $values.ToArray()
}

function Test-ItemSkuExact {
    param($Item, [string]$Sku)
    $target = $Sku.Trim().ToUpperInvariant()
    foreach ($value in (Get-ItemSkuValues $Item)) {
        if ($value.Trim().ToUpperInvariant() -eq $target) { return $true }
    }
    return $false
}

function Get-ItemDetail {
    param($Auth, [string]$Id)
    $last = $null
    foreach ($endpoint in @(
        "https://api.mercadolibre.com/marketplace/items/$([Uri]::EscapeDataString($Id))",
        "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($Id))"
    )) {
        try {
            $item = Invoke-MlApi -Auth $Auth -Uri $endpoint
            if ($Id -like "CBT*" -and -not $item.marketplace_items) {
                try {
                    $mp = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/items/$([Uri]::EscapeDataString($Id))/marketplace_items"
                    $item | Add-Member -NotePropertyName marketplace_items -NotePropertyValue $mp.marketplace_items -Force
                }
                catch {}
            }
            return $item
        }
        catch { $last = $_.Exception.Message }
    }
    throw $last
}

function Get-ChildItemDetails {
    param($Auth, $ParentItem)
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($mp in @($ParentItem.marketplace_items)) {
        if (-not $mp.item_id) { continue }
        Start-Sleep -Milliseconds 250
        try {
            $child = Invoke-MlApi -Auth $Auth -Uri "https://api.mercadolibre.com/marketplace/items/$([Uri]::EscapeDataString([string]$mp.item_id))"
            if ($child.inventory_id) { $items.Add($child) }
        }
        catch {}
    }
    $items.ToArray()
}

function Merge-MlCodeCandidates {
    param($Candidates)
    $byCode = [ordered]@{}
    foreach ($candidate in @($Candidates)) {
        if ([string]::IsNullOrWhiteSpace([string]$candidate.mlcode)) { continue }
        if (-not $byCode.Contains($candidate.mlcode)) {
            $byCode[$candidate.mlcode] = $candidate
            continue
        }
        $existing = $byCode[$candidate.mlcode]
        $existing.available = [math]::Max((To-Number $existing.available), (To-Number $candidate.available))
        $existing.total = [math]::Max((To-Number $existing.total), (To-Number $candidate.total))
        $existing.notAvailable = [math]::Max((To-Number $existing.notAvailable), (To-Number $candidate.notAvailable))
        $existing.listings = @($existing.listings) + @($candidate.listings)
    }
    @($byCode.Values)
}

function Lookup-Sku {
    param([string]$Store, [string]$Sku)

    $cachedResult = Read-LookupResultDiskCache -Store $Store -Sku $Sku
    if ($cachedResult -and $cachedResult.fresh -and $cachedResult.result) {
        return $cachedResult.result
    }

    $auth = Get-Auth $Store
    $search = Search-ItemIds -Auth $auth -Sku $Sku
    $candidates = @()
    foreach ($id in @($search.ids | Select-Object -First 20)) {
        try {
            $item = Get-ItemDetail -Auth $auth -Id $id
            $children = @(Get-ChildItemDetails -Auth $auth -ParentItem $item)
            $beforeCount = @($candidates).Count
            if ($children.Count -gt 0) {
                foreach ($child in $children) {
                    if (-not (Test-ItemSkuExact -Item $child -Sku $Sku)) { continue }
                    $candidate = New-MlCodeCandidate -Auth $auth -ChildItem $child -ParentItem $item -Sku $Sku
                    $candidates += $candidate
                }
            }
            if (@($candidates).Count -eq $beforeCount) {
                if ($search.matchedBy -ne "seller_sku" -and -not (Test-ItemSkuExact -Item $item -Sku $Sku)) { continue }
                $fallback = New-ItemCandidate -Item $item -Sku $Sku
                if ($fallback.mlcode) { $candidates += $fallback }
            }
        }
        catch {
            $candidates += [pscustomobject]@{ listingNumber = $id; error = $_.Exception.Message }
        }
    }
    if (@($candidates | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.mlcode) }).Count -eq 0) {
        try {
            $candidates += @(Search-StockGridCandidates -Auth $auth -Store $Store -Sku $Sku)
        }
        catch {
            $search.attempts += [pscustomobject]@{
                endpoint = "global-selling:/stock-management/shipment-planning/api/main/grid"
                ok = $false
                message = $_.Exception.Message
            }
        }
    }
    $result = [pscustomobject]@{
        store = $Store
        sku = $Sku
        userId = $auth.user_id
        refreshed = $auth.refreshed
        source = "api"
        candidates = @(Merge-MlCodeCandidates $candidates)
        attempts = $search.attempts
    }
    Write-LookupResultDiskCache -Store $Store -Sku $Sku -Result $result
    $result
}

function New-Inbound {
    param([string]$Store, $Items)
    $auth = Get-Auth $Store
    $payloadItems = @($Items | ForEach-Object {
        $mlcode = [string]$(if ($_.user_product_id) { $_.user_product_id } else { $_.mlcode })
        $qty = [int]$_.quantity
        if ([string]::IsNullOrWhiteSpace($mlcode)) { throw "Missing user_product_id/mlcode" }
        if ($qty -le 0) { throw "Invalid quantity for $mlcode" }
        [ordered]@{ user_product_id = $mlcode.Trim(); quantity = $qty }
    })
    $body = [ordered]@{ items = $payloadItems }
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    $tracePath = Join-Path $OutputDir ("{0}-web-inbound-attempt-{1}.json" -f $Store, (Get-Date -Format "yyyyMMdd-HHmmss"))
    try {
        $create = Invoke-MlApi -Auth $auth -Uri "https://api.mercadolibre.com/marketplace/fbm/inbounds" -Method "POST" -Body $body
    }
    catch {
        [ordered]@{
            store = $Store
            user_id = $auth.user_id
            body = $body
            error = $_.Exception.Message
            created_at = (Get-Date).ToString("o")
        } | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $tracePath -Encoding UTF8
        throw
    }
    $processId = if ($create.process_id) { [string]$create.process_id } elseif ($create.id) { [string]$create.id } elseif ($create.data -and $create.data.process_id) { [string]$create.data.process_id } else { "" }
    $outputPath = Join-Path $OutputDir ("{0}-web-inbound-{1}.json" -f $Store, (Get-Date -Format "yyyyMMdd-HHmmss"))
    [ordered]@{ store = $Store; body = $body; create_response = $create } | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $outputPath -Encoding UTF8
    [pscustomobject]@{ store = $Store; processId = $processId; createResponse = $create; outputPath = $outputPath }
}

function Get-InboundProcess {
    param([string]$Store, [string]$ProcessId)
    if ([string]::IsNullOrWhiteSpace($ProcessId)) { throw "process_id 不能为空" }
    $auth = Get-Auth $Store
    $process = Invoke-MlApi -Auth $auth -Uri "https://api.mercadolibre.com/marketplace/fbm/inbounds/process/$([Uri]::EscapeDataString($ProcessId))"
    [pscustomobject]@{ store = $Store; processId = $ProcessId; process = $process }
}

function Get-BrowserCapturePath {
    if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir | Out-Null }
    Join-Path $OutputDir "browser-capture.jsonl"
}

function Add-BrowserCapture {
    param($Payload)
    $path = Get-BrowserCapturePath
    $record = [ordered]@{
        received_at = (Get-Date).ToString("o")
        source = "browser"
        entry = $Payload
    }
    Add-Content -LiteralPath $path -Encoding UTF8 -Value ($record | ConvertTo-Json -Depth 50 -Compress)
    [pscustomobject]@{ ok = $true; file = $path }
}

function Get-BrowserCapture {
    param([int]$Limit = 80)
    $path = Get-BrowserCapturePath
    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{ file = $path; entries = @() }
    }
    $entries = Get-Content -LiteralPath $path -Encoding UTF8 -Tail $Limit | ForEach-Object {
        try { $_ | ConvertFrom-Json } catch { $null }
    } | Where-Object { $null -ne $_ }
    [pscustomobject]@{ file = $path; entries = @($entries) }
}

function Clear-BrowserCapture {
    $path = Get-BrowserCapturePath
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    [pscustomobject]@{ ok = $true; file = $path }
}

function Serve-Static {
    param($Context)
    $pathPart = [Uri]::UnescapeDataString($Context.Request.Url.AbsolutePath)
    if ($pathPart -eq "/") { $pathPart = "/index.html" }
    $relative = $pathPart.TrimStart("/")
    $file = [IO.Path]::GetFullPath((Join-Path $PublicDir $relative))
    if (-not $file.StartsWith([IO.Path]::GetFullPath($PublicDir))) {
        Send-Text $Context.Response "Forbidden" 403
        return
    }
    if (-not (Test-Path -LiteralPath $file)) {
        Send-Text $Context.Response "Not found" 404
        return
    }
    if ([IO.Path]::GetExtension($file).ToLowerInvariant() -in @(".html", ".js", ".css")) {
        $Context.Response.Headers["Cache-Control"] = "no-store, no-cache, must-revalidate"
    }
    Send-Bytes -Response $Context.Response -Bytes ([IO.File]::ReadAllBytes($file)) -ContentType (Get-MimeType $file)
}

function Write-AsyncJobFile {
    param([string]$JobFile, $Object)
    $Object | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath $JobFile -Encoding UTF8
}

function Read-AsyncJobFile {
    param([string]$JobFile)
    if (-not (Test-Path -LiteralPath $JobFile)) { throw "任务不存在：$JobFile" }
    Get-Content -LiteralPath $JobFile -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Start-AsyncMaterialsExport {
    param($Payload)
    if (-not (Test-Path -LiteralPath $AsyncJobsDir)) { New-Item -ItemType Directory -Path $AsyncJobsDir | Out-Null }
    $jobId = [guid]::NewGuid().ToString("N")
    $jobFile = Join-Path $AsyncJobsDir "$jobId.json"
    Write-AsyncJobFile -JobFile $jobFile -Object ([ordered]@{
        id = $jobId
        type = "materials_export"
        status = "queued"
        createdAt = (Get-Date).ToString("o")
        updatedAt = (Get-Date).ToString("o")
        payload = $Payload
        result = $null
        error = $null
    })
    Start-Process -FilePath powershell.exe -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $PSCommandPath,
        "-ReportsRoot", $ReportsRoot,
        "-WorkerJob", $jobFile
    ) | Out-Null
    [pscustomobject]@{ ok = $true; async = $true; jobId = $jobId; status = "queued" }
}

function Start-AsyncLookupBatch {
    param($Payload)
    if (-not (Test-Path -LiteralPath $AsyncJobsDir)) { New-Item -ItemType Directory -Path $AsyncJobsDir | Out-Null }
    $jobId = [guid]::NewGuid().ToString("N")
    $jobFile = Join-Path $AsyncJobsDir "$jobId.json"
    $rows = @($Payload.rows)
    Write-AsyncJobFile -JobFile $jobFile -Object ([ordered]@{
        id = $jobId
        type = "lookup_batch"
        status = "queued"
        createdAt = (Get-Date).ToString("o")
        updatedAt = (Get-Date).ToString("o")
        payload = [ordered]@{ rows = @($rows) }
        progress = [ordered]@{
            total = $rows.Count
            completed = 0
            running = 0
            queued = $rows.Count
            updatedAt = (Get-Date).ToString("o")
            logs = @([pscustomobject]@{ at = (Get-Date).ToString("HH:mm:ss"); text = "同步任务已排队，共 $($rows.Count) 个 SKU" })
        }
        result = $null
        error = $null
    })
    Start-Process -FilePath powershell.exe -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $PSCommandPath,
        "-ReportsRoot", $ReportsRoot,
        "-WorkerJob", $jobFile
    ) | Out-Null
    [pscustomobject]@{ ok = $true; async = $true; jobId = $jobId; status = "queued" }
}

function Start-AsyncPlatformCacheSync {
    param($Payload)
    if (-not (Test-Path -LiteralPath $AsyncJobsDir)) { New-Item -ItemType Directory -Path $AsyncJobsDir | Out-Null }
    $jobId = [guid]::NewGuid().ToString("N")
    $jobFile = Join-Path $AsyncJobsDir "$jobId.json"
    Write-AsyncJobFile -JobFile $jobFile -Object ([ordered]@{
        id = $jobId
        type = "platform_cache_sync"
        status = "queued"
        createdAt = (Get-Date).ToString("o")
        updatedAt = (Get-Date).ToString("o")
        payload = $Payload
        progress = [ordered]@{
            total = 1
            completed = 0
            running = 0
            queued = 1
            updatedAt = (Get-Date).ToString("o")
            logs = @([pscustomobject]@{ at = (Get-Date).ToString("HH:mm:ss"); text = "平台数据缓存刷新任务已排队" })
        }
        result = $null
        error = $null
    })
    Start-Process -FilePath powershell.exe -WindowStyle Hidden -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $PSCommandPath,
        "-ReportsRoot", $ReportsRoot,
        "-WorkerJob", $jobFile
    ) | Out-Null
    [pscustomobject]@{ ok = $true; async = $true; jobId = $jobId; status = "queued" }
}

function Get-AsyncJobStatus {
    param([string]$JobId)
    $safeId = ([string]$JobId) -replace "[^a-zA-Z0-9_-]", ""
    if (-not $safeId) { throw "jobId 不能为空" }
    $jobFile = Join-Path $AsyncJobsDir "$safeId.json"
    $job = Read-AsyncJobFile $jobFile
    [pscustomobject]@{
        ok = $true
        jobId = $job.id
        type = $job.type
        status = $job.status
        createdAt = $job.createdAt
        updatedAt = $job.updatedAt
        progress = $job.progress
        result = $job.result
        error = $job.error
    }
}

function Invoke-AsyncJobWorker {
    param([string]$JobFile)
    $job = Read-AsyncJobFile $JobFile
    $job.status = "running"
    $job | Add-Member -NotePropertyName updatedAt -NotePropertyValue (Get-Date).ToString("o") -Force
    Write-AsyncJobFile -JobFile $JobFile -Object $job
    try {
        if ([string]$job.type -eq "materials_export") {
            $result = Export-ShipmentMaterials $job.payload
        }
        elseif ([string]$job.type -eq "lookup_batch") {
            $result = [pscustomobject]@{ results = @(Lookup-SkuBatch -Rows $job.payload.rows -ProgressJobFile $JobFile -Throttle 4) }
        }
        elseif ([string]$job.type -eq "platform_cache_sync") {
            $result = Sync-PlatformLookupCache -Payload $job.payload -ProgressJobFile $JobFile
        }
        else {
            throw "未知任务类型：$($job.type)"
        }
        $job = Read-AsyncJobFile $JobFile
        $job.status = "completed"
        $job | Add-Member -NotePropertyName updatedAt -NotePropertyValue (Get-Date).ToString("o") -Force
        $job | Add-Member -NotePropertyName result -NotePropertyValue $result -Force
        $job | Add-Member -NotePropertyName error -NotePropertyValue $null -Force
        Write-AsyncJobFile -JobFile $JobFile -Object $job
    }
    catch {
        $job = Read-AsyncJobFile $JobFile
        $job.status = "failed"
        $job | Add-Member -NotePropertyName updatedAt -NotePropertyValue (Get-Date).ToString("o") -Force
        $job | Add-Member -NotePropertyName error -NotePropertyValue $_.Exception.Message -Force
        $job | Add-Member -NotePropertyName stack -NotePropertyValue $_.ScriptStackTrace -Force
        $job | Add-Member -NotePropertyName result -NotePropertyValue $null -Force
        Write-AsyncJobFile -JobFile $JobFile -Object $job
    }
}

if (-not [string]::IsNullOrWhiteSpace($LookupWorkerJob)) {
    Invoke-LookupWorkerJob -JobFile $LookupWorkerJob
    return
}

if (-not [string]::IsNullOrWhiteSpace($WorkerJob)) {
    Invoke-AsyncJobWorker -JobFile $WorkerJob
    return
}

$listener = [Net.HttpListener]::new()
$prefixHost = if ($BindAddress -in @("0.0.0.0", "*", "+")) { "+" } else { $BindAddress }
$displayHost = if ($prefixHost -eq "+") { "0.0.0.0" } else { $prefixHost }
$listener.Prefixes.Add("http://$prefixHost`:$Port/")
$listener.Start()
Write-Host "ML Shipment web app running at http://$displayHost`:$Port/"

try {
    while ($listener.IsListening) {
        $context = $listener.GetContext()
        try {
            $request = $context.Request
            $response = $context.Response
            if ($request.HttpMethod -eq "OPTIONS") { Send-Text $response ""; continue }
            $path = $request.Url.AbsolutePath

            if ($path -eq "/api/health" -and $request.HttpMethod -eq "GET") {
                $stores = [ordered]@{}
                foreach ($key in $StoreFiles.Keys) {
                    try {
                        $paths = Get-StorePaths $key
                        $token = Read-TokenRecord $paths.token_file
                        $stores[$key] = [pscustomobject]@{ ok = $true; userId = $token.token.user_id; tokenFile = $paths.token_file }
                    }
                    catch {
                        $stores[$key] = [pscustomobject]@{ ok = $false; message = $_.Exception.Message }
                    }
                }
                Send-Json $response ([pscustomobject]@{ ok = $true; reportsRoot = $ReportsRoot; stores = $stores; platformCache = Get-PlatformCacheStatus })
                continue
            }

            if ($path -eq "/api/lookup" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Lookup-Sku -Store $request.QueryString["store"] -Sku $request.QueryString["sku"])
                continue
            }

            if ($path -eq "/api/lookup-batch/start" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Start-AsyncLookupBatch $payload)
                continue
            }

            if ($path -eq "/api/platform-cache/sync" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Start-AsyncPlatformCacheSync $payload)
                continue
            }

            if ($path -eq "/api/platform-cache/status" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-PlatformCacheStatus)
                continue
            }

            if ($path -eq "/api/lookup-cache-match" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response ([pscustomobject]@{ results = @(Match-SkuBatchFromLookupCache -Rows $payload.rows) })
                continue
            }

            if ($path -eq "/api/lookup-batch" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response ([pscustomobject]@{ results = @(Lookup-SkuBatch -Rows $payload.rows) })
                continue
            }

            if ($path -eq "/api/mercado/product-details/enrich" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Get-MercadoProductEnrichment $payload)
                continue
            }

            if ($path -eq "/api/shared-product-details" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Read-SharedProductDetails -Platform $request.QueryString["platform"])
                continue
            }

            if ($path -eq "/api/shared-product-details" -and $request.HttpMethod -eq "PUT") {
                $payload = Read-BodyJson $request
                Send-Json $response (Write-SharedProductDetails -Platform ([string]$payload.platform) -Payload $payload)
                continue
            }

            if ($path -eq "/api/output-file" -and $request.HttpMethod -eq "GET") {
                $file = Get-OutputFileForDownload (Get-RequestQueryValue -Request $request -Name "path")
                $downloadName = [IO.Path]::GetFileName($file)
                $encodedName = [Uri]::EscapeDataString($downloadName)
                $response.Headers.Add("Content-Disposition", "attachment; filename=""download$([IO.Path]::GetExtension($file))""; filename*=UTF-8''$encodedName")
                Send-Bytes -Response $response -Bytes ([IO.File]::ReadAllBytes($file)) -ContentType (Get-MimeType $file)
                continue
            }

            if ($path -eq "/api/manage/inbounds" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-ManagedInbounds `
                    -Store $request.QueryString["store"] `
                    -Query $request.QueryString["query"] `
                    -Status $request.QueryString["status"] `
                    -Page ([int]$(if ($request.QueryString["page"]) { $request.QueryString["page"] } else { 1 })) `
                    -Limit ([int]$(if ($request.QueryString["limit"]) { $request.QueryString["limit"] } else { 20 })))
                continue
            }

            if ($path -eq "/api/manage/inbound-details" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-ManagedInboundDetails -Store $request.QueryString["store"] -InboundId $request.QueryString["id"])
                continue
            }

            if ($path -eq "/api/manage/box-labels" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Download-ManagedBoxLabels $payload)
                continue
            }

            if ($path -eq "/api/manage/cancel-inbound" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Cancel-ManagedInbound $payload)
                continue
            }

            if ($path -eq "/api/materials/export" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Start-AsyncMaterialsExport $payload)
                continue
            }

            if ($path -eq "/api/jobs/status" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-AsyncJobStatus -JobId $request.QueryString["id"])
                continue
            }

            if ($path -eq "/api/materials/open-folder" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Open-MaterialsFolder $payload)
                continue
            }

            if ($path -eq "/api/walmart/label-split" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Invoke-WalmartLabelSplit $payload)
                continue
            }

            if ($path -eq "/api/walmart/shipments/create" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (New-WalmartInboundShipments $payload)
                continue
            }

            if ($path -eq "/api/listing/drafts" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (New-ListingDrafts $payload)
                continue
            }

            if ($path -eq "/api/listing/categories" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Search-MercadoCategories `
                    -SiteId $request.QueryString["siteId"] `
                    -Query $request.QueryString["q"] `
                    -Limit ([int]$(if ($request.QueryString["limit"]) { $request.QueryString["limit"] } else { 8 })))
                continue
            }

            if ($path -eq "/api/listing/category-tree" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-MercadoCategoryTree `
                    -Store $(if ($request.QueryString["store"]) { $request.QueryString["store"] } else { "dgyz" }) `
                    -SiteId $(if ($request.QueryString["siteId"]) { $request.QueryString["siteId"] } else { "MLM" }) `
                    -MaxCategories ([int]$(if ($request.QueryString["limit"]) { $request.QueryString["limit"] } else { 5000 })))
                continue
            }

            if ($path -eq "/api/listing/category-cache" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-ListingCategoryCacheStatus -SiteId $(if ($request.QueryString["siteId"]) { $request.QueryString["siteId"] } else { "MLM" }))
                continue
            }

            if ($path -eq "/api/listing/category-sync" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Start-MercadoCategoryCacheSync `
                    -Store $(if ($payload.store) { [string]$payload.store } else { "dgyz" }) `
                    -SiteId $(if ($payload.siteId) { [string]$payload.siteId } else { "MLM" }))
                continue
            }

            if ($path -eq "/api/listing/category-attributes" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-MercadoCategoryAttributes -CategoryId $request.QueryString["categoryId"])
                continue
            }

            if ($path -eq "/api/listing/template" -and $request.HttpMethod -eq "GET") {
                $bytes = New-ListingTemplateWorkbookBytes `
                    -Store $(if ($request.QueryString["store"]) { $request.QueryString["store"] } else { "dgyz" }) `
                    -SiteId $(if ($request.QueryString["siteId"]) { $request.QueryString["siteId"] } else { "MLM" }) `
                    -MaxCategories ([int]$(if ($request.QueryString["limit"]) { $request.QueryString["limit"] } else { 5000 }))
                $response.Headers.Add("Content-Disposition", "attachment; filename=""mercado_listing_template.xlsx""")
                Send-Bytes -Response $response -Bytes $bytes -ContentType "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                continue
            }

            if ($path -eq "/api/listing/publish" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Publish-ListingDrafts $payload)
                continue
            }

            if ($path -eq "/api/listing/mercado-listings" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-MercadoListings `
                    -Store $request.QueryString["store"] `
                    -Query $request.QueryString["query"] `
                    -Limit ([int]$(if ($request.QueryString["limit"]) { $request.QueryString["limit"] } else { 30 })))
                continue
            }

            if ($path -eq "/api/walmart/auth" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-WalmartAuthStatus)
                continue
            }

            if ($path -eq "/api/walmart/auth/test" -and $request.HttpMethod -eq "POST") {
                Send-Json $response (Test-WalmartAuth)
                continue
            }

            if ($path -eq "/api/accounts" -and $request.HttpMethod -eq "GET") {
                Send-Json -Response $response -Object @(Get-AccountSettings)
                continue
            }

            if ($path -eq "/api/accounts/config" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Save-AccountConfig $payload)
                continue
            }

            if ($path -eq "/api/accounts/add" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Add-AccountStore $payload)
                continue
            }

            if ($path -eq "/api/accounts/authorize" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Get-AuthorizationUrl $payload)
                continue
            }

            if ($path -eq "/api/accounts/browser-bind-link" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Get-BrowserBindBookmarklet $payload)
                continue
            }

            if ($path -eq "/api/accounts/backend-cookie" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Save-BackendCookie $payload)
                continue
            }

            if ($path -eq "/api/accounts/backend-cookie/clear" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Clear-BackendCookie $payload)
                continue
            }

            if ($path -eq "/api/accounts/backend-cookie/test" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Test-BackendCookie $payload)
                continue
            }

            if ($path -eq "/api/accounts/open-cookie-browser" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Open-CookieBrowser $payload)
                continue
            }

            if ($path -eq "/api/accounts/capture-browser-cookie" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Save-BackendCookieFromBrowser $payload)
                continue
            }

            if ($path -eq "/browser-bind.js" -and $request.HttpMethod -eq "GET") {
                $script = Get-BrowserBindScript -Store $request.QueryString["store"]
                Send-Bytes -Response $response -Bytes ([Text.Encoding]::UTF8.GetBytes($script)) -ContentType "application/javascript; charset=utf-8"
                continue
            }

            if ($path -eq "/api/browser-session/bind" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Save-BrowserSessionBinding $payload)
                continue
            }

            if ($path -eq "/api/browser-session/bind-pixel" -and $request.HttpMethod -eq "GET") {
                Save-BrowserSessionBindingFromQuery $request.QueryString
                Send-TransparentPixel $response
                continue
            }

            if ($path -eq "/api/browser-flow/create-jobs" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (New-BrowserFlowJobs $payload)
                continue
            }

            if ($path -eq "/api/web-session/create-inbounds" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (New-WebSessionInbounds $payload)
                continue
            }

            if ($path -eq "/api/web-session/complete-inbound" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Complete-InboundViaWebSession $payload)
                continue
            }

            if ($path -eq "/api/browser-flow/job" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-BrowserFlowJob -JobId $request.QueryString["id"])
                continue
            }

            if ($path -eq "/api/browser-flow/result" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Add-BrowserFlowResult $payload)
                continue
            }

            if ($path -eq "/api/create-inbounds" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                $results = New-Object System.Collections.Generic.List[object]
                foreach ($group in @($payload.groups)) {
                    try { $results.Add([pscustomobject]@{ shipmentName = $group.shipmentName; result = New-Inbound -Store ([string]$group.store) -Items $group.items }) }
                    catch { $results.Add([pscustomobject]@{ shipmentName = $group.shipmentName; error = $_.Exception.Message }) }
                }
                Send-Json $response ([pscustomobject]@{ results = $results.ToArray() })
                continue
            }

            if ($path -eq "/api/inbound-process" -and $request.HttpMethod -eq "GET") {
                Send-Json $response (Get-InboundProcess -Store $request.QueryString["store"] -ProcessId $request.QueryString["process_id"])
                continue
            }

            if ($path -eq "/api/browser-capture" -and $request.HttpMethod -eq "POST") {
                $payload = Read-BodyJson $request
                Send-Json $response (Add-BrowserCapture $payload)
                continue
            }

            if ($path -eq "/api/browser-capture" -and $request.HttpMethod -eq "GET") {
                $limit = 80
                if ($request.QueryString["limit"]) { $limit = [int]$request.QueryString["limit"] }
                Send-Json $response (Get-BrowserCapture -Limit $limit)
                continue
            }

            if ($path -eq "/api/browser-capture/clear" -and $request.HttpMethod -eq "POST") {
                Send-Json $response (Clear-BrowserCapture)
                continue
            }

            Serve-Static $context
        }
        catch {
            try { Send-Json $context.Response ([pscustomobject]@{ error = $_.Exception.Message }) 500 } catch {}
        }
    }
}
finally {
    $listener.Stop()
}









