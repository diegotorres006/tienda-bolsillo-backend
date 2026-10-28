# Auditoría de datos sensibles — qué está protegido y qué falta

Generado 2026-09-11 a partir de una revisión completa del backend
(`src/backend/tdservice`), a raíz de la pregunta de si hacía falta cifrar
`numero_cuenta`. Cubre todo lo que la app guarda que podría considerarse
sensible, no solo cuentas bancarias.

## Hallazgos que requieren acción

- [x] **`PasswordReset.token` y `PasswordReset.code` en texto plano** — ya
      corregido. Al investigar a fondo resultó ser peor de lo que parecía:
      `token` no era un string random, era un **JWT sin cifrar** con el
      código embebido en un claim (`payload["code"]`) — un JWT solo está
      *firmado*, no *cifrado*, así que cualquiera con la fila podía
      decodificarlo sin ninguna clave y leer el código directamente, sin
      necesitar romper nada. Además, resultó que la columna `code` en texto
      plano ni siquiera se usaba para validar (la validación real decodifica
      el JWT) — dos columnas redundantes cargando el mismo secreto de dos
      formas distintas, ambas leíbles.
      - Se reemplazaron `token`/`code` por una sola columna `code_hash`
        (Argon2, mismo algoritmo que las contraseñas — no SHA-256 simple,
        porque un código de 6 dígitos son solo 1M combinaciones y un hash
        rápido se fuerza-bruta al instante si se filtra).
      - Se simplificó `_find_matching_reset` (ya no decodifica nada, compara
        directo contra el hash y usa el email de la propia fila).
      - `create_reset_token`/`verify_reset_token` se eliminaron de
        `core/security.py` (quedaron sin ningún uso).
      - Migración `database/migrations/109_hash_codigo_password_reset.sql`
        — pendiente de correr en el VPS (mismo flujo que las migraciones
        anteriores). Invalida cualquier código de reset activo en el
        momento de aplicarla (son de corta vida, ~1h, no rompe nada grave).
      - ⚠️ Nota menor: cuando `reset_password` se llama sin `email` (el
        campo es opcional en ese endpoint), la verificación ahora hace un
        Argon2-verify (deliberadamente lento) por cada solicitud de reset
        activa en toda la plataforma en vez de un decode de JWT (rápido).
        Con pocos resets activos simultáneos no se nota; si en algún
        momento se vuelve un problema de performance, la solución es hacer
        `email` obligatorio en ese endpoint (ya lo es en
        `verify_reset_code`).
- [x] **Endpoints de "disponibilidad" sin autenticación permitían enumerar
      datos sensibles** (`check-registration-availability`,
      `check-cedula-as-client`, `check-email-availability`) — se les agregó
      rate limiting por IP (`core/rate_limit.py`, 20 consultas/60s por
      defecto, configurable vía `AUTH_CHECK_RATE_LIMIT_MAX`/
      `AUTH_CHECK_RATE_LIMIT_WINDOW_SEGUNDOS`). Las 3 comparten un solo
      cupo por IP -- repartir las consultas entre los 3 endpoints no
      esquiva el límite. La funcionalidad sigue intacta (la necesita el
      flujo de registro), solo se le puso techo.
      - El limiter es en memoria (ventana fija), mismo patrón que ya
        existía para el chat (`chat_service.py`) -- de hecho se extrajo a
        un helper compartido (`core/rate_limit.py`) y `chat_service.py` se
        actualizó para usarlo también, en vez de tener dos copias casi
        idénticas del mismo algoritmo.
      - No sirve si el backend corre en más de una réplica a la vez (cada
        proceso lleva su propio conteo) -- alcanza mientras corra como un
        solo contenedor, igual que el rate limit del chat que ya existía.
- [x] **`Cuenta.numero_cuenta`** — cifrado (opción B: cifrado aleatorio +
      columna de hash aparte para mantener el `UNIQUE`). Detalle:
      - `numero_cuenta_encrypted`: AES-256-GCM (`utils/crypto.py`), nonce
        aleatorio por fila — el mismo número de cuenta en dos filas
        distintas produce cifrados distintos, no correlacionables.
      - `numero_cuenta_hash`: HMAC-SHA256 determinístico con una clave
        **separada** de la de cifrado — sostiene el `UNIQUE` y los 3
        puntos que comparaban por igualdad (`cuenta_repository.py`,
        `signup_service.py`, `auth.py::check_registration_availability`)
        sin poder revertir al valor original desde un dump.
      - El modelo expone una property `numero_cuenta` que cifra/descifra
        transparente — todo el resto del código (constructores `Cuenta(...)`,
        schemas de respuesta, el endpoint de update) sigue leyendo/
        escribiendo `cuenta.numero_cuenta` como si fuera texto plano, sin
        cambios.
      - Migración `database/migrations/110_cifrar_numero_cuenta.sql` —
        pendiente de correr en el VPS. Como confirmaste que son solo datos
        de testing, la migración **vacía `cuentas` y `transferencias`**
        (`transferencias.cuenta_destino_id` es NOT NULL, no se puede
        migrar en el lugar) y desvincula `documentos.cuenta_id` — no hay
        forma de recalcular el cifrado desde SQL puro para las filas
        existentes.
      - Nuevas variables de entorno **obligatorias** (agregadas como
        placeholder en `staging.example.env`, hay que ponerlas con valor
        real en `staging.env`, que no toco):
        ```
        ACCOUNTS_ENCRYPTION_KEY=1LFxeTRjN0sOJCFTIAAovvx+1Lnugo0rvda3q3jMhiM=
        ACCOUNTS_HMAC_KEY=GUwyg/e5r42NtXyVO8gU3QAJi8xKIFDv9BDVobqSC0s=
        ```
        (generadas ahora, listas para usar — o generá las tuyas con el
        comando que quedó documentado en `staging.example.env`). Sin
        estas dos variables el backend no arranca ningún endpoint que
        toque cuentas bancarias.
      - Nueva dependencia directa: `cryptography==50.0.1` en
        `pyproject.toml` (ya venía transitiva de `python-jose`, se declaró
        explícita) — `uv.lock` regenerado.
- [x] **`Cuenta.nombre_titular` y `Cuenta.ci_ruc`** — mismo tratamiento,
      pero sin columna de hash: nada en el código filtra o busca por estos
      dos campos, así que solo hacía falta cifrar/descifrar, no mantener
      un `UNIQUE`.
      - `nombre_titular_encrypted`/`ci_ruc_encrypted` (AES-256-GCM, misma
        clave `ACCOUNTS_ENCRYPTION_KEY` que `numero_cuenta`).
      - Mismo mecanismo de property transparente en el modelo — ningún
        otro archivo necesitó cambios.
      - Migración `database/migrations/111_cifrar_titular_y_ci_ruc_cuenta.sql`
        — pendiente de correr en el VPS, justo después de la 110 (mismo
        vaciado de `cuentas`/`transferencias`; si la 110 ya corrió, esta es
        un no-op sobre esas tablas, solo cambia el esquema).

## Revisado y sin problema (no requiere acción)

- **Documentos de identidad** (cédula/RUC escaneados, para verificación de
  negocio): se guardan en disco local o como bytes en DB
  (`models/Documento.py`), pero el endpoint de descarga exige sesión +
  verifica que el documento pertenezca al usuario que lo pide
  (`api/v1/documents.py:161-183`). El panel de soporte que los revisa
  también está protegido por permiso de rol. Bien resuelto.
- **Comprobantes de pago** (fotos de transferencia): se guardan como bytes
  en `ImagenTransferencia.contenido`, no en una URL pública ni una ruta
  adivinable. El endpoint que los sirve verifica que quien pide la imagen
  sea el cliente o el proveedor de esa transacción puntual
  (`api/v1/transaccion.py:417-446`). Bien resuelto.
- **Chat entre cliente y proveedor**: mensajes e imágenes están
  protegidos por la misma verificación de pertenencia a la conversación
  (`api/v1/chat.py:195-247`). No hay política de retención/borrado
  automático de mensajes viejos, pero eso es una decisión de producto, no
  un problema de seguridad.
- **Contraseñas**: hasheadas con Argon2 (ya confirmado antes).
- **Refresh tokens de sesión**: hasheados con SHA-256 y con expiración
  (`models/RefreshToken.py:23`) — el contraste con `PasswordReset` de
  arriba es justamente lo que hace notar que ese caso quedó sin el mismo
  tratamiento.
- **Teléfonos, emails, ubicación (lat/lon), tokens de FCM**: en texto
  plano, pero es lo esperado para estos datos — no se encontró ningún
  endpoint público que los exponga sin autenticación más allá de los
  "oracles" de disponibilidad ya mencionados arriba.
- **Secretos de la plataforma** (JWT secret, credenciales de DeUna, SMTP):
  viven en variables de entorno, no en la base de datos — no aplica
  cifrado a nivel de columna para estos.
- El perfil público de un proveedor (`ProveedorPublicSchema`) ya excluye
  explícitamente cédula y teléfono a propósito — es una decisión de
  diseño correcta y ya implementada.

## Prioridad sugerida si se va a atacar esto

1. Hashear `PasswordReset.token`/`code` — mismo patrón que `RefreshToken`,
   bajo esfuerzo, alto impacto (es un token utilizable directamente, no
   solo un dato de identificación).
2. Rate-limiting en los endpoints de "disponibilidad" sin auth.
3. Cifrado de `Cuenta.numero_cuenta` (decisión pendiente: determinístico
   vs. columna de hash aparte — ver conversación previa).
