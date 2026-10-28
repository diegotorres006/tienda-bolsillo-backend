"""
Schemas Pydantic para el sistema de chat.
"""


from pydantic import BaseModel, Field, model_validator

from tdservice.app.utils.imagen_policy import CATALOGO, validar_imagen_base64


class ConversacionCreateRequest(BaseModel):
    oferta_id: int
    proveedor_id: int


class MensajeCreateRequest(BaseModel):
    contenido: str | None = Field(default=None, max_length=4000)
    tipo_contenido: str = Field(default="TEXT")
    imagen_base64: str | None = Field(default=None)

    @model_validator(mode="after")
    def check_content(self) -> "MensajeCreateRequest":
        if self.tipo_contenido == "IMAGE":
            if not self.imagen_base64:
                raise ValueError("imagen_base64 es requerido para tipo_contenido IMAGE")
            self.imagen_base64 = validar_imagen_base64(self.imagen_base64, CATALOGO)
        else:
            if not self.contenido or not self.contenido.strip():
                raise ValueError("contenido es requerido para mensajes de texto")
        return self


class MensajeResponse(BaseModel):
    id: int
    conversacion_id: int
    remitente_tipo: str
    remitente_id: int
    contenido: str | None
    tipo_contenido: str
    enviado_at: str | None
    leido_at: str | None


class ConversacionResponse(BaseModel):
    id: int
    oferta_id: int
    cliente_id: int
    proveedor_id: int
    estado: str
    iniciada_por_cliente: bool
    mi_rol: str
    proveedor_nombre: str
    cliente_nombre: str
    proveedor_usuario_id: int | None
    oferta_descripcion: str | None
    oferta_total: float | None
    solicitud_id: int | None
    solicitud_titulo: str | None
    solicitud_imagen_id: str | None
    unread_count: int
    ultimo_mensaje: dict | None
    created_at: str | None
    updated_at: str | None


class PaginatedMensajesResponse(BaseModel):
    items: list[MensajeResponse]
    total: int
    page: int
    limit: int
    total_pages: int


class PaginatedConversacionesResponse(BaseModel):
    items: list[ConversacionResponse]
    total: int
    page: int
    limit: int
    total_pages: int
    unread_total: int


class UnreadCountResponse(BaseModel):
    unread_count: int
