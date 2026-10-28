# Flujo de Validación de Identidad

> Regla de negocio central: **ningún documento de identidad se aplica de forma directa sin revisión humana.** Al registrarse, el usuario sube su cédula/RUC y queda en estado `PENDIENTE` hasta que el administrador apruebe la solicitud. Lo mismo aplica si el usuario desea cambiar su documento después del registro.

---

## Componentes involucrados

| Componente                                 | Rol                                                                                                                                                            |
| ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SignupService` (backend)                  | Al registrar un cliente/proveedor, crea automáticamente una `SolicitudActualizacionIdentidad` con `es_registro_inicial=true` y vincula los documentos subidos. |
| `IdentityUpdateService` (backend)          | Gestiona creación, aprobación y rechazo de solicitudes.                                                                                                        |
| `identity_updates.py` (API)                | 10 endpoints REST bajo el prefijo `/api/identity-updates/`.                                                                                                    |
| `IdentityUpdateWidget` (Flutter)           | Widget reutilizable en las pantallas de editar perfil de cliente y proveedor.                                                                                  |
| `solicitudes_actualizacion_identidad` (BD) | Tabla de staging con shadow fields (`pre_tipo_identificacion`, `pre_numero_identificacion`, `pre_ruc`) y flag `es_registro_inicial`.                           |
| `documentos` (BD)                          | FK `solicitud_actualizacion_id` vincula los documentos al staging mientras están pendientes.                                                                   |

---

## Diagrama general del sistema

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
flowchart TD
    A([Registro nuevo / Actualización de perfil]) --> B{¿Es registro inicial?}

    B -- Sí --> C[SignupService guarda perfil en campos oficiales\ny crea solicitud con es_registro_inicial=true]
    B -- No --> D[IdentityUpdateService crea solicitud\ncon PRE_ shadow fields]

    C --> E[Documentos vinculados a solicitud\nestado: PENDIENTE]
    D --> E

    E --> F([Admin revisa en panel])

    F --> G{Decisión}

    G -- Aprobar --> H{¿Es registro inicial?}
    G -- Rechazar --> I{¿Es registro inicial?}

    H -- Sí --> J[Marca docs como VERIFICADO\nActiva proveedor si estaba PENDIENTE\nSolicitud → APROBADO]
    H -- No --> K[Mueve PRE_ → campos oficiales\nMarca docs como VERIFICADO\nSolicitud → APROBADO]

    I -- Sí --> L[Desvincula docs del staging\nSolicitud → RECHAZADO con motivo]
    I -- No --> M[Elimina docs de staging\nSolicitud → RECHAZADO con motivo]
```

---

## Flujo 1 — Registro con validación inicial

Al crear una cuenta, los datos van directo a los campos oficiales pero además se genera una solicitud de validación para que el admin verifique los documentos.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant App as App (Flutter)
    participant BE as Backend /auth/verify-and-register
    participant BD as PostgreSQL
    participant Admin as Administrador

    App->>BE: POST /api/auth/verify-and-register (multipart)
    BE->>BD: INSERT Usuario + Cliente/Proveedor (campos oficiales)
    BD-->>BE: cliente.id / proveedor.id
    BE->>BD: INSERT solicitudes_actualizacion_identidad (es_registro_inicial=true, PENDIENTE)
    BD-->>BE: solicitud.id
    BE->>BD: INSERT documentos (solicitud_actualizacion_id=solicitud.id, PENDIENTE)
    BE-->>App: 201 Created + JWT

    Note over Admin: Admin ve solicitud en panel
    Admin->>BE: POST /api/identity-updates/admin/{id}/approve
    BE->>BD: docs.estado = VERIFICADO, solicitud_actualizacion_id = NULL
    BE->>BD: proveedor.estado = ACTIVO (si aplicable)
    BE->>BD: solicitud.estado = APROBADO
    BE-->>Admin: 200 OK
```

---

## Flujo 2 — Actualización de documento (usuario ya registrado)

Cuando un usuario con cuenta activa desea cambiar su cédula, RUC o documentos de identidad, los nuevos datos van a campos shadow (`PRE_`) y no se aplican hasta aprobación.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant App as App (Flutter)
    participant BE as Backend /identity-updates
    participant BD as PostgreSQL
    participant Admin as Administrador

    App->>BE: POST /api/identity-updates/customer/{id} (multipart)
    Note over BE: Valida unicidad del nuevo número\ndentro de la tabla clientes
    BE->>BD: INSERT solicitud (PRE_ shadow fields, PENDIENTE)
    BE->>BD: INSERT documentos staging (solicitud_actualizacion_id=solicitud.id)
    BE-->>App: 200 SolicitudActualizacionDetailSchema

    App->>App: IdentityUpdateWidget muestra banner "En revisión"

    alt Admin aprueba
        Admin->>BE: POST /api/identity-updates/admin/{id}/approve
        BE->>BD: cliente.numero_identificacion = pre_numero_identificacion
        BE->>BD: docs.estado = VERIFICADO, solicitud_actualizacion_id = NULL
        BE->>BD: solicitud.estado = APROBADO
        BE-->>Admin: 200 OK
    else Admin rechaza
        Admin->>BE: POST /api/identity-updates/admin/{id}/reject (motivo)
        BE->>BD: DELETE documentos staging
        BE->>BD: solicitud.estado = RECHAZADO + motivo_rechazo
        BE-->>Admin: 200 OK
        App->>App: Usuario puede enviar nueva solicitud
    end
```

---

## Regla de multi-perfil

La misma cédula puede existir **una vez como cliente** y **una vez como proveedor**. No puede existir dos veces dentro del mismo tipo de perfil. Esta regla se aplica en la capa de servicio, no con UNIQUE constraints globales en la BD.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
flowchart LR
    C1["clientes\n0303149603 CORRECTO"]
    P1["proveedores\n0303149603 CORRECTO"]
    C2["clientes\n0303149603 INCORRECTO
    (duplicado dentro del mismo perfil)"]

    ID([Cédula 0303149603]) --> C1
    ID --> P1
    ID -. bloqueado .-> C2
```

---

## Endpoints de referencia

### Endpoints de usuario

| Método | Ruta                                            | Descripción                                   |
| ------ | ----------------------------------------------- | --------------------------------------------- |
| `POST` | `/api/identity-updates/customer/{cliente_id}`   | Enviar solicitud de actualización (cliente)   |
| `POST` | `/api/identity-updates/provider/{proveedor_id}` | Enviar solicitud de actualización (proveedor) |
| `GET`  | `/api/identity-updates/my/customer`             | Ver mis solicitudes (cliente autenticado)     |
| `GET`  | `/api/identity-updates/my/provider`             | Ver mis solicitudes (proveedor autenticado)   |

### Endpoints de administrador

| Método | Ruta                                                 | Descripción                                          |
| ------ | ---------------------------------------------------- | ---------------------------------------------------- |
| `GET`  | `/api/identity-updates/admin/pending`                | Listar solicitudes PENDIENTES                        |
| `GET`  | `/api/identity-updates/admin/all`                    | Listar todas las solicitudes (con filtro por estado) |
| `GET`  | `/api/identity-updates/admin/{id}`                   | Detalle de una solicitud                             |
| `GET`  | `/api/identity-updates/admin/{id}/document/{doc_id}` | Descargar documento de la solicitud                  |
| `POST` | `/api/identity-updates/admin/{id}/approve`           | Aprobar solicitud                                    |
| `POST` | `/api/identity-updates/admin/{id}/reject`            | Rechazar solicitud con motivo                        |

---

## Ejemplos cURL

### 1. Login como administrador

```bash
curl -X POST "http://localhost:8082/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{
    "email": "adigitalkiosko@gmail.com",
    "password": "DigitalKiosko123#"
  }'
```

**Response:**

```json
{
  "access_token": "<JWT>",
  "refresh_token": "<JWT>",
  "token_type": "bearer",
  "user_id": 11,
  "access_token_expires_in": 86400
}
```

---

### 2. Ver solicitudes pendientes

```bash
curl -X GET "http://localhost:8082/api/identity-updates/admin/pending" \
  -H "Authorization: Bearer <TOKEN>"
```

**Response:**

```json
[
  {
    "id": 1,
    "cliente_id": 7,
    "proveedor_id": null,
    "pre_tipo_identificacion": "CEDULA",
    "pre_numero_identificacion": "0303149603",
    "pre_ruc": null,
    "estado": "PENDIENTE",
    "es_registro_inicial": true,
    "motivo_rechazo": null,
    "revisado_por": null,
    "fecha_revision": null,
    "created_at": "2026-05-06T22:18:18.810518",
    "updated_at": "2026-05-06T22:18:18.810532",
    "documentos": [
      {
        "id": 20,
        "tipo_documento": "COPIA_CEDULA",
        "nombre_archivo": "cedula.pdf",
        "mime_type": "application/pdf",
        "orden": 1,
        "estado": "PENDIENTE",
        "created_at": "2026-05-06T22:18:18.940291"
      }
    ]
  }
]
```

---

### 3. Descargar documento para revisión

```bash
curl -X GET "http://localhost:8082/api/identity-updates/admin/1/document/20" \
  -H "Authorization: Bearer <TOKEN>" \
  --output cedula_revision.pdf
```

---

### 4. Aprobar solicitud

```bash
curl -X POST "http://localhost:8082/api/identity-updates/admin/1/approve" \
  -H "Authorization: Bearer <TOKEN>"
```

**Response:**

```json
{
  "id": 1,
  "estado": "APROBADO",
  "es_registro_inicial": true,
  "revisado_por": 11,
  "fecha_revision": "2026-05-06T22:30:00.000000",
  ...
}
```

---

### 5. Rechazar solicitud con motivo

```bash
curl -X POST "http://localhost:8082/api/identity-updates/admin/1/reject" \
  -H "Authorization: Bearer <TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{
    "motivo_rechazo": "El documento adjunto está borroso y no es legible. Por favor suba una foto más clara."
  }'
```

---

### 6. Enviar solicitud de actualización (usuario cliente)

```bash
curl -X POST "http://localhost:8082/api/identity-updates/customer/7" \
  -H "Authorization: Bearer <TOKEN_CLIENTE>" \
  -F "tipo_identificacion=CEDULA" \
  -F "numero_identificacion=0303149603" \
  -F "documentos_identificacion=@/ruta/cedula_frente.jpg;type=image/jpeg" \
  -F "documentos_identificacion=@/ruta/cedula_reverso.jpg;type=image/jpeg"
```

---

## Modelo de datos

### Tabla `solicitudes_actualizacion_identidad`

| Columna                     | Tipo                    | Descripción                                         |
| --------------------------- | ----------------------- | --------------------------------------------------- |
| `id`                        | `SERIAL`                | PK                                                  |
| `cliente_id`                | `INTEGER`               | FK a `clientes.id` (null si es proveedor)           |
| `proveedor_id`              | `INTEGER`               | FK a `proveedores.id` (null si es cliente)          |
| `pre_tipo_identificacion`   | `VARCHAR(20)`           | Shadow field: nuevo tipo propuesto                  |
| `pre_numero_identificacion` | `VARCHAR(20)`           | Shadow field: nuevo número propuesto                |
| `pre_ruc`                   | `VARCHAR(13)`           | Shadow field: nuevo RUC propuesto (proveedor)       |
| `estado`                    | `estado_solicitud_enum` | `PENDIENTE` / `APROBADO` / `RECHAZADO`              |
| `es_registro_inicial`       | `BOOLEAN`               | `true` si fue creada automáticamente al registrarse |
| `motivo_rechazo`            | `TEXT`                  | Razón del rechazo (solo cuando `estado=RECHAZADO`)  |
| `revisado_por`              | `INTEGER`               | FK a `usuarios.id` del admin que revisó             |
| `fecha_revision`            | `TIMESTAMP`             | Fecha y hora de la revisión                         |
| `created_at` / `updated_at` | `TIMESTAMP`             | Auditoría                                           |

### Relación con `documentos`

```
documentos.solicitud_actualizacion_id → solicitudes_actualizacion_identidad.id
```

Mientras la solicitud está `PENDIENTE`, los documentos permanecen vinculados.
Al **aprobar**: `solicitud_actualizacion_id = NULL` + `estado = VERIFICADO`.
Al **rechazar** (no inicial): documentos se eliminan.
Al **rechazar** (registro inicial): documentos se desvinculan pero no se borran.

---

## Estados posibles de una solicitud

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
stateDiagram-v2
    [*] --> PENDIENTE : Registro o solicitud de actualización
    PENDIENTE --> APROBADO : Admin aprueba
    PENDIENTE --> RECHAZADO : Admin rechaza con motivo
    APROBADO --> [*]
    RECHAZADO --> [*] : Usuario puede enviar nueva solicitud
```
