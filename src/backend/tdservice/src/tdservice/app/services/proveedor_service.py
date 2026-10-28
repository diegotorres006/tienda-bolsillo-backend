from datetime import datetime

from fastapi import HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.models.enums import EstadoProveedorEnum
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.repository.cliente_repository import (
    get_cliente_by_usuario_id,
)
from tdservice.app.repository.proveedor_repository import (
    create_proveedor,
    delete_proveedor,
    get_proveedor_by_id,
    get_proveedor_by_usuario_id,
    get_proveedor_operado_by_usuario_id,
    update_proveedor,
)
from tdservice.app.schemas.request.proveedor import (
    ProveedorCreateRequest,
    ProveedorUpdateRequest,
)
from tdservice.app.schemas.response.proveedor import (
    LocalProveedorBaseSchema,
    ProveedorPublicSchema,
    ProveedorSchema,
)
from tdservice.app.services.account_deletion_service import AccountDeletionService
from tdservice.app.services.interfaces.proveedor_service import IProveedorService
from tdservice.app.utils.identification import validate


class ProveedorService(IProveedorService):
    """
    Servicio encargado de manejar las operaciones relacionadas con proveedores.
    """

    def _generate_provider_code(self, db: Session, tipo_persona: str) -> str:
        """Genera un código único para un proveedor."""
        last_provider = (
            db.query(Proveedor)
            .filter(Proveedor.codigo_proveedor.like(f"PR-{tipo_persona}-%"))
            .order_by(Proveedor.id.desc())
            .first()
        )
        
        if last_provider:
            try:
                last_number = int(last_provider.codigo_proveedor.split("-")[-1])
                new_number = last_number + 1
            except (ValueError, IndexError):
                new_number = 1
        else:
            new_number = 1
        
        code = f"PR-{tipo_persona}-{new_number:04d}"
        
        if db.query(Proveedor).filter(Proveedor.codigo_proveedor == code).first():
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"No se pudo generar un código de proveedor único: {code}",
            )
        
        return code

    def _proveedor_to_schema(self, proveedor: Proveedor) -> ProveedorSchema:
        """Convierte un modelo Proveedor a ProveedorSchema con IDs de relaciones."""
        return ProveedorSchema(
            id=proveedor.id,
            tipo_persona=proveedor.tipo_persona,
            ruc=proveedor.ruc,
            cedula=proveedor.cedula,
            codigo_proveedor=proveedor.codigo_proveedor,
            nombre_comercial=proveedor.nombre_comercial,
            razon_social=proveedor.razon_social,
            primer_nombre_representante=proveedor.primer_nombre_representante,
            segundo_nombre_representante=proveedor.segundo_nombre_representante,
            apellido_paterno_representante=proveedor.apellido_paterno_representante,
            apellido_materno_representante=proveedor.apellido_materno_representante,
            fecha_nacimiento_representante=proveedor.fecha_nacimiento_representante,
            sexo_representante=proveedor.sexo_representante,
            fecha_inicio_actividad_comercial=proveedor.fecha_inicio_actividad_comercial,
            vendedor_asignado=proveedor.vendedor_asignado,
            acepta_pedidos_automaticamente=proveedor.acepta_pedidos_automaticamente,
            estado=proveedor.estado,
            foto_perfil_id=proveedor.foto_perfil_id,
            created_at=proveedor.created_at,
            updated_at=proveedor.updated_at,
            telefono_ids=[t.id for t in proveedor.telefonos],
            direccion_ids=[d.id for d in proveedor.direcciones],
            local_ids=[l.id for l in proveedor.locales],
            categoria_ids=[c.id for c in proveedor.categorias],
        )

    def _proveedor_to_public_schema(self, proveedor: Proveedor) -> ProveedorPublicSchema:
        """Convierte un modelo Proveedor a ProveedorPublicSchema (sin datos sensibles)."""
        locales_schemas = [
            LocalProveedorBaseSchema.model_validate(local)
            for local in proveedor.locales
        ]
        
        return ProveedorPublicSchema(
            id=proveedor.id,
            tipo_persona=proveedor.tipo_persona,
            ruc=proveedor.ruc,  # RUC no es sensible para proveedores
            codigo_proveedor=proveedor.codigo_proveedor,
            nombre_comercial=proveedor.nombre_comercial,
            razon_social=proveedor.razon_social,
            primer_nombre_representante=proveedor.primer_nombre_representante,
            segundo_nombre_representante=proveedor.segundo_nombre_representante,
            apellido_paterno_representante=proveedor.apellido_paterno_representante,
            apellido_materno_representante=proveedor.apellido_materno_representante,
            fecha_nacimiento_representante=proveedor.fecha_nacimiento_representante,
            sexo_representante=proveedor.sexo_representante,
            fecha_inicio_actividad_comercial=proveedor.fecha_inicio_actividad_comercial,
            vendedor_asignado=proveedor.vendedor_asignado,
            estado=proveedor.estado,
            foto_perfil_id=proveedor.foto_perfil_id,
            created_at=proveedor.created_at,
            updated_at=proveedor.updated_at,
            direccion_ids=[d.id for d in proveedor.direcciones],
            categoria_ids=[c.id for c in proveedor.categorias],
            locales=locales_schemas,
        )

    def create_proveedor(
        self,
        db: Session, proveedor_data: ProveedorCreateRequest, usuario_id: int
    ) -> ProveedorSchema:
        """
        Crea un nuevo proveedor en la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_data (ProveedorCreateRequest): Datos del proveedor a crear
            usuario_id (int): ID del usuario autenticado

        Returns:
            ProveedorSchema: Proveedor creado

        Raises:
            HTTPException: Si el usuario ya tiene un perfil o hay errores
        """
        existing_proveedor = get_proveedor_by_usuario_id(db, usuario_id)
        if existing_proveedor:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El usuario ya tiene un perfil de proveedor",
            )

        existing_cliente = get_cliente_by_usuario_id(db, usuario_id)
        if existing_cliente:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El usuario ya tiene un perfil de cliente",
            )

        if not validate(proveedor_data.ruc):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"El RUC {proveedor_data.ruc} no es válido",
            )

        existing_ruc = (
            db.query(Proveedor)
            .filter(Proveedor.ruc == proveedor_data.ruc)
            .first()
        )
        if existing_ruc:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"El RUC {proveedor_data.ruc} ya está registrado",
            )

        existing_cedula = (
            db.query(Proveedor)
            .filter(Proveedor.cedula == proveedor_data.cedula)
            .first()
        )
        if existing_cedula:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"La cédula {proveedor_data.cedula} ya está registrada",
            )

        try:
            provider_code = self._generate_provider_code(
                db, proveedor_data.tipo_persona.value
            )

            proveedor = Proveedor(
                usuario_id=usuario_id,
                tipo_persona=proveedor_data.tipo_persona,
                ruc=proveedor_data.ruc,
                cedula=proveedor_data.cedula,
                codigo_proveedor=provider_code,
                nombre_comercial=proveedor_data.nombre_comercial,
                razon_social=proveedor_data.razon_social,
                primer_nombre_representante=proveedor_data.primer_nombre_representante,
                segundo_nombre_representante=proveedor_data.segundo_nombre_representante,
                apellido_paterno_representante=proveedor_data.apellido_paterno_representante,
                apellido_materno_representante=proveedor_data.apellido_materno_representante,
                fecha_nacimiento_representante=proveedor_data.fecha_nacimiento_representante,
                sexo_representante=proveedor_data.sexo_representante,
                fecha_inicio_actividad_comercial=proveedor_data.fecha_inicio_actividad_comercial,
                vendedor_asignado=proveedor_data.vendedor_asignado,
                estado=EstadoProveedorEnum.PENDIENTE,
            )

            created_proveedor = create_proveedor(db, proveedor)
            return self._proveedor_to_schema(created_proveedor)

        except IntegrityError:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Error de integridad en la base de datos",
            )
        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al crear el proveedor: {e!s}",
            )

    def get_my_proveedor(self, db: Session, usuario_id: int) -> ProveedorSchema:
        """
        Obtiene el perfil completo del proveedor del usuario autenticado.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            usuario_id (int): ID del usuario autenticado

        Returns:
            ProveedorSchema: Perfil completo del proveedor

        Raises:
            HTTPException: Si el proveedor no existe
        """
        proveedor = get_proveedor_operado_by_usuario_id(db, usuario_id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Proveedor no encontrado",
            )

        return self._proveedor_to_schema(proveedor)

    def get_proveedor_by_id(self, db: Session, proveedor_id: int) -> ProveedorPublicSchema:
        """
        Obtiene el perfil público de un proveedor por su ID.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_id (int): ID del proveedor

        Returns:
            ProveedorPublicSchema: Perfil público del proveedor (sin datos sensibles)

        Raises:
            HTTPException: Si el proveedor no existe
        """
        proveedor = get_proveedor_by_id(db, proveedor_id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Proveedor no encontrado",
            )

        return self._proveedor_to_public_schema(proveedor)

    def update_proveedor(
        self,
        db: Session,
        proveedor_id: int,
        proveedor_data: ProveedorUpdateRequest,
        usuario_id: int,
    ) -> ProveedorSchema:
        """
        Actualiza un proveedor existente.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_id (int): ID del proveedor a actualizar
            proveedor_data (ProveedorUpdateRequest): Datos a actualizar
            usuario_id (int): ID del usuario autenticado

        Returns:
            ProveedorSchema: Proveedor actualizado

        Raises:
            HTTPException: Si el proveedor no existe, no tiene permisos, o hay errores
        """
        proveedor = get_proveedor_by_id(db, proveedor_id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Proveedor no encontrado",
            )

        if proveedor.usuario_id != usuario_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tiene permisos para actualizar este perfil",
            )

        try:
            if proveedor_data.tipo_persona is not None:
                proveedor.tipo_persona = proveedor_data.tipo_persona
            if proveedor_data.nombre_comercial is not None:
                proveedor.nombre_comercial = proveedor_data.nombre_comercial
            if proveedor_data.razon_social is not None:
                proveedor.razon_social = proveedor_data.razon_social
            if proveedor_data.primer_nombre_representante is not None:
                proveedor.primer_nombre_representante = proveedor_data.primer_nombre_representante
            if proveedor_data.segundo_nombre_representante is not None:
                proveedor.segundo_nombre_representante = proveedor_data.segundo_nombre_representante
            if proveedor_data.apellido_paterno_representante is not None:
                proveedor.apellido_paterno_representante = proveedor_data.apellido_paterno_representante
            if proveedor_data.apellido_materno_representante is not None:
                proveedor.apellido_materno_representante = proveedor_data.apellido_materno_representante
            if proveedor_data.fecha_nacimiento_representante is not None:
                proveedor.fecha_nacimiento_representante = proveedor_data.fecha_nacimiento_representante
            if proveedor_data.sexo_representante is not None:
                proveedor.sexo_representante = proveedor_data.sexo_representante
            if proveedor_data.fecha_inicio_actividad_comercial is not None:
                proveedor.fecha_inicio_actividad_comercial = proveedor_data.fecha_inicio_actividad_comercial
            if proveedor_data.vendedor_asignado is not None:
                proveedor.vendedor_asignado = proveedor_data.vendedor_asignado
            if proveedor_data.acepta_pedidos_automaticamente is not None:
                proveedor.acepta_pedidos_automaticamente = (
                    proveedor_data.acepta_pedidos_automaticamente
                )

            proveedor.updated_at = datetime.now()
            updated_proveedor = update_proveedor(db, proveedor)
            return self._proveedor_to_schema(updated_proveedor)

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al actualizar el proveedor: {e!s}",
            )

    def delete_proveedor(self, db: Session, proveedor_id: int, usuario_id: int) -> None:
        """
        Elimina un proveedor de la base de datos.

        Args:
            db (Session): Sesión activa de SQLAlchemy
            proveedor_id (int): ID del proveedor a eliminar
            usuario_id (int): ID del usuario autenticado

        Raises:
            HTTPException: Si el proveedor no existe, no tiene permisos, o hay errores
        """
        proveedor = get_proveedor_by_id(db, proveedor_id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Proveedor no encontrado",
            )

        if proveedor.usuario_id != usuario_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="No tiene permisos para eliminar este perfil",
            )

        # Sin este chequeo se evaden las condiciones de bloqueo de
        # account_deletion_service.py. AccountDeletionBlockedError la captura
        # un handler global de FastAPI y la mapea a 409. (El equivalente para
        # Cliente, delete_cliente(), se eliminó por ser una puerta trasera
        # combinado con create_cliente() -- este de Proveedor queda pendiente
        # de la misma revisión.)
        AccountDeletionService().check_blocking_conditions(db, None, proveedor)

        try:
            deleted = delete_proveedor(db, proveedor_id)
            if not deleted:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="No se pudo eliminar el proveedor",
                )

        except HTTPException:
            raise
        except Exception as e:
            db.rollback()
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error inesperado al eliminar el proveedor: {e!s}",
            )



def get_proveedor_service() -> IProveedorService:
    return ProveedorService()
