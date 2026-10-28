from fastapi import HTTPException, status
from sqlalchemy.orm import Session

from tdservice.app.models.Imagen import Imagen
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.image_repository import (
    create_image,
    update_image,
)
from tdservice.app.repository.profile_repository import (
    get_cliente_by_usuario_id,
    get_proveedor_by_usuario_id,
    update_cliente_foto_perfil,
    update_proveedor_foto_perfil,
)
from tdservice.app.schemas.request.imagen import (
    ImagenCreateRequest,
    ImagenUpdateRequest,
)
from tdservice.app.schemas.response.imagen import ImagenIdSchema
from tdservice.app.services.interfaces.profile_service import IProfileService
from tdservice.app.utils.imagen_policy import campos_imagen, desde_base64


class ProfileService(IProfileService):
    """
    Servicio de dominio para la gestión de recursos multimedia del perfil de usuario.
    
    Responsabilidades:
    - Orquestar la carga y actualización de fotos de perfil (Base64).
    - Garantizar la integridad referencial entre Usuarios, Perfiles (Cliente/Proveedor) e Imágenes.
    - Manejar las reglas de negocio sobre la existencia previa de imágenes.
    """

    def create_client_profile_image(
        self,
        db: Session, user: Usuario, data: ImagenCreateRequest
    ) -> ImagenIdSchema:
        """
        Asigna una nueva foto de perfil a un Cliente.
        
        Reglas de Negocio:
        1. El usuario debe tener un perfil de Cliente asociado.
        2. El Cliente NO debe tener una foto de perfil previa (para actualizar, usar update).

        Args:
            db (Session): Sesión de base de datos.
            user (Usuario): Entidad del usuario autenticado.
            data (ImagenCreateRequest): DTO con el contenido de la imagen en Base64.

        Returns:
            ImagenIdSchema: El ID de la imagen recién creada.

        Raises:
            HTTPException (404): Si el usuario no tiene perfil de Cliente.
            HTTPException (400): Si el cliente ya posee una foto de perfil asignada.
        """

        cliente = get_cliente_by_usuario_id(db, user.id)
        if not cliente:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Cliente no encontrado para el usuario con ID: {user.id}"
            )
        
        if cliente.foto_perfil_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El cliente ya tiene una foto de perfil."
            )

        image = Imagen(**campos_imagen(data.contenido_base64))
        created_image = create_image(db, image)
        
        update_cliente_foto_perfil(db, cliente.id, created_image.id)
        
        return ImagenIdSchema(id=created_image.id)

    def update_client_profile_image(
        self,
        db: Session, user: Usuario, data: ImagenUpdateRequest
    ) -> ImagenIdSchema:
        """
        Actualiza la foto de perfil existente de un Cliente.

        Args:
            db (Session): Sesión de base de datos.
            user (Usuario): Entidad del usuario autenticado.
            data (ImagenUpdateRequest): DTO con el nuevo contenido Base64.

        Returns:
            ImagenIdSchema: El ID de la imagen actualizada.

        Raises:
            HTTPException (404): Si el cliente no existe o no tiene una foto previa para actualizar.
        """
        cliente = get_cliente_by_usuario_id(db, user.id)
        if not cliente:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Cliente no encontrado para el usuario con ID: {user.id}"
            )
        
        if not cliente.foto_perfil_id:
            raise HTTPException( status_code=status.HTTP_404_NOT_FOUND,
                detail="El cliente no tiene una foto de perfil."
            )
        
        updated_image = update_image(
            db, cliente.foto_perfil_id, *desde_base64(data.contenido_base64)
        )
        
        return ImagenIdSchema(id=updated_image.id)

    def create_provider_profile_image(
        self,
        db: Session, user: Usuario, data: ImagenCreateRequest
    ) -> ImagenIdSchema:
        """
        Asigna una nueva foto de perfil a un Proveedor.
        
        Sigue la misma lógica restrictiva que `create_client_profile_image`:
        falla si ya existe una imagen asignada.
        
        Args:
            db (Session): Sesión de base de datos.
            user (Usuario): Usuario autenticado.
            data (ImagenCreateRequest): Payload de la imagen.

        Returns:
            ImagenIdSchema: ID de la nueva imagen.
        """
        proveedor = get_proveedor_by_usuario_id(db, user.id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Proveedor no encontrado para el usuario con ID: {user.id}"
            )
        
        if proveedor.foto_perfil_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El proveedor ya tiene una foto de perfil."
            )

        image = Imagen(**campos_imagen(data.contenido_base64))
        created_image = create_image(db, image)
        
        update_proveedor_foto_perfil(db, proveedor.id, created_image.id)
        
        return ImagenIdSchema(id=created_image.id)

    def update_provider_profile_image(
        self,
        db: Session, user: Usuario, data: ImagenUpdateRequest
    ) -> ImagenIdSchema:
        """
        Actualiza el contenido de la foto de perfil de un Proveedor.
        
        Args:
            db (Session): Sesión de base de datos.
            user (Usuario): Usuario autenticado.
            data (ImagenUpdateRequest): Nuevo contenido de la imagen.

        Returns:
            ImagenIdSchema: ID de la imagen actualizada.
        """
        proveedor = get_proveedor_by_usuario_id(db, user.id)
        if not proveedor:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Proveedor no encontrado para el usuario con ID: {user.id}"
            )
        
        if not proveedor.foto_perfil_id:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="El proveedor no tiene una foto de perfil."
            )
        
        updated_image = update_image(
            db, proveedor.foto_perfil_id, *desde_base64(data.contenido_base64)
        )
        
        return ImagenIdSchema(id=updated_image.id)


def get_profile_service() -> IProfileService:
    return ProfileService()
