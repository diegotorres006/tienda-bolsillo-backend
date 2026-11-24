[CmdletBinding()]
param(
    [switch]$Docker,
    [switch]$ResetDb,
    [switch]$Stop,
    [switch]$ValidateOnly,
    [int]$Port = 8082
)

$ErrorActionPreference = 'Stop'
$RepoRoot = $PSScriptRoot
$ServiceDir = Join-Path $RepoRoot 'src\backend\tdservice'
$LocalEnvScript = Join-Path $RepoRoot 'scripts\ensure_local_env.py'
$LocalEnvFile = Join-Path $ServiceDir 'local.env'
$ComposeFile = Join-Path $RepoRoot 'docker-compose.local.yml'
$DbScript = Join-Path $RepoRoot 'Levantar-Base-Pruebas.ps1'

function Resolve-Python {
    $venvPy = Join-Path $ServiceDir '.venv\Scripts\python.exe'
    if (Test-Path -LiteralPath $venvPy) { return $venvPy }
    $uv = Get-Command uv -ErrorAction SilentlyContinue
    if ($uv) {
        Write-Host 'Instalando dependencias de tdservice con uv sync...'
        Push-Location $ServiceDir
        try { & uv sync --frozen } finally { Pop-Location }
        if (Test-Path -LiteralPath $venvPy) { return $venvPy }
    }
    $sysPy = Get-Command python -ErrorAction SilentlyContinue
    if ($sysPy) { return $sysPy.Source }
    throw 'No se encontro Python ni uv. Instala uv o Docker Desktop.'
}

if ($ValidateOnly) {
    foreach ($required in @($LocalEnvScript, $ComposeFile, $DbScript, (Join-Path $ServiceDir 'local.example.env'), (Join-Path $RepoRoot 'docker\local-db\init-local-db.sh'))) {
        if (-not (Test-Path -LiteralPath $required)) {
            throw "Falta archivo requerido para el entorno local: $required"
        }
    }
    & $DbScript -ValidateOnly
    if ($LASTEXITCODE -ne 0) { throw 'Fallo validacion de migraciones base.' }
    Write-Host 'Configuracion reproducible del backend local validada correctamente (sin Docker).'
    exit 0
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Instala e inicia Docker Desktop para levantar PostgreSQL y el backend local.'
}

if ($Stop) {
    if (Test-Path -LiteralPath $LocalEnvFile) {
        & docker compose -f $ComposeFile down | Out-Null
    }
    & $DbScript -Stop
    Write-Host 'Entorno local detenido y contenedores de prueba limpiados.'
    exit 0
}

$py = Resolve-Python
& $py $LocalEnvScript | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar src/backend/tdservice/local.env.' }

if ($Docker) {
    if ($ResetDb) {
        & docker compose -f $ComposeFile down -v
    }
    & docker compose -f $ComposeFile up -d --build
    if ($LASTEXITCODE -ne 0) { throw 'Error iniciando docker-compose.local.yml.' }
    for ($i = 0; $i -lt 30; $i++) {
        try {
            $resp = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/api/health" -TimeoutSec 2 -ErrorAction Stop
            if ($resp.ok -eq $true) {
                Write-Host "Backend local listo (Docker) en http://127.0.0.1:$Port/docs"
                Write-Host 'Inicia el frontend con: pnpm dev:local'
                exit 0
            }
        } catch {}
        Start-Sleep -Seconds 2
    }
    throw "tdservice en Docker no respondio /api/health en http://127.0.0.1:$Port."
}

$runningDb = & docker ps --filter 'name=^/tienda-bolsillo-postgres-test$' --format '{{.Names}}'
if ($ResetDb -or -not $runningDb) {
    if ($ResetDb) { & $DbScript -Reset } else { & $DbScript }
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar la base PostgreSQL local.' }
}

$venvPy = Join-Path $ServiceDir '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $venvPy)) {
    throw "No se encontro entorno virtual en $venvPy. Usa -Docker o ejecuta 'uv sync' en src/backend/tdservice."
}

Write-Host "Iniciando tdservice local en http://127.0.0.1:$Port (Ctrl+C para detener)..."
Write-Host 'Admin local: admin.local@tiendabolsillo.com / AdminLocal123!'
Write-Host 'Usuarios de prueba: proveedor@example.com / cliente@example.com (clave: Test1234!)'
Write-Host 'Frontend: ejecutar pnpm dev:local'

Push-Location $ServiceDir
try {
    & $venvPy -m uvicorn tdservice:app --app-dir src --env-file local.env --host 127.0.0.1 --port $Port
} finally {
    Pop-Location
}
