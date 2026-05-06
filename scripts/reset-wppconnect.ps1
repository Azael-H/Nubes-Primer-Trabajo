# Reset y recuperacion completa del stack CobrarApp
# Uso (en PowerShell, desde la raiz del proyecto):
#   .\scripts\reset-wppconnect.ps1
#
# Lo que hace:
#  1. Levanta los contenedores con docker compose
#  2. Espera a que wppconnect responda
#  3. Genera un nuevo WPPCONNECT_TOKEN usando WPPCONNECT_SECRET_KEY del .env
#  4. Actualiza la linea WPPCONNECT_TOKEN= dentro de .env
#  5. Reinicia python-api y n8n para que tomen el token nuevo
#  6. Imprime los enlaces y siguientes pasos

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path -Parent $PSScriptRoot
$EnvPath     = Join-Path $ProjectRoot ".env"

if (-not (Test-Path $EnvPath)) {
    Write-Error "No encuentro $EnvPath. Copia .env.example a .env primero."
    exit 1
}

# --- 1. Leer .env ---------------------------------------------------------
$envLines = Get-Content -LiteralPath $EnvPath -Encoding UTF8
$envMap = @{}
foreach ($line in $envLines) {
    if ($line -match '^\s*([A-Z0-9_]+)\s*=\s*(.*)$') {
        $envMap[$matches[1]] = $matches[2].Trim()
    }
}

$secret  = $envMap["WPPCONNECT_SECRET_KEY"]
$session = $envMap["WPPCONNECT_SESSION"]
if (-not $session) { $session = "cobrapp" }

if (-not $secret -or $secret -eq "replace_with_your_secret_key") {
    Write-Error "WPPCONNECT_SECRET_KEY no esta definido en .env"
    exit 1
}

$baseUrl = "http://localhost:21465"

# --- 2. Levantar contenedores --------------------------------------------
Write-Host "==> docker compose up -d --build" -ForegroundColor Cyan
Push-Location $ProjectRoot
try {
    docker compose up -d --build
} finally {
    Pop-Location
}

# --- 3. Esperar a que WPPConnect responda --------------------------------
Write-Host "==> Esperando a que WPPConnect responda en $baseUrl ..." -ForegroundColor Cyan
$ready = $false
for ($i = 0; $i -lt 60; $i++) {
    try {
        $r = Invoke-WebRequest -Uri "$baseUrl/api/$session/check-connection-session" -UseBasicParsing -TimeoutSec 3 -ErrorAction Stop
        $ready = $true
        break
    } catch {
        Start-Sleep -Seconds 2
    }
}
if (-not $ready) {
    Write-Warning "WPPConnect no respondio en 2 minutos. Revisa: docker compose logs wppconnect"
}

# --- 4. Generar nuevo token ----------------------------------------------
Write-Host "==> Generando nuevo WPPCONNECT_TOKEN" -ForegroundColor Cyan
$tokenUrl = "$baseUrl/api/$session/$secret/generate-token"
$response = Invoke-RestMethod -Method Post -Uri $tokenUrl -TimeoutSec 30
if (-not $response.token) {
    Write-Error "No se pudo generar el token. Respuesta: $($response | ConvertTo-Json -Depth 4)"
    exit 1
}

# WPPConnect devuelve algo como "cobrapp:$2b$10$abc..."  ->  guardamos solo la parte despues de ":"
$rawToken = [string]$response.token
if ($rawToken.Contains(":")) {
    $tokenValue = $rawToken.Substring($rawToken.IndexOf(":") + 1)
} else {
    $tokenValue = $rawToken
}
Write-Host ("    Token nuevo: {0}..." -f $tokenValue.Substring(0, [Math]::Min(20, $tokenValue.Length))) -ForegroundColor Green

# --- 5. Actualizar .env ---------------------------------------------------
# Importante: docker compose interpreta '$' en valores del .env como
# referencias a otras variables (ej. $2b -> empty). Para que el token
# bcrypt llegue intacto al contenedor escribimos '$$' en el archivo,
# que docker compose convierte a '$' en tiempo de interpolacion.
$tokenForEnv = $tokenValue -replace '\$', '$$$$'
Write-Host "==> Actualizando WPPCONNECT_TOKEN en .env (con $ escapado)" -ForegroundColor Cyan
$replaced = $false
$newLines = foreach ($line in $envLines) {
    if ($line -match '^\s*WPPCONNECT_TOKEN\s*=') {
        $replaced = $true
        "WPPCONNECT_TOKEN=$tokenForEnv"
    } else {
        $line
    }
}
if (-not $replaced) {
    $newLines += "WPPCONNECT_TOKEN=$tokenForEnv"
}
Set-Content -LiteralPath $EnvPath -Value $newLines -Encoding UTF8

# --- 6. Reiniciar python-api y n8n para que tomen el token nuevo ----------
Write-Host "==> Reiniciando python-api y n8n con el token nuevo" -ForegroundColor Cyan
Push-Location $ProjectRoot
try {
    docker compose up -d --force-recreate python-api n8n
} finally {
    Pop-Location
}

# --- 7. Mensaje final -----------------------------------------------------
Write-Host ""
Write-Host "============================================================" -ForegroundColor Yellow
Write-Host "  Stack listo. Pasos manuales que faltan:" -ForegroundColor Yellow
Write-Host "============================================================" -ForegroundColor Yellow
Write-Host "1. Obtener QR para vincular WhatsApp:" -ForegroundColor White
Write-Host "   Opcion A:  Abre $baseUrl  (la UI web)" -ForegroundColor White
Write-Host "   Opcion B:  Si la UI no muestra QR, ejecuta:" -ForegroundColor White
Write-Host "              .\scripts\get-wppconnect-qr.ps1" -ForegroundColor Yellow
Write-Host "              -> Te abre el PNG y te imprime el urlcode (texto)" -ForegroundColor White
Write-Host "                 que puedes pegar en un generador de QR online" -ForegroundColor White
Write-Host "                 (igual que hacias antes)." -ForegroundColor White
Write-Host "2. Abre http://localhost:5678  -> importa o abre el workflow" -ForegroundColor White
Write-Host "   'CobrarApp - WhatsApp Grupo WPPConnect' y activalo (toggle Active)." -ForegroundColor White
Write-Host "3. Manda una captura Yape o Plin al grupo configurado:" -ForegroundColor White
Write-Host "   $($envMap['WHATSAPP_GROUP_ID'])" -ForegroundColor White
Write-Host ""
Write-Host "Para ver logs en vivo:" -ForegroundColor Gray
Write-Host "  docker compose logs -f python-api" -ForegroundColor Gray
Write-Host "  docker compose logs -f wppconnect" -ForegroundColor Gray
Write-Host ""
