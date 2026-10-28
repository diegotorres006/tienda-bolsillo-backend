from typing import Any

from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.repository.parametro_sistema_repository import (
    get_parametro,
    get_valor,
    list_parametros,
    upsert_parametro,
)
from tdservice.app.schemas.request.parametro_sistema import (
    ParametroSistemaUpsertRequest,
)
from tdservice.app.schemas.response.parametro_sistema import ParametroSistemaSchema
from tdservice.app.services.interfaces.parametro_sistema_service import (
    IParametroSistemaService,
)

_CLAVE_VENTANA_PAGO = "reserva_ventana_pago_minutos"
_CLAVE_AVISO_PREVIO = "reserva_aviso_previo_minutos"


def _como_entero_positivo(clave: str, valor: Any) -> int:
    try:
        entero = int(valor)
    except (TypeError, ValueError):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"'{clave}' debe ser un número entero de minutos",
        )
    if entero <= 0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"'{clave}' debe ser mayor que 0",
        )
    return entero


def _validar_coherencia_reserva(db: Session, clave: str, valor: Any) -> None:
    """El aviso previo tiene que caber dentro de la ventana de pago.

    Si el aviso fuera mayor o igual, toda reserva nacería ya dentro de su
    ventana de aviso y el cliente recibiría el "te queda poco" en el mismo
    momento de aceptar la oferta.

    Se valida contra el otro parámetro tal como está en la base, sin importar
    cuál de los dos se esté escribiendo.
    """
    if clave not in (_CLAVE_VENTANA_PAGO, _CLAVE_AVISO_PREVIO):
        return

    nuevo = _como_entero_positivo(clave, valor)

    if clave == _CLAVE_VENTANA_PAGO:
        ventana = nuevo
        aviso = _como_entero_positivo(
            _CLAVE_AVISO_PREVIO, get_valor(db, _CLAVE_AVISO_PREVIO, 15)
        )
    else:
        aviso = nuevo
        ventana = _como_entero_positivo(
            _CLAVE_VENTANA_PAGO, get_valor(db, _CLAVE_VENTANA_PAGO, 60)
        )

    if aviso >= ventana:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"El aviso previo ({aviso} min) debe ser menor que la ventana de "
                f"pago ({ventana} min); si no, el cliente recibiría el aviso al "
                "instante de aceptar la oferta"
            ),
        )


class ParametroSistemaService(IParametroSistemaService):
    def listar(self, db: Session) -> list[ParametroSistemaSchema]:
        return [
            ParametroSistemaSchema.model_validate(p) for p in list_parametros(db)
        ]

    def obtener(self, db: Session, clave: str) -> ParametroSistemaSchema:
        parametro = get_parametro(db, clave)
        if parametro is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Parametro '{clave}' no encontrado",
            )
        return ParametroSistemaSchema.model_validate(parametro)

    def obtener_valor(self, db: Session, clave: str, default: Any = None) -> Any:
        return get_valor(db, clave, default)

    def actualizar(
        self,
        db: Session,
        clave: str,
        data: ParametroSistemaUpsertRequest,
        usuario_id: int,
    ) -> ParametroSistemaSchema:
        if get_parametro(db, clave) is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Parametro '{clave}' no encontrado. Usa crear() para uno nuevo.",
            )
        _validar_coherencia_reserva(db, clave, data.valor)
        parametro = upsert_parametro(db, clave, data.valor, data.descripcion, usuario_id)
        return ParametroSistemaSchema.model_validate(parametro)

    def crear(
        self,
        db: Session,
        clave: str,
        data: ParametroSistemaUpsertRequest,
        usuario_id: int,
    ) -> ParametroSistemaSchema:
        if get_parametro(db, clave) is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"El parametro '{clave}' ya existe. Usa actualizar() para cambiarlo.",
            )
        _validar_coherencia_reserva(db, clave, data.valor)
        parametro = upsert_parametro(db, clave, data.valor, data.descripcion, usuario_id)
        return ParametroSistemaSchema.model_validate(parametro)


def get_parametro_sistema_service() -> IParametroSistemaService:
    return ParametroSistemaService()
