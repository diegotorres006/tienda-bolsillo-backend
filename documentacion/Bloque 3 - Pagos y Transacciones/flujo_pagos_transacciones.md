# Bloque 3 - Pagos y Transacciones

> ## ⚠️ DOCUMENTO OBSOLETO
>
> Describe el ciclo anterior al refactor de compra-venta: usa estados que ya
> no existen, el prefijo `/v1/` (la API real es `/api/...`) y endpoints
> inexistentes. **No usar como referencia.**
>
> Vigente: [Ciclo de Compra y Venta — AS-IS](../Ciclo%20de%20Compra%20y%20Venta/ciclo_compra_venta_as_is.md)


Documentación visual del proceso de liquidación económica. Incluye el manejo de comprobantes bancarios, ciclos de rechazo por error y métodos alternativos de pago.

## 1. Diagrama de Secuencia (Validaciones y Bifurcaciones)

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    box "Dispositivo Móvil (Cliente)"
        participant Cliente as App (Flutter)
    end
    box "Producción: http://186.4.240.226:8083/api"
        participant TxSVC as TransactionService<br/>(Backend)
        participant FileSVC as FileStorageService<br/>(Backend)
    end
    box "Servicios Externos"
        participant FCM as Firebase FCM
    end
    box "Dispositivo Móvil (Proveedor)"
        participant Proveedor as App (Flutter)
    end
    
    Note over Cliente, Proveedor: Estado Inicial: Transacción PENDIENTE (ID: 300)
    
    rect rgb(240, 248, 255)
    Note over Cliente, TxSVC: 1. Subida de Comprobante (Transferencia)
    Cliente->>TxSVC: GET /v1/providers/{id}/bank-accounts
    TxSVC-->>Cliente: HTTP 200 OK<br/>Response: [{"banco": "...", "cuenta": "..."}]
    Cliente->>TxSVC: PUT /v1/transactions/300/voucher<br/>Content-Type: multipart/form-data<br/>Payload: {file: [Binary Image]}
    TxSVC->>FileSVC: save_voucher_image(file)
    TxSVC->>TxSVC: UPDATE transactions SET voucher_url='...'
    TxSVC-->>Cliente: HTTP 200 OK<br/>Response: {"status": "Voucher uploaded"}
    TxSVC->>FCM: Dispatch push notification
    FCM-->>Proveedor: FCM Message: {"type": "voucher_uploaded"}
    end
    
    rect rgb(255, 250, 240)
    Note over Proveedor, TxSVC: 2. Validación de Pago
    Proveedor->>TxSVC: GET /v1/transactions/300
    TxSVC-->>Proveedor: HTTP 200 OK<br/>Response: {"voucher_url": "..."}
    
    alt Comprobante Válido
        Proveedor->>TxSVC: PUT /v1/transactions/300/validate<br/>Payload: {"action": "approve"}
        TxSVC->>TxSVC: UPDATE transactions SET estado='VERIFICADO'
        TxSVC-->>Proveedor: HTTP 200 OK<br/>Response: {"estado": "VERIFICADO"}
        TxSVC->>FCM: Dispatch push notification
        FCM-->>Cliente: FCM Message: {"type": "payment_approved"}
    else Comprobante Inválido / Ilegible
        Proveedor->>TxSVC: PUT /v1/transactions/300/reject<br/>Payload: {"action": "reject", "reason": "Ilegible"}
        TxSVC->>TxSVC: UPDATE transactions SET estado='PENDIENTE' (Voucher nulo)
        TxSVC-->>Proveedor: HTTP 200 OK<br/>Response: {"estado": "PENDIENTE"}
        TxSVC->>FCM: Dispatch push notification
        FCM-->>Cliente: FCM Message: {"type": "payment_rejected"}
        Note over Cliente: Cliente vuelve a Paso 1 (Subir nuevo)
    end
    end
    
    rect rgb(245, 255, 245)
    Note over Cliente, Proveedor: 3. Alternativa: Pago Efectivo (Contraentrega)
    Cliente->>TxSVC: POST /v1/transactions/300/confirm-cash<br/>Payload: {"method": "CASH"}
    TxSVC->>TxSVC: UPDATE transactions SET pay_method='CASH'
    TxSVC-->>Cliente: HTTP 200 OK<br/>Response: {"status": "Cash selected"}
    TxSVC->>FCM: Dispatch push notification
    FCM-->>Proveedor: FCM Message: {"type": "cash_payment_requested"}
    end
```

## 2. Máquina de Estados (State Machine)

```mermaid
stateDiagram-v2
    direction LR
    
    [*] --> PENDIENTE : Transacción Creada
    
    PENDIENTE --> PENDIENTE : Cliente Sube Comprobante
    PENDIENTE --> PENDIENTE : Proveedor Rechaza Comprobante
    
    PENDIENTE --> VERIFICADO : Proveedor Aprueba Pago
    PENDIENTE --> CANCELADO : Mutuo Acuerdo / Fraude
    
    VERIFICADO --> [*] : Habilita Logística (Bloque 5)
    CANCELADO --> [*] : Fin del flujo
```
