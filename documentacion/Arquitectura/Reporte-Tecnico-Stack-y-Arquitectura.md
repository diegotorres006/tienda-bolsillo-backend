# Reporte Técnico — Stack, Versiones y Arquitectura

Monorepo con tres componentes: backend principal (`tdservice`), un servicio auxiliar de automatización (`orchestrator`), y el frontend móvil/web (`tienda_bolsillo`, Flutter).

---

## 1. Backend — `tdservice`

**Qué es:** API de negocio (FastAPI) que sirve a la app de cliente y proveedor: pedidos, ofertas, pagos, entregas, chat en tiempo real, llamadas 1 a 1, notificaciones, identidad/KYC, métricas.

### Stack y versiones
| Tecnología | Versión | Uso |
|---|---|---|
| Python | ≥3.12 | Runtime |
| FastAPI | 0.121.3 | Framework web / API REST |
| Uvicorn | 0.38.0 | Servidor ASGI |
| SQLAlchemy | 2.0.44 | ORM |
| psycopg (binary) | 3.3.1 | Driver PostgreSQL |
| Pydantic | 2.12.4 | Validación de schemas request/response |
| PostgreSQL | 17 | Base de datos (contenedor `postgres:17`) |
| pwdlib[argon2] | 0.3.0 | Hashing de contraseñas |
| passlib[bcrypt] | 1.7.4 | Hashing (legado/compatibilidad) |
| python-jose[cryptography] | 3.5.0 | JWT (access/refresh tokens) |
| firebase_admin | 7.1.0 | Push notifications (FCM) |
| agora-token-builder | 1.0.0 | Tokens para llamadas 1 a 1 (Agora RTC) |
| email-validator | 2.3.0 | Validación de emails |
| Hatchling | — | Build system del paquete Python |
| Ruff + basedpyright | — | Lint y type-checking estático |

### Arquitectura (por capas)
```
tdservice/
├── api.py                  # Entry point (FastAPI app, CORS, lifespan, jobs)
└── app/
    ├── api/v1/              # ~40 routers (uno por dominio: requests, offers,
    │                        #   pagos, entregas, chat, streaming, identity_updates,
    │                        #   providers, customers, admin_usuarios, etc.)
    ├── services/            # Lógica de negocio (1 servicio por dominio, ~50 archivos)
    │   └── interfaces/      # Contratos/abstracciones de servicios
    ├── repository/          # Acceso a datos (queries SQLAlchemy)
    ├── models/              # ~35 modelos SQLAlchemy (Usuario, Proveedor, Solicitud,
    │                        #   Oferta, Transaccion, Entrega, Chat, Llamada, etc.)
    ├── schemas/             # Pydantic (request/, response/, chat/)
    ├── jobs/                # 9 workers en background (asyncio, corren dentro del
    │                        #   mismo proceso uvicorn): limpieza de notificaciones,
    │                        #   expiración de solicitudes/reservas/chats, recordatorios
    │                        #   de entrega, escalamiento de traspasos, llamadas huérfanas
    ├── core/                # config, database (engine/session), security (JWT,
    │                        #   permisos CLAD), exception_handlers, email_config
    └── utils/
```

Patrón: **Router → Service → Repository → Model**, con inyección de dependencias vía `Depends()` de FastAPI (auth, sesión de DB, permisos por rol).

### Dominios cubiertos (routers)
Auth/signup, direcciones (cliente y proveedor), bancos/cuentas bancarias, banners, calificaciones (usuario y app), categorías, chat (WebSocket), documentos/identidad (KYC por niveles N0/N1), entregas, favoritos, FCM, geo (provincias/cantones/parroquias), imágenes, métricas de proveedor, notificaciones, pagos/transacciones, parámetros de sistema, perfiles, categorías de proveedor, solicitudes/pedidos, soporte, tiendas/locales, streaming (señalización de llamadas), traspasos entre locales.

### Tiempo real
- **Chat**: WebSocket propio (`realtime_service.py` + `chat_service.py`), mismo socket también transporta eventos de ciclo de vida del pedido.
- **Llamadas 1 a 1**: señalización propia por WebSocket (`call_ws_service.py`) + **Agora RTC** para audio/video.

### Base de datos
- PostgreSQL 17, sin ORM-migrations tipo Alembic — **migraciones SQL a mano**, versionadas y numeradas en `database/migrations/` (104 archivos al momento de este reporte, `097`–`101` son las más recientes: nivel 1 de proveedores, cuentas bancarias, fotos de establecimiento).
- Incluye vistas materializadas (`kpi_tiempo_ciclo_ciudad_categoria`, `kpi_tiempo_ciclo_semanal`) para métricas.

### Seguridad / negocio
- Auth por JWT (access + refresh token), passwords con Argon2 (pwdlib).
- Permisos por rol vía matriz CLAD (`core/permissions.py`, dependencia parametrizada `require_permission(...)`).
- Zona horaria fija a `America/Guayaquil` (Ecuador) a nivel de proceso — todas las fechas de negocio (vencimientos, expiraciones) se calculan en hora local, no UTC.
- CORS configurable por `CORS_ALLOWED_ORIGINS` (env var), con fallback a un set fijo de orígenes de desarrollo.

### Integraciones externas
- **SMTP2GO** (o SMTP genérico) — emails transaccionales (verificación, reset de password).
- **Firebase Cloud Messaging** — notificaciones push.
- **Agora** — señalización + medios de llamadas 1 a 1.
- **Google Maps API** — geocodificación/mapas.
- **DeUna** — pasarela de pago (integración presente, credenciales vacías en el entorno visto).

---

## 2. Backend auxiliar — `orchestrator`

**Qué es:** utilitario FastAPI separado, para automatización sobre GitLab (nombre del paquete: `orchestrator`, dependencia `python-gitlab`). No forma parte del flujo de negocio de la app; vive en `src/backend/orchestrator` con su propio `pyproject.toml` y Dockerfile (`docker/orchestrator/Dockerfile`).

| Tecnología | Versión |
|---|---|
| FastAPI | 0.121.3 |
| python-gitlab | 7.0.0 |
| httpx | 0.28.1 |
| Uvicorn | 0.38.0 |

---

## 3. Frontend — `tienda_bolsillo` (Flutter)

**Qué es:** app móvil/web única con dos roles (cliente y proveedor), Dart/Flutter.

### Stack y versiones clave
| Tecnología | Versión | Uso |
|---|---|---|
| Flutter/Dart SDK | ≥3.11.0 | Framework |
| provider | 6.1.2 | Manejo de estado |
| http | 1.6.0 | Cliente REST |
| web_socket_channel | 3.0.1 | Chat y señalización de llamadas en tiempo real |
| agora_rtc_engine | 6.5.3 | Llamadas de audio/video 1 a 1 |
| firebase_core / firebase_messaging | 4.3.0 / 16.1.0 | Push notifications |
| flutter_local_notifications | 19.5.0 | Notificaciones locales (banner de llamada entrante, chat) |
| flutter_ringtone_player | 4.0.0+4 | Tono de llamada entrante |
| wakelock_plus | 1.4.0 | Mantener pantalla activa durante llamadas |
| hive / hive_flutter | 2.2.3 / 1.1.0 | Caché local (NoSQL embebido) |
| flutter_secure_storage | 10.3.1 | Almacenamiento cifrado (selector multi-cuenta) |
| flutter_map + latlong2 | 7.0.2 / 0.9.1 | Mapas basados en OpenStreetMap (sin API key) |
| geolocator / geocoding | 10.0.0 / 3.0.0 | GPS + geocodificación nativa (fallback) |
| image_picker / flutter_image_compress | 1.0.4 / ^2.5.1 | Selección y compresión de fotos antes de subir |
| file_picker / flutter_pdfview | 8.3.7 / ^1.4.1+1 | Selección y visor de PDF (proformas) |
| fl_chart | ^1.2.0 | Gráficos de métricas del proveedor |
| google_fonts / flutter_svg | 6.3.3 / ^2.3.0 | Tipografía e íconos vectoriales |
| lucide_icons_flutter | ^3.1.15 | Set de íconos |
| app_links | ^6.4.1 | Deep links (verificación de email, esquema `tiendabolsillo://`) |
| permission_handler | 11.4.0 | Permisos de cámara/mic/ubicación |

### Arquitectura
```
lib/
├── app/           # Bootstrap, rutas, shell de navegación
├── config/        # ApiConfig (URL base), tema (AppTheme), API endpoints
├── core/          # Sesión (SessionService), HTTP autenticado, errores
├── controllers/   # Lógica de pantalla desacoplada de widgets (ChangeNotifier)
├── service/       # Clientes HTTP/WS por dominio (ChatService, CallService,
│                  #   SolicitudService, ProveedorService, NotificationService...)
├── models/        # DTOs / parsing de JSON del backend
├── screens/       # ~63 pantallas (cliente y proveedor)
├── widgets/       # ~76 componentes reutilizables
├── data/
└── utils/
```

- **Patrón**: separación Screen (UI) → Controller/Service (lógica + llamadas HTTP/WS) → Model, con `provider` como inyección/observación de estado.
- **Roles duales**: cliente y proveedor comparten la misma base de código y muchas pantallas (shells de navegación separados: `cliente_shell_screen.dart` / `provider_layout.dart`).
- **Multi-cuenta**: selector de cuentas guardadas con tokens cifrados vía `flutter_secure_storage`.
- **`API_BASE_URL`**: configurable vía `--dart-define`, con valor por defecto en `lib/config/api_config.dart` (ajustado en este reporte a `https://api.tiendabolsillo.com/api`).

---

## 4. Infraestructura y despliegue

### Estado actual (post-migración, en curso)
- **Cómputo (producción)**: VPS Hostinger (Debian 13, KVM 4 vCPU) — Docker (preinstalado) + Docker Compose.
- **Cómputo (desarrollo/pruebas)**: servidor personal (`dockersrv`, Ubuntu 22.04, LXC/VM sobre un host Proxmox `pve`), se conserva como entorno de testing.
- **Base de datos**: PostgreSQL 17 en contenedor Docker, red interna de Docker (sin exponer puerto al host ni a internet).
- **Reverse proxy / TLS**: Caddy (fuera de Docker, como servicio systemd), TLS automático (Let's Encrypt) para `api.tiendabolsillo.com`, reenviando a `tdservice` en `127.0.0.1:8083`.
- **Imagen del backend**: `registry.gitlab.com/leo1690/tiendabolsillo/tdservice`, tag por commit SHA corto.
- **Firewall**: `ufw`, solo 22 (SSH), 80 y 443 abiertos públicamente.

### CI/CD
- GitLab CI (`.gitlab-ci.yml` + `gitlab-ci/common.yml`), dos stages:
  1. **`docker`**: build + push de la imagen `tdservice` al Container Registry de GitLab (en cada push a `main`).
  2. **`deploy`**: SSH con `ProxyJump` (salto por el host público hacia el host interno) para actualizar `compose.yaml` con el tag nuevo y reiniciar el stack.
- **Nota**: el pipeline de `deploy` actual apunta al servidor personal (`dockersrv`), no al VPS nuevo — pendiente actualizar el pipeline si se quiere que los despliegues automáticos vayan a producción (VPS) en vez de al entorno de pruebas.

---

## 5. Pendientes de seguridad relacionados (fuera del alcance de este reporte, ver tareas activas)
- Rotación de credenciales que quedaron expuestas durante la migración (password de DB, JWT secret, API keys de SMTP2GO/Google Maps/Agora, passwords de usuario del servidor personal).
- Corte de DNS de `api.tiendabolsillo.com` hacia el VPS nuevo (en curso).
