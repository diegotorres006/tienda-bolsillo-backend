"""
Punto de extensión (DIP) para la validación externa de identidad.

Hoy la única implementación es `ManualIdentityValidationProvider`
(services/identity_validation_provider.py): no llama a ningún servicio
externo. Para proveedor, sigue dejando la solicitud lista para revisión
humana. Para cliente, desde la auto-aprobación de Nivel 1
(submit_actualizacion_cliente), el resultado de este proveedor ya no
bloquea la aprobación -- solo se loguea. El día que exista un convenio con
un proveedor ecuatoriano (ApiConsult, CipherByte) que valide cédula/RUC en
tiempo real, se agrega una nueva implementación de esta interfaz, se cambia
el `return` de `get_identity_validation_provider()`, y ahí sí puede volver
a usarse `requires_manual_review` para decidir cuándo cliente cae a
revisión humana en vez de auto-aprobarse -- sin tocar `IdentityUpdateService`
ni el resto del flujo.
"""
from abc import ABC, abstractmethod

from pydantic import BaseModel
from sqlalchemy.orm import Session

from tdservice.app.models.enums import TiposIdentificacionEnum


class IdentityValidationResult(BaseModel):
    # None = el proveedor no pudo determinar coincidencia (p.ej. manual)
    matched: bool | None = None
    requires_manual_review: bool = True
    source: str = "MANUAL"
    detail: str | None = None


class IIdentityValidationProvider(ABC):
    @abstractmethod
    def validate(
        self,
        db: Session,
        tipo_identificacion: TiposIdentificacionEnum,
        numero_identificacion: str,
        primer_nombre: str | None = None,
        apellido_paterno: str | None = None,
    ) -> IdentityValidationResult: ...
