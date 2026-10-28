# Radio de búsqueda y descubrimiento — historias pendientes

> Backlog abierto el 2026-08-18 desde la rama `feat/implementar-radio-busqueda-cliente`.
> Surgieron del diagnóstico de por qué `radio_busqueda_km` existía desde el principio
> pero no aparecía en ninguna cláusula `WHERE`.

## Lo que ya se cerró

| Historia | Dónde quedó |
|---|---|
| El radio filtra el listado del proveedor, no solo el aviso | migración 080, `proveedor_cercania_repository`, `request_repository.get_filtered_requests` |
| Ofertar fuera del radio (o sobre un pedido muerto) se rechaza en el servidor | `offer_service._validate_solicitud_ofertable` |
| Los apagados del proveedor apagan de verdad | `proveedor_cercania_repository._locales_que_reciben` |
| Republicar devuelve el pedido a su radio inicial | `request_service.republicar_solicitud` |
| Descubrimiento progresivo 5→15 km, parametrizable desde el admin | migración 081, `jobs/ampliacion_radio_job.py` |
| HU-3 — mover la ubicación (o cambiar la categoría) de un pedido publicado avisa igual que publicarlo, y retira las ofertas que quedaron fuera de alcance | `request_service.update_request`, `_retirar_ofertas_fuera_de_cobertura`, notificación `OFFER_RETRACTED` |
| HU-5 — un solo lugar define el radio por defecto | `Solicitud.RADIO_BUSQUEDA_DEFECTO_KM`, reusada por el repositorio y el servicio; doc del endpoint corregida a 0.5–500 |
| HU-8 — editar una oferta verifica que el pedido siga vivo | `offer_service._assert_solicitud_viva`, llamado desde `create_offer` y `update_offer` |
| HU-9 — republicar vuelve al radio con el que se publicó el pedido, no al del sistema | migración 082, `solicitudes.radio_busqueda_inicial_km`, `request_service.republicar_solicitud` |
| HU-10 — el aviso de ampliación sale del registro de envíos, no de la geometría | migración 083, tabla `solicitudes_proveedores_avisados`, `_task_new_request_to_providers` |

Colateral: el bounding box usaba 111.32 km/grado contra un haversine de 111.195 y recortaba
el 0.11% exterior del radio. Corregido para derivar del mismo radio terrestre.

---

## HU-7 — El proveedor elige desde qué local oferta

**Prioridad: media.**

### Por qué existe

El endpoint sobrescribe el local con el primero de la lista:

```python
offer_data.local_id = current_user.proveedor.locales[0].id   # api/v1/offers.py
```

`locales[0]` es arbitrario. Para un proveedor con varias sucursales eso significa que
`distancia_conduccion_km` y el origen de entrega pueden corresponder a la matriz aunque quien
atienda sea la sucursal de la esquina — y el cliente ve una distancia que no es la real.

Es lo que obligó a que la validación de radio al ofertar mire *cualquier* local del proveedor
en vez del que oferta: con `locales[0]` fijo, exigir que fuera ese dejaría sin poder ofertar a
la cadena con matriz lejos y sucursal cerca.

### Historia de Usuario

**Como** proveedor con más de un local, **quiero** elegir desde cuál atiendo cada pedido,
**para** que el cliente vea la distancia y el punto de entrega reales y no los de una matriz
que no le va a llevar nada.

```gherkin
Escenario: Elegir el local al ofertar
  Dado que tengo matriz y sucursal
  Cuando armo una oferta
  Entonces puedo elegir desde qué local la hago
  Y la distancia mostrada al cliente corresponde a ese local

Escenario: Un solo local no pregunta nada
  Dado que tengo un único local
  Cuando armo una oferta
  Entonces se usa ese local sin preguntarme

Escenario: Solo locales que reciben pedidos
  Dado que tengo un local con la recepción apagada
  Cuando elijo desde dónde ofertar
  Entonces ese local no aparece entre las opciones

Escenario: El local elegido debe alcanzar el pedido
  Cuando elijo un local que está fuera del radio del pedido
  Entonces el servidor rechaza la oferta
```

### Notas

- Al cerrarse, la validación de radio de `_validate_solicitud_ofertable` puede volver a ser
  contra el local que oferta, que es lo coherente.
- Toca Flutter: hoy no hay selector de local en el armado de la oferta.

---

## Replanteo pendiente — el radio elegible por el cliente

La rama se llama `feat/implementar-radio-busqueda-cliente` y esa historia **nunca se hizo**:
el cliente sigue sin elegir ni ver el radio antes de publicar.

La lectura actual es que el descubrimiento progresivo la reemplazó. Pedirle al cliente que
fije un radio compite con un mecanismo que se abre solo de 5 a 15 km en 25 minutos: cualquier
número que elija queda superado en media hora.

Lo que sí sigue en pie de esa idea es **mostrarle** que la búsqueda se está ensanchando —
información, no un control. Conviene decidir eso antes de escribir nada, y renombrar la rama
si se descarta.

---

## Pendientes operativos

- Las migraciones **078 a 083** corrieron solo en la base local de prueba
  (`./test/localserver.sh`), no en la real. HU-3, HU-5 y HU-8 no agregan ninguna; HU-9 agrega
  la **082** (columna nullable, sin backfill) y HU-10 la **083** (tabla nueva + backfill
  geométrico de los pedidos ACTIVO).
- El bloque de HU-3, HU-5, HU-8, HU-9 y HU-10 está **sin commitear**, sobre la rama
  `feat/implementar-filtro-recepcion-ofertas-negocio`, cuyo nombre ya no describe lo que
  contiene.

### Decisiones de HU-9 y HU-10, por si se revisan

- El backfill de la 083 siembra los pedidos vivos con quien hoy cae dentro del radio. Evita
  una tanda de avisos repetidos al desplegar, a cambio de que en esos pedidos el hueco
  sobreviva: se cierra recién con los publicados después de la migración. Decidido así a
  propósito.
- Republicar **borra** el historial de avisados del pedido. Sin eso, un republicado no le
  sonaría a nadie, porque todos figurarían ya avisados de la vuelta anterior.
- Un `radio_busqueda_km` explícito en una **edición** pasa a ser el radio de origen. Hoy es
  teórico: la app nunca envía el campo.
- La 082 no hace backfill. De los pedidos anteriores no consta con qué radio se publicaron
  (era el parámetro vigente ese día), así que NULL significa "no consta" y republicar cae al
  parámetro — exactamente lo que hacía antes.

### Decisiones que HU-3 dejó tomadas, por si se revisan

- Se retiran solo las ofertas `ACTIVO`: mientras la solicitud sigue `ACTIVO` no puede haber
  ninguna adjudicada, porque elegirla la pasa a `ACEPTADA` y editar exige `ACTIVO`.
- Cambiar la **categoría** avisa pero no retira ofertas: la validación de ofertar mira radio y
  estado, no categoría, así que la oferta existente sigue siendo cumplible.
- Al cliente no se le dice cuántas ofertas se retiraron; solo ve la lista actualizada. Si se
  quiere el aviso explícito, es una historia aparte.
