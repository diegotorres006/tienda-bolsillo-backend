# Diagnóstico: baja de cuenta (eliminar + anonimizar) y HU de suspender cuenta

> Estado: **anonimización completada (Opción A, 2026-08-13); HU de suspender cuenta
> todavía sin implementar** — su decisión de reactivación sigue pendiente (sección 4).
> Verificado contra el código en la rama `feat/suspender-cuenta`.
> Lo implementado se detalla en la sección 5.

## 1. Cómo está implementado hoy "eliminar cuenta"

Flujo completo: `DeleteAccountScreen` (Flutter) → `DELETE /profile/account` → `AccountDeletionService`.

| Pieza | Ubicación |
|---|---|
| Endpoint | `app/api/v1/profile.py:116-144` — sin body, sin response model, 204 |
| Servicio | `app/services/account_deletion_service.py:46-58` |
| Interfaz | `app/services/interfaces/account_deletion_service.py` |
| Excepción | `AccountDeletionBlockedError` → 409 en `app/core/exception_handlers.py:47` |
| Pantalla | `src/tienda_bolsillo/lib/screens/delete_account_screen.dart` |
| Ruta Flutter | `lib/app/routes.dart` → `/account/delete` |

### Condiciones de bloqueo (409)

`check_blocking_conditions` (`account_deletion_service.py:60-108`):

- **Cliente**: transacción `PENDIENTE`; entrega en curso (tx `VERIFICADO` + `Entrega` no terminal); `Solicitud` en `ACTIVO`.
- **Proveedor**: transacción `PENDIENTE`; entrega en curso; `Oferta` en `ESTADOS_OFERTA_VIVOS`.

El bloqueo por entrega en curso existe para que no se anonimice a una de las partes a mitad
de una entrega, dejando a la otra sin poder completarla (comentario en las líneas 35-41).

### Qué ejecuta realmente (una sola transacción)

1. `_revoke_sessions`: revoca todos los refresh tokens + invalida tokens de reset de password.
2. `_clear_devices`: **hard delete** de `DispositivoUsuario` (dispositivos FCM).
3. `_anonymize_profiles`: `Cliente` → los 4 campos de nombre a `NULL`; `Proveedor` → los 4 nombres del representante a `NULL`.
4. `_anonymize_user`: `estado=INACTIVO`, `email=eliminado_{id}@deleted.com`, `numero_dactilar=NULL`, `fcm_token=NULL`, código de verificación y expiración a `NULL`, `password_hash=hash(secrets.token_hex(32))`, `updated_at=now`.

Es **soft delete + anonimización parcial**: la fila `usuarios` sobrevive, y por eso el historial
de transacciones, ofertas y calificaciones no pierde integridad referencial.

## 2. Hallazgos

### H1 — La anonimización es incompleta y la UI promete de más

`delete_account_screen.dart` dice *"Todos tus datos personales serán anonimizados"*, pero
sobreviven intactos en `Cliente`:

- `numero_identificacion` (cédula / pasaporte) y `tipo_identificacion`
- `fecha_nacimiento`, `sexo`, `edad`
- **todos los campos `*_representante` del Cliente** (persona jurídica) — el servicio solo limpia los del `Proveedor`
- `foto_perfil_id` (la imagen sigue en storage)
- las relaciones `Telefono`, `Direccion`, `Documento`
- `Cliente.estado` y `Proveedor.estado` siguen en `ACTIVO`

Riesgo legal/reputacional, no solo técnico. **Pertenece a la HU de eliminar, no a la de suspender.**

### H2 — `INACTIVO` está sobrecargado

`EstadoUsuarioEnum` = `{ACTIVO, INACTIVO, PENDIENTE}`. Hoy `INACTIVO` ya significa dos cosas
incompatibles y no distinguibles en BD:

- cuenta eliminada + anonimizada (`account_deletion_service.py:163`)
- staff interno deshabilitado por admin (`admin_usuario_service.py:68`)

Añadir "suspendida" como tercer significado del mismo valor haría imposible saber si una
cuenta se puede retomar. La suspensión necesita **su propio valor de enum**.

### H3 — Eliminar destruye las credenciales por diseño

Email reescrito + password aleatorio ⇒ genuinamente irreversible. "Retomar" no puede ser un
undo de este flujo: tiene que ser un camino distinto que nunca toque email ni password.

### H4 — El huevo y la gallina de la reactivación

`login_service.py:43` y `core/security.py:338` rechazan `INACTIVO` con "Cuenta deshabilitada".
Un usuario suspendido no podría autenticarse y por tanto no podría pedir su reactivación desde
dentro de la app. **Es el problema de diseño central de la HU de suspender.**

### H5 (menor) — Puerta lateral en proveedores

`DELETE /providers/{proveedor_id}` hace hard delete real de la fila `Proveedor`
(`repository/proveedor_repository.py`). Reusa las condiciones de bloqueo
(`proveedor_service.py:381`), pero el propio comentario del código señala que queda pendiente
de la misma revisión que ya se aplicó al equivalente de Cliente.

### Lo que NO existe (verificado)

- Ningún estado `SUSPENDIDO` en ningún enum de `models/enums.py`.
- Ningún endpoint suspender/reactivar para cliente o proveedor. `deshabilitar`/`habilitar`
  en `admin_usuarios.py` es exclusivo de staff interno y reusa `ACTIVO`/`INACTIVO`.
- Ninguna columna de auditoría (`fecha_suspension`, `fecha_eliminacion`, `anonimizado_at`)
  en las migraciones 001→071.
- Ninguna HU escrita para eliminar cuenta, ni política de retención/privacidad en `documentacion/`.

## 3. Historia de Usuario: Suspender cuenta

**Como** cliente o proveedor de TiendaBolsillo,
**quiero** suspender temporalmente mi cuenta en lugar de eliminarla,
**para** dejar de recibir actividad y notificaciones sin perder mi identidad, mi historial ni
mi nivel de registro, y poder retomarla cuando quiera.

**INVEST**: *Independiente* de la anonimización (H1 va en su propia HU). *Negociable* en cómo
se reactiva. *Valiosa*: hoy la única salida disponible es irreversible. *Estimable*: enum +
migración + 2 endpoints + 1 pantalla. *Pequeña*: no toca el ciclo de compra-venta.
*Testeable*: transiciones de estado verificables.

### Criterios de aceptación

```gherkin
Escenario: Suspender la cuenta sin actividad viva
  Dado que soy un usuario ACTIVO sin transacciones pendientes,
        sin entregas en curso y sin solicitudes/ofertas activas
  Cuando confirmo "Suspender mi cuenta"
  Entonces mi estado pasa a SUSPENDIDO
  Y se revocan mis sesiones y se borran mis dispositivos FCM
  Y mis nombres, email, cédula, teléfonos y direcciones quedan INTACTOS
  Y mi password sigue siendo el mío
  Y dejo de aparecer en listados públicos

Escenario: Suspensión bloqueada por actividad viva
  Dado que tengo una transacción PENDIENTE o una entrega en curso
  Cuando intento suspender mi cuenta
  Entonces recibo 409 con el motivo concreto
  Y mi estado sigue siendo ACTIVO

Escenario: Retomar la cuenta
  Dado que mi cuenta está SUSPENDIDA
  Cuando me autentico con mis credenciales de siempre
  Entonces mi cuenta vuelve a ACTIVO
  Y conservo mi nivel de registro (N0/N1) y todo mi historial

Escenario: Suspender NO es eliminar
  Dado que mi cuenta está SUSPENDIDA
  Entonces sigo pudiendo eliminarla definitivamente
  Y una cuenta ya eliminada NUNCA puede pasar a SUSPENDIDA
```

### Reglas de negocio

1. Suspender reusa **las mismas** condiciones de bloqueo que eliminar
   (`check_blocking_conditions`): no se abandona actividad viva a la otra parte.
2. Suspender **no destruye ni anonimiza nada**. Esa es la línea que lo separa de eliminar.
3. `SUSPENDIDO` es un valor **nuevo** del enum, nunca `INACTIVO` reutilizado (ver H2).
4. Transiciones válidas: `ACTIVO → SUSPENDIDO → ACTIVO` y `SUSPENDIDO → INACTIVO` (eliminar).
   Prohibida: `INACTIVO → SUSPENDIDO`.
5. Se registra `fecha_suspension` para auditoría y para poder aplicar política de retención
   más adelante.

### Casos borde

- Usuario con rol dual (cliente **y** proveedor): se evalúan los bloqueos de ambos roles.
- Push/FCM entrante durante la suspensión: sin dispositivos registrados, no se entrega.
- Proveedor suspendido con local publicado: el local se oculta del catálogo, no se borra.
- Reactivación tras mucho tiempo: el nivel N1 sigue aprobado, no se re-verifica.

### Resultado esperado

El usuario tiene una salida reversible además de la definitiva. La baja irreversible deja de
ser la única opción para quien solo quiere una pausa.

## 4. Opciones de diseño (decisión pendiente)

La decisión real es **cómo se retoma la cuenta**, porque hoy el login rechaza cualquier estado
no activo (H4).

### Opción A — Reactivación automática al iniciar sesión ("hibernar")

`login_service` acepta `SUSPENDIDO`: valida credenciales y, si son correctas, devuelve el
estado a `ACTIVO` en el mismo request, informando al usuario. `get_current_user` sigue
rechazando `SUSPENDIDO`.

- **Esfuerzo**: medio-bajo — enum + migración, `POST /profile/account/suspend`, login, 1 pantalla.
- **Riesgo**: bajo. El cuidado está en que el login pasa a tener un efecto secundario sobre el estado, y eso debe quedar explícito.
- **Ventaja**: retomar es fricción cero; el usuario entra y ya está.
- **Desventaja**: no sirve como sanción administrativa, porque el suspendido se auto-reactiva.

### Opción B — Reactivación explícita en dos pasos

El login detecta `SUSPENDIDO` y responde con un código dedicado + token corto de reactivación;
Flutter muestra "Tu cuenta está suspendida — ¿Reactivarla?" y llama a
`POST /profile/account/reactivate`.

- **Esfuerzo**: medio-alto — token nuevo, pantalla intermedia, estado extra en Flutter.
- **Riesgo**: medio, más superficie de auth.
- **Ventaja**: reactivación deliberada y auditable; el mismo mecanismo soporta después una suspensión administrativa donde el usuario no puede auto-reactivarse.
- **Desventaja**: más fricción para el caso común, que es el 99%.

### Recomendación

**Opción A**, nombrando el valor del enum `SUSPENDIDO_VOLUNTARIO` en vez de `SUSPENDIDO`, para
dejar libre el espacio de un `SUSPENDIDO_ADMIN` futuro sin otra migración de tipo. Coincide con
el patrón de enums por contexto establecido en la migración 043.

### Fuera de alcance de esta HU

H1 (anonimización incompleta) y H5 (`DELETE /providers/{id}`) son problemas reales, pero de la
HU de *eliminar*, no de *suspender*. Mezclarlos rompería la regla de no empaquetar historias.

## 5. Implementado: cierre de H1 (anonimización completa)

Estrategia elegida: **Opción A, scrub profundo in-place**, con la cédula **liberada**
(`numero_identificacion` se anula, así la persona puede volver a registrarse).

### Cambios

| Archivo | Qué cambió |
|---|---|
| `app/services/account_deletion_service.py` | Inventario declarativo de PII + 3 métodos nuevos de scrub |
| `app/models/enums.py` | `EstadoProveedorEnum` gana `INACTIVO` (solo tenía ACTIVO/PENDIENTE) |
| `database/migrations/072_estado_proveedor_inactivo.sql` | `ALTER TYPE estado_proveedor_enum ADD VALUE 'INACTIVO'` |

### Qué hace ahora la eliminación

1. **G1 — campos anulables**: 18 campos de `Cliente` (incluidos los `*_representante`, que eran
   el olvido más grave) y 11 de `Proveedor`, declarados en `_CLIENTE_CAMPOS_PII` y
   `_PROVEEDOR_CAMPOS_PII`.
2. **G2 — `NOT NULL` + `UNIQUE`**: `codigo_cliente` y `codigo_proveedor` pasan a
   `ELIMINADO-{id}`; `ruc` pasa a `E{id:012d}` (13 caracteres exactos, el límite de la columna).
3. **G3 — filas de PII pura**: se borran `Telefono`, `Documento` (los escaneos de cédula que
   viven en la BD como `LargeBinary`), `Direccion` y la `Imagen` de perfil. `ClienteDireccion`
   **no se borra**: se sobrescriben solo los campos de calle y se conservan
   `provincia_id`/`canton_id`/`parroquia_id`, porque `kpi_tiempo_ciclo_ciudad_categoria` deriva
   ciudad y provincia de ese JOIN y borrar la fila mandaría el historial a `SIN_CIUDAD`.
4. **G4 — PII copiada en el historial**: las coordenadas de `Solicitud` se truncan a 2 decimales
   (~1 km, elimina el domicilio y conserva geografía agregada) y se anulan `nombre_receptor`,
   `telefono_receptor` y `direccion_entrega` (JSONB) de cada `Entrega`. Esto último **solo para
   el rol de cliente**: en una entrega el receptor es el cliente, así que al dar de baja a un
   proveedor esos campos son PII de la contraparte y no deben tocarse.
5. **Estados**: `Cliente.estado`, `Proveedor.estado` y los `LocalProveedor` del proveedor pasan a
   `INACTIVO` (antes quedaban en `ACTIVO`, así que un proveedor anonimizado seguía contando como
   activo para cualquier filtro de catálogo).

### Validaciones hechas

- El módulo importa y la app levanta (193 rutas, `DELETE /api/profile/account` intacto).
- Se verificó por reflexión que **cada campo del inventario existe realmente** en su modelo.
- El placeholder de RUC mide exactamente 13 caracteres.

### Pendiente / riesgos

- **Sin prueba funcional contra base de datos.** El backend no tiene infraestructura de tests
  (0 archivos `test_*.py`, sin pytest en `pyproject.toml`), así que el scrub no se ejecutó
  contra datos reales. Es el riesgo principal: si algún `NOT NULL` quedó sin cubrir, la
  transacción entera falla en producción y el usuario cree que se eliminó cuando no.
- **Migración 072 sin correr.** Debe aplicarse contra una copia real del dump antes de
  desplegar, por la convención del proyecto.
- El guardrail que evitaría la reaparición del bug (un test que falle cuando se agregue una
  columna PII no clasificada) requiere montar pytest desde cero: decisión aparte.
- H5 (`DELETE /providers/{id}`) sigue abierto.
