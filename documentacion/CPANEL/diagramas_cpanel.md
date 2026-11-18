# Diagramas técnicos y funcionales — cPanel Tienda Bolsillo

## 1. Alcance y estado actual

Estos diagramas describen el panel administrativo interno (cPanel) de Tienda
Bolsillo a partir del backend existente. El repositorio contiene las APIs,
reglas de autorización y datos administrativos, pero no contiene todavía un
frontend web exclusivo para el cPanel. Por ello:

- Los diagramas de datos e integración representan la implementación actual.
- El diagrama funcional combina las capacidades actuales de la API con la
  matriz de permisos CLAD.
- El diagrama de navegación es la propuesta de interfaz para construir el
  frontend del cPanel.

Leyenda de estado:

- **Actual**: existe endpoint y lógica en el backend.
- **Parcial**: existe permiso o parte del dominio, pero falta completar la API
  administrativa o su pantalla.
- **Propuesto**: navegación recomendada para el frontend del cPanel.

---

## 2. Diagrama técnico de datos

El modelo se divide en seguridad administrativa, revisión de identidad,
configuración/contenido y operación/soporte. No se muestran todos los campos
del modelo transaccional; solamente los que intervienen en el cPanel.

```mermaid
erDiagram
    USUARIO {
        int id PK
        string email UK
        string password_hash
        string estado
        int max_dispositivos_concurrentes
        datetime ultimo_acceso
    }

    USUARIO_ROL {
        int id PK
        int usuario_id FK
        string rol
        boolean activo
    }

    CLIENTE {
        int id PK
        int usuario_id FK
        string estado
        string numero_identificacion
    }

    PROVEEDOR {
        int id PK
        int usuario_id FK
        string estado
        string ruc
        string razon_social
    }

    SOLICITUD_ACTUALIZACION_IDENTIDAD {
        int id PK
        int cliente_id FK
        int proveedor_id FK
        int cuenta_id FK
        string estado
        boolean auto_aprobado
        int revisado_por FK
        string motivo_rechazo
        datetime fecha_revision
    }

    DOCUMENTO {
        int id PK
        int solicitud_actualizacion_id FK
        string tipo
        string estado
        binary contenido
        string mime_type
    }

    CUENTA_BANCARIA {
        int id PK
        int usuario_id FK
        string estado
        string numero_cuenta_cifrado
    }

    PARAMETRO_SISTEMA {
        int id PK
        string clave UK
        jsonb valor
        int actualizado_por_usuario_id FK
        datetime updated_at
    }

    BANNER_PUBLICIDAD {
        uuid id PK
        binary contenido
        string mime_type
        string titulo
        boolean activo
        int orden
        datetime fecha_inicio
        datetime fecha_fin
    }

    SOLICITUD {
        int id PK
        int cliente_id FK
        string estado
    }

    OFERTA {
        int id PK
        int solicitud_id FK
        int proveedor_id FK
        string estado
    }

    TRANSACCION {
        int id PK
        int oferta_id FK
        string estado
        boolean requiere_soporte
    }

    ENTREGA {
        int id PK
        int transaccion_id FK
        string estado
        boolean requiere_reembolso
    }

    REPORTE_USUARIO {
        bigint id PK
        int reportante_usuario_id FK
        int reportado_usuario_id FK
        int transaccion_id FK
        string motivo
        string origen
    }

    USUARIO ||--o{ USUARIO_ROL : posee
    USUARIO ||--o| CLIENTE : identifica
    USUARIO ||--o| PROVEEDOR : identifica
    USUARIO ||--o{ CUENTA_BANCARIA : registra
    CLIENTE ||--o{ SOLICITUD_ACTUALIZACION_IDENTIDAD : solicita
    PROVEEDOR ||--o{ SOLICITUD_ACTUALIZACION_IDENTIDAD : solicita
    CUENTA_BANCARIA o|--o{ SOLICITUD_ACTUALIZACION_IDENTIDAD : se_verifica_en
    SOLICITUD_ACTUALIZACION_IDENTIDAD ||--o{ DOCUMENTO : adjunta
    USUARIO o|--o{ SOLICITUD_ACTUALIZACION_IDENTIDAD : revisa
    USUARIO o|--o{ PARAMETRO_SISTEMA : actualiza
    CLIENTE ||--o{ SOLICITUD : crea
    SOLICITUD ||--o{ OFERTA : recibe
    PROVEEDOR ||--o{ OFERTA : presenta
    OFERTA ||--o| TRANSACCION : genera
    TRANSACCION ||--o| ENTREGA : controla
    TRANSACCION o|--o{ REPORTE_USUARIO : contextualiza
    USUARIO ||--o{ REPORTE_USUARIO : reporta
    USUARIO ||--o{ REPORTE_USUARIO : es_reportado
```

### Reglas de datos relevantes

1. Un usuario puede tener varios roles y solamente cuentan los roles activos.
2. Una solicitud de identidad pertenece a cliente o proveedor, no a ambos.
3. La aprobación mueve los campos temporales `pre_*` al perfil oficial y
   registra al usuario revisor; el rechazo exige un motivo.
4. La imagen de un banner se almacena como binario y se consulta separada de
   sus metadatos.
5. Los parámetros guardan valores JSONB y trazan al administrador que realizó
   la última actualización.
6. Los casos de soporte se construyen a partir de transacciones y entregas; no
   existe una tabla genérica única llamada `casos_soporte`.

---

## 3. Diagrama técnico de integración

```mermaid
flowchart LR
    subgraph Usuarios[Usuarios del sistema]
        ADMIN[Personal administrativo]
        APP[App Flutter\ncliente y proveedor]
    end

    subgraph Presentacion[Capa de presentación]
        CPANEL[cPanel web\nPropuesto / no incluido aún]
        MOBILE[Flutter móvil/web\nActual]
    end

    subgraph Infraestructura[Infraestructura]
        CADDY[Caddy\nHTTPS + TLS]
        API[FastAPI tdservice\n/api/v1]
    end

    subgraph Seguridad[Seguridad y autorización]
        AUTH[JWT access + refresh]
        CLAD[Matriz CLAD\nrol + recurso + acción]
    end

    subgraph Servicios[Servicios de cPanel]
        IDENTIDAD[Identidad y documentos]
        SOPORTE[Mesa de ayuda y moderación]
        CONFIG[Parámetros y banners]
        STAFF[Usuarios internos y roles]
        METRICAS[Métricas de negocio]
    end

    subgraph Persistencia[Persistencia]
        PG[(PostgreSQL 17)]
        VISTAS[(Vistas KPI / agregaciones)]
    end

    subgraph Externos[Servicios externos relacionados]
        SMTP[SMTP2GO / SMTP\ncorreo transaccional]
        FCM[Firebase Cloud Messaging\nnotificaciones push]
    end

    ADMIN --> CPANEL
    APP --> MOBILE
    CPANEL -->|REST JSON + multipart| CADDY
    MOBILE -->|REST / WebSocket| CADDY
    CADDY --> API
    API --> AUTH
    AUTH --> CLAD
    CLAD --> IDENTIDAD
    CLAD --> SOPORTE
    CLAD --> CONFIG
    CLAD --> STAFF
    CLAD --> METRICAS
    IDENTIDAD --> PG
    SOPORTE --> PG
    CONFIG --> PG
    STAFF --> PG
    METRICAS --> VISTAS
    VISTAS --> PG
    IDENTIDAD -. aviso de aprobación o rechazo .-> SMTP
    IDENTIDAD -. notificación al usuario .-> FCM
    CONFIG -. banners y configuración pública .-> MOBILE
```

### Secuencia de una operación administrativa

```mermaid
sequenceDiagram
    autonumber
    actor Admin as Personal administrativo
    participant UI as cPanel web
    participant API as FastAPI
    participant JWT as Autenticación + CLAD
    participant Service as Servicio de dominio
    participant DB as PostgreSQL
    participant Notify as Email / FCM

    Admin->>UI: Selecciona una acción
    UI->>API: Request HTTPS + Bearer token
    API->>JWT: Validar token, estado y roles activos
    JWT->>JWT: Validar recurso + acción CLAD
    alt Sin permiso
        JWT-->>UI: 401 o 403
        UI-->>Admin: Mostrar acceso denegado
    else Con permiso
        API->>Service: Ejecutar caso de uso
        Service->>DB: Consultar o modificar datos
        DB-->>Service: Resultado
        opt Acción que informa al usuario
            Service-->>Notify: Enviar aviso asíncrono
        end
        Service-->>UI: Respuesta JSON / archivo
        UI-->>Admin: Actualizar pantalla y estado
    end
```

---

## 4. Diagrama funcional del cPanel

```mermaid
flowchart TB
    subgraph Actores[Roles internos]
        AP[Admin de plataforma]
        AS[Admin de seguridad]
        SV[Soporte y ventas]
        AU[Auditor de seguridad]
        AN[Analista de negocio]
        AG[Administrador genérico]
    end

    subgraph Funciones[Funciones del cPanel]
        F1[Gestionar banners\nActual]
        F2[Gestionar parámetros\nActual]
        F3[Gestionar usuarios internos y roles\nActual]
        F4[Revisar identidad y cuentas\nActual]
        F5[Resolver casos de pago y reembolso\nActual]
        F6[Consultar reportes de moderación\nActual]
        F7[Ajustar tope de dispositivos\nActual]
        F8[Consultar métricas y ranking\nActual]
        F9[Consultar bitácoras y reportes\nParcial]
        F10[Gestionar catálogos y monitoreo\nParcial]
        F11[CRM, campañas, convenios y suscripciones\nParcial]
    end

    AP --> F1
    AP --> F2
    AP --> F10
    AS --> F3
    SV --> F4
    SV --> F5
    SV --> F6
    SV --> F7
    SV --> F11
    AU --> F3
    AU --> F8
    AU --> F9
    AN --> F8
    AN --> F9
    AG --> F1
    AG --> F2
    AG --> F4
    AG --> F5
    AG --> F6
```

### Funciones actuales y endpoints principales

| Módulo | Funciones | API principal | Permiso CLAD |
|---|---|---|---|
| Acceso | Iniciar y cerrar sesión, renovar token | `/auth/login`, `/auth/refresh`, `/auth/logout` | Usuario autenticado |
| Identidad | Listar, ver documentos, aprobar y rechazar | `/identity-updates/admin/*` | `mesa_ayuda` |
| Soporte | Casos, reembolso, intento extra, cierre y liberación | `/soporte/casos/*` | `mesa_ayuda` |
| Moderación | Consultar reportes pendientes | `/moderacion/reportes` | `mesa_ayuda:LISTAR` |
| Cuentas | Cambiar máximo de dispositivos | `/soporte/cuentas/*` | `cliente_final` / `mi_negocio` |
| Banners | Crear, listar, editar, habilitar y deshabilitar | `/banners/*` | `banners_publicidad` |
| Configuración | Listar, crear y actualizar parámetros | `/admin/parametros/*` | `configuracion_sistema` |
| Personal | Crear, listar, asignar roles y cambiar estado | `/admin/usuarios-internos/*` | `usuarios_internos` |
| Métricas | Ranking y detalle por negocio | `/metrics/negocios/*` | `metricas:LISTAR` |

---

## 5. Diagrama de navegación propuesto

El menú debe construirse con los permisos recibidos para el usuario. Ocultar
una opción mejora la experiencia, pero el backend siempre debe volver a
validar el permiso en cada operación.

```mermaid
flowchart TD
    START([Inicio]) --> LOGIN[Iniciar sesión]
    LOGIN -->|Credenciales inválidas| ERROR[Mostrar error]
    ERROR --> LOGIN
    LOGIN -->|JWT válido| LOAD[Cargar usuario, roles y permisos]
    LOAD --> DASH[Dashboard]

    DASH --> ID[Revisión de identidad]
    ID --> IDLIST[Pendientes / historial]
    IDLIST --> IDDETAIL[Detalle y documentos]
    IDDETAIL --> IDAPPROVE[Aprobar]
    IDDETAIL --> IDREJECT[Rechazar con motivo]

    DASH --> HELP[Mesa de ayuda]
    HELP --> CASES[Casos de pago y entrega]
    CASES --> CASEDETAIL[Detalle del caso]
    CASEDETAIL --> REFUND[Confirmar reembolso]
    CASEDETAIL --> RETRY[Conceder intento extra]
    CASEDETAIL --> RELEASE[Liberar pedido]
    CASEDETAIL --> CLOSE[Cerrar caso]
    HELP --> REPORTS[Reportes de usuarios]
    HELP --> ACCOUNTS[Configuración de cuentas]

    DASH --> CONTENT[Contenido]
    CONTENT --> BANNERS[Banners]
    BANNERS --> BANNERFORM[Crear / editar]
    BANNERS --> BANNERSTATE[Habilitar / deshabilitar]

    DASH --> SETTINGS[Configuración]
    SETTINGS --> PARAMS[Parámetros del sistema]
    PARAMS --> PARAMEDIT[Editar valor]

    DASH --> SECURITY[Seguridad]
    SECURITY --> STAFF[Usuarios internos]
    STAFF --> STAFFCREATE[Crear usuario]
    STAFF --> STAFFROLES[Asignar roles]
    STAFF --> STAFFSTATE[Habilitar / deshabilitar]

    DASH --> BI[Analítica]
    BI --> RANKING[Ranking de negocios]
    RANKING --> BUSINESS[Detalle y rango de fechas]

    DASH --> PROFILE[Mi cuenta]
    PROFILE --> LOGOUT[Cerrar sesión]
    LOGOUT --> LOGIN
```

### Menú visible por rol

| Rol | Entradas principales recomendadas |
|---|---|
| `ADMIN_PLATAFORMA` | Dashboard, contenido, configuración, catálogos/monitoreo cuando se completen |
| `ADMIN_SEGURIDAD` | Dashboard, seguridad, usuarios internos y roles |
| `SOPORTE_VENTAS` | Dashboard, revisión de identidad, mesa de ayuda y cuentas |
| `AUDITOR_SEGURIDAD` | Dashboard, seguridad en modo lectura, analítica, bitácoras/reportes cuando se completen |
| `ANALISTA_NEGOCIO` | Dashboard, analítica y reportes |
| `ADMINISTRADOR` | Dashboard, banners, parámetros, identidad y mesa de ayuda |

---

## 6. Observaciones para la implementación del frontend

1. Crear un frontend administrativo independiente o un módulo web claramente
   separado de la aplicación de cliente/proveedor.
2. Mantener el JWT en almacenamiento seguro y aplicar rotación mediante el
   refresh token existente.
3. Resolver el menú por permisos efectivos, no únicamente por el nombre del
   rol, porque un usuario puede tener varios roles activos.
4. Añadir confirmación para acciones sensibles: aprobación/rechazo, cierre de
   casos, reembolsos, cambios de roles y deshabilitación.
5. Incorporar una bitácora administrativa antes de producción. El modelo
   actual registra algunos responsables (`revisado_por`,
   `actualizado_por_usuario_id`), pero no existe una auditoría transversal de
   todas las acciones del cPanel.
6. Los módulos CRM, campañas, convenios, suscripciones, catálogos, monitoreo y
   reportes aparecen en la matriz CLAD, pero no todos cuentan aún con APIs
   administrativas equivalentes; deben mostrarse solamente al implementarse.

