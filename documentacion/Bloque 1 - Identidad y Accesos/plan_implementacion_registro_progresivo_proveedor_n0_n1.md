# Plan de implementación: Registro progresivo de Proveedor (N0/N1)

> Estado: **plan aprobado para iniciar implementación**, alcance N0+N1. N2 (logo, cuentas
> bancarias adicionales, cobertura geográfica ampliada) queda fuera, para un plan/HU separado
> inmediatamente después — mismo criterio que se usó al cerrar el registro por niveles de
> Cliente.
>
> Decisiones de ruta ya tomadas (2026-08-25):
> 1. Ubicación en N0: **pin mínimo de mapa**, reutilizando el selector ya construido.
> 2. Cuenta bancaria: **bloquea ofertar y cobrar**, no solo cobrar.
> 3. Modelo de datos del nivel: **reusa `EstadoProveedorEnum`**, agregando `PERFIL_INCOMPLETO`
>    (sin campo `nivel_registro` separado).
> 4. Alcance: **solo N0 + N1** en este plan.
>
> No reinventa mecanismos — cada pieza reutiliza lo que ya se construyó y probó para el registro
> por niveles de **Cliente** (`diagnostico_registro_cliente_por_niveles.md`, implementado en
> `1d62a56 feat: registro de cliente por niveles (N0/N1) con aprobación de soporte`), que resulta
> ser una plantilla casi directa.

---

## 0. Hallazgo que cambia el punto de partida

El comentario en `identity_update_service.py:692-695` (rama `es_registro_inicial` de
`_apply_approval`) dice textualmente: *"Registro inicial de proveedor: los datos ya están en
campos oficiales (**el registro de proveedor no se tocó en este esfuerzo**). Solo activar el
proveedor si estaba PENDIENTE."*

Esto confirma dos cosas:

1. El mecanismo de aprobación (`SolicitudActualizacionIdentidad` + `IdentityUpdateService` +
   endpoints `/identity-updates/provider/*`, protegidos por CLAD/`SOPORTE_VENTAS`) **ya soporta
   Proveedor de punta a punta** — incluye `submit_actualizacion_proveedor`,
   `approve_solicitud`/`reject_solicitud` genéricos, y ya sabe poner
   `Proveedor.estado = ACTIVO` al aprobar. No hay que construir el flujo de aprobación desde
   cero, solo extenderlo.
2. Lo que falta es exactamente lo que el diagnóstico de Cliente dejó fuera a propósito (G3-bis):
   partir el **registro** de Proveedor en dos momentos reales, y **usar** el estado resultante
   para bloquear ofertar/cobrar/entregar (hoy no lo bloquea nadie — confirmado en código: ningún
   chequeo de `Proveedor.estado` existe en `offer_service.py`/`offers.py`, solo se valida la
   suscripción).

Cada tarea de abajo construye sobre esa base, no la reemplaza.

---

## 1. Modelo de datos

### 1.1 `Proveedor.ruc` pasa a nullable

```sql
ALTER TABLE proveedores ALTER COLUMN ruc DROP NOT NULL;
```

No se toca la constraint `UNIQUE` — Postgres permite múltiples `NULL` en una columna única
(mismo razonamiento que ya se aplicó a `Cliente.numero_identificacion`). `cedula` ya es
`Optional` en el modelo, no requiere cambio.

### 1.2 `tipo_persona` se queda en N0

Se sigue pidiendo en el registro inicial, sin prueba documental (la prueba real llega en N1 vía
RUC/cédula + documentos). Es lo mismo que ya hace `register_customer` para Cliente: guarda
`tipo_persona` siempre, incluso cuando `numero_identificacion` viene vacío
(`signup_service.py:407`). Con esto, **`_generate_provider_code`
(`signup_service.py:128-155`) no necesita ningún cambio** — sigue generando
`PR-{TIPO}-{SECUENCIA}` en el momento de crear el `Proveedor`, igual que hoy.

### 1.3 `EstadoProveedorEnum`: agregar `PERFIL_INCOMPLETO`

```python
class EstadoProveedorEnum(str, enum.Enum):
    PERFIL_INCOMPLETO = "PERFIL_INCOMPLETO"  # nuevo: N0, sin enviar RUC/cédula/documentos
    PENDIENTE = "PENDIENTE"                   # ya existe: N1 enviado, en revisión de soporte
    ACTIVO = "ACTIVO"                         # ya existe: N1 aprobado
    INACTIVO = "INACTIVO"                     # ya existe: sin cambios
```

```sql
ALTER TYPE estado_proveedor_enum ADD VALUE 'PERFIL_INCOMPLETO';
```

Nombre no arbitrario: ya aparece en `registro_cliente_proveedor_to_be_taskrabbit_apiconsult.bpmn`
como el estado modelado para Proveedor en el TO-BE. No requiere backfill — los proveedores
existentes ya pasaron por el registro atómico completo, su estado real (`PENDIENTE`/`ACTIVO`) no
cambia.

### 1.4 `SolicitudActualizacionIdentidad`: sin columnas nuevas

`pre_fecha_constitucion` (línea 63) ya existe con el mismo propósito para Cliente Jurídica. Se
generaliza su uso en `_apply_approval` para también aplicar a `Proveedor.fecha_creacion_empresa`
cuando `solicitud.proveedor_id` está presente. `pre_ruc` y `pre_numero_identificacion` (usado
como cédula) ya son genéricos, sin cambios.

### 1.5 `Direccion` del `LocalProveedor` en N0: verificar nullability

Antes de implementar, confirmar que `barrio`, `sector`, `lotizacion`, `edificio`,
`avenida_principal`, `avenida_secundaria`, `numero_casa`, `referencia`, `detalles` son
`Optional` en el modelo — necesario para poder crear la fila con solo
`latitud`/`longitud`/`coordenada_google_maps`/`provincia_id`/`canton_id`/`parroquia_id` en N0.

---

## 2. Backend — N0 (registro mínimo)

### 2.1 `signup_service.py::register_provider`

Se reescribe para aceptar `ruc`/`cedula`/`documentos` **opcionales**, con el mismo patrón que ya
usa `register_customer` para Cliente: un único método, una rama condicional
(`signup_service.py:303-362` es la plantilla exacta — `if signup_data.numero_identificacion: ...
else: ...`).

- Si `ruc` no llega: `Proveedor.estado = PERFIL_INCOMPLETO`, no se crea
  `SolicitudActualizacionIdentidad` todavía (igual que Cliente: `solicitud_registro` solo se
  crea `if signup_data.numero_identificacion`, línea 448), no se validan/exigen documentos.
- Si `ruc` llega (compatibilidad con quien complete todo de una — jurídica u otro caso): se
  comporta como hoy, atómico, con `SolicitudActualizacionIdentidad(es_registro_inicial=True)`.

### 2.2 Ubicación en N0 — pin mínimo de mapa

- El wizard de N0 pide **un solo pin de mapa** (lat/lon), reutilizando el selector interactivo
  ya construido (`58378a9 feat: selector de mapa interactivo para ubicar el negocio en el
  registro`) — no es UI nueva.
- `register_provider` crea de una vez un `LocalProveedor` (`tipo_local=MATRIZ`,
  `activo_recibir_solicitudes=True`, `estado=ACTIVO`) y una `Direccion` con solo
  `latitud`/`longitud`/`coordenada_google_maps` + `provincia_id`/`canton_id`/`parroquia_id`
  resueltos por geocodificación inversa (integración ya documentada en
  `Servicios/google_api_integracion.md`).
- Se corre `validate_cuenca_coverage(db, lat, lon)` (`utils/location_validation.py:36`) ya en
  N0 — rechaza temprano un negocio fuera de Cuenca en vez de dejarlo avanzar hasta N1.
- **Resultado:** "recibir pedidos" en N0 usa el motor de radio/categoría existente
  (`proveedor_cercania_repository`, descubrimiento progresivo 5→15 km) **sin ningún código nuevo
  de descubrimiento** — el `LocalProveedor` ya existe desde el minuto uno, solo con dirección
  incompleta. N1 actualiza la misma fila de `Direccion` en vez de crear una nueva.
- Como el `LocalProveedor` ya existe en N0, el chequeo `proveedor.locales` no vacío de
  `offers.py:92-96` sigue pasando igual que hoy — el bloqueo real de "no ofertar hasta N1" pasa a
  depender del gate de la sección 4, no de este chequeo.

### 2.3 Cuenta bancaria en N0: opcional

`cuentas: list[CuentaCreateRequest] = Field(..., min_length=1)` en
`schemas/request/proveedor.py:80` pasa a `min_length=0` (o `Optional`) en el schema usado por
N0. El gate real de "necesitas cuenta bancaria" se aplica en la sección 4, no en el schema de
registro.

---

## 3. Backend — N1 (completar perfil)

### 3.1 Extender `identity_update_service.py::submit_actualizacion_proveedor`

Endpoint ya existente: `POST /identity-updates/provider/{proveedor_id}`. Cambios:

- Agregar parámetro `pre_fecha_creacion_empresa`, mapeado al campo ya existente
  `pre_fecha_constitucion` de `SolicitudActualizacionIdentidad`.
- Reemplazar la validación floja actual (`if not documentos: raise "al menos un documento"`,
  línea 549) por la ya existente `_required_documents_for_provider(proveedor.tipo_persona)`
  (`signup_service.py:242-246`) — importada, no reescrita.

### 3.2 Extender `_apply_approval`, rama `es_registro_inicial` (línea 692-702)

Hoy solo activa el estado. Se extiende para que, cuando no haya datos oficiales previos (caso
N0→N1 real, a diferencia del registro atómico legado que sí los tenía), copie:

- `pre_ruc → Proveedor.ruc`
- `pre_numero_identificacion → Proveedor.cedula`
- `pre_fecha_constitucion → Proveedor.fecha_creacion_empresa`

Misma mecánica que ya usa la rama `else` (actualización posterior, línea 703-714), aplicada
también al caso de alta inicial. Al aprobar, `Proveedor.estado` pasa de `PENDIENTE` a `ACTIVO`
(sin cambios respecto a lo que ya hace hoy).

### 3.3 Cuenta bancaria y dirección completa del local — self-service, sin admin

Ninguna de las dos necesita verificación humana. Se completan en cualquier momento vía los
endpoints ya existentes de edición de perfil/local de proveedor — **confirmar nombre exacto al
iniciar la implementación** (hay trabajo previo en "reingeniería de perfiles de negocio" y
"matriz sucursales" que probablemente ya cubre esto; si no existe, es el único punto de esta
sección que requiere endpoint nuevo). Mantenerlas fuera de `SolicitudActualizacionIdentidad`
evita sobrecargar una tabla pensada para identidad con datos bancarios/geográficos que no
necesitan el mismo flujo de aprobación.

---

## 4. Backend — Gate de nivel (bloquear ofertar/cobrar/entregar)

### 4.1 `core/exceptions.py`

Nueva clase `ProveedorNivelInsuficienteError`, hermana de `ClienteNivelInsuficienteError`
(línea 157).

### 4.2 `core/security.py`

Nueva dependencia junto a `get_provider` (línea 406), copiando el patrón de
`require_cliente_nivel1_aprobado` (líneas 387-403):

```python
def require_proveedor_nivel1_aprobado(db, current_user):
    proveedor = get_provider(db, current_user)
    if proveedor.estado != EstadoProveedorEnum.ACTIVO:
        raise ProveedorNivelInsuficienteError(
            "Debes completar la verificación de tu negocio antes de ofertar, cobrar o entregar."
        )
    if not proveedor.usuario.cuentas:
        raise ProveedorNivelInsuficienteError(
            "Debes registrar al menos una cuenta bancaria antes de ofertar o cobrar."
        )
    return proveedor
```

Reusa `current_user.proveedor_operado` a través de `get_provider` — ya resuelve cuentas
delegadas de sucursal (Fase 2/HU-2a), mismo chokepoint que ya usa `offers.py:101` para la
suscripción.

### 4.3 Conectar el gate en los 3 puntos que hoy no bloquean nada

1. **`offers.py::create_offer`** — se agrega el chequeo de nivel (+ cuenta bancaria) además del
   de suscripción que ya existe. Son ejes independientes: nivel = identidad/negocio verificado +
   medio de cobro; suscripción = facturación al día. Los dos deben pasar.
2. **`transaccion.py`** — endpoint(s) de cobro y validación de comprobante del lado proveedor
   (localizar el equivalente a `transaccion.py:69`/`:192` pero para el rol `PROVEEDOR` —
   confirmar nombre exacto al implementar).
3. **Endpoint de confirmación/entrega del pedido** — identificar archivo exacto al implementar,
   debe recibir el mismo gate.

---

## 5. Frontend (Flutter)

- **N0:** wizard corto — email+OTP, contraseña, teléfono, nombre comercial, tipo de persona,
  categoría, pin de mapa, T&C. Reutiliza el selector de mapa ya construido.
- **N1:** pantalla de "completar perfil de negocio" — reutiliza `DocumentUploadWidget` y
  `IdentityUpdateWidget`, ya usados en editar perfil de proveedor según el diagnóstico de
  Cliente (`diagnostico_registro_cliente_por_niveles.md`, sección 3).
- **Pantalla admin de aprobación:** ya debería existir o estar en curso para Cliente
  (`identity_updates.py` ya expone los endpoints admin genéricos); si no existe todavía en
  Flutter, hay que confirmar su estado antes de asumir que Proveedor la hereda gratis.
- **Estados de UI a cubrir:** negocio en `PERFIL_INCOMPLETO` (banner "completa tu perfil para
  poder ofertar"), `PENDIENTE` (banner "en revisión"), `ACTIVO` (sin banner, todo desbloqueado).

---

## 6. Verificaciones pendientes antes de codear (no bloquean el plan, sí el orden de tareas)

1. Nullability real de los campos secundarios de `Direccion` (sección 1.5).
2. Endpoint(s) exactos de cobro/validación de comprobante y de confirmación de entrega del lado
   proveedor (sección 4.3).
3. Endpoint(s) existentes de edición de cuenta bancaria y dirección completa del local
   (sección 3.3) — si no existen, se agregan a este plan como tarea nueva.
4. Estado real de la pantalla admin de aprobación en Flutter (sección 5).

---

## 7. Fuera de alcance de este plan

- **N2** (logo del negocio, cuentas bancarias adicionales, categorías/cobertura adicional) — plan
  separado inmediatamente después.
- **API externa de validación de identidad** (CipherByte/ApiConsult) — se sigue usando
  `ManualIdentityValidationProvider` (ya el default hoy); LOPDP y costo real quedan sin resolver,
  documentado en `diagnostico_registro_minimo_progresivo.md`, sección 5.
- **Corrección de que hoy nada valida `Proveedor.estado`** deja de ser una brecha una vez este
  plan se implemente — pero cualquier otro lugar del código que dependa de `Proveedor.estado`
  fuera de los 3 puntos listados en la sección 4.3 debe auditarse aparte si aparece.
