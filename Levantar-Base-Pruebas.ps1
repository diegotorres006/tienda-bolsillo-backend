[CmdletBinding()]
param(
    [switch]$Reset,
    [switch]$Stop,
    [switch]$SkipTestUsers,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$RepoRoot = $PSScriptRoot
$Container = 'tienda-bolsillo-postgres-test'
$Network = 'tienda-bolsillo-test'
$Label = 'tiendabolsillo.entorno=pruebas-locales'
$DbName = 'mi_app_db'
$DbUser = 'admin'
$DbPassword = 'PostgresSecure123!'
$BaselinePath = Join-Path $RepoRoot 'database\schema\esquema-base-antes-de-037.sql'
$MigrationsPath = Join-Path $RepoRoot 'database\migrations'
$SeedersPath = Join-Path $RepoRoot 'database\seeders'
$TestUsersPath = Join-Path $RepoRoot 'test\db-tests\create_test_users.sql'

function Invoke-LocalDocker {
    $previousContext = $env:DOCKER_CONTEXT
    $previousHost = $env:DOCKER_HOST
    # pg_isready usa un código no cero mientras arranca; quien llama decide si es fatal.
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        $env:DOCKER_CONTEXT = $null
        $env:DOCKER_HOST = $null
        & docker --host $DockerEndpoint @args
    } finally {
        $env:DOCKER_CONTEXT = $previousContext
        $env:DOCKER_HOST = $previousHost
    }
}

function Invoke-Docker {
    Invoke-LocalDocker @args
    if ($LASTEXITCODE -ne 0) {
        throw "Docker termino con codigo ${LASTEXITCODE}. Se detuvo la preparacion."
    }
}

function Remove-TestEnvironment {
    $names = @(Invoke-Docker ps -a --filter "name=^/$Container$" --format '{{.Names}}')
    if ($names -contains $Container) {
        $owner = Invoke-Docker inspect --format '{{index .Config.Labels "tiendabolsillo.entorno"}}' $Container
        if ($owner -ne 'pruebas-locales') {
            throw "El contenedor $Container no tiene la etiqueta de este script. No se eliminara."
        }
        # Solo se elimina el contenedor de este script y su volumen anonimo.
        Invoke-Docker rm -f -v $Container | Out-Null
    }
}

function Invoke-SqlFile {
    param([string]$Path, [switch]$SingleTransaction)
    $options = @()
    if ($SingleTransaction) { $options += '--single-transaction' }
    Invoke-Docker cp $Path "${Container}:/tmp/preparacion.sql"
    Invoke-Docker exec $Container psql -X -U $DbUser -d $DbName -v ON_ERROR_STOP=1 @options -f /tmp/preparacion.sql
}

function Invoke-Sql {
    param([string]$Sql)
    Invoke-Docker exec $Container psql -X -U $DbUser -d $DbName -v ON_ERROR_STOP=1 -At -c $Sql
}

$modes = @($Reset, $Stop, $ValidateOnly) | Where-Object { $_ }
if (@($modes).Count -gt 1) { throw 'Usa solo una opcion: -Reset, -Stop o -ValidateOnly.' }

if (-not $Stop) {
    $required = @($BaselinePath, $MigrationsPath)
    foreach ($seed in @('001_populate_ecuador_locations.sql', '002_populate_banks_table.sql',
                        '003_populate_sector_and_category_tables.sql', '004_parametros_sistema.sql',
                        '005_activar_categorias_productos.sql')) {
        $required += Join-Path $SeedersPath $seed
    }
    if (-not $SkipTestUsers) { $required += $TestUsersPath }
    foreach ($path in $required) {
        if (-not (Test-Path -LiteralPath $path)) { throw "Falta el archivo o carpeta: $path" }
    }
    $migrationFiles = @(Get-ChildItem -LiteralPath $MigrationsPath -File -Filter '*.sql' |
        Where-Object { $_.Name -match '^\d+_' -and [int]($_.Name.Split('_')[0]) -ge 34 } |
        Sort-Object @{ Expression = { [int]($_.Name.Split('_')[0]) } }, Name)
    $migrationNumbers = @($migrationFiles | ForEach-Object { [int]($_.Name.Split('_')[0]) })
    $lastRequired = [Math]::Max(126, [int]($migrationNumbers | Select-Object -Last 1))
    foreach ($number in 34..$lastRequired) {
        if ($migrationNumbers -notcontains $number) {
            throw "Falta la migracion $number. Actualiza el repositorio antes de continuar."
        }
    }
    $categorySql = [System.IO.File]::ReadAllText((Join-Path $SeedersPath '003_populate_sector_and_category_tables.sql'))
    $providerInsert = [regex]::Match($categorySql, '(?is)INSERT\s+INTO\s+proveedor_categoria\b')
    if (-not $providerInsert.Success) { throw 'El seeder de categorias cambio; revisar antes de usarlo.' }
    $categorySql = $categorySql.Substring(0, $providerInsert.Index)
    if ($ValidateOnly) {
        Write-Host "Archivos y migraciones 034-$lastRequired disponibles ($($migrationFiles.Count) archivos)."
        Write-Host 'Validacion sin Docker, sin restauracion y sin cambios de conexion.'
        exit 0
    }
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Instala e inicia Docker Desktop.' }
if ($env:DOCKER_CONTEXT -or -not $env:DOCKER_HOST) {
    $contextArgs = @()
    if ($env:DOCKER_CONTEXT) { $contextArgs += $env:DOCKER_CONTEXT }
    $DockerEndpoint = & docker context inspect @contextArgs --format '{{.Endpoints.docker.Host}}'
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo determinar el motor Docker local.' }
} else {
    $DockerEndpoint = $env:DOCKER_HOST
}
if ($DockerEndpoint -isnot [string] -or $DockerEndpoint -cnotmatch '^(unix:///.+|npipe:////\./pipe/[^/]+)$') {
    throw 'Este script requiere un motor Docker local mediante socket o named pipe.'
}
Invoke-Docker info | Out-Null
if ($Stop) {
    Remove-TestEnvironment
    Write-Host 'Contenedor de pruebas eliminado. Las otras bases no se modificaron.'
    exit 0
}

# Comprobar el puerto antes de eliminar un entorno previo.
$otherPublishers = @(Invoke-Docker ps --filter 'publish=5432' --format '{{.Names}}' |
    Where-Object { $_ -ne $Container })
if ($otherPublishers.Count -gt 0) { throw "El puerto 5432 esta publicado por: $($otherPublishers -join ', '). No se detendran esos contenedores." }
$existing = @(Invoke-Docker ps -a --filter "name=^/$Container$" --format '{{.Names}}')
if (($existing -contains $Container) -and -not $Reset) { throw 'El entorno ya existe. -Reset elimina sus datos y lo reconstruye.' }
if (-not ($existing -contains $Container)) {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 5432)
    try { $listener.Start() } catch { throw 'El puerto local 5432 esta ocupado. No se modifico ningun servicio.' }
    finally { $listener.Stop() }
}

# Descargar la imagen antes de eliminar una base previa.
Invoke-Docker pull postgres:17 | Out-Null
if ($Reset) { Remove-TestEnvironment }
$networkNames = @(Invoke-Docker network ls --filter "name=^$Network$" --format '{{.Name}}')
if ($networkNames -notcontains $Network) { Invoke-Docker network create $Network | Out-Null }

$tempSql = Join-Path ([System.IO.Path]::GetTempPath()) ("tb-preparacion-" + [guid]::NewGuid().ToString('N') + '.sql')
try {
    Invoke-Docker run --name $Container --network $Network --label $Label `
        -e "POSTGRES_USER=$DbUser" -e "POSTGRES_PASSWORD=$DbPassword" -e "POSTGRES_DB=$DbName" `
        -p '127.0.0.1:5432:5432' -d postgres:17 | Out-Null
    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
        Invoke-LocalDocker exec $Container pg_isready -U $DbUser -d $DbName *> $null
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $ready) { throw 'PostgreSQL no respondio en 60 segundos.' }

    Invoke-SqlFile $BaselinePath -SingleTransaction | Out-Null
    $roles = Invoke-Sql "SELECT CASE WHEN to_regclass('public.usuarios_roles') IS NOT NULL THEN 1 ELSE 0 END;"
    if ($roles -ne '1') { throw 'Al esquema inicial le falta usuarios_roles.' }
    $baseline = Invoke-Sql "SELECT COUNT(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='ofertas' AND column_name='acepta_pago_local';"
    if ($baseline -ne '0') { throw 'El esquema inicial ya contiene 037 o posterior; no es la version esperada.' }

    foreach ($file in $migrationFiles) {
        # 069 necesita el catalogo geografico inicial, ausente del esquema.
        if ([int]($file.Name.Split('_')[0]) -eq 69) {
            Invoke-SqlFile (Join-Path $SeedersPath '001_populate_ecuador_locations.sql') | Out-Null
        }
        Write-Host "Aplicando $($file.Name)"
        Invoke-SqlFile $file.FullName | Out-Null
    }

    # Sustituir solo los bancos de catalogo sembrados por 065; aun no hay cuentas.
    Invoke-Sql "DO `$$ BEGIN IF EXISTS(SELECT 1 FROM cuentas) THEN RAISE EXCEPTION 'Hay cuentas: no reemplazar bancos'; END IF; END `$$; DELETE FROM bancos;" | Out-Null
    Invoke-SqlFile (Join-Path $SeedersPath '002_populate_banks_table.sql') | Out-Null
    # Omitir relaciones a proveedores 1-5 que no existen en este entorno limpio.
    [System.IO.File]::WriteAllText($tempSql, "BEGIN;`n$categorySql`nCOMMIT;", [System.Text.UTF8Encoding]::new($false))
    Invoke-SqlFile $tempSql | Out-Null
    Invoke-SqlFile (Join-Path $SeedersPath '004_parametros_sistema.sql') | Out-Null
    Invoke-SqlFile (Join-Path $SeedersPath '005_activar_categorias_productos.sql') | Out-Null
    if (-not $SkipTestUsers) { Invoke-SqlFile $TestUsersPath | Out-Null }

    $smokeSql = @'
BEGIN;
CREATE TEMP TABLE tb_prueba_crud(id INTEGER PRIMARY KEY, nombre TEXT NOT NULL) ON COMMIT DROP;
INSERT INTO tb_prueba_crud VALUES (1,'Inicial'),(2,'Eliminar');
UPDATE tb_prueba_crud SET nombre='Actualizado' WHERE id=1;
DO $$ BEGIN
  IF (SELECT nombre FROM tb_prueba_crud WHERE id=1) <> 'Actualizado'
     OR (SELECT COUNT(*) FROM tb_prueba_crud) <> 2 THEN
    RAISE EXCEPTION 'Fallo INSERT/SELECT/UPDATE';
  END IF;
END $$;
DELETE FROM tb_prueba_crud WHERE id=2;
DO $$ BEGIN
  IF (SELECT COUNT(*) FROM tb_prueba_crud) <> 1 THEN RAISE EXCEPTION 'Fallo DELETE'; END IF;
  IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public'
                AND table_name='suscripciones' AND column_name='local_id') THEN
    RAISE EXCEPTION 'Falta suscripciones.local_id';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM planes WHERE tipo='FREEMIUM' AND dias_prueba_gratis=45) THEN
    RAISE EXCEPTION 'Falta plan gratuito de 45 dias';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM information_schema.tables WHERE table_schema='public'
                AND table_name='business_email_verifications') THEN
    RAISE EXCEPTION 'Falta tabla business_email_verifications';
  END IF;
END $$;
COMMIT;
'@
    [System.IO.File]::WriteAllText($tempSql, $smokeSql, [System.Text.UTF8Encoding]::new($false))
    Invoke-SqlFile $tempSql | Out-Null
    Invoke-Sql "SELECT 'provincias',count(*) FROM provincias UNION ALL SELECT 'cantones',count(*) FROM cantones UNION ALL SELECT 'parroquias',count(*) FROM parroquias UNION ALL SELECT 'bancos',count(*) FROM bancos UNION ALL SELECT 'categorias',count(*) FROM categorias;"
    if (-not $SkipTestUsers) {
        $testUsers = Invoke-Sql "SELECT count(*) FROM usuarios WHERE email IN ('cliente@example.com','proveedor@example.com') AND email_verified=true;"
        if ($testUsers -ne '2') { throw 'No se crearon los dos usuarios verificados de prueba.' }
    }
    Write-Host 'Base local lista. CRUD y estructura verificados. Esto no certifica el flujo web completo.'
    Write-Host "Host: 127.0.0.1 | Puerto: 5432 | Base: $DbName | Usuario: $DbUser"
    Write-Host 'La conexion del backend no se cambio automaticamente. Consulta la guia.'
} catch {
    Write-Warning "Preparacion fallida: $($_.Exception.Message)"
    Write-Warning "Se conserva $Container para diagnostico en el motor Docker local validado."
    throw
} finally {
    if (Test-Path -LiteralPath $tempSql) { Remove-Item -LiteralPath $tempSql }
}
