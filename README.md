### `src/tienda_bolsillo/`
# Tienda Bolsillo 📱

Tienda Bolsillo es una plataforma móvil basada en un modelo de marketplace inverso, donde la necesidad del cliente es el punto de partida.
En lugar de navegar por catálogos fijos, el usuario publica qué necesita (texto y/o fotos) y los comercios cercanos compiten enviando propuestas personalizadas.

## 🚀 Propuesta de valor

**Necesidad → Oferta:** el flujo comienza con la publicación del requerimiento del cliente.

**Cotizaciones manuales y detalladas:** cada proveedor arma su propia lista de ítems y precios para esa necesidad concreta.

**Interacción humana:** la negociación no depende de inventarios estáticos sino de la conversación directa entre cliente y comercio.

## ✨ Características principales

- **Modelo Necesidad-Oferta:** publicación de requerimientos por parte del cliente.
- **Cotizaciones en "tiempo real":** los proveedores responden con propuestas personalizadas.
- **Comunicación directa:** chat integrado y soporte de videollamadas vía Agora.io para revisar productos en vivo.
- **Geolocalización avanzada:** conectar clientes con comercios relevantes en su zona.
- **Modelo de suscripción:** prueba de 45 días por matriz/sucursal y suscripción independiente por local. Primera compra Premium durante la prueba: bono adicional de 45 días una sola vez (migraciones 114 y 115).

---

## Documentación técnica

- [`documentacion/`: guías e informes por módulo](documentacion/README.md).
- [`docs/`: evidencias de base de datos, QA, pagos y correos](docs/README.md).

El arranque no crea un administrador por defecto. Para una base descartable, el seed requiere un entorno local explícito, `SEED_ADMIN_ENABLED=true` y credenciales propias de prueba mediante `SEED_ADMIN_EMAIL` y `SEED_ADMIN_PASSWORD`. No se permite activarlo en staging o producción.

Tarjeta es un simulador, sin adquirente ni cobros. Su disponibilidad (`GET /api/pagos/tarjeta/disponible`) solo es verdadera en `dev`, `development`, `local` y `test`. En otros entornos no permite crear, procesar ni actualizar pagos simulados; la verificación de un intento histórico autorizado sigue siendo de solo lectura.

## 🛠️ Desarrollo

### Requisitos

- Python 3.12
- [uv](https://docs.astral.sh/uv/getting-started/installation/) - Gestor de paquetes y entornos

### Instalación

```bash
# Instalar dependencias
uv sync

# Activar entorno virtual
source .venv/bin/activate
```

### Arranque reproducible en 1 comando (desarrolladores web)

Ver [guía completa de backend local](docs/Desarrollo/backend-local-web.md) (`docker-compose.local.yml`, `Levantar-Backend-Local.ps1` o `sh scripts/local-backend.sh`). Expone PostgreSQL 17 migrado y `tdservice` en `http://127.0.0.1:8082` sin requerir `firebase.json` ni VPN.

### Ejecución manual con uv

```bash
uv run uvicorn tdservice:app --host 127.0.0.1 --port 8082 --workers 1
```

### Docker

El `Dockerfile` usa `uv` como gestor de paquetes dentro de la imagen, tomando las dependencias desde `pyproject.toml` y `uv.lock`.

```bash
# Construir la imagen
docker build -t tdservice .

# Ejecutar el contenedor
docker run --rm -p 8082:8083 tdservice
```

También puedes ajustar la cantidad de workers con la variable `WORKERS`:

```bash
docker run --rm -p 8083:8083 -e WORKERS=2 tdservice
```

```
tienda_bolsillo (Flutter)
├── analysis_options.yaml   # Reglas de lint para Dart/Flutter
├── pubspec.yaml            # Dependencias, assets y configuración general
├── pubspec.lock            # Versiones resueltas (no editar manualmente)
├── lib/                    # Código fuente Dart
│   ├── main.dart           # Punto de entrada
│   ├── app/                # Inicialización de la app (theme, routes)
│   ├── controllers/        # Controladores/logic (ChangeNotifiers, BLoC, etc.)
│   ├── models/             # Entidades y DTOs
│   ├── screens/            # Widgets de página y navegación
│   ├── services/           # Integraciones con APIs, storage u orígenes externos
│   ├── utils/              # Helpers, constantes y extensiones
│   └── widgets/            # Componentes UI reutilizables
├── test/                   # Pruebas unitarias/widget (`widget_test.dart`)
├── build/                  # Artefactos generados (se puede limpiar)
├── android/, ios/, macos/, linux/, windows/  # Proyectos nativos para cada plataforma
│   └── ...                 # Configuración específica (Gradle, Xcode, CMake)
├── web/                    # Entrypoint HTML, manifest y assets PWA
└── README.md               # Notas específicas de la app Flutter
```

# tienda-bolsillo-backend

