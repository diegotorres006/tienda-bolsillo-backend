# Backend local reproducible para desarrolladores web (Punto 3.9)

**Actualizado:** 23 de noviembre de 2026.

## Objetivo

Permitir que cualquier desarrollador web levante **PostgreSQL 17 completo + API `tdservice`** en `http://127.0.0.1:8082` con **un solo comando**, sin necesidad de VPN, sin `firebase.json`, sin credenciales de producción y con administrador local y usuarios de prueba preconfigurados.

## Requisitos mínimos

- Docker Desktop / Docker Engine en ejecución.
- Opcional (solo modo Python nativo en Windows): `uv` instalado (`src/backend/tdservice/.venv`).

## Arranque en 1 comando

### Opción A: Docker Compose completo (Windows, Linux y macOS — recomendada)

Genera automáticamente `src/backend/tdservice/local.env` con claves aleatorias de desarrollo (ignorado por Git), inicializa PostgreSQL 17 con el esquema base y todas las migraciones `034–126+`, siembra los catálogos/usuarios y levanta `tdservice` en `http://127.0.0.1:8082`.

En **Windows PowerShell**:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Levantar-Backend-Local.ps1 -Docker
```

En **Linux / macOS / WSL**:

```sh
sh scripts/local-backend.sh
```

### Opción B: PostgreSQL en Docker + Uvicorn local (Windows)

Usa `Levantar-Base-Pruebas.ps1` y levanta `uvicorn` con `.venv`:

```powershell
.\Levantar-Backend-Local.ps1
```

## Conectar el frontend web

En el repositorio `tiendabolsillo-frontend`:

```powershell
pnpm dev:local
```

Esto inicia Next.js en `http://localhost:3000` apuntando automáticamente a `http://127.0.0.1:8082` (autorizado en `CORS_ALLOWED_ORIGINS`).

## Credenciales locales incluidas

| Tipo | Correo | Contraseña | Uso |
|---|---|---|---|
| Admin CPanel | `admin.local@tiendabolsillo.com` | `AdminLocal123!` | Consola `/login` |
| Proveedor | `proveedor@example.com` | `Test1234!` | Mi Negocio / Sucursal |
| Cliente final | `cliente@example.com` | `Test1234!` | Flujo cliente |

## Reiniciar o detener

```powershell
.\Levantar-Backend-Local.ps1 -Docker -ResetDb   # reconstruye base y datos de prueba
.\Levantar-Backend-Local.ps1 -Stop              # detiene el stack local
```
