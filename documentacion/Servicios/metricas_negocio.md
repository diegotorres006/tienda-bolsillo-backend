# Métricas de Negocio — Tienda Bolsillo

## ¿Para qué se usa?

Expone, vía API, indicadores de desempeño por negocio (proveedor) registrado en la
plataforma, para que soporte/negocio pueda identificar proveedores con bajo
rendimiento y ofrecerles campañas de marketing o servicios que mejoren sus
ingresos. Pensado para ser consumido desde una webapp externa (fuera de la app
Flutter), no tiene UI propia en este repositorio.

---

## Endpoints

| Método | Ruta | Descripción |
|---|---|---|
| `GET` | `/api/metrics/negocios/{proveedor_id}` | Métricas de un negocio puntual |
| `GET` | `/api/metrics/negocios` | Ranking paginado de todos los negocios |

**Query params (ambos endpoints):** `fecha_desde`, `fecha_hasta` (formato `YYYY-MM-DD`, opcionales).
**Query params (solo ranking):** `page` (default 1), `limit` (default 20, máximo 100).

**Permiso requerido:** `metricas:LISTAR`. Hoy lo tienen los roles `ANALISTA_NEGOCIO` y
`AUDITOR_SEGURIDAD` (ver matriz completa en `app/core/permissions.py`).

---

## Ancla temporal: una sola, `Oferta.created_at`

Todos los campos de la respuesta se filtran por la misma fecha: cuándo el
proveedor **creó la oferta**, no cuándo se pagó o se entregó. Se eligió esta
ancla porque es la única fecha que existe siempre, incluso en ofertas que
nunca se convirtieron en venta — y esas ofertas "perdidas" son necesarias para
poder calcular una tasa de conversión real (si solo se contaran las ventas
completadas, no habría denominador).

Consecuencia práctica: si consultas "enero 2026", una venta cuya oferta se
creó en enero pero se entregó en febrero **sí** se cuenta en `ventas_completadas`
de enero; una oferta creada en diciembre que se paga en enero **no** se cuenta
en enero.

```mermaid
flowchart LR
    P[Proveedor] -->|1..N| O[Oferta\ncreated_at ← ancla del rango]
    O -->|solicitud_id| S[Solicitud\ncreated_at]
    O -.->|orden_id, LEFT JOIN| T[Transacción\nmonto_total]
    T -.->|transaccion_id, LEFT JOIN\nsolo si estado_entrega=COMPLETADA| E[Entrega\nmetodo_entrega, fecha_despacho,\nfecha_entrega]
```

Las líneas punteadas son `LEFT JOIN`: una oferta que nunca se convirtió en
venta simplemente no tiene fila de `Transaccion`/`Entrega`, y aporta `0`/`NULL`
en las columnas que dependen de ellas, sin desaparecer del conteo de ofertas.

---

## Qué mide cada campo

| Campo | Qué mide | Fuente / fórmula | Si no hay datos |
|---|---|---|---|
| `total_ofertas_creadas` | Cuántas ofertas envió el negocio en el rango, se hayan vendido o no | `COUNT(Oferta.id)` | `0` |
| `tiempo_respuesta_promedio_segundos` | Qué tan rápido oferta el negocio después de publicada la solicitud (en un marketplace inverso, quien responde más lento pierde frente a la competencia) | `AVG(Oferta.created_at − Solicitud.created_at)` | `None` |
| `ventas_completadas` | Cuántas de esas ofertas terminaron en una entrega con `estado_entrega = COMPLETADA` | `COUNT(Entrega.id)` (vía el LEFT JOIN) | `0` |
| `tasa_conversion_ofertas` | Qué proporción de las ofertas enviadas se convierten en venta — negocios con tasa baja necesitan ayuda con precio/descripción, no más tráfico | `ventas_completadas / total_ofertas_creadas` | `None` si no hubo ofertas |
| `tiempo_ciclo_promedio_segundos` | Cuánto dura el ciclo completo de una venta, desde que se publica la solicitud hasta que se entrega | `AVG(Entrega.fecha_entrega − Solicitud.created_at)`, solo ventas completadas | `None` |
| `pedidos_retiro_local` | Ventas completadas con retiro en el local | `COUNT` con `metodo_entrega = EN_LOCAL` | `0` |
| `pedidos_domicilio` | Ventas completadas con entrega a domicilio | `COUNT` con `metodo_entrega != EN_LOCAL` (`PROPIO`/`COURIER`) | `0` |
| `ingresos_totales` | Dinero generado por las ventas completadas del rango | `SUM(Transaccion.monto_total)`, solo ventas completadas | `0` |
| `ticket_promedio` | Monto promedio por venta | `ingresos_totales / ventas_completadas` | `None` si no hay ventas |
| `entregas_domicilio_evaluadas` | Cuántas entregas a domicilio completadas tienen datos suficientes para evaluar si cumplieron el tiempo prometido | Entregas con `metodo_entrega != EN_LOCAL`, `estado_entrega = COMPLETADA`, `fecha_despacho`, `fecha_entrega` y `Oferta.tiempo_envio_domicilio_minutos` todos no nulos | `0` |
| `tasa_cumplimiento_tiempos_envio` | Qué proporción de esas entregas llegó dentro del tiempo prometido — negocios que incumplen sistemáticamente tienden a tener peor conversión futura | Cumple si `(fecha_entrega − fecha_despacho)` en minutos `≤ tiempo_envio_domicilio_minutos` (prometido en la oferta) | `None` si no hay entregas evaluables |

Los campos `Optional` (`None`) representan explícitamente "no hay datos suficientes para
calcular esto", nunca se devuelve `0` como sustituto de "sin datos" cuando el
cálculo implicaría una división por cero.

---

## Ejemplo de respuesta

```json
{
  "proveedor_id": 42,
  "nombre_comercial": "Panadería Don Pepe",
  "total_ofertas_creadas": 30,
  "tiempo_respuesta_promedio_segundos": 720.0,
  "ventas_completadas": 18,
  "tasa_conversion_ofertas": 0.6,
  "tiempo_ciclo_promedio_segundos": 9800.5,
  "pedidos_retiro_local": 10,
  "pedidos_domicilio": 8,
  "ingresos_totales": 540.0,
  "ticket_promedio": 30.0,
  "entregas_domicilio_evaluadas": 8,
  "tasa_cumplimiento_tiempos_envio": 0.75
}
```

El endpoint de ranking (`GET /api/metrics/negocios`) devuelve una página de
objetos con esta misma forma, envuelta en `{ items, page, limit, total, total_pages }`.
Un negocio sin ninguna oferta en el rango **sí aparece** en el listado, con
`total_ofertas_creadas = 0` y el resto de campos en `0`/`None` — no desaparece.

---

## Archivos involucrados

```
app/repository/metrics_repository.py   ← queries agregadas (SQLAlchemy, sin triggers ni SQL crudo)
app/services/metrics_service.py        ← calcula los ratios derivados (conversión, ticket, SLA)
app/schemas/response/metrics.py        ← forma de la respuesta HTTP
app/api/v1/metrics.py                  ← endpoints, protegidos con permiso metricas:LISTAR
app/core/permissions.py                ← matriz de roles/permisos (quién puede ver métricas)
```

## Decisiones de diseño

- **Sin triggers ni stored procedures.** Todo se calcula on-demand con queries
  agregadas de SQLAlchemy, consistente con el resto del backend (0 triggers/SPs
  de negocio en las migraciones del proyecto). Evolucionar a una tabla resumen
  precalculada (con un job periódico) queda como mejora futura si el volumen
  de datos lo justifica.
- **"Venta completada" = `Entrega.estado_entrega == COMPLETADA`.** No se usa
  `Solicitud.estado` ni `Transaccion.estado` para esto, para evitar depender de
  tres señales de estado que no están garantizadas a cambiar atómicamente juntas.
