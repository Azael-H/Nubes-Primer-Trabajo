# Imprime el urlcode (texto bruto del QR de WhatsApp) en vivo, refrescandolo
# cada vez que WPPConnect lo rota (cada ~20s). Ideal cuando el QR caduca antes
# de poder escanearlo: copia el texto, pegalo en un generador de QR online,
# escanea, y listo.
#
# Uso:
#   .\scripts\get-wppconnect-qr.ps1

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$EnvPath     = Join-Path $ProjectRoot ".env"

if (-not (Test-Path $EnvPath)) { Write-Error "No encuentro $EnvPath"; exit 1 }

# --- 1. Leer .env ---------------------------------------------------------
$envMap = @{}
foreach ($line in Get-Content -LiteralPath $EnvPath -Encoding UTF8) {
    if ($line -match '^\s*([A-Z0-9_]+)\s*=\s*(.*)$') {
        $envMap[$matches[1]] = $matches[2].Trim()
    }
}
$session = $envMap["WPPCONNECT_SESSION"]; if (-not $session) { $session = "cobrapp" }
$token   = $envMap["WPPCONNECT_TOKEN"]
$secret  = $envMap["WPPCONNECT_SECRET_KEY"]
$baseUrl = "http://localhost:21465"

# El token en .env esta guardado con '$$' para evitar que docker compose
# expanda $XYZ; aca lo des-escapamos antes de usarlo contra la API.
if ($token) { $token = $token -replace '\$\$', '$' }

if (-not $token) {
    if (-not $secret) { Write-Error "Falta WPPCONNECT_TOKEN o WPPCONNECT_SECRET_KEY en .env"; exit 1 }
    Write-Host "Generando token..." -ForegroundColor Yellow
    $tr = Invoke-RestMethod -Method Post -Uri "$baseUrl/api/$session/$secret/generate-token" -TimeoutSec 30
    $raw = [string]$tr.token
    if ($raw.Contains(":")) { $token = $raw.Substring($raw.IndexOf(":") + 1) } else { $token = $raw }
}
$headers = @{ Authorization = "Bearer $token" }

# --- 2. Iniciar sesion (idempotente) -------------------------------------
$body = @{ webhook = "http://python-api:8000/whatsapp/n8n-bridge"; waitQrCode = $true } | ConvertTo-Json
try {
    Invoke-RestMethod -Method Post -Uri "$baseUrl/api/$session/start-session" -Headers $headers -ContentType "application/json" -Body $body -TimeoutSec 60 | Out-Null
} catch {}

Write-Host ""
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host "  Esperando QR. Cuando lo veas:" -ForegroundColor Cyan
Write-Host "    1. Copia TODO el texto entre las lineas amarillas" -ForegroundColor Cyan
Write-Host "    2. Pegalo en  https://www.qr-code-generator.com/  (Texto)" -ForegroundColor Cyan
Write-Host "       o en       https://api.qrserver.com/v1/create-qr-code/?size=400x400&data=URLCODE" -ForegroundColor Cyan
Write-Host "    3. Escanea con WhatsApp del telefono" -ForegroundColor Cyan
Write-Host "  Ctrl+C para salir." -ForegroundColor Cyan
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host ""

$lastUrlcode = $null
$lastStatus  = $null
$idleTries   = 0

while ($true) {
    Start-Sleep -Seconds 2
    $st = $null
    try {
        $status = Invoke-RestMethod -Method Get -Uri "$baseUrl/api/$session/status-session" -Headers $headers -TimeoutSec 10
        $st = $status.status
        if ($status.urlcode) { $urlcode = $status.urlcode } else { $urlcode = $null }
    } catch {
        $st = "ERROR"
    }

    if ($st -ne $lastStatus) {
        Write-Host ("    [status] {0}" -f $st) -ForegroundColor DarkGray
        $lastStatus = $st
    }

    if ($st -eq "CONNECTED" -or $st -eq "inChat" -or $st -eq "isLogged") {
        Write-Host ""
        Write-Host "WhatsApp vinculado correctamente." -ForegroundColor Green
        break
    }

    # Si el status no trajo urlcode, lo pedimos al endpoint dedicado
    if (-not $urlcode -and $st -in @("QRCODE", "NOTLOGGED", "UNPAIRED", "INITIALIZING")) {
        try {
            $qr = Invoke-RestMethod -Method Get -Uri "$baseUrl/api/$session/qrcode-session" -Headers $headers -TimeoutSec 10
            if ($qr.urlcode) { $urlcode = $qr.urlcode }
        } catch {}
    }

    if ($urlcode -and $urlcode -ne $lastUrlcode) {
        $lastUrlcode = $urlcode
        $idleTries = 0
        $generatorUrl = "https://api.qrserver.com/v1/create-qr-code/?size=400x400&data=" + [System.Web.HttpUtility]::UrlEncode($urlcode)
        Add-Type -AssemblyName System.Web -ErrorAction SilentlyContinue
        try { $generatorUrl = "https://api.qrserver.com/v1/create-qr-code/?size=400x400&data=" + [System.Web.HttpUtility]::UrlEncode($urlcode) } catch {}

        Write-Host ""
        Write-Host ("--- urlcode  {0} ---" -f (Get-Date -Format "HH:mm:ss")) -ForegroundColor Yellow
        Write-Host $urlcode -ForegroundColor White
        Write-Host "------------------------------------------" -ForegroundColor Yellow
        Write-Host ("QR listo en navegador (clic o copia/pega): {0}" -f $generatorUrl) -ForegroundColor Green
        Write-Host ""
    } else {
        $idleTries++
        if ($idleTries % 10 -eq 0) {
            Write-Host ("    (sin nuevo urlcode todavia, status={0})" -f $st) -ForegroundColor DarkGray
        }
    }
}
