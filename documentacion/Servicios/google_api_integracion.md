# Integración Google Routes API — Tienda Bolsillo

## ¿Para qué se usa?

Cuando un proveedor crea una oferta en respuesta a una solicitud de un cliente, el sistema
necesita calcular la **distancia entre el local del proveedor y la ubicación del cliente**.
Esta distancia se usa para ordenar y recomendar ofertas al cliente (algoritmo 70% precio +
30% distancia).

---

## Flujo completo

```mermaid
flowchart TD
    A[Proveedor crea oferta\nPOST /api/offers/] --> B[offer_service.py\ncreate_offer]
    B --> C[_calculate_and_assign_distance]
    C --> D{¿Hay API Key\nconfigurada?}

    D -- No --> E[Haversine fallback\ndistance.py]
    D -- Sí --> F[maps_client.py\nget_road_distance_km]

    F --> G[POST routes.googleapis.com\n/directions/v2:computeRoutes]
    G --> H{¿Respuesta OK?}

    H -- Sí --> I[distancia por carretera\nmodo DRIVE en km]
    H -- No --> E

    I --> J[oferta.distancia_conduccion_km\nmodo = google_driving]
    E --> K[oferta.distancia_conduccion_km\nmodo = haversine]

    J --> L[DB commit]
    K --> L
```

---

## Prioridad de cálculo

| Prioridad | Método | Campo `modo_calculo_distancia` | Descripción |
|---|---|---|---|
| 1 | Google Routes API | `google_driving` | Distancia real por calles en vehículo |
| 2 | Haversine (fallback) | `haversine` | Distancia en línea recta |

El fallback a Haversine ocurre cuando:
- No hay `google_maps_api_key` en config
- La Routes API devuelve error o no encuentra ruta
- Las coordenadas de origen y destino están en continentes distintos o muy alejadas entre sí (por ejemplo, cliente en USA y proveedor en Ecuador) — Google Routes no encuentra ruta terrestre y devuelve respuesta vacía `{}`, por lo que el sistema usa Haversine automáticamente

> **Nota:** Haversine en distancias muy extensas sigue siendo útil como valor referencial, pero en producción esto indica coordenadas incorrectas (datos de prueba, GPS no disponible, etc.). En uso real, cliente y proveedor siempre estarán en la misma zona geográfica y Google Routes calculará la ruta correctamente.

---

## Arquitectura de archivos

```
src/backend/tdservice/src/tdservice/
│
├── config.json                          ← API key almacenada aquí
│     "google_maps_api_key": "AIza..."
│
├── app/
│   ├── core/
│   │   └── config.py                   ← Lee config.json + override con GOOGLE_MAPS_API_KEY env
│   │
│   ├── services/
│   │   └── offer_service.py            ← Orquesta el cálculo (_calculate_and_assign_distance)
│   │
│   └── utils/
│       ├── maps_client.py              ← Cliente HTTP para Google Routes API
│       └── distance.py                 ← Implementación Haversine (fallback)
```

---

## Detalle: maps_client.py

Usa la **Google Routes API v2** (`computeRoutes`), que reemplazó a la legacy Distance Matrix API.

### Request

```
POST https://routes.googleapis.com/directions/v2:computeRoutes
Headers:
  X-Goog-Api-Key: <api_key>
  X-Goog-FieldMask: routes.distanceMeters
Body:
{
  "origin":      { "location": { "latLng": { "latitude": lat1, "longitude": lon1 } } },
  "destination": { "location": { "latLng": { "latitude": lat2, "longitude": lon2 } } },
  "travelMode": "DRIVE"
}
```

### Response

```json
{
  "routes": [
    { "distanceMeters": 4823 }
  ]
}
```

### Conversión

```
distanceMeters / 1000 → km (redondeado a 3 decimales)
```

---

## Coordenadas usadas

```mermaid
sequenceDiagram
    participant OS as offer_service.py
    participant DB as Base de datos
    participant MC as maps_client.py
    participant G as Google Routes API

    OS->>DB: db.get(Solicitud, oferta.solicitud_id)
    DB-->>OS: solicitud.latitud / solicitud.longitud (cliente)

    OS->>DB: oferta.local.direcciones (proveedor)
    DB-->>OS: direccion.latitud / direccion.longitud (proveedor)

    OS->>MC: get_road_distance_km(cliente_lat, cliente_lon, proveedor_lat, proveedor_lon)
    MC->>G: POST computeRoutes
    G-->>MC: distanceMeters
    MC-->>OS: km (float)
```

**Origen** = ubicación del cliente (de `Solicitud.latitud/longitud`)  
**Destino** = dirección del local del proveedor (`Direccion.latitud/longitud`)

#### ¿Qué dirección del local se usa como referencia?

El sistema aplica esta prioridad para seleccionar la dirección del local (`_get_active_local_address`):

1. **Dirección principal activa** — `es_principal = true` y `estado = ACTIVO`
2. **Cualquier dirección activa** — si no hay principal, la primera con `estado = ACTIVO`
3. **Sin distancia** — si el local no tiene ninguna dirección activa, no se calcula

```
Local / Sucursal del proveedor
 └── direcciones[]
       ├── es_principal=true,  estado=ACTIVO   ← usa esta (prioridad 1)
       ├── es_principal=false, estado=ACTIVO   ← fallback  (prioridad 2)
       └── es_principal=false, estado=INACTIVO ← ignorada
```

> Si el proveedor tiene varias sucursales, la distancia se calcula desde el local asociado a la oferta, usando su dirección principal activa como punto de referencia.

---

## Algoritmo de ordenamiento de ofertas

Una vez calculada la distancia, las ofertas se ordenan con este score:

```
score = (precio_normalizado × 0.7) + (distancia_normalizada × 0.3)
```

La normalización es **min-max** sobre el conjunto de ofertas de esa solicitud.
Menor score = mejor oferta (más barata y más cercana).

```mermaid
graph LR
    A[Precio mínimo de la oferta] -->|peso 70%| C[Score ponderado]
    B[Distancia al cliente] -->|peso 30%| C
    C --> D[Ordenar ascendente]
    D --> E[Oferta recomendada]
```

---

## Configuración

### Dónde va la API Key

**Desarrollo local** — `src/backend/tdservice/.env.local`:
```env
GOOGLE_MAPS_API_KEY=AIza...
```

**Producción** — `src/backend/tdservice/src/tdservice/config.json`:
```json
{
  "google_maps_api_key": "AIza..."
}
```

> La variable de entorno tiene prioridad sobre config.json si ambas están definidas.

### APIs que deben estar habilitadas en Google Cloud Console

| API | Requerida para |
|---|---|
| **Routes API** | Cálculo de distancia por carretera |

> La legacy **Distance Matrix API** ya NO se usa — fue reemplazada por Routes API.

---

## Pricing Routes API (SKU Essentials — abril 2025)

| Requests/mes | Costo por 1,000 |
|---|---|
| 0 – 10,000 | **Gratis** |
| 10,001 – 100,000 | $5.00 USD |
| 100,001 – 500,000 | $4.00 USD |
| 500,001 – 1,000,000 | $3.00 USD |

Cada creación de oferta consume **1 request**. El crédito de $200/mes fue eliminado en marzo 2025.

---

## Logs esperados en producción

| Nivel | Mensaje | Significado |
|---|---|---|
| `INFO` | `Routes API: origen=(...) destino=(...) → X.XXX km` | Cálculo exitoso con Google |
| `WARNING` | `Google Maps no disponible, usando fallback Haversine` | Se usó línea recta |
| `WARNING` | `Google Routes API falló: ...` | Error HTTP o de red |
| `WARNING` | `api_key está vacía, abortando` | Falta configurar la key |
