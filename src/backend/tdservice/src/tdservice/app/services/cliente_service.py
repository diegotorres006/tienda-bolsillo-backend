from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.Cliente import Cliente
from tdservice.app.repository.cliente_repository import (
    get_cliente_by_id,
    get_cliente_by_usuario_id,
)
from tdservice.app.schemas.response.cliente import (
    ClientePublicSchema,
    ClienteSchema,
)
from tdservice.app.services.interfaces.cliente_service import IClienteService


class ClienteService(IClienteService):
    """
    Servicio encargado de manejar las operaciones relacionadas con clientes.

    La creación y eliminación de clientes NO viven acá a propósito: el alta
    real es signup_service.register_customer (registro atómico N0, con
    Usuario+Cliente en la misma transacción) y la baja real es
    AccountDeletionService vía /profile/account (anonimiza y revoca sesión).
    Este servicio antes tenía create_cliente/delete_cliente propios que
    dejaban al Usuario huérfano y permitían recrear el Cliente autodeclarando
    tipo_persona/es_extranjero/tipo_identificacion/numero_identificacion sin
    documentos ni aprobación -- se eliminaron por ser una puerta trasera al
    flujo de verificación de Nivel 1.
    """

    def _cliente_to_schema(self, cliente: Cliente) -> ClienteSchema:
        """Convierte un modelo Cliente a ClienteSchema con IDs de relaciones."""
        return ClienteSchema(
            id=cliente.id,
            tipo_persona=cliente.tipo_persona,
            es_extranjero=cliente.es_extranjero,
            tipo_identificacion=cliente.tipo_identificacion,
            numero_identificacion=cliente.numero_identificacion,
            codigo_cliente=cliente.codigo_cliente,
            primer_nombre=cliente.primer_nombre,
            segundo_nombre=cliente.segundo_nombre,
            apellido_paterno=cliente.apellido_paterno,
            apellido_materno=cliente.apellido_materno,
            fecha_nacimiento=cliente.fecha_nacimiento,
            fecha_constitucion=cliente.fecha_constitucion,
            sexo=cliente.sexo,
            edad=cliente.edad,
            estado=cliente.estado,
            nivel_registro=cliente.nivel_registro,
            foto_perfil_id=cliente.foto_perfil_id,
            created_at=cliente.created_at,
            updated_at=cliente.updated_at,
            telefono_ids=[t.id for t in cliente.telefonos],
            direccion_ids=[d.id for d in cliente.direcciones],
        )

    def _cliente_to_public_schema(self, cliente: Cliente) -> ClientePublicSchema:
        """Convierte un modelo Cliente a ClientePublicSchema (sin datos sensibles)."""
        return ClientePublicSchema(
            id=cliente.id,
            tipo_persona=cliente.tipo_persona,
            es_extranjero=cliente.es_extranjero,
            codigo_cliente=cliente.codigo_cliente,
            primer_nombre=cliente.primer_nombre,
            segundo_nombre=cliente.segundo_nombre,
            apellido_paterno=cliente.apellido_paterno,
            apellido_materno=cliente.apellido_materno,
            fecha_nacimiento=cliente.fecha_nacimiento,
            fecha_constitucion=cliente.fecha_constitucion,
            sexo=cliente.sexo,
            edad=cliente.edad,
            estado=cliente.estado,
            foto_perfil_id=cliente.foto_perfil_id,
            created_at=cliente.created_at,
            updated_at=cliente.updated_at,
            direccion_ids=[d.id for d in cliente.direcciones],
        )

    def get_my_cliente(self, db: Session, usuario_id: int) -> ClienteSchema:
        """
        Obtiene el perfil completo del cliente del usuario autenticado.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            usuario_id (int): ID del usuario autenticado

        Returns:
            ClienteSchema: Perfil completo del cliente

        Raises:
            HTTPException: Si el cliente no existe
        """
        cliente = get_cliente_by_usuario_id(db, usuario_id)
        if not cliente:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Cliente no encontrado",
            )

        return self._cliente_to_schema(cliente)

    def get_cliente_by_id(self, db: Session, cliente_id: int) -> ClientePublicSchema:
        """
        Obtiene el perfil público de un cliente por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            cliente_id (int): ID del cliente

        Returns:
            ClientePublicSchema: Perfil público del cliente (sin datos sensibles)

        Raises:
            HTTPException: Si el cliente no existe
        """
        cliente = get_cliente_by_id(db, cliente_id)
        if not cliente:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Cliente no encontrado",
            )

        return self._cliente_to_public_schema(cliente)


def get_cliente_service() -> IClienteService:
    return ClienteService()
