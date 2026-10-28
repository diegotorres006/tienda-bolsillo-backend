import logging

from sqlalchemy.orm import Session

from tdservice.app.models.enums import TiposIdentificacionEnum
from tdservice.app.services.interfaces.identity_validation_provider import (
    IdentityValidationResult,
    IIdentityValidationProvider,
)

logger = logging.getLogger(__name__)


class ManualIdentityValidationProvider(IIdentityValidationProvider):
    """No llama a ningún servicio externo -- devuelve siempre
    requires_manual_review=True. Para proveedor, ese resultado sigue
    determinando la revisión 100% humana de un admin. Para cliente, desde la
    auto-aprobación de Nivel 1, el resultado de este proveedor ya NO gatea
    la aprobación (solo se loguea) -- queda como metadata para si el día de
    mañana se conecta un proveedor real (ApiConsult, CipherByte) que sí
    resuelva la comparación foto-vs-documento y decida cuándo pedir revisión
    humana."""

    def validate(
        self,
        db: Session,
        tipo_identificacion: TiposIdentificacionEnum,
        numero_identificacion: str,
        primer_nombre: str | None = None,
        apellido_paterno: str | None = None,
    ) -> IdentityValidationResult:
        return IdentityValidationResult(
            matched=None,
            requires_manual_review=True,
            source="MANUAL",
        )


def get_identity_validation_provider() -> IIdentityValidationProvider:
    return ManualIdentityValidationProvider()
