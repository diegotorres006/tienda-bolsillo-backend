# Bloquear usuario no debe ser una vía de escape de una transacción activa

> Backlog abierto el 2026-09-18, a partir de un hueco operativo detectado sobre
> el feature de reportar/bloquear (rama `feat/reportar-bloquear-usuario-chat`,
> migración 112).
>
> **Estado: HU-1 implementada (migración 113); HU-2 implementada.** Ver
> "Implementación de HU-1" al final de la sección de notas de HU-1.

## Por qué existe

Hasta esta HU, `POST /moderacion/conversaciones/{id}/bloquear` no miraba si había una
transacción o entrega en curso entre las dos partes — bloqueaba de inmediato,
sin condición, y cortaba chat y videollamada en ambos sentidos
(`chat_service._validate_puede_enviar`, `streaming.py::initiate_call`).

Eso abre dos escenarios de abuso simétricos:

1. **El proveedor cobra y desaparece.** El cliente paga, sube el comprobante
   (`Transaccion.estado = PENDIENTE` o recién `VERIFICADO`), y el proveedor
   bloquea al cliente para no coordinar la entrega ni responder reclamos. El
   cliente se queda sin el canal que el propio diseño del chat dice que tiene
   que existir "mientras viva el pedido... porque las partes necesitan hablar"
   (comentario en `chat_service.py`).
2. **Cualquiera de las dos partes bloquea para silenciar un reclamo legítimo.**
   Una entrega llega incompleta o el pago resulta fraudulento
   (`Entrega.estado_entrega = EN_DISPUTA` / `INCIDENCIA`), y quien está en
   falta bloquea a la contraparte antes de que el reclamo se resuelva,
   cortando la negociación y borrando el rastro de la conversación.

El hueco no es que exista el bloqueo — para la seguridad del usuario, bloquear
tiene que seguir siendo inmediato, nunca puede depender de que alguien "deje"
bloquear a su acosador o estafador. El hueco es que **bloquear no debería ser
gratis cuando hay dinero o una entrega sin resolver de por medio**: hoy no deja
ningún rastro distinto a un bloqueo cualquiera, y nadie del lado de soporte se
entera.

Ya existe precedente exacto para esta misma decisión de negocio, del lado de
baja de cuenta: `account_deletion_service.check_blocking_conditions` impide
eliminar/suspender la cuenta mientras haya una `Transaccion` en
`_BLOCKING_TX_STATES` (`PENDIENTE`) o una `Entrega` fuera de
`_ENTREGA_ESTADOS_TERMINALES` (`COMPLETADA`, `CANCELADA`) — exactamente por la
misma razón: *"cancelar eso unilateralmente le rompe el flujo a una
contraparte que ya está pagando/cobrando"*. Bloquear a alguien tiene el mismo
efecto práctico que desaparecer; debería pesar la misma regla.

## Historia de Usuario

**Como** cliente o proveedor con una transacción o entrega sin resolver,
**quiero** que si la otra parte me bloquea (o yo la bloqueo) igual quede un
caso abierto para que soporte intervenga, **para** no perder mi dinero o mi
pedido solo porque la otra parte cortó la comunicación.

```gherkin
Escenario: Bloquear sigue siendo inmediato, siempre
  Dado que quiero bloquear a otro usuario
  Cuando confirmo el bloqueo
  Entonces se aplica en el acto, sin esperar ninguna aprobación
  Y deja de poder escribirme o llamarme y yo a él/ella, como hoy

Escenario: Bloquear con una transacción pendiente de cobro
  Dado que existe una Transaccion en estado PENDIENTE entre ambas partes
  Cuando cualquiera de las dos bloquea a la otra
  Entonces el bloqueo se aplica igual
  Pero el sistema exige un motivo (reutiliza los motivos de "reportar")
  Y se genera automáticamente un caso en la cola de la mesa de ayuda
  Y ese caso referencia la transacción y la conversación de origen

Escenario: Bloquear con una entrega en curso
  Dado que existe una Entrega para esa transacción fuera de los estados
    terminales (COMPLETADA, CANCELADA) -- incluye EN_DISPUTA e INCIDENCIA
  Cuando cualquiera de las dos partes bloquea a la otra
  Entonces vale la misma regla: motivo obligatorio + caso en mesa de ayuda

Escenario: Bloquear sin ninguna transacción de por medio
  Dado que nunca hubo Transaccion entre ambas partes, o ya están todas
    COMPLETADA/CANCELADA
  Cuando bloqueo a la otra persona
  Entonces funciona exactamente como hoy: sin motivo obligatorio, sin caso
    de soporte

Escenario: Bloquear no deja la entrega sin dueño
  Dado que un proveedor bloquea a un cliente con una entrega en curso
  Entonces se abre el caso de mesa de ayuda con esa transacción
  Y cuando soporte cancele o libere la entrega, cuenta como CANCELADA en el
    cumplimiento del proveedor (get_cumplimiento_detalle_by_proveedor)

Escenario: El caso de soporte no depende de que se desbloquee después
  Dado que se generó un caso de mesa de ayuda por un bloqueo mid-transacción
  Cuando la parte que bloqueó decide desbloquear después
  Entonces el caso sigue abierto hasta que soporte lo resuelva
    (desbloquear no lo cierra solo)
```

## Notas

- **Reusar, no duplicar.** La condición "transacción pendiente / entrega en
  curso" ya está escrita en `account_deletion_service.py`
  (`_BLOCKING_TX_STATES`, `_ENTREGA_ESTADOS_TERMINALES`,
  `_has_entrega_en_curso`). Conviene subir esa lógica a un
  helper compartido (p. ej. `repository/transaccion_repository.py`) en vez de
  copiarla a `moderacion_repository.py` — hoy ya viven ligeramente
  divergentes (account_deletion mira por `cliente_id`/`proveedor_id` sueltos,
  moderación necesita mirar por el **par** cliente+proveedor de la
  conversación).
- **Dónde engancha el chequeo.** En `moderacion.py::bloquear`, antes de
  llamar a `create_bloqueo`: resolver si existe una `Transaccion` entre
  `conv.cliente_id` y `conv.proveedor_id` en estado no terminal. Si la hay,
  `motivo` deja de ser opcional (hoy solo `reportar` lo pide) y el endpoint
  además llama a `create_reporte` y deja el caso visible para
  `GET /soporte/casos` o `GET /moderacion/reportes` — a decidir cuál cola es
  la definitiva, hoy son dos endpoints separados con permisos distintos
  (`mesa_ayuda`).
- **Qué NO cambia.** El bloqueo sigue sin demora ni aprobación — la regla
  nueva no es "no podés bloquear", es "si bloqueás en medio de un pedido con
  plata de por medio, queda constancia y alguien de soporte lo revisa". Frenar
  el bloqueo en sí mismo sería peor: dejaría a alguien genuinamente acosado
  sin salida inmediata.
- **Pendiente de decidir:** si el motivo obligatorio en este caso debe ser
  exactamente el mismo enum de `reportar` (`ACOSO_O_LENGUAJE_ABUSIVO`,
  `ESTAFA_O_FRAUDE`, `CONTENIDO_INAPROPIADO`, `SPAM`, `OTRO`) o si hace falta
  uno más específico para este contexto (p. ej. `PEDIDO_INCOMPLETO`,
  `NO_RESPONDE_TRAS_COBRAR`) — el enum actual cubre bastante bien con
  `ESTAFA_O_FRAUDE` y `OTRO`, pero un motivo dedicado ayudaría a la mesa de
  ayuda a priorizar sin tener que leer la descripción libre.

### Implementación de HU-1

- **Regla.** "En curso" = `Transaccion` `PENDIENTE`, o `VERIFICADO` con la
  `Entrega` fuera de `ESTADOS_ENTREGA_TERMINALES` (`COMPLETADA`, `CANCELADA`).
  Vive en `transaccion_repository.get_transaccion_en_curso_entre(cliente_id,
  proveedor_id)`, sobre el par de la conversación; la constante de estados
  terminales subió a `models/enums.py` y la baja de cuenta ahora la comparte.
- **Endpoint.** `POST /moderacion/conversaciones/{id}/bloquear` acepta un cuerpo
  opcional `{motivo, descripcion}`. Sin transacción en curso funciona igual que
  antes (sin cuerpo, sin caso). Con una en curso y sin `motivo` responde **400**
  y no bloquea; con `motivo` crea el caso y bloquea. Bloquear a quien ya
  estaba bloqueado es idempotente y no abre otro caso.
- **Caso.** Es una fila de `reportes_usuario` con `origen =
  'BLOQUEO_EN_TRANSACCION'` y `transaccion_id` (migración 113), visible en
  `GET /moderacion/reportes` (permiso `mesa_ayuda`). El reporte se crea
  **antes** que el bloqueo, para que un fallo en el medio no deje un bloqueo sin
  rastro. `reportar` a mano también adjunta `transaccion_id` si hay una en curso.
- **Se decidió no tocar `transacciones.requiere_soporte`.** Esa bandera
  alimenta `GET /soporte/casos` con motivos de pago ("se agotaron los intentos de
  comprobante") que no describirían este caso. Si más adelante se quiere una
  sola cola, es un cambio aparte.
- **Motivos.** Se reusa el mismo enum de `reportar`; `ESTAFA_O_FRAUDE` y `OTRO`
  cubren los dos escenarios de la HU. Un motivo dedicado (`PEDIDO_INCOMPLETO`,
  `NO_RESPONDE_TRAS_COBRAR`) sigue siendo una mejora posible.
- **Cumplimiento.** No se modificó. `get_cumplimiento_detalle_by_proveedor` solo
  cuenta entregas que llegaron a un estado terminal, así que abandonar un pedido
  (bloqueando o no) no suma ni resta hasta que soporte lo cierre como
  `CANCELADA`. El escenario original de esta HU decía otra cosa; se corrigió.
- **Flutter.** `GET .../estado` devuelve `bloqueo_requiere_motivo`; el chat
  vuelve a consultarlo justo antes de bloquear y, si hace falta, pide el motivo
  con la misma hoja de "Reportar usuario".
- **Pendiente fuera del repo.** La pantalla del panel interno que lea
  `/moderacion/reportes` (hoy solo existe el endpoint).

- **Fuera de alcance de esta HU:** qué hace soporte con el caso una vez
  abierto (forzar reembolso, liberar el pedido, etc.) — eso ya existe en
  `soporte.py` (`liberar_pedido_por_soporte`, `cerrar_caso_soporte`,
  reembolsos); esta historia solo se ocupa de que el caso **se genere**, no de
  resolverlo.

---

## HU-2 — La dirección del negocio queda visible para el cliente en todo momento

**Prioridad: media-alta.** Complementa a la HU anterior: si bloquear a alguien
en medio de una transacción activa genera un caso de soporte, ese caso tarda
en resolverse — mientras tanto, el cliente no debería depender *solo* del
chat (que puede estar cortado) para saber dónde queda el negocio al que ya le
pagó.

### Por qué existe

La dirección del local **ya existe** en el modelo y **ya viaja** al cliente:
`LocalInfoSchema` (`direccion_resumida`, `avenida_principal`,
`avenida_secundaria`, `numero_casa`, `referencia`, `latitud`, `longitud`) es
parte de `OfertaOrdenadaSchema.local`, y se renderiza hoy en
`oferta_card.dart` — pero **solo ahí**, en la comparación de ofertas antes de
aceptar una.

Revisé el resto de la cadena y el dato se pierde después:

- `EntregaResponse` (`app/schemas/response/entrega.py`) no incluye `local` en
  absoluto — solo `direccion_entrega` (dict), que es el destino de **entrega
  al cliente**, no la ubicación del negocio.
- `TransaccionResponse` tampoco lo incluye (solo `proveedor_id`, sin nombre ni
  ubicación).
- `entrega_detalle_screen.dart` — la pantalla del pedido ya pagado, en
  curso — no muestra ninguna dirección, ni siquiera cuando
  `metodo_entrega = EN_LOCAL` ("Confirmar retiro en el local" no dice dónde
  queda ese local).

O sea: hoy la dirección del negocio desaparece de la vista **justo cuando más
importa** — después de pagar, mientras el pedido está en curso, y también
después si hay que reclamar por un pedido cerrado.

La cadena de datos para resolverlo ya existe de punta a punta:
`Transaccion.orden_id → Oferta.id → Oferta.local_id → LocalProveedor →
Direccion`. No hace falta ninguna migración ni dato nuevo, solo que los
endpoints que ya arman `TransaccionResponse`/`EntregaResponse` incluyan
`local: LocalInfoSchema` (reusar el schema existente, no crear uno nuevo) y
que Flutter lo pinte donde falta.

### Historia de Usuario

**Como** cliente, **quiero** ver la dirección del negocio en cualquier
momento de mi relación con un pedido — comparando ofertas, con el pedido ya
pagado y en curso, o incluso después de cerrado o cancelado —, **para** no
depender únicamente del chat para ubicar al negocio si me bloquea, si el chat
se corta, o si necesito reclamar en persona o ante una autoridad.

```gherkin
Escenario: Comparando ofertas (ya funciona hoy)
  Dado que estoy viendo las ofertas recibidas para mi pedido
  Entonces cada oferta muestra la dirección resumida del local que ofertó

Escenario: Pedido ya aceptado y pagado, en curso
  Dado que acepté una oferta y ya pagué (o estoy por pagar)
  Cuando entro al detalle del pedido/entrega
  Entonces veo la dirección del negocio, sin tener que volver a la oferta
    original ni preguntarla por chat

Escenario: Retiro en el local
  Dado que el método de entrega es EN_LOCAL
  Cuando veo el detalle del pedido
  Entonces la dirección del local está visible de forma prominente, no
    escondida en un detalle secundario

Escenario: Pedido cerrado o cancelado
  Dado que mi pedido ya está COMPLETADA, CANCELADA o en disputa
  Cuando reviso el historial de ese pedido
  Entonces la dirección del negocio con el que transaccioné sigue visible
    (no se borra ni se oculta al cerrarse el pedido)

Escenario: La dirección del cliente NO se ve afectada por esta historia
  Dado que un proveedor consulta el detalle de un pedido
  Entonces las reglas de visibilidad de la dirección de entrega del CLIENTE
    (`direccion_entrega`) siguen exactamente como están hoy — esta historia
    no amplía ni reduce esa visibilidad, solo toca el lado del negocio
```

### Notas

- **Por qué es asimétrico, a propósito.** La mayor frecuencia de intento de
  fraude/abuso de bloqueo va a venir del lado del negocio, porque es quien
  recibe el pago — el cliente nunca tiene plata del proveedor retenida
  esperando algo. Por eso esta historia solo mejora la visibilidad del lado
  del negocio; no es un desprolijo, es la lectura correcta de dónde está el
  riesgo real. No tocar la visibilidad de la dirección del cliente como parte
  de este trabajo.
- **Backend:** agregar `local: LocalInfoSchema | None` a `TransaccionResponse`
  y a `EntregaResponse` (o resolverlo desde el service antes de serializar,
  como ya hace `OfertaService._build_oferta_ordenada_schema` para
  `OfertaOrdenadaSchema`). Mover `LocalInfoSchema` fuera de
  `schemas/response/oferta.py` a un lugar compartido si va a usarse desde
  `transaccion.py`/`entrega.py` también, para no duplicar el schema.
- **Frontend:** reusar el mismo snippet de `oferta_card.dart`
  (`direccionResumida` + ícono `mapPin`) en `entrega_detalle_screen.dart` y en
  la pantalla de historial de pedidos, en vez de reinventar el widget.
- **Nice-to-have, no bloqueante:** hoy `oferta_card.dart` solo muestra texto.
  Como `latitud`/`longitud` ya están en el schema, un botón "Cómo llegar" que
  abra Google/Apple Maps sería una mejora natural una vez que el texto ya
  esté visible en todas las pantallas — pero es un paso aparte, no hace falta
  para cerrar esta historia.
