# Bloque 2 - Solicitudes y Ofertas (Marketplace)

> ## ⚠️ DOCUMENTO OBSOLETO
>
> Describe el ciclo anterior al refactor de compra-venta: usa estados que ya
> no existen, el prefijo `/v1/` (la API real es `/api/...`) y endpoints
> inexistentes. **No usar como referencia.**
>
> Vigente: [Ciclo de Compra y Venta — AS-IS](../Ciclo%20de%20Compra%20y%20Venta/ciclo_compra_venta_as_is.md)


Este documento ilustra el núcleo del negocio. Hemos minimizado el texto para priorizar diagramas técnicos exhaustivos que cubren el ciclo principal y sus variaciones lógicas (ediciones y filtros de interfaz).

## 1. Diagrama de Secuencia (Interacciones y Casos Borde)

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    box "Dispositivo Móvil (Cliente)"
        participant Cliente as App (Flutter)
    end
    box "Producción: http://186.4.240.226:8083/api"
        participant ReqSVC as RequestService<br/>(Backend)
        participant OfferSVC as OfferService<br/>(Backend)
    end
    box "Servicios Externos"
        participant FCM as Firebase FCM
    end
    box "Dispositivo Móvil (Proveedor)"
        participant Proveedor as App (Flutter)
    end
    
    rect rgb(240, 248, 255)
    Note over Cliente, ReqSVC: 1. Creación de Solicitud
    Cliente->>ReqSVC: POST /v1/requests<br/>Payload: {"titulo": "...", "categoria_id": 1, "detalles": "..."}
    ReqSVC->>ReqSVC: INSERT INTO requests (estado='ABIERTA')
    ReqSVC-->>Cliente: HTTP 201 Created<br/>Response: {"id": 100, "estado": "ABIERTA"}
    ReqSVC->>FCM: Dispatch push notification
    FCM-->>Proveedor: FCM Message: {"type": "new_request", "request_id": 100}
    end
    
    rect rgb(255, 250, 240)
    Note over Proveedor, OfferSVC: 2. Formulación de Oferta
    Proveedor->>ReqSVC: GET /v1/requests/matching?categoria_id=1
    ReqSVC-->>Proveedor: HTTP 200 OK<br/>Response: [{"id": 100, "titulo": "..."}]
    Proveedor->>OfferSVC: POST /v1/requests/100/offers<br/>Payload: {"precio": 50.00, "comentarios": "..."}
    OfferSVC->>OfferSVC: INSERT INTO offers (estado='ACTIVA')
    OfferSVC-->>Proveedor: HTTP 201 Created<br/>Response: {"id": 200, "precio": 50.00}
    OfferSVC->>FCM: Dispatch push notification
    FCM-->>Cliente: FCM Message: {"type": "new_offer", "offer_id": 200}
    end
    
    rect rgb(245, 255, 245)
    Note over Cliente, OfferSVC: 3. Aceptación de Oferta
    Cliente->>OfferSVC: GET /v1/requests/100/offers
    OfferSVC-->>Cliente: HTTP 200 OK<br/>Response: [{"id": 200, "precio": 50.00}]
    Cliente->>Cliente: Ordena en UI por precio/cercanía
    Cliente->>ReqSVC: POST /v1/requests/100/accept<br/>Payload: {"offer_id": 200}
    ReqSVC->>ReqSVC: UPDATE requests SET estado='CERRADA'
    ReqSVC->>OfferSVC: UPDATE offers SET estado='ACEPTADA' WHERE id=200
    ReqSVC-->>Cliente: HTTP 200 OK<br/>Response: {"transaction_id": 300}
    ReqSVC->>FCM: Dispatch push notification
    FCM-->>Proveedor: FCM Message: {"type": "offer_accepted"}
    end
```

## 2. Máquina de Estados (State Machine)

```mermaid
stateDiagram-v2
    direction LR
    
    state "Solicitud (Request)" as SR {
        [*] --> ABIERTA : Creada
        ABIERTA --> ABIERTA : Cliente Edita
        ABIERTA --> CERRADA : Oferta Aceptada
        ABIERTA --> CANCELADA : Cliente Anula
    }
    
    state "Oferta (Offer)" as SO {
        [*] --> ACTIVA : Enviada
        ACTIVA --> ACTIVA : Proveedor Edita
        ACTIVA --> ACEPTADA : Cliente Elige esta opción
        ACTIVA --> RECHAZADA : Cliente elige otra oferta
    }
```
