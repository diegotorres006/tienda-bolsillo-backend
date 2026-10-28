from abc import ABC, abstractmethod

from sqlalchemy.orm import Session

from tdservice.app.models.enums import TipoDocumentoEnum
from tdservice.app.schemas.request.cliente import ClienteSignupRequest
from tdservice.app.schemas.request.proveedor import ProveedorSignupRequest
from tdservice.app.schemas.response.usuario import (
    UsuarioClienteSignupResponse,
    UsuarioProveedorSignupResponse,
)


class ISignupService(ABC):
    @abstractmethod
    def register_customer(
        self,
        db: Session,
        signup_data: ClienteSignupRequest,
        documentos: dict[TipoDocumentoEnum, list],
    ) -> UsuarioClienteSignupResponse: ...

    @abstractmethod
    def register_provider(
        self,
        db: Session,
        signup_data: ProveedorSignupRequest,
        documentos: dict[TipoDocumentoEnum, list],
    ) -> UsuarioProveedorSignupResponse: ...
