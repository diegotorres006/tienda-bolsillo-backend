import logging
import secrets
import threading
from datetime import date, datetime

from email_validator import EmailNotValidError, validate_email
from fastapi import HTTPException, status
from pydantic import ValidationError
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from tdservice.app.models.Categoria import Categoria
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.EmailPreVerification import EmailPreVerification
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.schemas.request.cliente import ClienteSignupRequest
from tdservice.app.schemas.request.proveedor import ProveedorSignupRequest
from tdservice.app.schemas.request.verify_email import VerifyEmailRequest
from tdservice.app.schemas.response.usuario import (
    UsuarioClienteSignupResponse,
    UsuarioProveedorSignupResponse,
)
from tdservice.app.schemas.response.verify_email import VerifyEmailResponse
from tdservice.app.services.email_service import EmailService
from tdservice.app.services.interfaces.email_pre_verification_service import (
    IEmailPreVerificationService,
)
from tdservice.app.utils.identification import get_natural_person_ruc_variant
from tdservice.app.utils.identification import validate as validate_identification
from tdservice.app.utils.location_validation import validate_cuenca_coverage
from tdservice.app.utils.verification import (
    get_verification_expiration_delta,
    get_verification_expiration_minutes,
)

logger = logging.getLogger(__name__)

# El código es de 6 caracteres hexadecimales (secrets.token_hex(3), ~16.7M
# combinaciones) y vive varias horas sin rate limiting en el endpoint — sin
# este límite era adivinable por fuerza bruta contra el email de otra persona.
_MAX_VERIFICATION_ATTEMPTS = 5


class EmailPreVerificationService(IEmailPreVerificationService):
    def _calculate_age(self, birth_date: date) -> int:
        today = datetime.now().date()
        age = today.year - birth_date.year
        if (today.month, today.day) < (birth_date.month, birth_date.day):
            age -= 1
        return age

    def _validate_minimum_age_from_payload(self, user_data: dict) -> None:
        is_provider = self._is_provider_payload(user_data)
        tipo_persona = (user_data.get("tipo_persona") or "").strip()

        # Proveedores y clientes jurídicos validan edad del representante (mín 18)
        if is_provider or tipo_persona == "J":
            field_name = "fecha_nacimiento_representante"
            minimum_age = 18
            error_detail = "La edad del representante legal debe estar entre 18 y 80 años"
        else:
            field_name = "fecha_nacimiento"
            minimum_age = 16
            error_detail = "La edad para registro de cliente debe estar entre 16 y 80 años"

        raw_value = user_data.get(field_name)
        if raw_value in (None, ""):
            return

        try:
            birth_date = datetime.fromisoformat(str(raw_value)).date()
        except ValueError:
            raise HTTPException(
                status_code=400,
                detail=f"Formato de {field_name} inválido. Usa YYYY-MM-DD",
            )

        age = self._calculate_age(birth_date)
        if age < minimum_age or age > 80:
            raise HTTPException(status_code=400, detail=error_detail)

    def _is_provider_payload(self, user_data: dict) -> bool:
        # El payload de proveedor siempre incluye "ruc" como campo raíz.
        # Los clientes jurídicos usan "numero_identificacion" aunque su tipo sea RUC.
        return "ruc" in user_data

    def _validate_ruc_format_and_checksum(self, ruc: str) -> None:
        """Valida formato y checksum del RUC ecuatoriano."""
        if not ruc:
            return
        
        ruc_clean = ruc.strip()
        if not validate_identification(ruc_clean):
            raise HTTPException(
                status_code=400,
                detail=f"RUC '{ruc_clean}' tiene formato inválido o checksum incorrecto. Verifica que sea válido."
            )

    def _validate_cedula_format_and_checksum(self, cedula: str) -> None:
        """Valida formato y checksum de cédula ecuatoriana."""
        if not cedula:
            return
        
        cedula_clean = cedula.strip()
        if not validate_identification(cedula_clean):
            raise HTTPException(
                status_code=400,
                detail=f"Cédula '{cedula_clean}' tiene formato inválido o checksum incorrecto. Verifica que sea válida."
            )

    def _validate_fecha_constitucion(self, fecha_constitucion: date) -> None:
        """Valida que la fecha de constitución sea anterior a hoy."""
        if not fecha_constitucion:
            return
        
        today = datetime.now().date()
        if fecha_constitucion > today:
            raise HTTPException(
                status_code=400,
                detail=f"Fecha de constitución '{fecha_constitucion}' no puede ser en el futuro. Verifica la fecha."
            )

    def _validate_provider_categories(
        self, db: Session, categoria_ids: list[int] | None
    ) -> None:
        """Valida que todas las categorías existan y estén activas."""
        if not categoria_ids:
            raise HTTPException(
                status_code=400,
                detail="Debe seleccionar al menos una categoría para el proveedor."
            )
        
        for cat_id in categoria_ids:
            categoria = db.query(Categoria).filter(
                Categoria.id == cat_id,
                Categoria.estado == 'ACTIVO'
            ).first()
            if not categoria:
                raise HTTPException(
                    status_code=400,
                    detail=f"Categoría con ID {cat_id} no existe o no está activa."
                )

    def _check_coverage(self, db, latitud, longitud) -> None:
        try:
            latitud = float(latitud)
            longitud = float(longitud)

            if latitud == 0 and longitud == 0:
                return

            validate_cuenca_coverage(db, latitud, longitud)
        except ValueError:
            raise HTTPException(
                status_code=400,
                detail="Coordenadas de ubicación inválidas."
            )
        except HTTPException:
            raise
        except Exception as e:
            raise HTTPException(
                status_code=400,
                detail=f"Ubicación fuera del área de cobertura: {e!s}"
            )

    def _validate_provider_location(self, db, user_data: dict) -> None:
        """Valida que la ubicación del proveedor esté dentro del área de
        cobertura, tanto en Nivel 0 (`ubicacion`: pin único) como en el
        registro atómico legado (`locales`: uno o más locales, cada uno con
        su lista de `direcciones`)."""
        ubicacion = user_data.get("ubicacion")
        if ubicacion:
            self._check_coverage(db, ubicacion.get("latitud", 0), ubicacion.get("longitud", 0))

        for local in user_data.get("locales") or []:
            for direccion in local.get("direcciones") or []:
                self._check_coverage(db, direccion.get("latitud", 0), direccion.get("longitud", 0))

    def request_verification(self, db: Session, user_data: dict, resend: bool = False) -> VerifyEmailResponse:
        """
        Solicita verificación de email antes del registro.
        Valida formato, envía código y guarda datos temporalmente.

        Args:
            db (Session): Sesión de base de datos.
            user_data (dict): Datos del formulario de registro.
            resend (bool): Si True, permite regenerar código aunque uno exista.

        Returns:
            VerifyEmailResponse: Confirmación de envío.

        Raises:
            HTTPException: Si email inválido o ya existe.
        """
        # Validar payload contra sus esquemas Pydantic para prevenir problemas en verify_and_register
        try:
            if self._is_provider_payload(user_data):
                ProveedorSignupRequest(**user_data)
            else:
                ClienteSignupRequest(**user_data)
        except ValidationError as e:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=e.errors(),
            )

        email = user_data.get("usuario", {}).get("email")
        if not email:
            raise HTTPException(status_code=400, detail="Email requerido")

        self._validate_minimum_age_from_payload(user_data)

        try:
            valid = validate_email(email, check_deliverability=True)
            email = valid.email
        except EmailNotValidError as e:
            raise HTTPException(status_code=400, detail=f"Email inválido: {e!s}")

        from tdservice.app.models import Usuario
        existing_user = db.query(Usuario).filter(Usuario.email == email).first()
        if existing_user:
            raise HTTPException(status_code=400, detail="Email ya registrado")

        ruc = (user_data.get("ruc") or "").strip()
        cedula = (user_data.get("cedula") or "").strip()
        numero_identificacion = (user_data.get("numero_identificacion") or "").strip()

        if ruc:
            self._validate_ruc_format_and_checksum(ruc)

        if cedula:
            self._validate_cedula_format_and_checksum(cedula)

        if numero_identificacion and not self._is_provider_payload(user_data):
            self._validate_cedula_format_and_checksum(numero_identificacion)

        # Validar duplicados DESPUÉS de validar checksum
        if ruc:
            # RUC: único dentro de proveedores (un RUC = una empresa)
            ruc_exists = (
                db.query(Proveedor.id)
                .filter(Proveedor.ruc == ruc)
                .first()
                is not None
            )
            if ruc_exists:
                raise HTTPException(status_code=400, detail="RUC ya registrado")

        if cedula:
            # Cédula representante: única dentro de proveedores.
            # La misma cédula SÍ puede existir en clientes (multi-perfil).
            cedula_exists = (
                db.query(Proveedor.id)
                .filter(Proveedor.cedula == cedula)
                .first()
                is not None
            )
            if cedula_exists:
                raise HTTPException(status_code=400, detail="Cédula ya registrada como proveedor")

        if numero_identificacion:
            # numero_identificacion de cliente: único dentro de clientes.
            # La misma cédula SÍ puede existir en proveedores (multi-perfil).
            numero_identificacion_exists = (
                db.query(Cliente.id)
                .filter(Cliente.numero_identificacion == numero_identificacion)
                .first()
                is not None
            )
            if numero_identificacion_exists:
                raise HTTPException(
                    status_code=400,
                    detail="Número de identificación ya registrado",
                )

            # Validar variante cédula↔RUC: 0303149603 y 0303149603001 son el mismo titular.
            variant = get_natural_person_ruc_variant(numero_identificacion)
            if variant:
                variant_exists = (
                    db.query(Cliente.id)
                    .filter(Cliente.numero_identificacion == variant)
                    .first()
                    is not None
                )
                if variant_exists:
                    raise HTTPException(
                        status_code=400,
                        detail=(
                            f"Ya existe un cliente registrado con '{variant}', que corresponde "
                            f"al mismo titular que '{numero_identificacion}'. "
                            "La cédula y el RUC de persona natural del mismo titular no pueden "
                            "coexistir en la misma tabla de clientes."
                        ),
                    )

            # Persona jurídica solo puede usar RUC
            tipo_persona = (user_data.get("tipo_persona") or "").strip()
            tipo_identificacion = (user_data.get("tipo_identificacion") or "").strip()
            if tipo_persona == "J" and tipo_identificacion != "RUC":
                raise HTTPException(
                    status_code=400,
                    detail="Las personas jurídicas deben registrarse con RUC. Cambia el tipo de identificación a RUC.",
                )

        if self._is_provider_payload(user_data):
            fecha_constitucion = user_data.get("fecha_inicio_actividad_comercial")
            if fecha_constitucion:
                try:
                    if isinstance(fecha_constitucion, str):
                        fecha_constitucion = datetime.fromisoformat(fecha_constitucion).date()
                    self._validate_fecha_constitucion(fecha_constitucion)
                except ValueError as e:
                    raise HTTPException(
                        status_code=400,
                        detail=f"Formato de fecha_inicio_actividad_comercial inválido: {e!s}"
                    )

            categoria_ids = user_data.get("categoria_ids") or user_data.get("categorias_id")
            self._validate_provider_categories(db, categoria_ids)

            self._validate_provider_location(db, user_data)

        email_service = EmailService()
        user_name = user_data.get("primer_nombre") or user_data.get("razon_social")

        existing_pre = db.query(EmailPreVerification).filter(EmailPreVerification.email == email).first()
        if existing_pre:
            if resend:
                db.delete(existing_pre)
                db.commit()
            elif existing_pre.code_expires_at > datetime.now():
                raise HTTPException(
                    status_code=409,
                    detail=f"Ya existe una solicitud de verificación pendiente para {email}. Verifica el código que ya recibiste o haz clic en 'Reenviar Código' para obtener uno nuevo."
                )
            else:
                db.delete(existing_pre)
                db.commit()

        verification_code = secrets.token_hex(3)
        expires_at = datetime.now() + get_verification_expiration_delta()

        pre_verification = EmailPreVerification(
            email=email,
            verification_code=verification_code,
            code_expires_at=expires_at,
            user_data=user_data
        )
        db.add(pre_verification)
        try:
            db.commit()
        except IntegrityError:
            # Carrera real: otra request para el mismo email hizo commit
            # entre nuestro chequeo de `existing_pre` y este insert (el
            # email es UNIQUE en BD). Devolvemos el mismo 409 amigable que
            # el caso secuencial en vez de un 500 crudo.
            db.rollback()
            raise HTTPException(
                status_code=409,
                detail=f"Ya existe una solicitud de verificación pendiente para {email}. Verifica el código que ya recibiste o haz clic en 'Reenviar Código' para obtener uno nuevo."
            )

        # 🔄 ENVÍO ASINCRÓNICO - No esperar a que se envíe, retornar inmediatamente
        def _send_email_async():
            try:
                email_service.send_verification_email(email, verification_code, user_name)
                logger.info(f"Email de verificación enviado a {email} (background)")
            except Exception as e:
                logger.warning(f"Error enviando email de verificación a {email}: {e!s}")
        
        # Iniciar en thread daemon para que no bloquee
        email_thread = threading.Thread(target=_send_email_async, daemon=True)
        email_thread.start()

        return VerifyEmailResponse(
            message="Código enviado. Verifica tu email.",
            expires_in_minutes=get_verification_expiration_minutes(),
        )

    def _validate_document_list(self, files: list, nombre: str, min_count: int, max_count: int) -> None:
        """Valida que la lista de archivos tenga entre min_count y max_count elementos."""
        count = len(files) if files else 0
        if count < min_count:
            raise HTTPException(
                status_code=400,
                detail=f"Se requiere al menos {min_count} archivo(s) para {nombre}. Recibido: {count}."
            )
        if count > max_count:
            raise HTTPException(
                status_code=400,
                detail=f"Se permiten máximo {max_count} archivo(s) para {nombre}. Recibido: {count}."
            )

    def verify_and_complete_registration(
        self,
        db: Session,
        email: str,
        code: str,
        signup_payload: dict,
        is_provider: bool,
        documento_ruc: list | None = None,
        documento_cedula_representante: list | None = None,
        documento_cert_bancario: list | None = None,
        documento_identificacion: list | None = None,
        documento_nombramiento: list | None = None,
        documento_fotos_establecimiento: list | None = None,
    ) -> UsuarioProveedorSignupResponse | UsuarioClienteSignupResponse:
        """
        Verifica el código de email y REGISTRA el usuario en BD de forma atómica.

        Soporta múltiples archivos por tipo de documento (PDF o imágenes JPG/PNG/etc).
        Solo registra si el código es válido. Si falla en cualquier punto, rollback.

        Args:
            db: Sesión de base de datos
            email: Email del usuario
            code: Código de verificación
            signup_payload: Datos del usuario
            is_provider: True si es proveedor, False si es cliente
            documento_*: Listas de archivos (UploadFile) por tipo de documento

        Returns:
            Respuesta de registro (UsuarioProveedorSignupResponse o UsuarioClienteSignupResponse)

        Raises:
            HTTPException: Si código inválido, expirado, o hay error en registro
        """
        from tdservice.app.models.enums import TipoDocumentoEnum
        from tdservice.app.services.signup_service import SignupService

        doc_ruc = documento_ruc or []
        doc_cedula = documento_cedula_representante or []
        doc_cert = documento_cert_bancario or []
        doc_id = documento_identificacion or []
        doc_nombramiento = documento_nombramiento or []
        doc_fotos_establecimiento = documento_fotos_establecimiento or []

        # FOR UPDATE: bloquea la fila hasta que esta transacción haga commit/
        # rollback. Sin esto, dos requests concurrentes con el mismo código
        # (doble-tap, retry del cliente) podían leer la pre-verificación
        # ambas como válida y disparar el registro completo dos veces antes
        # de que cualquiera la marcara consumida. Con el lock, la segunda
        # request espera a que la primera termine y vuelve a leer el estado
        # ya resuelto (fila borrada => 404, o intentos_fallidos actualizado).
        pre_verification = (
            db.query(EmailPreVerification)
            .filter(EmailPreVerification.email == email)
            .with_for_update()
            .first()
        )

        if not pre_verification:
            logger.warning(f"No se encontró pre-verificación para {email}")
            raise HTTPException(
                status_code=404,
                detail="Solicitud de verificación no encontrada"
            )

        if pre_verification.intentos_fallidos >= _MAX_VERIFICATION_ATTEMPTS:
            db.delete(pre_verification)
            db.commit()
            logger.warning(f"Demasiados intentos fallidos para {email}, pre-verificación eliminada")
            raise HTTPException(
                status_code=429,
                detail="Demasiados intentos fallidos. Inicia el registro nuevamente.",
            )

        if pre_verification.verification_code != code:
            pre_verification.intentos_fallidos += 1
            db.commit()
            logger.warning(f"Código incorrecto para {email}.")
            raise HTTPException(status_code=400, detail="Código incorrecto")

        if pre_verification.code_expires_at < datetime.now():
            db.delete(pre_verification)
            db.commit()
            logger.warning(f"Código expirado para {email}")
            raise HTTPException(status_code=400, detail="Código expirado")

        logger.info(f"Código verificado correctamente para {email}. Procediendo con registro...")

        # Única fuente de verdad a partir de acá: el payload que ya pasó por
        # request_verification (fecha de constitución no futura, checksum de
        # cédula/RUC, categorías, ubicación, edad mínima -- ver arriba en este
        # mismo archivo). El `signup_payload`/`is_provider` que llega en esta
        # segunda llamada es responsabilidad del cliente y puede divergir del
        # validado (incluso el email); sin esto, alguien podía pedir el OTP
        # con un payload válido y registrar uno distinto que nunca pasó esas
        # validaciones.
        signup_payload = pre_verification.user_data
        is_provider = self._is_provider_payload(signup_payload)

        try:
            if is_provider:
                cedula_proveedor = (signup_payload.get("cedula") or "").strip()
                if not cedula_proveedor:
                    # Registro Nivel 0: sin cedula no se piden documentos
                    # todavía -- se completan al pasar a Nivel 1 desde
                    # /identity-updates/provider/{id}. Mismo criterio que
                    # el registro Nivel 0 de cliente, más abajo.
                    # register_provider() rechaza el registro si igual
                    # llegan documentos sin cedula (quedarían huérfanos).
                    documentos = {}
                else:
                    self._validate_document_list(doc_ruc, "RUC", 1, 3)
                    self._validate_document_list(doc_cedula, "cédula del representante", 1, 2)
                    self._validate_document_list(doc_cert, "certificado bancario", 1, 1)
                    self._validate_document_list(
                        doc_fotos_establecimiento, "fotos del local físico", 4, 4
                    )

                    documentos = {
                        TipoDocumentoEnum.RUC_DOC: doc_ruc,
                        TipoDocumentoEnum.COPIA_CEDULA: doc_cedula,
                        TipoDocumentoEnum.CERT_BANCARIO: doc_cert,
                        TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO: doc_fotos_establecimiento,
                    }
                    if signup_payload.get("tipo_persona") == "J" and doc_nombramiento:
                        self._validate_document_list(
                            doc_nombramiento, "nombramiento del representante legal", 0, 1
                        )
                        documentos[TipoDocumentoEnum.NOMBRAMIENTO_REPRESENTANTE] = doc_nombramiento

                from tdservice.app.schemas.request.proveedor import (
                    ProveedorSignupRequest,
                )
                signup_data = ProveedorSignupRequest.model_validate(signup_payload)
                logger.info(f"Payload de proveedor validado para {email}")

                result = SignupService().register_provider(db, signup_data, documentos)
                logger.info(f"Proveedor registrado exitosamente: {email}")
            else:
                tipo_persona = signup_payload.get("tipo_persona", "")
                numero_identificacion = (signup_payload.get("numero_identificacion") or "").strip()

                if not numero_identificacion:
                    # Registro Nivel 0: sin identificación no se piden documentos
                    # todavía -- se completan al pasar a Nivel 1 desde el perfil.
                    # register_customer() rechaza el registro si igual llegan
                    # documentos sin identificación (quedarían huérfanos).
                    documentos = {}
                elif tipo_persona == "J":
                    self._validate_document_list(doc_ruc, "RUC activo", 1, 3)
                    self._validate_document_list(doc_cedula, "cédula del representante", 1, 2)
                    self._validate_document_list(doc_cert, "certificado bancario", 1, 1)

                    documentos = {
                        TipoDocumentoEnum.RUC_DOC: doc_ruc,
                        TipoDocumentoEnum.COPIA_CEDULA: doc_cedula,
                        TipoDocumentoEnum.CERT_BANCARIO: doc_cert,
                    }
                else:
                    self._validate_document_list(doc_id, "identificación", 1, 2)
                    documentos = {
                        TipoDocumentoEnum.COPIA_CEDULA: doc_id,
                    }

                from tdservice.app.schemas.request.cliente import ClienteSignupRequest
                signup_data = ClienteSignupRequest.model_validate(signup_payload)
                logger.info(f"Payload de cliente validado para {email}")

                result = SignupService().register_customer(db, signup_data, documentos)
                logger.info(f"Cliente registrado exitosamente: {email}")

            # El código solo se invalida una vez el registro quedó comprometido
            # en BD -- si esto corriera antes de llamar a register_provider/
            # register_customer, un rollback interno de esos métodos también
            # deshacía este delete, reviviendo el código "usado" y forzando
            # un reenvío (bug: doble correo con código distinto tras un
            # registro fallido).
            db.delete(pre_verification)
            db.commit()

            return result

        except Exception as e:
            logger.error(f"Error durante registro de usuario {email}: {e!s}")
            db.rollback()
            raise

    def verify_and_register(self, db: Session, request: VerifyEmailRequest) -> VerifyEmailResponse:
        """
        Verifica código y registra usuario si válido.

        Args:
            db (Session): Sesión de base de datos.
            request (VerifyEmailRequest): Email y código.

        Returns:
            VerifyEmailResponse: Confirmación de registro.

        Raises:
            HTTPException: Si código inválido o expirado.
        """
        pre_verification = db.query(EmailPreVerification).filter(
            EmailPreVerification.email == request.email
        ).first()

        if not pre_verification:
            raise HTTPException(status_code=404, detail="Solicitud de verificación no encontrada")

        if pre_verification.intentos_fallidos >= _MAX_VERIFICATION_ATTEMPTS:
            db.delete(pre_verification)
            db.commit()
            raise HTTPException(
                status_code=429,
                detail="Demasiados intentos fallidos. Inicia el registro nuevamente.",
            )

        if pre_verification.verification_code != request.code:
            pre_verification.intentos_fallidos += 1
            db.commit()
            raise HTTPException(status_code=400, detail="Código incorrecto")

        if pre_verification.code_expires_at < datetime.now():
            db.delete(pre_verification)
            db.commit()
            raise HTTPException(status_code=400, detail="Código expirado")

        # Validación de código correcta; limpiar el registro temporal y pedir los datos vía auth
        db.delete(pre_verification)
        db.commit()

        return VerifyEmailResponse(
            message=(
                "Código verificado. Completa el registro enviando los datos y documentos "
                "requeridos en /auth/verify-and-register."
            )
        )

    def resend_verification(self, db: Session, email: str) -> VerifyEmailResponse:
        """
        Reenvía el código de verificación si ya existe pre-verificación pendiente.

        Args:
            db (Session): Sesión de base de datos.
            email (str): Email del usuario.

        Returns:
            VerifyEmailResponse: Confirmación de reenvío.

        Raises:
            HTTPException: Si no existe pre-verificación o si expiró.
        """
        existing_pre = db.query(EmailPreVerification).filter(
            EmailPreVerification.email == email
        ).first()

        if not existing_pre:
            raise HTTPException(
                status_code=404,
                detail="No existe solicitud de verificación pendiente para este email. Inicia el registro nuevamente."
            )

        if existing_pre.code_expires_at < datetime.now():
            db.delete(existing_pre)
            db.commit()
            raise HTTPException(
                status_code=410,
                detail="El código expiró. Inicia el registro nuevamente."
            )

        verification_code = secrets.token_hex(3)
        expires_at = datetime.now() + get_verification_expiration_delta()
        existing_pre.verification_code = verification_code
        existing_pre.code_expires_at = expires_at
        existing_pre.intentos_fallidos = 0
        db.commit()

        email_service = EmailService()
        user_data = existing_pre.user_data
        user_name = user_data.get("primer_nombre") or user_data.get("razon_social")

        # Envío asincrónico - no esperar a que se envíe, retornar inmediatamente
        # (mismo patrón que request_verification: el código ya quedó válido en BD)
        def _send_email_async():
            try:
                email_service.send_verification_email(email, verification_code, user_name)
                logger.info(f"Email de verificación reenviado a {email} (background)")
            except Exception as e:
                logger.warning(f"Error reenviando email de verificación a {email}: {e!s}")

        threading.Thread(target=_send_email_async, daemon=True).start()

        return VerifyEmailResponse(
            message="Código reenviado. Verifica tu email.",
            expires_in_minutes=get_verification_expiration_minutes(),
        )

def get_email_pre_verification_service() -> IEmailPreVerificationService:
    return EmailPreVerificationService()
