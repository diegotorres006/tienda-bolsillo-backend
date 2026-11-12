"""
Manejador de excepciones globales para la aplicación Tienda Bolsillo Service.

Este módulo centraliza la política de traducción de errores de dominio (Python Exceptions)
a errores de protocolo (HTTP Status Codes). Permite que los servicios lancen errores
semánticos (ej: "Email ya existe") sin preocuparse por la capa de transporte HTTP.
"""

import logging

from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

logger = logging.getLogger(__name__)

from tdservice.app.core.exceptions import (
    AccountDeletionBlockedError,
    AccountNumberAlreadyExistsError,
    AccountSuspensionBlockedError,
    BankNotFoundError,
    BaseAppException,
    ClientCodeGenerationError,
    ClienteNivelInsuficienteError,
    DatabaseError,
    DataUsageNotAcceptedError,
    EmailAlreadyExistsError,
    EmailNotFoundError,
    ExpiredResetTokenError,
    FileTooLargeError,
    IdentificationNumberAlreadyExistsError,
    InvalidFileTypeError,
    InvalidIdentificationNumberError,
    InvalidResetTokenError,
    InvalidSolicitudStateError,
    LocationCoverageError,
    MissingRequiredDocumentsError,
    PendingIdentityUpdateError,
    ProveedorNivelInsuficienteError,
    ProviderCodeGenerationError,
    ResetTokenAlreadyUsedError,
    ResourceNotFoundError,
    RUCAlreadyExistsError,
    SMTPEmailError,
    SolicitudNotFoundError,
    TermsNotAcceptedError,
)

EXCEPTION_STATUS_MAP = {
    AccountDeletionBlockedError: status.HTTP_409_CONFLICT,
    AccountSuspensionBlockedError: status.HTTP_409_CONFLICT,
    TermsNotAcceptedError: status.HTTP_400_BAD_REQUEST,
    DataUsageNotAcceptedError: status.HTTP_400_BAD_REQUEST,
    InvalidIdentificationNumberError: status.HTTP_400_BAD_REQUEST,
    InvalidResetTokenError: status.HTTP_400_BAD_REQUEST,
    ExpiredResetTokenError: status.HTTP_400_BAD_REQUEST,
    ResetTokenAlreadyUsedError: status.HTTP_400_BAD_REQUEST,
    MissingRequiredDocumentsError: status.HTTP_400_BAD_REQUEST,
    InvalidFileTypeError: status.HTTP_400_BAD_REQUEST,
    FileTooLargeError: status.HTTP_413_CONTENT_TOO_LARGE,
    EmailAlreadyExistsError: status.HTTP_409_CONFLICT,
    IdentificationNumberAlreadyExistsError: status.HTTP_409_CONFLICT,
    RUCAlreadyExistsError: status.HTTP_409_CONFLICT,
    AccountNumberAlreadyExistsError: status.HTTP_409_CONFLICT,
    BankNotFoundError: status.HTTP_422_UNPROCESSABLE_ENTITY,
    ClientCodeGenerationError: status.HTTP_500_INTERNAL_SERVER_ERROR,
    ProviderCodeGenerationError: status.HTTP_500_INTERNAL_SERVER_ERROR,
    DatabaseError: status.HTTP_500_INTERNAL_SERVER_ERROR,
    SMTPEmailError: status.HTTP_500_INTERNAL_SERVER_ERROR,
    EmailNotFoundError: status.HTTP_404_NOT_FOUND,
    ResourceNotFoundError: status.HTTP_404_NOT_FOUND,
    LocationCoverageError: status.HTTP_422_UNPROCESSABLE_ENTITY,
    PendingIdentityUpdateError: status.HTTP_409_CONFLICT,
    SolicitudNotFoundError: status.HTTP_404_NOT_FOUND,
    InvalidSolicitudStateError: status.HTTP_409_CONFLICT,
    ClienteNivelInsuficienteError: status.HTTP_403_FORBIDDEN,
    ProveedorNivelInsuficienteError: status.HTTP_403_FORBIDDEN,
}


def app_exception_handler(request: Request, exc: BaseAppException) -> JSONResponse:
    """
    Función Middleware para capturar excepciones personalizadas.

    Se registra en la instancia principal de FastAPI para interceptar cualquier
    `BaseAppException` que suba por la pila de llamadas.

    Lógica:
    1. Identifica el tipo (clase) de la excepción recibida.
    2. Busca su código HTTP correspondiente en `EXCEPTION_STATUS_MAP`.
    3. Si la excepción no está mapeada, aplica un fallback seguro (500 Internal Server Error).
    4. Retorna un JSON estandarizado con la clave `detail`.

    Args:
        request (Request): La petición HTTP que causó el error.
        exc (BaseAppException): La instancia de la excepción lanzada.

    Returns:
        JSONResponse: Respuesta HTTP con el código de estado y mensaje JSON.
    """
    status_code = EXCEPTION_STATUS_MAP.get(
        type(exc), status.HTTP_500_INTERNAL_SERVER_ERROR
    )

    if status_code >= 500:
        logger.exception(
            "Error 500 en %s %s: %s", request.method, request.url.path, exc.message
        )

    return JSONResponse(status_code=status_code, content={"detail": exc.message})


def register_global_exception_handlers(app: FastAPI):
    """Registrar handlers adicionales globales (SQLAlchemy, BussinesException, genérico).

    Esta función reemplaza la implementación que estaba en
    `tdservice.app.exceptions.global_exceptions_handlers` y centraliza
    el registro dentro de `core`.
    """
    from fastapi.responses import JSONResponse

    # Import locally to avoid import cycles at module import time
    from sqlalchemy.exc import SQLAlchemyError

    from tdservice.app.core.exceptions import BussinesException

    @app.exception_handler(SQLAlchemyError)
    async def sqlalchemy_exception_handler(request: Request, exc: SQLAlchemyError):
        # El detalle real (nombre de columna/tabla, constraint violado, etc.)
        # NUNCA se expone al cliente -- solo se loguea server-side. Antes esto
        # se descartaba por completo, dejando cualquier 500 de DB indiagnosticable
        # desde los logs.
        logger.exception(
            "Error de base de datos en %s %s", request.method, request.url.path
        )
        return JSONResponse(
            status_code=500,
            content={"detail": "Error interno en la base de datos."},
        )

    @app.exception_handler(BussinesException)
    async def bussines_exception_handler(request: Request, exc: BussinesException):
        if exc.status_code >= 500:
            logger.exception(
                "Error 500 en %s %s: %s", request.method, request.url.path, exc.detail
            )
        return JSONResponse(
            status_code=exc.status_code,
            content={"detail": exc.detail},
        )

    @app.exception_handler(Exception)
    async def generic_exception_handler(request: Request, exc: Exception):
        # Catch-all: cualquier excepcion no mapeada a un handler mas especifico
        # cae aqui. Antes se descartaba sin loguear -- era el peor caso posible
        # para diagnosticar, ya que ni siquiera se sabia que clase de excepcion fue.
        logger.exception(
            "Excepcion no manejada en %s %s", request.method, request.url.path
        )
        return JSONResponse(
            status_code=500,
            content={"detail": "Error interno del servidor."},
        )
