import enum


class EstadoUsuarioEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"
    PENDIENTE = "PENDIENTE"
    # Pausa reversible pedida por el propio usuario. Nombrado "_VOLUNTARIO"
    # porque INACTIVO ya significa dos cosas a la vez (cuenta eliminada y
    # staff deshabilitado por un admin) y no se distinguen en BD; el sufijo
    # deja libre un SUSPENDIDO_ADMIN futuro sin otra migración de tipo.
    SUSPENDIDO_VOLUNTARIO = "SUSPENDIDO_VOLUNTARIO"


class EstadoProveedorEnum(str, enum.Enum):
    # N0: registro mínimo, sin RUC/cédula/documentos enviados todavía.
    PERFIL_INCOMPLETO = "PERFIL_INCOMPLETO"
    ACTIVO = "ACTIVO"
    # N1 enviado (RUC/cédula/documentos), en cola de revisión de soporte.
    PENDIENTE = "PENDIENTE"
    INACTIVO = "INACTIVO"


class EstadoLocalEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class EstadoDocumentoEnum(str, enum.Enum):
    PENDIENTE = "PENDIENTE"
    VERIFICADO = "VERIFICADO"


class EstadoBancoEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class TipoEntidadBancariaEnum(str, enum.Enum):
    BANCO = "BANCO"
    COOPERATIVA = "COOPERATIVA"
    MUTUALISTA = "MUTUALISTA"


class EstadoCuentaEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"
    # Cuenta recién agregada, con documento de respaldo subido pero sin
    # revisión de admin todavía -- no puede usarse para cobrar/retirar.
    PENDIENTE_VERIFICACION = "PENDIENTE_VERIFICACION"
    RECHAZADA = "RECHAZADA"


class EstadoClienteEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class NivelRegistroClienteEnum(str, enum.Enum):
    N0 = "N0"
    N1_PENDIENTE = "N1_PENDIENTE"
    N1_APROBADO = "N1_APROBADO"
    N1_RECHAZADO = "N1_RECHAZADO"


class EstadoTelefonoEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class EstadoDireccionEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class EstadoCatalogoGeograficoEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class EstadoPasswordResetEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    INACTIVO = "INACTIVO"


class EstadoOfertaEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    RESERVADA = "RESERVADA"
    EN_ESPERA = "EN_ESPERA"
    ACEPTADA = "ACEPTADA"
    EN_PROCESO = "EN_PROCESO"
    COMPLETADA = "COMPLETADA"
    CANCELADA = "CANCELADA"
    INACTIVO = "INACTIVO"
    RECHAZADA = "RECHAZADA"


# La adjudicación es reversible hasta que el pedido se compromete: el cliente
# elige una oferta (RESERVADA) y las competidoras se congelan (EN_ESPERA) en
# vez de morir, para poder descongelarlas si la reserva se libera. Solo al
# verificarse el pago pasan a INACTIVO, que sí es terminal.
ESTADOS_OFERTA_VIVOS = frozenset(
    {
        EstadoOfertaEnum.ACTIVO,
        EstadoOfertaEnum.RESERVADA,
        EstadoOfertaEnum.EN_ESPERA,
        EstadoOfertaEnum.ACEPTADA,
        EstadoOfertaEnum.EN_PROCESO,
    }
)

# Las que el cliente sigue viendo en el detalle de su solicitud: una oferta
# congelada debe seguir a la vista, o la promesa de "recuperable" es invisible.
ESTADOS_OFERTA_VISIBLES_EN_SOLICITUD = frozenset(
    {
        EstadoOfertaEnum.ACTIVO,
        EstadoOfertaEnum.RESERVADA,
        EstadoOfertaEnum.EN_ESPERA,
        EstadoOfertaEnum.ACEPTADA,
    }
)

# Los dos relojes del pedido, en secuencia y no en paralelo: primero el
# proveedor confirma que puede atenderlo (RESERVADA), y recién ahí el cliente
# puede pagar (ACEPTADA). Al revés, un rechazo posterior al pago obligaría a
# devolver dinero, y no existe ruta de reembolso.
ESTADOS_OFERTA_ESPERANDO_CONFIRMACION = frozenset({EstadoOfertaEnum.RESERVADA})

ESTADOS_OFERTA_PENDIENTE_PAGO = frozenset({EstadoOfertaEnum.ACEPTADA})

# El cliente ya la eligió, esté confirmada o no: a efectos del chat, ambas
# partes pueden escribirse desde ese momento.
ESTADOS_OFERTA_ADJUDICADA = (
    ESTADOS_OFERTA_ESPERANDO_CONFIRMACION | ESTADOS_OFERTA_PENDIENTE_PAGO
)

ESTADOS_OFERTA_BLOQUEAN_NUEVA = ESTADOS_OFERTA_VIVOS | {EstadoOfertaEnum.COMPLETADA}


class EstadoSolicitudEnum(str, enum.Enum):
    ACTIVO = "ACTIVO"
    ACEPTADA = "ACEPTADA"
    CERRADO = "CERRADO"
    CANCELADA = "CANCELADA"
    EXPIRADA = "EXPIRADA"


class RolUsuarioEnum(str, enum.Enum):
    CLIENTE_FINAL = "CLIENTE_FINAL"
    PROVEEDOR = "PROVEEDOR"
    PARTNER = "PARTNER"
    ADMINISTRADOR = "ADMINISTRADOR"
    ADMIN_PLATAFORMA = "ADMIN_PLATAFORMA"
    ADMIN_SEGURIDAD = "ADMIN_SEGURIDAD"
    SOPORTE_VENTAS = "SOPORTE_VENTAS"
    MARKETING = "MARKETING"
    CONTABILIDAD = "CONTABILIDAD"
    AUDITOR_SEGURIDAD = "AUDITOR_SEGURIDAD"
    ANALISTA_NEGOCIO = "ANALISTA_NEGOCIO"


class TipoPersonaEnum(str, enum.Enum):
    J = "J"  # Jurídica
    N = "N"  # Natural
    E = "E"  # Extranjero
    CF = "CF"  # Consumidor Final


class SexoEnum(str, enum.Enum):
    M = "M"
    F = "F"
    O = "O"


class TiposIdentificacionEnum(str, enum.Enum):
    CEDULA = "CEDULA"
    RUC = "RUC"
    PASAPORTE = "PASAPORTE"


class TipoTelefonoEnum(str, enum.Enum):
    PRINCIPAL = "PRINCIPAL"
    SECUNDARIO = "SECUNDARIO"
    LOCAL = "LOCAL"
    PERSONAL = "PERSONAL"


class TipoDireccionEnum(str, enum.Enum):
    DOMICILIO_SRI = "DOMICILIO_SRI"
    ENTREGA = "ENTREGA"
    LOCAL_PRINCIPAL = "LOCAL_PRINCIPAL"
    LOCAL_SUCURSAL = "LOCAL_SUCURSAL"


class TipoLocalEnum(str, enum.Enum):
    MATRIZ = "MATRIZ"
    SUCURSAL = "SUCURSAL"


class TipoDocumentoEnum(str, enum.Enum):
    CERT_SRI = "CERT_SRI"
    CERT_BANCARIO = "CERT_BANCARIO"
    REF_COMERCIAL = "REF_COMERCIAL"
    COPIA_CEDULA = "COPIA_CEDULA"
    RUC_DOC = "RUC_DOC"
    CONTRATO_SERVICIOS = "CONTRATO_SERVICIOS"
    # Nombramiento del representante legal -- requerido en Nivel 1 de
    # proveedor cuando tipo_persona es Jurídica.
    NOMBRAMIENTO_REPRESENTANTE = "NOMBRAMIENTO_REPRESENTANTE"
    # Fotos del local físico -- requerido en Nivel 1 de proveedor, Natural
    # y Jurídica por igual (la app apunta a negocios con establecimiento,
    # no a domicilio).
    FOTOS_ESTABLECIMIENTO = "FOTOS_ESTABLECIMIENTO"


class TipoSolicitudEnum(str, enum.Enum):
    PRODUCTO = "PRODUCTO"
    SERVICIO = "SERVICIO"
    PRODUCTO_Y_SERVICIO = "PRODUCTO_Y_SERVICIO"
    OTRO = "OTRO"


class TipoEntregaOfertaEnum(str, enum.Enum):
    RETIRO_TIENDA = "RETIRO_TIENDA"
    ENVIO_DOMICILIO = "ENVIO_DOMICILIO"


class MetodoEntregaEnum(str, enum.Enum):
    EN_LOCAL = "EN_LOCAL"
    COURIER = "COURIER"
    PROPIO = "PROPIO"


class ResolucionDisputaEnum(str, enum.Enum):
    """A favor de quién se resolvió un reclamo de entrega."""

    CLIENTE = "CLIENTE"
    PROVEEDOR = "PROVEEDOR"


class EstadoEntregaEnum(str, enum.Enum):
    PENDIENTE_PREPARACION = "PENDIENTE_PREPARACION"
    EN_PREPARACION = "EN_PREPARACION"
    LISTO_PARA_RETIRO = "LISTO_PARA_RETIRO"
    EN_CAMINO = "EN_CAMINO"
    INCIDENCIA = "INCIDENCIA"
    ENTREGADA = "ENTREGADA"
    EN_DISPUTA = "EN_DISPUTA"
    COMPLETADA = "COMPLETADA"
    CANCELADA = "CANCELADA"


# El pedido ya llegó a manos del cliente pero todavía puede reclamarse: ni el
# proveedor puede seguir moviéndolo ni el ciclo está cerrado.
ESTADOS_ENTREGA_ENTREGADA = frozenset(
    {EstadoEntregaEnum.ENTREGADA, EstadoEntregaEnum.EN_DISPUTA}
)

# La entrega ya cerró su ciclo. Cualquier otro estado cuenta como "en curso":
# lo usan la baja de cuenta y el bloqueo de usuarios para no dejar a una
# contraparte sin poder completar o reclamar un pedido ya pagado.
ESTADOS_ENTREGA_TERMINALES = frozenset(
    {EstadoEntregaEnum.COMPLETADA, EstadoEntregaEnum.CANCELADA}
)

# Estados desde los que el proveedor puede registrar la entrega.
ESTADOS_ENTREGA_REGISTRABLE = frozenset(
    {EstadoEntregaEnum.LISTO_PARA_RETIRO, EstadoEntregaEnum.EN_CAMINO}
)


class AspectoCalificacionEnum(str, enum.Enum):
    METODOS_PAGO = "METODOS_PAGO"
    METODOS_ENTREGA = "METODOS_ENTREGA"
    EXPERIENCIA_GENERAL = "EXPERIENCIA_GENERAL"


class TipoCuentaEnum(str, enum.Enum):
    CORRIENTE = "CORRIENTE"
    AHORROS = "AHORROS"


class MetodoPagoEnum(str, enum.Enum):
    TARJETA_CREDITO = "TARJETA_CREDITO"
    TARJETA_DEBITO = "TARJETA_DEBITO"
    DEUNA = "DEUNA"
    TRANSFERENCIA = "TRANSFERENCIA"
    CONTRAENTREGA = "CONTRAENTREGA"


class EstadoTransaccionEnum(str, enum.Enum):
    PENDIENTE = "PENDIENTE"
    VERIFICADO = "VERIFICADO"
    CANCELADO = "CANCELADO"


class MotivoAnulacionEnum(str, enum.Enum):
    """Por qué el proveedor rechazó un comprobante.

    Tipificado y no texto libre: el cliente necesita saber qué corregir, y con
    el motivo clasificado se puede medir al negocio que rechaza de más.
    """

    ILEGIBLE = "ILEGIBLE"
    MONTO_NO_COINCIDE = "MONTO_NO_COINCIDE"
    NO_ACREDITADO = "NO_ACREDITADO"
    REFERENCIA_DUPLICADA = "REFERENCIA_DUPLICADA"
    OTRO = "OTRO"


# Qué debe hacer el cliente con cada motivo. El texto viaja al aviso para que
# el rechazo llegue con la instrucción, no solo con la etiqueta.
INSTRUCCION_POR_MOTIVO_ANULACION = {
    MotivoAnulacionEnum.ILEGIBLE: "No se alcanza a leer el comprobante. Vuelve a tomar la foto.",
    MotivoAnulacionEnum.MONTO_NO_COINCIDE: "El monto transferido no coincide con el del pedido.",
    MotivoAnulacionEnum.NO_ACREDITADO: "La transferencia todavía no aparece acreditada en la cuenta.",
    MotivoAnulacionEnum.REFERENCIA_DUPLICADA: "Ese comprobante ya se usó en otro pedido.",
    MotivoAnulacionEnum.OTRO: "Revisa el detalle que dejó el negocio.",
}


class EstadoCustodiaEnum(str, enum.Enum):
    """Dónde está el dinero, que es un eje distinto del estado del pago: una
    transacción VERIFICADO puede tener el dinero en la plataforma o no haber
    pasado nunca por ella."""

    SIN_CUSTODIA = "SIN_CUSTODIA"
    RETENIDO = "RETENIDO"
    LIBERADO = "LIBERADO"
    REEMBOLSADO = "REEMBOLSADO"


# Los métodos que cobran a través de la plataforma: solo esos pueden
# retener el dinero y, por lo tanto, garantizar una devolución.
METODOS_PAGO_CON_CUSTODIA = frozenset(
    {
        MetodoPagoEnum.DEUNA,
        MetodoPagoEnum.TARJETA_CREDITO,
        MetodoPagoEnum.TARJETA_DEBITO,
    }
)

# Los que hoy funcionan de punta a punta. El resto está declarado en el enum
# pero sin implementación: aceptarlos en silencio dejaría al cliente esperando
# un cobro que nadie procesa.
METODOS_PAGO_DISPONIBLES = frozenset(
    {MetodoPagoEnum.TRANSFERENCIA, MetodoPagoEnum.CONTRAENTREGA}
)


class EstadoSolicitudActualizacionEnum(str, enum.Enum):
    PENDIENTE = "PENDIENTE"
    APROBADO = "APROBADO"
    RECHAZADO = "RECHAZADO"


class TipoPlanEnum(str, enum.Enum):
    FREEMIUM = "FREEMIUM"
    PREMIUM_ANUAL = "PREMIUM_ANUAL"
    PREMIUM_SEMESTRAL = "PREMIUM_SEMESTRAL"
    PREMIUM_MENSUAL = "PREMIUM_MENSUAL"


class EstadoSuscripcionEnum(str, enum.Enum):
    ACTIVA = "ACTIVA"
    VENCIDA = "VENCIDA"
    CANCELADA = "CANCELADA"
    PERIODO_GRACIA = "PERIODO_GRACIA"
    PENDIENTE_PAGO = "PENDIENTE_PAGO"


class EstadoTraspasoEnum(str, enum.Enum):
    PROPUESTO = "PROPUESTO"
    ACEPTADO = "ACEPTADO"
    DECLINADO = "DECLINADO"
    EXPIRADO = "EXPIRADO"
    SIN_ATENDER = "SIN_ATENDER"
    # La Solicitud subyacente se resolvió por otro camino (el cliente aceptó
    # otra oferta, o la Solicitud expiró/se cerró) mientras el traspaso
    # seguía PROPUESTO -- el estado real del pedido prioriza sobre la
    # coordinación interna, así que el traspaso se cancela en vez de
    # confirmarse sobre un pedido que ya no está disponible.
    CANCELADO = "CANCELADO"


# Traspasos que ya no aceptan ack/decline ni siguen siendo escalables.
ESTADOS_TRASPASO_RESUELTOS = frozenset(
    {
        EstadoTraspasoEnum.ACEPTADO,
        EstadoTraspasoEnum.DECLINADO,
        EstadoTraspasoEnum.EXPIRADO,
        EstadoTraspasoEnum.SIN_ATENDER,
        EstadoTraspasoEnum.CANCELADO,
    }
)
