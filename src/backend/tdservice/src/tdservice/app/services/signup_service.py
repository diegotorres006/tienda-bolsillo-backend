import logging
from tdservice.app.services.business_email_outbox import enqueue_business_email
import secrets
import string
from datetime import datetime

from email_validator import EmailNotValidError, validate_email
from fastapi import HTTPException
from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.core.exceptions import (
    AccountNumberAlreadyExistsError,
    BankNotFoundError,
    ClientCodeGenerationError,
    DatabaseError,
    DataUsageNotAcceptedError,
    EmailAlreadyExistsError,
    FileTooLargeError,
    IdentificationNumberAlreadyExistsError,
    InvalidFileTypeError,
    InvalidIdentificationNumberError,
    LocationCoverageError,
    MissingRequiredDocumentsError,
    ProviderCodeGenerationError,
    RUCAlreadyExistsError,
    TermsNotAcceptedError,
)
from tdservice.app.models import (
    Banco,
    Canton,
    Cliente,
    Cuenta,
    Direccion,
    Documento,
    EstadoSolicitudActualizacionEnum,
    Imagen,
    LocalProveedor,
    Proveedor,
    RolUsuarioEnum,
    Telefono,
    TipoDocumentoEnum,
    TipoPersonaEnum,
    TiposIdentificacionEnum,
    Usuario,
    UsuarioRol,
)
from tdservice.app.models.enums import (
    EstadoBancoEnum,
    EstadoClienteEnum,
    EstadoCuentaEnum,
    EstadoDireccionEnum,
    EstadoDocumentoEnum,
    EstadoLocalEnum,
    EstadoProveedorEnum,
    EstadoTelefonoEnum,
    EstadoUsuarioEnum,
    NivelRegistroClienteEnum,
    TipoDireccionEnum,
    TipoLocalEnum,
    TipoTelefonoEnum,
)
from tdservice.app.models.SolicitudActualizacion import SolicitudActualizacionIdentidad
from tdservice.app.repository import cuenta_repository
from tdservice.app.schemas.request.cliente import ClienteSignupRequest
from tdservice.app.schemas.request.proveedor import ProveedorSignupRequest
from tdservice.app.schemas.response.cliente import ClienteSchema
from tdservice.app.schemas.response.proveedor import ProveedorSchema
from tdservice.app.schemas.response.usuario import (
    UsuarioClienteSignupResponse,
    UsuarioDetalleSchema,
    UsuarioProveedorSignupResponse,
)
from tdservice.app.services.interfaces.signup_service import ISignupService
from tdservice.app.services.address_service import AddressService
from tdservice.app.services.proveedor_categoria_service import ProveedorCategoriaService
from tdservice.app.utils.files import (
    read_document_file_bytes,
    validate_document_file,
)
from tdservice.app.utils.identification import get_natural_person_ruc_variant, validate
from tdservice.app.utils.imagen_policy import campos_imagen
from tdservice.app.utils.email_validation import should_check_deliverability
from tdservice.app.utils.location_validation import (
    validate_cuenca_coverage,
    validate_ecuador_geography,
)
from tdservice.app.utils.launch_bonus import record_local_activation
from tdservice.app.utils.password import hash_password
from tdservice.app.utils.proveedor_documents import required_documents_for_provider

logger = logging.getLogger(__name__)


def _friendly_error_for_integrity_error(exc: IntegrityError) -> Exception | None:
    """Traduce una carrera real (dos requests concurrentes pasaron el chequeo
    de duplicado en memoria antes de que cualquiera hiciera commit) a la
    misma excepción de negocio que ya usa el caso secuencial, en vez de un
    DatabaseError/500 genérico. Devuelve None si no reconoce la constraint,
    para que el llamante siga cayendo al fallback genérico."""
    diag = getattr(exc.orig, "diag", None)
    constraint_name = (getattr(diag, "constraint_name", None) or "").lower()
    if not constraint_name:
        return None
    if "email" in constraint_name:
        return EmailAlreadyExistsError(
            "El correo ya está registrado. Usa un correo diferente o intenta con la opción 'Recuperar contraseña'."
        )
    if "ruc" in constraint_name:
        return RUCAlreadyExistsError("El RUC ya está registrado. Verifica que sea correcto.")
    if "cedula" in constraint_name or "numero_identificacion" in constraint_name:
        return IdentificationNumberAlreadyExistsError(
            "El número de identificación ya está registrado."
        )
    if "numero_cuenta" in constraint_name:
        return AccountNumberAlreadyExistsError("El número de cuenta ya está registrado.")
    if "codigo_proveedor" in constraint_name:
        return ProviderCodeGenerationError(
            "Colisión generando el código de proveedor, intenta de nuevo."
        )
    if "codigo_cliente" in constraint_name:
        return ClientCodeGenerationError(
            "Colisión generando el código de cliente, intenta de nuevo."
        )
    return None


class SignupService(ISignupService):
    """
    Servicio de dominio encargado de la orquestación del registro de nuevos usuarios.
    Maneja la creación atómica de cuentas para Clientes y Proveedores.
    """
    def _generate_client_code(self, db: Session, tipo_persona: str) -> str:
        """
        Genera un código único secuencial para clientes con formato: CL-{TIPO}-{SECUENCIA}.
        Ejemplo: CL-NAT-0045

        Args:
            db (Session): Sesión de base de datos.
            tipo_persona (str): 'NAT' (Natural) o 'JUR' (Jurídica).

        Returns:
            str: El código generado único.

        Raises:
            ClientCodeGenerationError: Si detecta colisión después de la generación.
        """
        last_client = (
            db.query(Cliente)
            .filter(Cliente.codigo_cliente.like(f"CL-{tipo_persona}-%"))
            .order_by(Cliente.id.desc())
            .first()
        )
        
        if last_client:
            try:
                last_number = int(last_client.codigo_cliente.split("-")[-1])
                new_number = last_number + 1
            except (ValueError, IndexError):
                new_number = 1
        else:
            new_number = 1
        
        code = f"CL-{tipo_persona}-{new_number:04d}"
        
        if db.query(Cliente).filter(Cliente.codigo_cliente == code).first():
            raise ClientCodeGenerationError(
                f"No se pudo generar un código de cliente único: {code}"
            )
        
        return code
    
    def _generate_provider_code(self, db: Session, tipo_persona: str) -> str:
        """
        Genera un código único secuencial para proveedores con formato: PR-{TIPO}-{SECUENCIA}.
        Ejemplo: PR-JUR-0012
        """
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
            raise ProviderCodeGenerationError(
                f"No se pudo generar un código de proveedor único: {code}"
            )
        
        return code
    
    def _resolve_provincia_id(self, db: Session, direccion_data) -> int | None:
        """
        El wizard de registro (Ciudad = cantón buscado a nivel nacional →
        Parroquia) no pide provincia por separado, así que provincia_id
        llega en None aunque canton_id sí venga. Se deriva del cantón para
        que la dirección quede completa (evita joins a través de canton_id
        en cualquier reporte/filtro futuro por provincia).
        """
        if direccion_data.provincia_id is not None:
            return direccion_data.provincia_id
        if direccion_data.canton_id is None:
            return None
        canton = db.query(Canton).filter(Canton.id == direccion_data.canton_id).first()
        return canton.provincia_id if canton else None

    def _generate_local_code(self, db: Session, tipo_local: str) -> str:
        """
        Genera un código alfanumérico aleatorio para identificar un local/sucursal.
        Formato: LOC-{TIPO}-{RANDOM}
        Ejemplo: LOC-MATRIZ-A1B2C3D4
        """
        prefix = f"LOC-{tipo_local}-"
        max_suffix_length = 20 - len(prefix)
        
        alphabet = string.ascii_uppercase + string.digits
        max_attempts = 100
        
        for _ in range(max_attempts):
            suffix = ''.join(secrets.choice(alphabet) for _ in range(max_suffix_length))
            code = f"{prefix}{suffix}"
            
            if not db.query(LocalProveedor).filter(LocalProveedor.codigo_local == code).first():
                return code
        
        raise ProviderCodeGenerationError(
            f"No se pudo generar un código de local único después de {max_attempts} intentos"
        )
    
    def _create_cuentas(
        self,
        db: Session,
        usuario_id: int,
        cuentas_data: list,
        estado: EstadoCuentaEnum = EstadoCuentaEnum.ACTIVO,
    ) -> list[Cuenta]:
        """
        Crea y persiste los registros Cuenta dentro de la transacción activa.
        Valida que el banco exista y que el número de cuenta sea único.
        No hace commit — el llamador es responsable.
        """
        created: list[Cuenta] = []
        for cuenta_data in cuentas_data:
            banco = db.query(Banco).filter(
                Banco.id == cuenta_data.banco_id,
                Banco.estado == EstadoBancoEnum.ACTIVO,
            ).first()
            if not banco:
                raise BankNotFoundError(
                    f"El banco con ID {cuenta_data.banco_id} no existe o no está activo."
                )

            existing = cuenta_repository.get_by_numero_cuenta(db, cuenta_data.numero_cuenta)
            if existing:
                raise AccountNumberAlreadyExistsError(
                    f"El número de cuenta '{cuenta_data.numero_cuenta}' ya está registrado."
                )

            cuenta = Cuenta(
                banco_id=cuenta_data.banco_id,
                usuario_id=usuario_id,
                numero_cuenta=cuenta_data.numero_cuenta,
                tipo_cuenta=cuenta_data.tipo_cuenta,
                nombre_titular=cuenta_data.nombre_titular,
                ci_ruc=cuenta_data.ci_ruc,
                email=cuenta_data.email,
                estado=estado,
            )
            db.add(cuenta)
            created.append(cuenta)

        db.flush()
        return created

    def _required_documents_for_customer(self, tipo_persona: TipoPersonaEnum = None) -> set[TipoDocumentoEnum]:
        if tipo_persona == TipoPersonaEnum.J:
            return {TipoDocumentoEnum.RUC_DOC, TipoDocumentoEnum.COPIA_CEDULA, TipoDocumentoEnum.CERT_BANCARIO}
        return {TipoDocumentoEnum.COPIA_CEDULA}

    def _required_documents_for_provider(self, tipo_persona: TipoPersonaEnum) -> set[TipoDocumentoEnum]:
        # Compartido con identity_update_service.py (Nivel 1) -- ver
        # utils/proveedor_documents.py para no mantener dos copias del set.
        return required_documents_for_provider(tipo_persona)

    def register_customer(
        self,
        db: Session,
        signup_data: ClienteSignupRequest,
        documentos: dict[TipoDocumentoEnum, list],
    ) -> UsuarioClienteSignupResponse:
        """
        Registra un nuevo Cliente Final en la plataforma.
        
        Flujo de Transacción:
        1. Validaciones de negocio (Términos, Unicidad de Email/ID).
        2. Creación de entidad `Usuario` (Credenciales y Auth).
        3. Asignación de Rol `CLIENTE_FINAL`.
        4. Creación de entidad `Cliente` (Perfil).
        5. Inserción masiva de `Telefono` y `Direccion`.
        
        Estado Inicial:
            El usuario nace con estado ACTIVO.

        Args:
            db (Session): Sesión de base de datos.
            signup_data (ClienteSignupRequest): DTO con toda la información anidada.

        Returns:
            UsuarioClienteSignupResponse: Estructura compuesta del usuario y perfil creado.

        Raises:
            EmailAlreadyExistsError: Si el correo ya existe.
            IdentificationNumberAlreadyExistsError: Si la cédula ya existe.
            DatabaseError: Para errores de integridad o desconexión.
        """
        try:

            if not signup_data.usuario.acepta_terminos:
                raise TermsNotAcceptedError(
                    message="Debe aceptar los términos y condiciones"
                )
            if not signup_data.usuario.acepta_uso_datos:
                raise DataUsageNotAcceptedError(
                    message="Debe aceptar el uso de datos"
                )

            try:
                valid = validate_email(signup_data.usuario.email, check_deliverability=True)
                signup_data.usuario.email = valid.email
            except EmailNotValidError as e:
                raise HTTPException(status_code=400, detail=f"Email inválido: {e!s}")

            # Comparación case-insensitive: GET /auth/check-email ya normaliza
            # a minúsculas antes de comparar, y ningún proveedor de correo
            # real trata el local-part como case-sensitive -- si aquí no
            # hiciéramos lo mismo, "Test@x.com" y "TEST@x.com" crearían dos
            # cuentas distintas para el mismo correo.
            existing_user = (
                db.query(Usuario)
                .filter(func.lower(Usuario.email) == signup_data.usuario.email.lower())
                .first()
            )
            if existing_user:
                raise EmailAlreadyExistsError(
                    f"El correo '{signup_data.usuario.email}' ya está registrado. "
                    f"Usa un correo diferente o intenta con la opción 'Recuperar contraseña'."
                )
            
            # Registro Nivel 0: sin numero_identificacion no hay nada que validar
            # de identidad todavía -- eso se completa en Nivel 1. Documentos solo
            # se aceptan junto con una identificación (evita quedar huérfanos sin
            # una solicitud a la que colgarse).
            if signup_data.numero_identificacion:
                existing_client = (
                    db.query(Cliente)
                    .filter(Cliente.numero_identificacion == signup_data.numero_identificacion)
                    .first()
                )
                if existing_client:
                    raise IdentificationNumberAlreadyExistsError(
                        f"El número de identificación '{signup_data.numero_identificacion}' ya está registrado. "
                        f"Verifica que sea correcto o usa otro número."
                    )

                # Validar variante cédula↔RUC: 0303149603 y 0303149603001 son el mismo titular
                variant = get_natural_person_ruc_variant(signup_data.numero_identificacion)
                if variant:
                    existing_variant = (
                        db.query(Cliente)
                        .filter(Cliente.numero_identificacion == variant)
                        .first()
                    )
                    if existing_variant:
                        raise IdentificationNumberAlreadyExistsError(
                            f"Ya existe un cliente con '{variant}', que corresponde al mismo titular "
                            f"que '{signup_data.numero_identificacion}'. "
                            "La cédula y el RUC de persona natural del mismo titular no pueden "
                            "coexistir en clientes."
                        )

                if signup_data.tipo_identificacion in (
                    TiposIdentificacionEnum.CEDULA, TiposIdentificacionEnum.RUC,
                ) and not validate(signup_data.numero_identificacion):
                    raise InvalidIdentificationNumberError(
                        f"El número de identificación {signup_data.numero_identificacion} no es válido"
                    )

                required_document_types = self._required_documents_for_customer(signup_data.tipo_persona)
                provided_document_types = set(documentos.keys()) if documentos else set()

                missing = required_document_types - provided_document_types
                if missing:
                    raise MissingRequiredDocumentsError(
                        f"Faltan los siguientes documentos requeridos: {', '.join([dt.value for dt in missing])}"
                    )

                for tipo_doc, archivos in documentos.items():
                    for archivo in (archivos or []):
                        try:
                            validate_document_file(archivo)
                        except (InvalidFileTypeError, FileTooLargeError) as e:
                            raise type(e)(
                                f"El documento {tipo_doc.value} tiene un archivo inválido: {e!s}"
                            )
            elif documentos:
                raise MissingRequiredDocumentsError(
                    "No se deben enviar documentos en el registro inicial (Nivel 0); "
                    "complétalos después desde tu perfil al pasar a Nivel 1."
                )

            client_code = self._generate_client_code(
                db, signup_data.tipo_persona.value
            )
            
            now = datetime.now()
            usuario = Usuario(
                email=signup_data.usuario.email,
                password_hash=hash_password(signup_data.usuario.password),
                numero_dactilar=signup_data.usuario.numero_dactilar,
                cuenta_concurrente=signup_data.usuario.cuenta_concurrente,
                acepta_terminos=signup_data.usuario.acepta_terminos,
                acepta_uso_datos=signup_data.usuario.acepta_uso_datos,
                fecha_aceptacion_terminos=now if signup_data.usuario.acepta_terminos else None,
                fecha_aceptacion_datos=now if signup_data.usuario.acepta_uso_datos else None,
                estado=EstadoUsuarioEnum.PENDIENTE,
            )
            db.add(usuario)
            db.flush()  # Obtener el id del usuario sin commitear

            # ✅ Email YA FUE VERIFICADO en request_verification()
            # No generar nuevo código, marcar como verificado
            usuario.email_verified = True
            usuario.email_verification_code = None
            usuario.code_expires_at = None

            usuario_rol = UsuarioRol(
                usuario_id=usuario.id,
                rol=RolUsuarioEnum.CLIENTE_FINAL,
                activo=True,
            )
            db.add(usuario_rol)
            
            foto_perfil_id = None
            if signup_data.foto_perfil_base64:
                imagen = Imagen(
                    **campos_imagen(signup_data.foto_perfil_base64)
                )
                db.add(imagen)
                db.flush()  # Obtener el id de la imagen sin commitear
                foto_perfil_id = imagen.id
            
            cliente = Cliente(
                usuario_id=usuario.id,
                tipo_persona=signup_data.tipo_persona,
                es_extranjero=signup_data.es_extranjero,
                tipo_identificacion=signup_data.tipo_identificacion,
                numero_identificacion=signup_data.numero_identificacion,
                codigo_cliente=client_code,
                primer_nombre=signup_data.primer_nombre or None,
                segundo_nombre=signup_data.segundo_nombre or None,
                apellido_paterno=signup_data.apellido_paterno or None,
                apellido_materno=signup_data.apellido_materno or None,
                fecha_nacimiento=signup_data.fecha_nacimiento,
                sexo=signup_data.sexo,
                foto_perfil_id=foto_perfil_id,
                # Representante legal (solo para tipo_persona == 'J')
                tipo_identificacion_representante=(
                    signup_data.tipo_identificacion_representante.value
                    if signup_data.tipo_identificacion_representante else None
                ),
                numero_identificacion_representante=signup_data.numero_identificacion_representante,
                primer_nombre_representante=signup_data.primer_nombre_representante,
                segundo_nombre_representante=signup_data.segundo_nombre_representante,
                apellido_paterno_representante=signup_data.apellido_paterno_representante,
                apellido_materno_representante=signup_data.apellido_materno_representante,
                fecha_nacimiento_representante=signup_data.fecha_nacimiento_representante,
                sexo_representante=(
                    signup_data.sexo_representante.value
                    if signup_data.sexo_representante else None
                ),
                estado=EstadoClienteEnum.ACTIVO,
                # Si llega con identificación (registro atómico legado / jurídica),
                # queda igual que un Nivel 1 recién enviado: pendiente de que un
                # admin lo revise. Sin identificación, es un alta Nivel 0 pura.
                nivel_registro=(
                    NivelRegistroClienteEnum.N1_PENDIENTE
                    if signup_data.numero_identificacion
                    else NivelRegistroClienteEnum.N0
                ),
            )
            db.add(cliente)
            db.flush()  # Obtener el id del cliente sin commitear

            solicitud_registro = None
            if signup_data.numero_identificacion:
                solicitud_registro = SolicitudActualizacionIdentidad(
                    cliente_id=cliente.id,
                    pre_tipo_identificacion=(
                        signup_data.tipo_identificacion.value
                        if signup_data.tipo_identificacion else None
                    ),
                    pre_numero_identificacion=signup_data.numero_identificacion,
                    pre_fecha_nacimiento=signup_data.fecha_nacimiento,
                    estado=EstadoSolicitudActualizacionEnum.PENDIENTE,
                    es_registro_inicial=True,
                )
                db.add(solicitud_registro)
                db.flush()  # Obtener solicitud_registro.id

            for telefono_data in signup_data.telefonos:
                telefono = Telefono(
                    cliente_id=cliente.id,
                    tipo_telefono=telefono_data.tipo_telefono,
                    numero=telefono_data.numero,
                    extension=telefono_data.extension,
                    verificado=telefono_data.verificado,
                    estado=EstadoTelefonoEnum.ACTIVO,
                )
                db.add(telefono)

            for direccion_data in signup_data.direcciones:
                direccion = Direccion(
                    cliente_id=cliente.id,
                    tipo_direccion=direccion_data.tipo_direccion,
                    provincia_id=self._resolve_provincia_id(db, direccion_data),
                    canton_id=direccion_data.canton_id,
                    parroquia_id=direccion_data.parroquia_id,
                    zona=direccion_data.zona,
                    barrio=direccion_data.barrio,
                    sector=direccion_data.sector,
                    lotizacion=direccion_data.lotizacion,
                    edificio=direccion_data.edificio,
                    avenida_principal=direccion_data.avenida_principal,
                    avenida_secundaria=direccion_data.avenida_secundaria,
                    numero_casa=direccion_data.numero_casa,
                    referencia=direccion_data.referencia,
                    detalles=direccion_data.detalles,
                    latitud=direccion_data.latitud,
                    longitud=direccion_data.longitud,
                    coordenada_google_maps=direccion_data.coordenada_google_maps,
                    es_principal=direccion_data.es_principal,
                    estado=EstadoDireccionEnum.ACTIVO,
                )
                db.add(direccion)

            # Guardar documentos obligatorios (soporta múltiples archivos por tipo)
            for tipo_doc, archivos in documentos.items():
                for orden, archivo in enumerate(archivos or [], start=1):
                    file_content, mime_type = read_document_file_bytes(archivo)
                    filename = archivo.filename or f"{tipo_doc.value}_{orden}"

                    documento = Documento(
                        cliente_id=cliente.id,
                        solicitud_actualizacion_id=solicitud_registro.id,
                        tipo_documento=tipo_doc,
                        nombre_archivo=filename,
                        contenido_pdf=file_content,
                        mime_type=mime_type,
                        orden=orden,
                        estado=EstadoDocumentoEnum.PENDIENTE,
                    )
                    db.add(documento)

            # Crear cuentas bancarias opcionales
            cuentas_creadas = self._create_cuentas(db, usuario.id, signup_data.cuentas)

            db.commit()

            # ✅ NO enviar email de verificación aquí - el usuario ya verificó su email en request_verification()
            # El usuario ya tiene email_verified=True
            
            # Actualizar para obtener todas las relaciones cargadas
            db.refresh(usuario)
            db.refresh(cliente)
            for cuenta in cuentas_creadas:
                db.refresh(cuenta)

            # Cargar relaciones
            usuario.roles
            cliente.telefonos
            cliente.direcciones
            
            # Crear respuesta, excluyendo cliente y proveedor de usuario para evitar referencia circular
            usuario_dict = UsuarioDetalleSchema.model_validate(usuario).model_dump()
            usuario_dict["cliente_id"] = cliente.id
            usuario_dict["proveedor_id"] = None
            
            cliente_schema = ClienteSchema(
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
                tipo_identificacion_representante=cliente.tipo_identificacion_representante,
                numero_identificacion_representante=cliente.numero_identificacion_representante,
                primer_nombre_representante=cliente.primer_nombre_representante,
                segundo_nombre_representante=cliente.segundo_nombre_representante,
                apellido_paterno_representante=cliente.apellido_paterno_representante,
                apellido_materno_representante=cliente.apellido_materno_representante,
                fecha_nacimiento_representante=cliente.fecha_nacimiento_representante,
                sexo_representante=cliente.sexo_representante,
            )
            
            from tdservice.app.schemas.response.transaccion import CuentaResponse
            return UsuarioClienteSignupResponse(
                usuario=UsuarioDetalleSchema.model_validate(usuario_dict),
                cliente=cliente_schema,
                cuentas=[CuentaResponse.model_validate(c) for c in cuentas_creadas],
            )
            
        except (EmailAlreadyExistsError, IdentificationNumberAlreadyExistsError,
                ClientCodeGenerationError, DataUsageNotAcceptedError, TermsNotAcceptedError,
                InvalidIdentificationNumberError, MissingRequiredDocumentsError,
                InvalidFileTypeError, FileTooLargeError,
                AccountNumberAlreadyExistsError, BankNotFoundError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            friendly = _friendly_error_for_integrity_error(e)
            if friendly is not None:
                raise friendly
            error_msg = str(e.orig) if hasattr(e, 'orig') else str(e)
            raise DatabaseError(f"Error de integridad en la base de datos: {error_msg}")
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al registrar cliente: {e!s}")
    
    def register_provider(
        self,
        db: Session,
        signup_data: ProveedorSignupRequest,
        documentos: dict[TipoDocumentoEnum, list]
    ) -> UsuarioProveedorSignupResponse:
        """
        Registra un nuevo Proveedor en la plataforma.
        
        Diferencias con Cliente:
        - Estado Inicial: PENDIENTE (requiere validación manual de admin).
        - Documentación: Recibe y guarda archivos PDF (RUC, Cédula, etc).
        - Estructura: Crea obligatoriamente un `LocalProveedor` (Matriz/Sucursal).

        Args:
            db (Session): Sesión de BD.
            signup_data (ProveedorSignupRequest): Datos del formulario.
            documentos (dict): Diccionario de archivos subidos {Tipo: Archivo}.

        Returns:
            UsuarioProveedorSignupResponse: Datos del proveedor creado.
        """

        try:
            if not signup_data.usuario.acepta_terminos:
                raise TermsNotAcceptedError(
                    message="Debe aceptar los términos y condiciones"
                )
            if not signup_data.usuario.acepta_uso_datos:
                raise DataUsageNotAcceptedError(
                    message="Debe aceptar el uso de datos"
                )

            try:
                valid = validate_email(
                    signup_data.usuario.email,
                    check_deliverability=should_check_deliverability(),
                )
                signup_data.usuario.email = valid.email
            except EmailNotValidError as e:
                raise HTTPException(status_code=400, detail=f"Email inválido: {e!s}")

            # Comparación case-insensitive: GET /auth/check-email ya normaliza
            # a minúsculas antes de comparar, y ningún proveedor de correo
            # real trata el local-part como case-sensitive -- si aquí no
            # hiciéramos lo mismo, "Test@x.com" y "TEST@x.com" crearían dos
            # cuentas distintas para el mismo correo.
            existing_user = (
                db.query(Usuario)
                .filter(func.lower(Usuario.email) == signup_data.usuario.email.lower())
                .first()
            )
            if existing_user:
                raise EmailAlreadyExistsError(
                    f"El correo '{signup_data.usuario.email}' ya está registrado. "
                    f"Usa un correo diferente o intenta con la opción 'Recuperar contraseña'."
                )
            
            # Registro Nivel 0: sin cedula no hay nada que validar de
            # identidad/RUC/documentos todavía -- eso se completa en Nivel 1
            # vía /identity-updates/provider/{id}. Mismo criterio que
            # register_customer usa con numero_identificacion.
            if signup_data.cedula:
                existing_provider = (
                    db.query(Proveedor)
                    .filter(Proveedor.ruc == signup_data.ruc)
                    .first()
                )
                if existing_provider:
                    raise RUCAlreadyExistsError(
                        f"El RUC '{signup_data.ruc}' ya está registrado. "
                        f"Verifica que sea correcto. Si es un error, contacta con soporte."
                    )

                existing_identification_number = (
                    db.query(Proveedor)
                    .filter(Proveedor.cedula == signup_data.cedula)
                    .first()
                )
                if existing_identification_number:
                    raise IdentificationNumberAlreadyExistsError(
                        f"La cédula '{signup_data.cedula}' ya está registrada como proveedor. "
                        f"No puedes usar la misma cédula para registrar dos proveedores."
                    )

                if not validate(signup_data.ruc):
                    raise InvalidIdentificationNumberError(
                        f"El RUC {signup_data.ruc} no es válido"
                    )

                # Para Natural, `cedula` son los primeros 10 dígitos del RUC
                # (ruc = cedula + "001"), así que su dígito verificador ya
                # quedó cubierto por el validate(ruc) de arriba. Para
                # Jurídica, `cedula` es un número completamente aparte (la
                # cédula del representante legal): sin este chequeo, un RUC
                # de empresa válido podía colarse con cualquier cédula de
                # representante, incluida una sin dígito verificador válido.
                if (
                    signup_data.tipo_persona == TipoPersonaEnum.J
                    and not validate(signup_data.cedula)
                ):
                    raise InvalidIdentificationNumberError(
                        f"La cédula del representante '{signup_data.cedula}' no es válida"
                    )

                required_document_types = self._required_documents_for_provider(signup_data.tipo_persona)
                for tipo in required_document_types:
                    if not documentos.get(tipo):
                        raise MissingRequiredDocumentsError(
                            f"Falta el documento requerido: {tipo.value}"
                        )

                for tipo_doc, archivos in documentos.items():
                    for archivo in (archivos or []):
                        try:
                            validate_document_file(archivo)
                        except (InvalidFileTypeError, FileTooLargeError) as e:
                            raise type(e)(
                                f"El documento {tipo_doc.value} tiene un archivo inválido: {e!s}"
                            )
            elif documentos:
                raise MissingRequiredDocumentsError(
                    "No se deben enviar documentos en el registro inicial (Nivel 0); "
                    "complétalos después desde tu perfil al pasar a Nivel 1."
                )

            # tipo_persona ahora es Nivel 1 (migración 097): en Nivel 0
            # todavía no se conoce, así que el código nace bajo un
            # prefijo neutro. No se renombra al completarse Nivel 1 -- ya
            # es un identificador asignado y visible para el proveedor.
            provider_code = self._generate_provider_code(
                db, signup_data.tipo_persona.value if signup_data.tipo_persona else "PEND"
            )

            now = datetime.now()
            usuario = Usuario(
                email=signup_data.usuario.email,
                password_hash=hash_password(signup_data.usuario.password),
                numero_dactilar=signup_data.usuario.numero_dactilar,
                cuenta_concurrente=signup_data.usuario.cuenta_concurrente,
                acepta_terminos=signup_data.usuario.acepta_terminos,
                acepta_uso_datos=signup_data.usuario.acepta_uso_datos,
                fecha_aceptacion_terminos=now if signup_data.usuario.acepta_terminos else None,
                fecha_aceptacion_datos=now if signup_data.usuario.acepta_uso_datos else None,
                estado=EstadoUsuarioEnum.PENDIENTE,  # Proveedor inicia en PENDIENTE hasta verificación
            )
            db.add(usuario)
            db.flush()  # Obtener el id del usuario sin commitear
            
            # ✅ Email YA FUE VERIFICADO en request_verification()
            # No generar nuevo código, marcar como verificado
            usuario.email_verified = True
            usuario.email_verification_code = None
            usuario.code_expires_at = None
            
            usuario_rol = UsuarioRol(
                usuario_id=usuario.id,
                rol=RolUsuarioEnum.PROVEEDOR,
                activo=True,
            )
            db.add(usuario_rol)
            
            foto_perfil_id = None
            if signup_data.foto_perfil_base64:
                imagen = Imagen(
                    **campos_imagen(signup_data.foto_perfil_base64)
                )
                db.add(imagen)
                db.flush()  # Obtener el id de la imagen sin commitear
                foto_perfil_id = imagen.id
            
            proveedor = Proveedor(
                usuario_id=usuario.id,
                tipo_persona=signup_data.tipo_persona,
                ruc=signup_data.ruc,
                cedula=signup_data.cedula,
                codigo_proveedor=provider_code,
                nombre_comercial=signup_data.nombre_comercial,
                razon_social=signup_data.razon_social,
                primer_nombre_representante=signup_data.primer_nombre_representante,
                segundo_nombre_representante=signup_data.segundo_nombre_representante,
                apellido_paterno_representante=signup_data.apellido_paterno_representante,
                apellido_materno_representante=signup_data.apellido_materno_representante,
                fecha_nacimiento_representante=signup_data.fecha_nacimiento_representante,
                sexo_representante=signup_data.sexo_representante,
                fecha_inicio_actividad_comercial=signup_data.fecha_inicio_actividad_comercial,
                vendedor_asignado=signup_data.vendedor_asignado,
                foto_perfil_id=foto_perfil_id,
                # Nivel 0 puro (sin cedula): PERFIL_INCOMPLETO, no puede
                # ofertar/cobrar/entregar hasta pasar Nivel 1. Con cedula
                # (registro atómico legado): PENDIENTE, igual que hoy.
                estado=(
                    EstadoProveedorEnum.PENDIENTE
                    if signup_data.cedula
                    else EstadoProveedorEnum.PERFIL_INCOMPLETO
                ),
            )
            db.add(proveedor)
            db.flush()  # Obtener el id del proveedor sin commitear

            # Crear cuentas bancarias primero para vincularlas a la solicitud inicial
            # (en PENDIENTE_VERIFICACION hasta que CPanel apruebe la incorporación).
            initial_account_state = (
                EstadoCuentaEnum.PENDIENTE_VERIFICACION
                if signup_data.cedula
                else EstadoCuentaEnum.ACTIVO
            )
            if len(signup_data.cuentas) > 1:
                cert_count = len(documentos.get(TipoDocumentoEnum.CERT_BANCARIO, []))
                if cert_count < len(signup_data.cuentas):
                    raise MissingRequiredDocumentsError(
                        f"Debes adjuntar un certificado bancario por cada cuenta registrada ({len(signup_data.cuentas)} requeridos)."
                    )
            cuentas_creadas = self._create_cuentas(
                db, usuario.id, signup_data.cuentas, estado=initial_account_state
            )

            # Solo se crea la solicitud de identidad cuando llega cedula --
            # sin identificación no hay nada que un admin pueda revisar
            # todavía (mismo criterio que register_customer, línea ~448).
            solicitud_registro = None
            if signup_data.cedula:
                solicitud_registro = SolicitudActualizacionIdentidad(
                    proveedor_id=proveedor.id,
                    cuenta_id=cuentas_creadas[0].id if cuentas_creadas else None,
                    pre_ruc=signup_data.ruc,
                    pre_numero_identificacion=signup_data.cedula,
                    pre_tipo_persona=signup_data.tipo_persona,
                    pre_razon_social=signup_data.razon_social,
                    pre_fecha_constitucion=signup_data.fecha_inicio_actividad_comercial,
                    pre_primer_nombre_representante=signup_data.primer_nombre_representante,
                    pre_segundo_nombre_representante=signup_data.segundo_nombre_representante,
                    pre_apellido_paterno_representante=signup_data.apellido_paterno_representante,
                    pre_apellido_materno_representante=signup_data.apellido_materno_representante,
                    pre_fecha_nacimiento_representante=signup_data.fecha_nacimiento_representante,
                    pre_sexo_representante=(
                        signup_data.sexo_representante.value
                        if signup_data.sexo_representante
                        else None
                    ),
                    estado=EstadoSolicitudActualizacionEnum.PENDIENTE,
                    es_registro_inicial=True,
                )
                db.add(solicitud_registro)
                db.flush()  # Obtener solicitud_registro.id

            # Guardar documentos requeridos (soporta múltiples archivos por tipo)
            for tipo_doc, archivos in documentos.items():
                for orden, archivo in enumerate(archivos or [], start=1):
                    file_content, mime_type = read_document_file_bytes(archivo)
                    filename = archivo.filename or f"{tipo_doc.value}_{orden}"
                    linked_cuenta_id = None
                    if tipo_doc == TipoDocumentoEnum.CERT_BANCARIO and cuentas_creadas:
                        linked_cuenta_id = cuentas_creadas[
                            min(orden - 1, len(cuentas_creadas) - 1)
                        ].id

                    documento = Documento(
                        proveedor_id=proveedor.id,
                        solicitud_actualizacion_id=solicitud_registro.id,
                        cuenta_id=linked_cuenta_id,
                        tipo_documento=tipo_doc,
                        nombre_archivo=filename,
                        contenido_pdf=file_content,
                        mime_type=mime_type,
                        orden=orden,
                        estado=EstadoDocumentoEnum.PENDIENTE,
                    )
                    db.add(documento)

            if signup_data.locales:
                # Registro atómico legado: locales con dirección completa
                # (referencia incluida), tal como se piden hoy.
                matriz_id = None
                ordered_locals = sorted(signup_data.locales, key=lambda local: local.tipo_local != TipoLocalEnum.MATRIZ)
                for local_data in ordered_locals:
                    for dir_data in local_data.direcciones:
                        resolved_prov = self._resolve_provincia_id(db, dir_data)
                        AddressService()._validate_geographic_hierarchy(
                            db, resolved_prov, dir_data.canton_id, dir_data.parroquia_id,
                        )
                        validate_ecuador_geography(
                            float(dir_data.latitud),
                            float(dir_data.longitud),
                            resolved_prov,
                        )
                        validate_cuenca_coverage(
                            db,
                            float(dir_data.latitud),
                            float(dir_data.longitud),
                        )

                    local_code = self._generate_local_code(
                        db, local_data.tipo_local.value
                    )

                    local_proveedor = LocalProveedor(
                        proveedor_id=proveedor.id,
                        tipo_local=local_data.tipo_local,
                        matriz_id=matriz_id if local_data.tipo_local == TipoLocalEnum.SUCURSAL else None,
                        codigo_local=local_code,
                        nombre_local=local_data.nombre_local,
                        activo_recibir_solicitudes=local_data.activo_recibir_solicitudes,
                        estado=EstadoLocalEnum.ACTIVO,
                    )
                    db.add(local_proveedor)
                    db.flush()
                    if local_data.tipo_local == TipoLocalEnum.MATRIZ:
                        matriz_id = local_proveedor.id

                    for telefono_data in local_data.telefonos:
                        telefono = Telefono(
                            proveedor_id=proveedor.id,
                            local_proveedor_id=local_proveedor.id,
                            tipo_telefono=telefono_data.tipo_telefono,
                            numero=telefono_data.numero,
                            extension=telefono_data.extension,
                            verificado=telefono_data.verificado,
                            estado=EstadoTelefonoEnum.ACTIVO,
                        )
                        db.add(telefono)

                    for dir_data in local_data.direcciones:
                        direccion = Direccion(
                            local_proveedor_id=local_proveedor.id,
                            tipo_direccion=dir_data.tipo_direccion,
                            provincia_id=self._resolve_provincia_id(db, dir_data),
                            canton_id=dir_data.canton_id,
                            parroquia_id=dir_data.parroquia_id,
                            zona=dir_data.zona,
                            barrio=dir_data.barrio,
                            sector=dir_data.sector,
                            lotizacion=dir_data.lotizacion,
                            edificio=dir_data.edificio,
                            avenida_principal=dir_data.avenida_principal,
                            avenida_secundaria=dir_data.avenida_secundaria,
                            numero_casa=dir_data.numero_casa,
                            referencia=dir_data.referencia,
                            detalles=dir_data.detalles,
                            latitud=dir_data.latitud,
                            longitud=dir_data.longitud,
                            coordenada_google_maps=dir_data.coordenada_google_maps,
                            es_principal=dir_data.es_principal,
                            estado=EstadoDireccionEnum.ACTIVO,
                        )
                        db.add(direccion)
            elif signup_data.ubicacion:
                # Nivel 0: pin de mapa mínimo. Crea el local matriz con
                # dirección incompleta (sin referencia ni el resto de
                # campos) para que el proveedor ya reciba pedidos por
                # radio/categoría desde el alta -- el resto de la
                # dirección se completa después vía PUT /addresses/{id}.
                validate_cuenca_coverage(
                    db,
                    float(signup_data.ubicacion.latitud),
                    float(signup_data.ubicacion.longitud),
                )

                local_code = self._generate_local_code(db, TipoLocalEnum.MATRIZ.value)

                local_proveedor = LocalProveedor(
                    proveedor_id=proveedor.id,
                    tipo_local=TipoLocalEnum.MATRIZ,
                    codigo_local=local_code,
                    # nombre_local es String(100) en BD; nombre_comercial
                    # admite hasta 255 -- se acota para no romper el INSERT.
                    nombre_local=signup_data.nombre_comercial[:100],
                    activo_recibir_solicitudes=True,
                    estado=EstadoLocalEnum.ACTIVO,
                )
                db.add(local_proveedor)
                db.flush()

                if signup_data.telefono:
                    db.add(
                        Telefono(
                            local_proveedor_id=local_proveedor.id,
                            tipo_telefono=TipoTelefonoEnum.LOCAL,
                            numero=signup_data.telefono,
                            verificado=False,
                            estado=EstadoTelefonoEnum.ACTIVO,
                        )
                    )

                direccion = Direccion(
                    local_proveedor_id=local_proveedor.id,
                    tipo_direccion=TipoDireccionEnum.LOCAL_PRINCIPAL,
                    provincia_id=self._resolve_provincia_id(db, signup_data.ubicacion),
                    canton_id=signup_data.ubicacion.canton_id,
                    parroquia_id=signup_data.ubicacion.parroquia_id,
                    latitud=signup_data.ubicacion.latitud,
                    longitud=signup_data.ubicacion.longitud,
                    coordenada_google_maps=signup_data.ubicacion.coordenada_google_maps,
                    es_principal=True,
                    estado=EstadoDireccionEnum.ACTIVO,
                )
                db.add(direccion)

            db.flush()
            for local in db.query(LocalProveedor).filter(LocalProveedor.proveedor_id == proveedor.id):
                record_local_activation(db, local.id, proveedor.id)

            # Asociar categorias del proveedor dentro de la misma transaccion
            ProveedorCategoriaService().add_categories_without_commit(
                db,
                proveedor.id,
                signup_data.categoria_ids,
            )

            enqueue_business_email(db, usuario.id, usuario.email, 'account_created')
            if solicitud_registro is not None:
                enqueue_business_email(db, usuario.id, usuario.email, 'request_received', solicitud_registro.id)
            db.commit()
            
            # ✅ NO enviar email de verificación aquí - el usuario ya verificó su email en request_verification()
            # El usuario ya tiene email_verified=True
            
            # Actualizar para obtener todas las relaciones cargadas
            db.refresh(usuario)
            db.refresh(proveedor)
            for cuenta in cuentas_creadas:
                db.refresh(cuenta)

            # Cargar relaciones
            usuario.roles
            proveedor.locales
            proveedor.documentos
            proveedor.telefonos
            proveedor.direcciones
            proveedor.categorias
            
            # Crear respuesta, excluyendo cliente y proveedor de usuario para evitar referencia circular
            usuario_dict = UsuarioDetalleSchema.model_validate(usuario).model_dump()
            usuario_dict["cliente_id"] = None
            usuario_dict["proveedor_id"] = proveedor.id
            
            proveedor_schema = ProveedorSchema(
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
                estado=proveedor.estado,
                foto_perfil_id=proveedor.foto_perfil_id,
                created_at=proveedor.created_at,
                updated_at=proveedor.updated_at,
                telefono_ids=[t.id for t in proveedor.telefonos],
                direccion_ids=[d.id for d in proveedor.direcciones],
                local_ids=[l.id for l in proveedor.locales],
                categoria_ids=[c.id for c in proveedor.categorias],
            )
            
            from tdservice.app.schemas.response.transaccion import CuentaResponse
            return UsuarioProveedorSignupResponse(
                usuario=UsuarioDetalleSchema.model_validate(usuario_dict),
                proveedor=proveedor_schema,
                cuentas=[CuentaResponse.model_validate(c) for c in cuentas_creadas],
                solicitud_id=solicitud_registro.id if solicitud_registro is not None else None,
            )
            
        except (HTTPException, EmailAlreadyExistsError, RUCAlreadyExistsError,
                ProviderCodeGenerationError, DataUsageNotAcceptedError, TermsNotAcceptedError,
                InvalidIdentificationNumberError, IdentificationNumberAlreadyExistsError,
                MissingRequiredDocumentsError, InvalidFileTypeError, FileTooLargeError,
                LocationCoverageError, AccountNumberAlreadyExistsError, BankNotFoundError):
            db.rollback()
            raise
        except IntegrityError as e:
            db.rollback()
            friendly = _friendly_error_for_integrity_error(e)
            if friendly is not None:
                raise friendly
            error_msg = str(e.orig) if hasattr(e, 'orig') else str(e)
            raise DatabaseError(f"Error de integridad en la base de datos: {error_msg}")
        except Exception as e:
            db.rollback()
            raise DatabaseError(f"Error inesperado al registrar proveedor: {e!s}")


def get_signup_service() -> ISignupService:
    return SignupService()
