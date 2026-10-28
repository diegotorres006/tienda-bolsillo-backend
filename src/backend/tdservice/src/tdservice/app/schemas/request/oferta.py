from decimal import Decimal

from pydantic import BaseModel, Field, field_validator, model_validator

from tdservice.app.models.enums import EstadoOfertaEnum, TipoEntregaOfertaEnum
from tdservice.app.utils.documento_policy import validar_pdf_base64_opcional
from tdservice.app.utils.imagen_policy import CATALOGO, validar_imagen_base64


class DetalleOfertaCreateSchema(BaseModel):
    nombre_producto: str | None = Field(None, max_length=100)
    descripcion_producto: str | None = Field(None, max_length=255)
    precio_unitario: Decimal | None = Field(None, ge=0)
    cantidad: int | None = Field(None, ge=0)
    subtotal_linea: Decimal | None = Field(None, ge=0)


class RetiroTiendaOfertaRequest(BaseModel):
    tiempo_estimado_minutos: int = Field(default=0, ge=0)


class EnvioDomicilioOfertaRequest(BaseModel):
    tiempo_estimado_minutos: int = Field(..., ge=0)
    recargo: Decimal = Field(..., ge=0)


class LogisticaOfertaRequest(BaseModel):
    retiro_tienda: RetiroTiendaOfertaRequest | None = None
    envio_domicilio: EnvioDomicilioOfertaRequest | None = None

    @model_validator(mode="after")
    def validate_at_least_one_delivery(self):
        if self.retiro_tienda is None and self.envio_domicilio is None:
            raise ValueError(
                "Debes ofrecer al menos una modalidad de entrega"
            )
        return self


def _validate_pago_entrega(
    acepta_pago_local: bool,
    acepta_transferencia: bool,
    logistica: LogisticaOfertaRequest | None,
) -> None:
    if not acepta_pago_local and not acepta_transferencia:
        raise ValueError("Debes aceptar al menos un método de pago")
    if (
        acepta_pago_local
        and not acepta_transferencia
        and logistica is not None
        and logistica.envio_domicilio is not None
    ):
        raise ValueError(
            "Si solo aceptas pago en el local, no puedes ofrecer envío a domicilio"
        )


class OfertaCreateRequest(BaseModel):
    solicitud_id: int = Field(...)
    proveedor_id: int | None = Field(default=None)
    local_id: int | None = Field(default=None)
    # Mensaje opcional del proveedor al cliente; los productos ofertados
    # viven únicamente en `detalles` (no duplicar el listado aquí).
    descripcion: str = Field(default="", max_length=500)
    subtotal_productos: Decimal = Field(..., ge=0)
    logistica: LogisticaOfertaRequest = Field(...)
    acepta_pago_local: bool = Field(...)
    acepta_transferencia: bool = Field(...)
    imagenes_base64: list[str] = Field(default_factory=list)
    # Evidencia alternativa a la foto: al menos una de las tres debe venir
    # con contenido (ver validate_tiene_evidencia). Las tres son
    # acumulables, no mutuamente excluyentes.
    descripcion_evidencia: str | None = Field(None, max_length=2000)
    proforma_pdf_base64: str | None = Field(default=None)
    proforma_nombre_archivo: str | None = Field(None, max_length=255)
    estado: EstadoOfertaEnum | None = Field(default=EstadoOfertaEnum.ACTIVO)
    detalles: list[DetalleOfertaCreateSchema] = Field(default_factory=list)

    @field_validator("imagenes_base64")
    @classmethod
    def _validar_imagenes(cls, v: list[str] | None) -> list[str] | None:
        if v is None:
            return v
        return [validar_imagen_base64(foto, CATALOGO) for foto in v]

    @field_validator("proforma_pdf_base64")
    @classmethod
    def _validar_proforma(cls, v: str | None) -> str | None:
        return validar_pdf_base64_opcional(v)

    @model_validator(mode="after")
    def validate_pago_entrega(self):
        _validate_pago_entrega(
            self.acepta_pago_local, self.acepta_transferencia, self.logistica
        )
        return self

    @model_validator(mode="after")
    def validate_tiene_evidencia(self):
        tiene_foto = bool(self.imagenes_base64)
        tiene_proforma = bool(self.proforma_pdf_base64)
        tiene_descripcion = bool(
            self.descripcion_evidencia and self.descripcion_evidencia.strip()
        )
        if not (tiene_foto or tiene_proforma or tiene_descripcion):
            raise ValueError(
                "Agrega al menos una foto, una proforma en PDF o una "
                "descripción de lo que ofreces"
            )
        return self


class OfertaUpdateRequest(BaseModel):
    descripcion: str | None = Field(None)
    subtotal_productos: Decimal | None = Field(None, ge=0)
    logistica: LogisticaOfertaRequest | None = Field(None)
    acepta_pago_local: bool | None = Field(None)
    acepta_transferencia: bool | None = Field(None)
    imagenes_base64: list[str] | None = Field(None)
    # None = sin cambios. Para descripcion_evidencia, "" borra el texto
    # (mismo criterio que descripcion). Para la proforma, "" quita el PDF
    # adjunto y un valor no vacío lo reemplaza.
    descripcion_evidencia: str | None = Field(None, max_length=2000)
    proforma_pdf_base64: str | None = Field(default=None)
    proforma_nombre_archivo: str | None = Field(None, max_length=255)
    estado: EstadoOfertaEnum | None = Field(None)
    detalles: list[DetalleOfertaCreateSchema] | None = Field(None)

    @field_validator("imagenes_base64")
    @classmethod
    def _validar_imagenes(cls, v: list[str] | None) -> list[str] | None:
        if v is None:
            return v
        return [validar_imagen_base64(foto, CATALOGO) for foto in v]

    @field_validator("proforma_pdf_base64")
    @classmethod
    def _validar_proforma(cls, v: str | None) -> str | None:
        if not v:
            return v
        return validar_pdf_base64_opcional(v)


class OfertaAcceptRequest(BaseModel):
    tipo_entrega: TipoEntregaOfertaEnum = Field(...)
