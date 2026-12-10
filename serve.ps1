param([int]$Port = 8765)

$root = [IO.Path]::GetFullPath($PSScriptRoot)
$url = "http://localhost:$Port/"
$types = @{
    '.html' = 'text/html; charset=utf-8'
    '.js'   = 'text/javascript; charset=utf-8'
    '.json' = 'application/json; charset=utf-8'
    '.css'  = 'text/css; charset=utf-8'
    '.wasm' = 'application/wasm'
    '.png'  = 'image/png'
    '.svg'  = 'image/svg+xml'
    '.ico'  = 'image/x-icon'
}

function Open-Library {
    $edge = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($edge) {
        Start-Process $edge "--app=$url"
    } else {
        Start-Process $url
    }
}

function Get-GameList {
    $folder = Join-Path $root 'games'
    $games = @()
    if (Test-Path -LiteralPath $folder) {
        $games = @(Get-ChildItem -LiteralPath $folder -File |
            Where-Object { $_.Name -ne 'list.json' } |
            Sort-Object Name |
            ForEach-Object { [ordered]@{ file = $_.Name; size = $_.Length } })
    }
    [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $games -Depth 2))
}

function Send-Response($context, [int]$status, [string]$type, [byte[]]$body) {
    $response = $context.Response
    $response.StatusCode = $status
    $response.ContentType = $type
    $response.Headers['Cache-Control'] = 'no-cache'
    $response.ContentLength64 = $body.Length
    if ($context.Request.HttpMethod -ne 'HEAD') {
        $response.OutputStream.Write($body, 0, $body.Length)
    }
    $response.Close()
}

function Send-File($context) {
    $request = $context.Request
    if ($request.HttpMethod -ne 'GET' -and $request.HttpMethod -ne 'HEAD') {
        return Send-Response $context 405 'text/plain' ([Text.Encoding]::UTF8.GetBytes('Method not allowed'))
    }
    $path = [Uri]::UnescapeDataString($request.Url.AbsolutePath).TrimStart('/')
    if ($path -eq '') { $path = 'index.html' }
    if ($path -eq 'games/list.json') {
        return Send-Response $context 200 $types['.json'] (Get-GameList)
    }
    $file = [IO.Path]::GetFullPath((Join-Path $root $path))
    $hidden = $path -split '[\\/]' | Where-Object { $_.StartsWith('.') }
    if ($hidden -or -not $file.StartsWith($root + [IO.Path]::DirectorySeparatorChar) -or -not (Test-Path -LiteralPath $file -PathType Leaf)) {
        return Send-Response $context 404 'text/plain' ([Text.Encoding]::UTF8.GetBytes('Not found'))
    }
    $type = $types[[IO.Path]::GetExtension($file).ToLower()]
    if (-not $type) { $type = 'application/octet-stream' }
    Send-Response $context 200 $type ([IO.File]::ReadAllBytes($file))
}

$listener = New-Object Net.HttpListener
$listener.Prefixes.Add($url)
try {
    $listener.Start()
} catch {
    Write-Host "Port $Port is already in use, so the library is probably open already. Opening it again."
    Open-Library
    Start-Sleep -Seconds 3
    exit
}

Write-Host "Game library is running at $url"
Write-Host 'Keep this window open while you play. Close it to stop the library.'
Open-Library

$pending = $listener.GetContextAsync()
while ($listener.IsListening) {
    if (-not $pending.Wait(500)) { continue }
    $context = $pending.Result
    $pending = $listener.GetContextAsync()
    try {
        Send-File $context
    } catch {
        try { $context.Response.Abort() } catch {}
    }
}
