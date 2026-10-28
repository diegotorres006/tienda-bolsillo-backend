from datetime import date
from tdservice.app.utils.activity_date import validate_activity_date
from decimal import Decimal

from pydantic import (
    AliasChoices,
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
    model_validator,
)

from tdservice.app.models.enums import (
    SexoEnum,
    TipoLocalEnum,
    TipoPersonaEnum,
)
from tdservice.app.schemas.request.direccion import DireccionCreateSchema
from tdservice.app.schemas.request.telefono import TelefonoCreateSchema
from tdservice.app.schemas.request.transaccion import CuentaCreateRequest
from tdservice.app.schemas.request.usuario import UsuarioCreateRequest


class UbicacionMinimaSchema(BaseModel):
    """Pin de mapa mínimo para el local matriz en el registro Nivel 0 de
    proveedor: solo coordenadas + división territorial ya resueltas por el
    selector de mapa (geocodificación inversa), sin referencia ni el resto
    de campos de dirección -- esos se completan después en Nivel 1 o desde
    la edición de perfil (ver PUT /addresses/{id})."""

    latitud: Decimal
    longitud: Decimal
    coordenada_google_maps: str | None = None
    provincia_id: int
    canton_id: int
    parroquia_id: int


def _calculate_age(birth_date: date, reference: date | None = None) -> int:
    today = reference or date.today()
    age = today.year - birth_date.year
    if (today.month, today.day) < (birth_date.month, birth_date.day):
        age -= 1
    return age


def _validate_provider_age_range(value: date | None) -> date | None:
    if value is None:
        return value
    age = _calculate_age(value)
    if age < 18 or age > 80:
        raise ValueError(
            "La edad del representante legal del proveedor debe estar entre 18 y 80 años."
        )
    return value


class LocalProveedorCreateSchema(BaseModel):
    """Schema para crear un local de proveedor."""

    tipo_local: TipoLocalEnum
    nombre_local: str | None = Field(None, max_length=100)
    telefonos: list[TelefonoCreateSchema] = Field(..., min_length=1)
    direcciones: list[DireccionCreateSchema] = Field(..., min_length=1)
    activo_recibir_solicitudes: bool = True


class ProveedorSignupRequest(BaseModel):
    """Schema para el registro de un nuevo proveedor con usuario.

    Registro Nivel 0 (por niveles): sin cédula/RUC/documentos todavía --
    se completan en Nivel 1 vía POST /identity-updates/provider/{id}. Solo
    se piden datos que no requieren verificación: negocio, categoría y un
    pin de mapa (`ubicacion`). Si `cedula` sí llega (compatibilidad con el
    registro atómico legado, ej. jurídica que completa todo de una), se
    exige el resto de campos de identidad/local/cuenta bancaria como hoy
    -- ver `validate_registro_completo_si_hay_cedula`.
    """

    model_config = ConfigDict(populate_by_name=True)

    usuario: UsuarioCreateRequest

    # Optional en Nivel 0 -- se completa en Nivel 1 junto con RUC/cédula,
    # vía POST /identity-updates/provider/{id} (pre_tipo_persona). Cuando
    # llega `cedula` (registro atómico legado) sí es obligatorio, ver
    # validate_registro_completo_si_hay_cedula.
    tipo_persona: TipoPersonaEnum | None = None
    # ruc: obligatorio para Jurídica (13 dígitos) cuando se completa junto
    # con cedula; para Natural se deriva de cedula + "001".
    ruc: str | None = Field(None, max_length=13)
    # cedula: Optional en Nivel 0 -- se completa en Nivel 1. Cuando llega,
    # dispara la validación completa (ver validate_registro_completo_si_hay_cedula).
    cedula: str | None = Field(None, min_length=10, max_length=10)
    nombre_comercial: str = Field(..., min_length=2, max_length=255)
    # Nivel 0: teléfono de contacto del negocio, sin local todavía -- se
    # guarda en el Telefono del local matriz que crea `ubicacion`. En el
    # registro atómico legado (con `locales`) se ignora: cada local ya trae
    # el suyo en `LocalProveedorCreateSchema.telefonos`.
    telefono: str | None = Field(None, max_length=20)
    razon_social: str | None = Field(None, min_length=3, max_length=255)
    primer_nombre_representante: str | None = Field(None, max_length=30)
    segundo_nombre_representante: str | None = Field(None, max_length=30)
    apellido_paterno_representante: str | None = Field(None, max_length=30)
    apellido_materno_representante: str | None = Field(None, max_length=30)
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None
    fecha_inicio_actividad_comercial: date | None = None
    vendedor_asignado: str | None = Field(None, max_length=100)

    foto_perfil_base64: str | None = None

    categoria_ids: list[int] = Field(
        ...,
        min_length=1,
        validation_alias=AliasChoices("categoria_ids", "categorias_id"),
        description="IDs de categorias activas a asociar al proveedor",
    )

    # Nivel 0: un pin de mapa mínimo crea el local matriz con dirección
    # incompleta, para que el proveedor ya reciba pedidos por radio/
    # categoría desde el alta. `locales` (con direcciones completas, con
    # referencia) sigue existiendo para el registro atómico legado.
    ubicacion: UbicacionMinimaSchema | None = None
    locales: list[LocalProveedorCreateSchema] = Field(default_factory=list)

    cuentas: list[CuentaCreateRequest] = Field(default_factory=list)

    @model_validator(mode="after")
    def validate_activity_date(self) -> "ProveedorSignupRequest":
        validate_activity_date(self.fecha_inicio_actividad_comercial,
                               self.fecha_nacimiento_representante,
                               self.tipo_persona == TipoPersonaEnum.N)
        return self

    @field_validator("fecha_nacimiento_representante")
    @classmethod
    def validate_fecha_nacimiento_representante(cls, value: date | None) -> date | None:
        return _validate_provider_age_range(value)

    @model_validator(mode="after")
    def validate_identity_by_tipo_persona(self) -> "ProveedorSignupRequest":
        """
        Para Persona Natural: la cédula (10 dígitos) es la identidad principal;
        el RUC se deriva automáticamente como cedula + "001".
        Para Persona Jurídica: el RUC (13 dígitos) es obligatorio y debe ser explícito.
        Solo aplica cuando `cedula` llega -- en Nivel 0 no hay nada que validar
        todavía (mismo criterio que `register_customer` para Cliente).
        """
        if not self.cedula:
            return self
        if self.tipo_persona is None:
            raise ValueError(
                "El registro completo (con cedula) requiere 'tipo_persona'."
            )
        if self.tipo_persona == TipoPersonaEnum.N:
            if not self.cedula.isdigit() or len(self.cedula) != 10:
                raise ValueError(
                    "Para persona natural la cédula debe tener exactamente 10 dígitos numéricos."
                )
            self.ruc = self.cedula + "001"
        else:
            if not self.ruc:
                raise ValueError(
                    "Para persona jurídica el RUC es obligatorio."
                )
            if not self.ruc.isdigit() or len(self.ruc) != 13:
                raise ValueError(
                    "Para persona jurídica el RUC debe tener exactamente 13 dígitos numéricos."
                )
        return self

    @model_validator(mode="after")
    def validate_registro_completo_si_hay_cedula(self) -> "ProveedorSignupRequest":
        """Si llega cedula (registro atómico legado, todo en Nivel 0), se
        exige el resto de campos que en el flujo por niveles se completan
        recién en Nivel 1 -- para no dejar crear un proveedor "verificado"
        a medias por esta vía."""
        if not self.cedula:
            if not self.ubicacion:
                raise ValueError(
                    "El registro Nivel 0 requiere 'ubicacion' (pin de mapa) si no se "
                    "envía 'cedula' con el registro completo."
                )
            return self

        missing = [
            field for field, val in {
                "razon_social": self.razon_social,
                "primer_nombre_representante": self.primer_nombre_representante,
                "apellido_paterno_representante": self.apellido_paterno_representante,
                "fecha_nacimiento_representante": self.fecha_nacimiento_representante,
                "sexo_representante": self.sexo_representante,
                "fecha_inicio_actividad_comercial": self.fecha_inicio_actividad_comercial,
            }.items()
            if not val or (isinstance(val, str) and not val.strip())
        ]
        if missing:
            raise ValueError(
                f"Para completar el registro en un solo paso se requieren: {', '.join(missing)}"
            )
        if not self.locales:
            raise ValueError("Se requiere al menos un local (la matriz) para el registro completo.")
        if not self.cuentas:
            raise ValueError("Se requiere al menos una cuenta bancaria para el registro completo.")
        return self


class ProveedorCreateRequest(BaseModel):
    """Schema para crear un proveedor (usuario_id se obtiene del token)."""

    tipo_persona: TipoPersonaEnum
    ruc: str = Field(..., max_length=13)
    cedula: str = Field(..., max_length=10)
    nombre_comercial: str | None = Field(None, max_length=255)
    razon_social: str = Field(..., max_length=255)
    primer_nombre_representante: str = Field(..., max_length=30)
    segundo_nombre_representante: str | None = Field(None, max_length=30)
    apellido_paterno_representante: str = Field(..., max_length=30)
    apellido_materno_representante: str | None = Field(None, max_length=30)
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None
    fecha_inicio_actividad_comercial: date | None = None
    vendedor_asignado: str | None = Field(None, max_length=100)

    @field_validator("fecha_nacimiento_representante")
    @classmethod
    def validate_fecha_nacimiento_representante(
        cls, value: date | None
    ) -> date | None:
        return _validate_provider_age_range(value)


class ProveedorUpdateRequest(BaseModel):
    """
    Schema para actualizar un proveedor.
    """

    tipo_persona: TipoPersonaEnum | None = None
    nombre_comercial: str | None = Field(None, max_length=255)
    razon_social: str | None = Field(None, max_length=255)
    primer_nombre_representante: str | None = Field(None, max_length=30)
    segundo_nombre_representante: str | None = Field(None, max_length=30)
    apellido_paterno_representante: str | None = Field(None, max_length=30)
    apellido_materno_representante: str | None = Field(None, max_length=30)
    fecha_nacimiento_representante: date | None = None
    sexo_representante: SexoEnum | None = None
    fecha_inicio_actividad_comercial: date | None = None
    vendedor_asignado: str | None = Field(None, max_length=100)
    # Si el proveedor lo apaga, cada pedido que le reserven queda esperando su
    # confirmación en vez de darse por aceptado.
    acepta_pedidos_automaticamente: bool | None = None

    @field_validator("fecha_nacimiento_representante")
    @classmethod
    def validate_fecha_nacimiento_representante(
        cls, value: date | None
    ) -> date | None:
        return _validate_provider_age_range(value)
