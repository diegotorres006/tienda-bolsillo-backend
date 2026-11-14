from datetime import datetime
import re

from pydantic import BaseModel, Field, field_validator, model_validator

from tdservice.app.models.enums import MotivoAnulacionEnum, TipoCuentaEnum
from tdservice.app.utils.identification import validate as validate_identification
from tdservice.app.utils.imagen_policy import (
    COMPROBANTE,
    validar_imagen_base64_opcional,
)


class CuentaCreateRequest(BaseModel):
    """Datos para registrar una cuenta bancaria de un usuario."""

    banco_id: int = Field(..., description="ID del banco (catálogo bancos)")
    numero_cuenta: str = Field(..., max_length=30)
    tipo_cuenta: TipoCuentaEnum = Field(..., description="CORRIENTE o AHORROS")
    nombre_titular: str = Field(..., max_length=150, description="Nombre completo del titular de la cuenta")
    ci_ruc: str = Field(..., max_length=13, description="CI o RUC del titular")
    email: str | None = Field(None, max_length=100, description="Email de notificación")


    @field_validator("numero_cuenta")
    @classmethod
    def validate_account_number(cls, value: str) -> str:
        if not re.fullmatch(r"[0-9]{1,30}", value) or not any(c != "0" for c in value):
            raise ValueError("La cuenta debe tener entre 1 y 30 dígitos y ser distinta de cero.")
        return value

    @field_validator("nombre_titular", mode="before")
    @classmethod
    def validate_holder_name(cls, value):
        if isinstance(value, str):
            value = value.strip()
            if not value:
                raise ValueError("El nombre del titular es obligatorio.")
        return value

    @field_validator("ci_ruc")
    @classmethod
    def validate_holder_identification(cls, value: str) -> str:
        if re.fullmatch(r"[0-9]{10}", value) and validate_identification(value):
            return value
        # Mismo contrato del frontend: para RUC se comprueba estructura, no existencia en SRI.
        if (re.fullmatch(r"[0-9]{13}", value) and value != "9999999999999"
                and not value.startswith("0000000000") and not value.endswith("000")):
            return value
        raise ValueError("Introduce una cédula válida de 10 dígitos o un RUC de 13 dígitos.")


class TransferenciaCreateRequest(BaseModel):
    """Datos de la transferencia bancaria al registrar un pago."""

    cuenta_origen_id: int | None = Field(None, description="ID de la cuenta del cliente (origen), si se registró")
    cuenta_destino_id: int = Field(..., description="ID de la cuenta del proveedor (destino)")
    referencia: str | None = Field(None, max_length=255, description="Número o referencia de la transferencia")


class TransferenciaUpdateRequest(BaseModel):
    """Actualización parcial de los datos de la transferencia.

    La cuenta de destino puede cambiar: si al cliente le rechazaron el
    comprobante y transfiere de nuevo a otra cuenta del negocio, guardar la
    anterior haría que el proveedor revisara la cuenta equivocada.
    """

    referencia: str | None = Field(None, max_length=255)
    cuenta_destino_id: int | None = None


class TransaccionCreateRequest(BaseModel):
    """Request para que el CLIENTE registre un pago manual por transferencia,
    o para que quede registrado un pago que se realizará en el local
    (metodo_pago=CONTRAENTREGA, sin comprobante)."""

    orden_id: int | None = None
    proveedor_id: int
    monto_total: float = Field(..., gt=0)
    metodo_pago: str = "TRANSFERENCIA"
    fecha_pago: datetime | None = None
    contenido_base64: str | None = Field(
        None, description="Foto del comprobante en base64 (no aplica a CONTRAENTREGA)"
    )
    transferencia: TransferenciaCreateRequest | None = Field(
        None,
        description="Requerido cuando metodo_pago=TRANSFERENCIA: cuentas origen/destino y referencia",
    )

    @field_validator("contenido_base64")
    @classmethod
    def _validar_comprobante(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, COMPROBANTE)

    @model_validator(mode="after")
    def check_contenido_base64(self) -> "TransaccionCreateRequest":
        if self.metodo_pago != "CONTRAENTREGA" and not self.contenido_base64:
            raise ValueError(
                "contenido_base64 es requerido cuando metodo_pago no es CONTRAENTREGA"
            )
        return self


class TransaccionUpdateRequest(BaseModel):
    """Request para que el CLIENTE actualice su transacción (solo en estado PENDIENTE)."""

    monto_total: float | None = Field(None, gt=0)
    fecha_pago: datetime | None = None
    contenido_base64: str | None = Field(
        None, description="Nueva foto del comprobante en base64"
    )
    transferencia: TransferenciaUpdateRequest | None = Field(
        None, description="Datos de transferencia a actualizar"
    )

    @field_validator("contenido_base64")
    @classmethod
    def _validar_comprobante(cls, v: str | None) -> str | None:
        return validar_imagen_base64_opcional(v, COMPROBANTE)


class TransaccionAnularRequest(BaseModel):
    """Rechazo de un comprobante.

    El motivo es obligatorio: sin él el cliente vuelve a subir lo mismo sin
    saber qué corregir, que es como el ciclo se volvía infinito.
    """

    motivo: MotivoAnulacionEnum
    nota: str | None = Field(None, max_length=500)
