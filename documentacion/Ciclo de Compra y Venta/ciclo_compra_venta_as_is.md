# Ciclo de Compra y Venta Cliente ↔ Proveedor — AS-IS

> **Qué es este documento:** el recorrido completo del pedido *tal como está implementado hoy*, con sus relojes, sus salidas y lo que queda pendiente. Describe lo que hace el código, no lo que debería hacer.

**Actualizado:** 2026-08-06 · **Base:** `main` tras el refactor del ciclo (migraciones 053–064)
**Reemplaza** la versión del 2026-08-05, que describía el ciclo anterior al refactor.

> ⚠️ Los diagramas de [Bloque 2](../Bloque%202%20-%20Solicitudes%20y%20Ofertas/solicitudes_ofertas_flow.md) y [Bloque 3](../Bloque%203%20-%20Pagos%20y%20Transacciones/flujo_pagos_transacciones.md) siguen desactualizados: usan estados que ya no existen, el prefijo `/v1/` y endpoints inexistentes. **Este documento es la referencia vigente.**

---

## 1. La idea que ordena todo el ciclo

Cada espera tiene **dueño, reloj y una salida por defecto**. Ninguna acción queda esperando indefinidamente a que alguien se acuerde, y ningún estado es terminal sin una ruta de salida.

Eso se traduce en tres reglas que explican casi todas las decisiones del código:

1. **Reversible hasta el compromiso.** Aceptar una oferta no mata a las demás: las congela. Solo al verificarse el pago la adjudicación deja de poder deshacerse.
2. **El valor se mueve contra evidencia.** La entrega se cierra con el código que el cliente muestra, no con un botón de confianza.
3. **Todo estado tiene salida.** Reclamos, reembolsos y pagos trabados terminan en la mesa de ayuda, nunca en el limbo.

---

## 2. Actores y superficies

| Actor | Rol | Pestañas |
|---|---|---|
| **Cliente final** | Publica, compara, elige entrega, paga y recibe | Inicio · Pide · **Paga** · Recibe |
| **Proveedor** | Cotiza, confirma, cobra, prepara, entrega | Inicio · **Oferta** · Cobra · Entrega |
| **Mesa de ayuda** | Resuelve lo que las partes no pueden | Perfil admin → *Mesa de ayuda* |

Ese tercer actor es nuevo: existe porque hay desenlaces —reclamos, pagos trabados— que ninguna de las dos partes puede cerrar sola.

**Cuentas de sucursal (Fase 2 / HU-2a):** un Proveedor "dueño" puede invitar a una sucursal a operar con su propio correo y contraseña (`Usuario.local_operado_id`), sin ser una cuenta de empleado — no hay gestión de horarios ni nómina, solo delegación de acceso a un local. La sesión de una sucursal ve y oferta en nombre de la misma red (misma suscripción, mismo cumplimiento), pero "Mis ofertas" le filtra solo lo que su propio local generó. El dueño invita, revoca (un clic, invalida la sesión de inmediato) y resetea la contraseña desde *Perfil → Gestión de sucursales*.

---

## 3. Los relojes

Todos parametrizables en `parametros_sistema`, sin desplegar.

| Reloj | Espera a | Defecto | Al vencer |
|---|---|---|---|
| `reserva_sla_confirmacion_minutos` | El proveedor confirma el pedido | 15 min | La oferta vuelve a `ACTIVO` y el cliente recupera las demás |
| `reserva_ventana_pago_minutos` | El cliente paga | 60 min | Se libera la reserva y se descongelan las competidoras |
| `reserva_aviso_previo_minutos` | — | 15 min | Aviso al cliente antes de perder la reserva |
| `pago_sla_validacion_horas` | El proveedor valida el comprobante | 24 h | **Escala a soporte** (no cancela: el dinero ya se transfirió) |
| `entrega_ventana_disputa_horas` | El cliente reclama tras una entrega probada | 48 h | El pedido se cierra solo |
| `entrega_ventana_sin_prueba_horas` | El cliente confirma una entrega sin código | 96 h | **Escala a reclamo** (nadie probó nada) |
| `calificacion_ventana_revelacion_dias` | La contraparte califica | 7 días | Las calificaciones se publican igual |
| `descubrimiento_minutos_sin_ofertas` | Que alguien oferte | 5 min | Se amplía el radio y se notifica a la franja que recién entra |

Otros parámetros: `pago_intentos_max` (3), `radio_busqueda_km` (5), `descubrimiento_ampliacion_radio_km` (2), `descubrimiento_radio_maximo_km` (15), `comision_plataforma_porcentaje` (**0**).

El descubrimiento es progresivo: el pedido arranca en 5 km y se abre de a 2 km cada 5 minutos hasta 15 km (migración 081). Los cuatro parámetros son editables desde el perfil de administrador, sin deploy.

---

## 4. Máquina de estados

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000'}}}%%
stateDiagram-v2
    direction LR

    state "Oferta" as SO {
        [*] --> O_ACTIVO : el proveedor oferta
        O_ACTIVO --> O_RESERVADA : el cliente la elige
        O_ACTIVO --> O_EN_ESPERA : perdió, pero recuperable
        O_EN_ESPERA --> O_ACTIVO : la reserva se liberó
        O_EN_ESPERA --> O_INACTIVO : pago verificado (terminal)
        O_RESERVADA --> O_ACEPTADA : el proveedor confirma
        O_RESERVADA --> O_ACTIVO : no confirmó a tiempo
        O_RESERVADA --> O_CANCELADA : el proveedor rechaza
        O_ACEPTADA --> O_EN_PROCESO : pago verificado
        O_ACEPTADA --> O_ACTIVO : no pagó a tiempo
        O_EN_PROCESO --> O_COMPLETADA : pedido cerrado
    }

    state "Entrega" as SE {
        [*] --> E_EN_PREPARACION : se crea al verificar el pago
        E_EN_PREPARACION --> E_LISTO_PARA_RETIRO
        E_EN_PREPARACION --> E_EN_CAMINO
        E_LISTO_PARA_RETIRO --> E_ENTREGADA : con el código del cliente
        E_EN_CAMINO --> E_ENTREGADA
        E_ENTREGADA --> E_COMPLETADA : venció la ventana de reclamo
        E_ENTREGADA --> E_EN_DISPUTA : el cliente reclama
        E_EN_DISPUTA --> E_COMPLETADA : soporte, a favor del negocio
        E_EN_DISPUTA --> E_CANCELADA : soporte, a favor del cliente
    }

    state "Custodia del dinero" as SC {
        [*] --> C_SIN_CUSTODIA : pago directo entre las partes
        [*] --> C_RETENIDO : cobra la plataforma (aún sin pasarela)
        C_RETENIDO --> C_LIBERADO : entrega cerrada
        C_RETENIDO --> C_REEMBOLSADO : reclamo a favor del cliente
    }
```

**Distinciones que no son obvias:**

- `EN_ESPERA` es **reversible**; `INACTIVO` es terminal. Una oferta congelada vuelve a competir si la reserva se cae.
- `RESERVADA` = el cliente eligió, falta el negocio. `ACEPTADA` = el negocio se comprometió, falta el pago.
- `ENTREGADA` ≠ `COMPLETADA`: la primera es "llegó a sus manos", la segunda es "ya no se puede reclamar".
- La custodia es un **eje aparte** del estado del pago: un pago `VERIFICADO` puede tener el dinero en la plataforma o no haber pasado nunca por ella.

---

## 5. Recorrido del cliente

**1 · Publica** — foto obligatoria, categoría, descripción, dirección, ubicación y radio. Si nadie oferta en 12 h, el sistema **amplía el radio solo** (hasta 2 veces) y avisa a más negocios. Si aun así expira, se lo notifica y puede **republicar en un toque**.

**2 · Compara** — ofertas ordenadas por **60% precio · 25% distancia · 15% cumplimiento**. Cada una muestra la calificación del negocio y su **porcentaje de pedidos cumplidos** (oculto mientras no tenga 5 pedidos con desenlace). Si el proveedor adjuntó proforma en PDF, puede **abrirla y leerla** (visor embebido, no solo un indicador); si adjuntó una descripción libre, la ve directamente en la tarjeta de la oferta. Ninguna de las dos participa en el cálculo del monto — eso siempre sale del precio estructurado.

**3 · Elige** — selecciona modalidad de entrega y acepta. Las demás ofertas **quedan congeladas, no descartadas**.

**4 · Espera o paga** — si el negocio acepta pedidos automáticamente, paga en el mismo paso. Si confirma a mano, el panel **no le pide el comprobante**: cierra explicando que el negocio debe confirmar, y el pago aparece después en **Paga** con su cuenta regresiva.

**5 · Si le rechazan el comprobante** — recibe **el motivo concreto** (ilegible, monto no coincide, no acreditado, referencia duplicada u otro con detalle) y puede reenviar. Hasta 3 comprobantes; al agotarlos el caso va a soporte.

**6 · Recibe** — sigue el estado en vivo y **muestra su código de 6 dígitos** al recibir. Puede confirmar por su cuenta o dejar que se cierre solo a las 48 h. Si algo salió mal, **reporta un problema** y el cierre se congela.

**7 · Califica** — su nota queda **oculta hasta que el negocio también califique** (o a los 7 días).

---

## 6. Recorrido del proveedor

**1 · Ve pedidos** que hacen match con sus categorías y radio. Puede descartarlos de su lista. Si dos locales de la misma red están en rango del mismo pedido, el primero que abre el formulario de oferta lo reclama por 15 minutos (`reclamada_por_local_id`), para que el otro local no compita consigo mismo — el reclamo se libera solo si expira sin enviarse la oferta. Desde ese mismo formulario, cualquier miembro de la red puede abrir las **notas internas** del pedido (Fase 3 / HU-2b) — un hilo de coordinación visible solo para el dueño y sus sucursales, para preguntar "¿alguien tiene esto?" antes de decidir si ofertar. No es un prerequisito: se puede ofertar sin haber escrito ni leído nada ahí. Si el local no tiene el producto, puede **trasladar** el pedido a otro local de su red (Fase 4 / HU-2c) en vez de descartarlo: no es "avisar y ya" — el destino tiene 10 minutos para confirmarlo (`ack`) antes de que la Solicitud pase a su bandeja normal. Si nadie confirma, el sistema lo escala solo al siguiente local de la cadena de escalamiento del proveedor (editable por el dueño desde *Gestión de sucursales*; por defecto, alta de sucursales + matriz al final), saltando los locales con la recepción apagada, hasta un destino final garantizado (`SIN_ATENDER`, con aviso explícito a la matriz de que necesita intervención manual). El traslado también aplica a una **oferta ya enviada** (no solo a la solicitud sin ofertar): mientras siga en estado ACTIVO, se puede trasladar igual, y recién al confirmarse (`ack`) el destino pasa a ser el local que la atiende — el cliente ve exactamente la misma oferta, solo cambia quién la despacha. Justo antes de enviar la oferta, el reclamo se revalida una vez más: si expiró mientras se llenaba el formulario, se ofrece reclamar de nuevo en vez de perder lo escrito.

**2 · Oferta** — precio total o desglose línea por línea, modalidades de entrega, métodos de pago y mensaje. Como evidencia, el proveedor adjunta al menos uno de tres mecanismos, acumulables: foto, proforma en PDF (negocios con facturación formal) o una descripción libre de lo que ofrece (negocios sin proforma). El precio que se cobra siempre es el del campo estructurado — la proforma y la descripción son solo respaldo documental, nunca fuente de cálculo.

**3 · Confirma** — si tiene *Confirmar pedidos manualmente* activo, el pedido reservado le aparece **arriba de su pestaña "Oferta" con cuenta regresiva** y dos botones. Si no confirma en 15 min, lo pierde.

**4 · Cobra** — revisa el comprobante y aprueba o **rechaza indicando el motivo**. Tiene 24 h; si lo deja vencer, el caso escala a soporte.

**5 · Prepara y entrega** — marca *listo para retiro* o *en camino*, y cierra la entrega **ingresando el código que el cliente le muestra**. Sin código puede registrarla igual, pero explicando por qué: esa entrega **no se cierra sola**.

**6 · Ve su cumplimiento** — en su perfil, con el desglose de qué se lo baja (pedidos no confirmados, entregas canceladas, reclamos perdidos) y la advertencia de que define el orden de sus ofertas.

---

## 7. Mesa de ayuda

Perfil admin → *Mesa de ayuda*. Permiso `mesa_ayuda` de la matriz CLAD.

| Caso | Salidas |
|---|---|
| **Reclamo de entrega** | A favor del cliente (entrega cancelada + devolución registrada) · A favor del negocio (pedido cerrado) |
| **Devolución pendiente** | Confirmar que el negocio ya devolvió |
| **Pago trabado** | Pago reconocido · Liberar el pedido · Dar un intento más |

**Por qué soporte no puede "dar por pagado" unilateralmente:** la transferencia es de banco a banco y la plataforma **no ve la cuenta del proveedor**. Registra lo que el negocio reconoció, no declara que el dinero llegó. Con escrow (pendiente) esa acción pasará a ser verificable.

---

## 8. Automatismos

| Job | Frecuencia | Qué hace |
|---|---|---|
| Reservas | 1 min | Expira confirmaciones y ventanas de pago, avisa antes de vencer, cierra entregas probadas, escala entregas sin confirmar, escala comprobantes sin revisar, revela calificaciones |
| Solicitudes | Nocturno | Amplía radios sin ofertas y expira solicitudes |
| Recordatorios de entrega | Configurable | Recuerda a proveedor y cliente |
| Chats / notificaciones / llamadas | Varias | Limpieza y barridos |
| Escalamiento de traspasos | 1 min | Expira traspasos sin `ack` y los reproprone al siguiente local de la cadena, o cancela si el pedido ya se resolvió por otro camino (Fase 4) |

---

## 9. Sincronización en tiempo real

**Normativa vigente:** notificaciones, nav bars, contadores y las pantallas de Chats, Oferta, Paga, Cobra, Recibe y Entrega deben reflejar los cambios **en tiempo real**.

Se cumple empujando eventos `pedido_actualizado` por el **WebSocket que el chat ya mantiene abierto**, con FCM como respaldo y un poll de red de seguridad. Cubre las transiciones del ciclo: crear y editar ofertas y pedidos, reservar, confirmar, pagar, validar, anular, mover y confirmar entregas, disputas y liberaciones.

**Límite conocido:** con la app en foreground es instantáneo; en background depende del push, y el estado se corrige al reanudar.

---

## 10. Lo que falta

| Pendiente | Estado |
|---|---|
| **Cobro por Deuna** (HU-3.4) | 🔒 Espera validación legal de custodia de fondos y confirmación de webhook, API de reembolso y split payment |
| **Liberación y payout al proveedor** (E4) | 🔒 Lo mismo |
| **Reembolso ejecutable** | ⚠️ Se registra la obligación; ejecutarla requiere custodia |
| **Comisión** | ⚠️ Calculada y auditable, en **0%** hasta que se defina |
| **Detalle de pedidos no confirmados** | El proveedor ve *cuántos*, no *cuáles* |
| **Rotar credenciales QA de Deuna** | Están en el historial de git |
| **Paridad de cuentas de sucursal en el resto de endpoints** | Categorías, pagos, transacciones, métricas, streaming y `/requests` ya resuelven al dueño de la red vía `get_provider`/`proveedor_operado` (Fase 2); pantallas de proveedor que llaman otros endpoints y no pasaron por ese chokepoint no están auditadas una por una |
| **Notas internas en tiempo real mientras el panel está abierto** | La campana de notificaciones sí es en tiempo real (reutiliza el WS que ya tiene `notificacion_nueva`); el panel de notas en sí no escucha ese WS — hay que cerrarlo y reabrirlo para ver una nota nueva de otra sucursal |
| **Tocar la notificación de nota interna no abre el hilo** | Llega el push y la campana, pero `INTERNAL_NOTE_ADDED` no está en el switch de `navigateFromNotificationData` — hay que entrar manualmente a la solicitud |
| **Tocar la notificación de traslado no abre la bandeja** | `TRANSFER_PROPOSED`/`TRANSFER_RESOLVED`/`TRANSFER_UNATTENDED` tampoco están en el switch de `navigateFromNotificationData`, mismo caso que las notas internas |
| **Tocar una notificación push de nota/traslado no engancha el resync en background** (`_syncSignalsForType`) | La campana ya es en tiempo real; falta enganchar `INTERNAL_NOTE_ADDED`/`TRANSFER_*` a la resincronización que corre al reanudar la app desde background, como sí tienen `NEW_OFFER`, `REQUEST_UPDATED`, etc. |
| **Cerrar la memoria de HU-7** | `hu7-local-selector-arquitectura-pendiente` sigue describiendo como "sin decidir" una pregunta que la Fase 2 ya resolvió e implementó (login propio bajo el mismo Proveedor) |

---

## 11. Dónde mirar en el código

| Tema | Archivo |
|---|---|
| Reservas, relojes, descubrimiento | `services/request_service.py` |
| Ofertas y ranking | `services/offer_service.py` |
| Pagos, custodia, comisión, escalamiento | `services/transaccion_service.py` |
| Entrega, prueba, disputas | `services/entrega_service.py` |
| Eventos en tiempo real | `services/realtime_service.py` |
| Cola de soporte | `api/v1/soporte.py` |
| Estados y conjuntos | `models/enums.py` |
