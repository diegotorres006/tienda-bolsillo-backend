"""
Controller for managing request (solicitud) operations.

This module handles the business logic for request creation and retrieval,
coordinating between the API layer and service layer.
"""

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import (
    ClientNotFoundError,
    InvalidBase64ImageError,
    InvalidRequestDataError,
)
from tdservice.app.models import Cliente
from tdservice.app.schemas.request.solicitud import (
    SolicitudCreateRequest,
    SolicitudUpdateRequest,
)
from tdservice.app.schemas.response.solicitud import SolicitudCreateResponse
from tdservice.app.services.request_service import RequestService
from tdservice.app.utils.location_validation import validate_cuenca_coverage


class RequestController:
    """
    Controller for handling request (solicitud) operations.

    Coordinates between API endpoints and business logic services.
    Handles validation, error handling, and response formatting.
    """

    @staticmethod
    def create_request(
        db: Session,
        cliente: Cliente,
        request_data: SolicitudCreateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse:
        """
        Create a new request with item list image.

        This method validates the client exists, validates the request data,
        and delegates to the RequestService to persist the request.

        Args:
            db: Database session
            cliente: Cliente object for the authenticated user
            request_data: Request creation schema with description and base64 image

        Returns:
            SolicitudCreateResponse: Created request with all details

        Raises:
            HTTPException 400: If the base64 image is invalid
            HTTPException 400: If the request data is incomplete or invalid
            HTTPException 404: If the cliente is not found
            HTTPException 422: If the location is outside the coverage area
            HTTPException 500: If there's a database error
        """
        validate_cuenca_coverage(db, request_data.latitud, request_data.longitud)

        try:
            if not cliente:
                raise ClientNotFoundError(
                    "No se encontró el perfil de cliente para el usuario autenticado"
                )

            if not request_data.categoria_ids:
                raise InvalidRequestDataError(
                    "Debe seleccionar al menos una categoria"
                )

            return RequestService().create_request(db, cliente, request_data, background_tasks)

        except ClientNotFoundError as e:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=str(e.message),
            )

        except InvalidBase64ImageError as e:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(e.message),
            )

        except InvalidRequestDataError as e:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=str(e.message),
            )

        except ValueError as e:
            detail_payload = e.args[0] if e.args else str(e)
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=detail_payload,
            )

        except HTTPException:
            # Ej. RequestService rechazando por SIN_COBERTURA_EN_RADIO: el
            # status y el detail estructurado tienen que llegar tal cual a la
            # app, no convertirse en un 500 opaco.
            raise

        except Exception:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Error al crear la solicitud. Por favor intente más tarde.",
            )

    @staticmethod
    def update_request(
        db: Session,
        cliente: Cliente,
        solicitud_id: int,
        update_data: SolicitudUpdateRequest,
        background_tasks: BackgroundTasks | None = None,
    ) -> SolicitudCreateResponse:
        """Update an existing request owned by the authenticated cliente.

        Validates ownership and delegates the update to the service layer.
        Returns the updated request data.
        """
        if update_data.latitud is not None and update_data.longitud is not None:
            validate_cuenca_coverage(db, update_data.latitud, update_data.longitud)

        try:
            if not cliente:
                raise ClientNotFoundError(
                    "No se encontró el perfil de cliente para el usuario autenticado"
                )

            return RequestService().update_request(
                db=db,
                cliente_id=cliente.id,
                solicitud_id=solicitud_id,
                descripcion=update_data.descripcion,
                fotos_base64=update_data.fotos_base64,
                latitud=update_data.latitud,
                longitud=update_data.longitud,
                radio_busqueda_km=update_data.radio_busqueda_km,
                fecha_expiracion_str=update_data.fecha_expiracion,
                tipo_solicitud=update_data.tipo_solicitud,
                categoria_ids=update_data.categoria_ids,
                categoria_otro=update_data.categoria_otro,
                cliente_direccion_id=update_data.cliente_direccion_id,
                apply_cliente_direccion=(
                    "cliente_direccion_id" in update_data.model_fields_set
                ),
                referencia_entrega=update_data.referencia_entrega,
                calle_principal=update_data.calle_principal,
                calle_secundaria=update_data.calle_secundaria,
                numero_casa=update_data.numero_casa,
                confirmar_sin_cobertura=update_data.confirmar_sin_cobertura,
                background_tasks=background_tasks,
            )
        except ClientNotFoundError as e:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=str(e.message),
            )
        except PermissionError as e:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=str(e),
            )
        except ValueError as e:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=str(e),
            )
        except HTTPException:
            # Ej. RequestService.update_request() rechazando por estado no
            # ACTIVO — dejar pasar el status/detail original en vez de que
            # el except genérico de abajo lo reemplace por un 500 opaco.
            raise
        except Exception:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Error al actualizar la solicitud. Por favor intente más tarde.",
            )

    @staticmethod
    def delete_request(
        db: Session,
        cliente: Cliente,
        solicitud_id: int,
    ) -> None:
        """Delete a request owned by the authenticated cliente."""
        try:
            if not cliente:
                raise ClientNotFoundError(
                    "No se encontró el perfil de cliente para el usuario autenticado"
                )
            RequestService().delete_request(db, cliente.id, solicitud_id)
        except ClientNotFoundError as e:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=str(e.message),
            )
        except PermissionError as e:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=str(e),
            )
        except ValueError as e:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=str(e),
            )
        except HTTPException:
            # Ej. RequestService.delete_request() rechazando por estado no
            # ACTIVO — dejar pasar el status/detail original en vez de que
            # el except genérico de abajo lo reemplace por un 500 opaco.
            raise
        except Exception as e:
            import traceback
            traceback.print_exc()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error al eliminar la solicitud: {e!s}",
            )
