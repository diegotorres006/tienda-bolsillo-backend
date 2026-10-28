import json
import logging

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Request,
    UploadFile,
    status,
)
from fastapi.security import HTTPAuthorizationCredentials
from jose import JWTError
from sqlalchemy.orm import Session

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import BaseAppException
from tdservice.app.core.rate_limit import check_rate_limit
from tdservice.app.core.security import (
    BACKEND_TOKEN_VERSION,
    decode_access_token,
    security_scheme,
)
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Cuenta import Cuenta
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.models.Usuario import Usuario
from tdservice.app.repository.refresh_token_repository import revoke_refresh_token
from tdservice.app.schemas.request.forgot_password import ForgotPasswordRequest
from tdservice.app.schemas.request.login_request import LoginRequest
from tdservice.app.schemas.request.logout_request import LogoutRequest
from tdservice.app.schemas.request.refresh_token_request import RefreshTokenRequest
from tdservice.app.schemas.request.request_verification import (
    RequestVerificationRequest,
)
from tdservice.app.schemas.request.resend_verification import ResendVerificationRequest
from tdservice.app.schemas.request.reset_password import ResetPasswordRequest
from tdservice.app.schemas.request.verify_email import VerifyEmailRequest
from tdservice.app.schemas.request.verify_reset_code import VerifyResetCodeRequest
from tdservice.app.schemas.response.forgot_password import ForgotPasswordResponse
from tdservice.app.schemas.response.login_response import LoginResponse
from tdservice.app.schemas.response.reset_password import ResetPasswordResponse
from tdservice.app.schemas.response.token_decode_response import TokenDecodeResponse
from tdservice.app.schemas.response.verify_email import VerifyEmailResponse
from tdservice.app.schemas.response.verify_reset_code import VerifyResetCodeResponse
from tdservice.app.services.email_pre_verification_service import (
    get_email_pre_verification_service,
)
from tdservice.app.services.email_verification_service import (
    get_email_verification_service,
)
from tdservice.app.services.fire_cloud_messaging import get_fire_cloud_messaging_service
from tdservice.app.services.interfaces.email_pre_verification_service import (
    IEmailPreVerificationService,
)
from tdservice.app.services.interfaces.email_verification_service import (
    IEmailVerificationService,
)
from tdservice.app.services.interfaces.fire_cloud_messaging import (
    IFireCloudMessagingService,
)
from tdservice.app.services.interfaces.login_service import ILoginService
from tdservice.app.services.interfaces.password_reset_service import (
    IPasswordResetService,
)
from tdservice.app.services.interfaces.password_update_service import (
    IPasswordUpdateService,
)
from tdservice.app.services.interfaces.refresh_token_service import IRefreshTokenService
from tdservice.app.services.login_service import get_login_service
from tdservice.app.services.password_reset_service import get_password_reset_service
from tdservice.app.services.password_update_service import get_password_update_service
from tdservice.app.services.refresh_token_service import get_refresh_token_service
from tdservice.app.utils.crypto import hash_for_lookup
from tdservice.app.utils.identification import get_natural_person_ruc_variant

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/auth", tags=["Auth"])


def _check_availability_rate_limit(request: Request) -> None:
    """Estos 3 endpoints no requieren sesión (necesario para el flujo de
    registro), así que sin esto cualquiera podía probar cédulas, RUC,
    números de cuenta o emails uno por uno y enterarse cuáles ya están
    registrados. Comparten un solo cupo por IP entre los 3 -- repartir las
    consultas entre ellos no debería esquivar el límite."""
    ip = request.client.host if request.client else "desconocida"
    check_rate_limit(
        f"availability-check:{ip}",
        max_requests=DB_CONFIG.auth_check_rate_limit_max,
        window_segundos=DB_CONFIG.auth_check_rate_limit_window_segundos,
        mensaje="Demasiadas consultas. Intenta de nuevo en un minuto.",
    )


@router.get(
    "/check-email",
    status_code=status.HTTP_200_OK,
    summary="Consultar disponibilidad de email",
    description="Retorna si un correo ya existe registrado en la base de datos.",
)
def check_email_availability(
    request: Request, email: str, db: Session = Depends(get_db)
):
    _check_availability_rate_limit(request)
    normalized_email = email.strip().lower()
    exists = (
        db.query(Usuario.id)
        .filter(Usuario.email == normalized_email)
        .first()
        is not None
    )
    return {
        "available": not exists,
        "message": "Email disponible" if not exists else "Email ya registrado",
    }


@router.get(
    "/check-registration-availability",
    status_code=status.HTTP_200_OK,
    summary="Consultar disponibilidad de datos de registro",
    description="Valida en BD si email, RUC o cédula/identificación ya existen.",
)
def check_registration_availability(
    request: Request,
    db: Session = Depends(get_db),
    email: str | None = None,
    ruc: str | None = None,
    cedula: str | None = None,
    numero_identificacion: str | None = None,
    numero_cuenta: str | None = None,
):
    _check_availability_rate_limit(request)
    normalized_email = (email or "").strip().lower()
    normalized_ruc = (ruc or "").strip()
    normalized_cedula = (cedula or "").strip()
    normalized_num_id = (numero_identificacion or "").strip()
    normalized_numero_cuenta = (numero_cuenta or "").strip()

    email_exists = False
    if normalized_email:
        email_exists = (
            db.query(Usuario.id)
            .filter(Usuario.email == normalized_email)
            .first()
            is not None
        )

    # RUC: único dentro de proveedores (regla de negocio: 1 RUC = 1 empresa proveedora)
    ruc_exists = False
    if normalized_ruc:
        ruc_exists = (
            db.query(Proveedor.id)
            .filter(Proveedor.ruc == normalized_ruc)
            .first()
            is not None
        )

    # Cédula como proveedor: solo se verifica dentro de proveedores.
    # La misma cédula SÍ puede existir en clientes (multi-perfil permitido).
    cedula_exists = False
    if normalized_cedula:
        cedula_exists = (
            db.query(Proveedor.id)
            .filter(Proveedor.cedula == normalized_cedula)
            .first()
            is not None
        )

    # numero_identificacion como cliente: solo se verifica dentro de clientes.
    # La misma cédula SÍ puede existir como cedula en proveedores (multi-perfil permitido).
    numero_identificacion_exists = False
    if normalized_num_id:
        numero_identificacion_exists = (
            db.query(Cliente.id)
            .filter(Cliente.numero_identificacion == normalized_num_id)
            .first()
            is not None
        )
        # También verificar la variante cédula↔RUC del mismo titular
        if not numero_identificacion_exists:
            variant = get_natural_person_ruc_variant(normalized_num_id)
            if variant:
                numero_identificacion_exists = (
                    db.query(Cliente.id)
                    .filter(Cliente.numero_identificacion == variant)
                    .first()
                    is not None
                )

    # Número de cuenta: único globalmente (misma regla que _create_cuentas en
    # signup_service.py), sin filtro de estado -- una cuenta usada por cualquier
    # proveedor o cliente, activo o no, bloquea el registro.
    numero_cuenta_exists = False
    if normalized_numero_cuenta:
        numero_cuenta_exists = (
            db.query(Cuenta.id)
            .filter(Cuenta.numero_cuenta_hash == hash_for_lookup(normalized_numero_cuenta))
            .first()
            is not None
        )

    return {
        "email_available": not email_exists,
        "ruc_available": not ruc_exists,
        "cedula_available": not cedula_exists,
        "numero_identificacion_available": not numero_identificacion_exists,
        "numero_cuenta_available": not numero_cuenta_exists,
    }


@router.get(
    "/check-cedula-as-client",
    status_code=status.HTTP_200_OK,
    summary="Verifica si una cédula está registrada como cliente",
    description="Retorna si una cédula se encuentra registrada específicamente en la tabla Cliente. Permite que proveedores reutilicen la cédula de un cliente existente.",
)
def check_cedula_as_client(
    request: Request, cedula: str, db: Session = Depends(get_db)
):
    """
    Endpoint especial para permitir que un proveedor reutilice la cédula de un cliente existente.

    Detalles:
    - Si cedula existe en Cliente → retorna True (permite registro dual: cliente + proveedor)
    - Si cedula NO existe en Cliente → retorna False (cédula en uso en otro contexto)
    """
    _check_availability_rate_limit(request)
    normalized_cedula = (cedula or "").strip()
    
    cedula_exists_as_client = False
    if normalized_cedula:
        cedula_exists_as_client = (
            db.query(Cliente.id)
            .filter(Cliente.numero_identificacion == normalized_cedula)
            .first()
            is not None
        )
    
    return {
        "cedula_exists_as_client": cedula_exists_as_client,
    }


@router.post("/login", response_model=LoginResponse, status_code=status.HTTP_200_OK)
def login(
    data: LoginRequest,
    db: Session = Depends(get_db),
    login_service: ILoginService = Depends(get_login_service),
):
    try:
        return login_service.login(db, data)

    except ValueError as e:
        message = str(e)

        if message == "Usuario no encontrado":
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND, detail="Usuario no encontrado"
            )

        if message == "Contraseña incorrecta":
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED, detail="Contraseña incorrecta"
            )

        if message == "Cuenta deshabilitada":
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN, detail="Cuenta deshabilitada"
            )

        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=message,
        )


@router.post(
    "/forgot-password",
    response_model=ForgotPasswordResponse,
    status_code=status.HTTP_200_OK,
    summary="Solicitar reseteo de contraseña",
    description="Envía un email con un token de reseteo de contraseña al usuario.",
)
async def forgot_password(
    request: ForgotPasswordRequest,
    db: Session = Depends(get_db),
    password_reset_service: IPasswordResetService = Depends(get_password_reset_service),
) -> ForgotPasswordResponse:
    return password_reset_service.request_password_reset(request)


@router.options(
    "/forgot-password",
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def forgot_password_options():
    # Respuesta vacía para preflight CORS
    return {}


@router.post(
    "/verify-reset-code",
    response_model=VerifyResetCodeResponse,
    status_code=status.HTTP_200_OK,
    summary="Verificar código de reseteo",
    description="Valida el código de 6 dígitos enviado por email sin cambiar aún la contraseña.",
)
async def verify_reset_code(
    request: VerifyResetCodeRequest,
    db: Session = Depends(get_db),
    password_update_service: IPasswordUpdateService = Depends(get_password_update_service),
) -> VerifyResetCodeResponse:
    return password_update_service.verify_reset_code(email=request.email, code=request.code)


@router.options(
    "/verify-reset-code",
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def verify_reset_code_options():
    # Respuesta vacía para preflight CORS
    return {}


@router.post(
    "/reset-password",
    response_model=ResetPasswordResponse,
    status_code=status.HTTP_200_OK,
    summary="Cambiar la contraseña con un token de reseteo valido",
    description="Endpoint para cambiar la contraseña usando un token de reseteo valido",
)
async def reset_password(
    request: ResetPasswordRequest,
    db: Session = Depends(get_db),
    password_update_service: IPasswordUpdateService = Depends(get_password_update_service),
) -> ResetPasswordResponse:
    return password_update_service.reset_password(request)


@router.options(
    "/reset-password",
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def reset_password_options():
    # Respuesta vacía para preflight CORS
    return {}


@router.post(
    "/verify-email",
    response_model=VerifyEmailResponse,
    status_code=status.HTTP_200_OK,
    summary="Verificar email con código",
    description="Verifica el email del usuario usando un código de 6 dígitos enviado por email.",
)
async def verify_email(
    request: VerifyEmailRequest,
    db: Session = Depends(get_db),
    email_verification_service: IEmailVerificationService = Depends(get_email_verification_service),
) -> VerifyEmailResponse:
    return email_verification_service.verify_email(db, request)


@router.post(
    "/resend-verification-code",
    response_model=VerifyEmailResponse,
    status_code=status.HTTP_200_OK,
    summary="Reenviar código de verificación",
    description="Reenvía un nuevo código de verificación al email del usuario.",
)
async def resend_verification_code(
    email: str,
    db: Session = Depends(get_db),
    email_verification_service: IEmailVerificationService = Depends(get_email_verification_service),
) -> VerifyEmailResponse:
    return email_verification_service.resend_verification_code(db, email)


@router.post(
    "/request-verification",
    response_model=VerifyEmailResponse,
    status_code=status.HTTP_200_OK,
    summary="Solicitar verificación de email para registro",
    description="Valida email y envía código de verificación antes del registro. Usa resend=true para reenviar un código existente.",
)
async def request_verification(
    request: RequestVerificationRequest,
    resend: bool = False,
    db: Session = Depends(get_db),
    email_pre_verification_service: IEmailPreVerificationService = Depends(get_email_pre_verification_service),
) -> VerifyEmailResponse:
    return email_pre_verification_service.request_verification(db, request.user_data, resend=resend)


@router.post(
    "/verify-and-register",
    status_code=status.HTTP_201_CREATED,
    summary="Verificar código y registrar usuario completamente",
    description="""
    Verifica el código de email y REGISTRA el usuario en BD de forma atómica.
    
    Este endpoint es multipart:
    - email: Email del usuario
    - code: Código de 6 dígitos de verificación
    - signup_payload: JSON con los datos del usuario
    - Para proveedores: documento_ruc (1-3 archivos), documento_cedula_representante (1-2 archivos),
      documento_cert_bancario (1 archivo). Acepta PDF o imágenes (JPG, PNG, GIF, BMP).
    - Para clientes: documento_identificacion (1-2 archivos). Acepta PDF o imágenes.

    Enviar el mismo campo varias veces con distintos archivos para subir múltiples imágenes.
    IMPORTANTE: Los datos solo se guardan en BD si el código es válido.
    Si el código falla o expira, NO se persiste nada.
    """,
)
async def verify_and_register(
    email: str = Form(..., description="Email del usuario"),
    code: str = Form(..., description="Código de verificación de 6 dígitos"),
    signup_payload: str = Form(..., description="JSON con datos de registro"),
    documento_ruc: list[UploadFile] = File(default=[], description="RUC (1-3 archivos PDF/imagen, para proveedores)"),
    documento_cedula_representante: list[UploadFile] = File(default=[], description="Cédula representante (1-2 archivos PDF/imagen, para proveedores)"),
    documento_cert_bancario: list[UploadFile] = File(default=[], description="Certificado bancario (1 archivo PDF/imagen, para proveedores)"),
    documento_identificacion: list[UploadFile] = File(default=[], description="Identificación (1-2 archivos PDF/imagen, para clientes)"),
    documento_nombramiento: list[UploadFile] = File(default=[], description="Nombramiento del representante legal (1 archivo PDF/imagen, solo proveedor Jurídica)"),
    documento_fotos_establecimiento: list[UploadFile] = File(default=[], description="4 fotos del local físico (para proveedores)"),
    db: Session = Depends(get_db),
    email_pre_verification_service: IEmailPreVerificationService = Depends(get_email_pre_verification_service),
):
    """
    Completa el registro después de verificar el email.
    
    Flujo atómico:
    1. Verifica que el código sea válido
    2. Si es válido, registra al usuario EN BD
    3. Si falla en cualquier punto, rollback (no hay datos en BD)
    """
    try:
        try:
            payload_dict = json.loads(signup_payload)
        except json.JSONDecodeError:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="signup_payload no es JSON válido"
            )
        
        # Determinar si es proveedor o cliente basado en el payload.
        # Los proveedores siempre envían "ruc" como campo raíz.
        # Los clientes jurídicos usan "numero_identificacion" aunque el valor sea un RUC.
        is_provider = "ruc" in payload_dict

        # Nota: `payload_dict`/`is_provider` solo sirven para el 422 rápido de
        # JSON inválido arriba -- el servicio ignora su contenido y usa el
        # payload que ya pasó por request_verification (ligado al email/OTP),
        # así que un `signup_payload` divergente en esta segunda llamada no
        # tiene efecto sobre lo que finalmente se registra.
        result = email_pre_verification_service.verify_and_complete_registration(
            db=db,
            email=email,
            code=code,
            signup_payload=payload_dict,
            is_provider=is_provider,
            documento_ruc=documento_ruc,
            documento_cedula_representante=documento_cedula_representante,
            documento_cert_bancario=documento_cert_bancario,
            documento_identificacion=documento_identificacion,
            documento_nombramiento=documento_nombramiento,
            documento_fotos_establecimiento=documento_fotos_establecimiento,
        )
        
        return result
        
    except HTTPException as e:
        logger.error(f"HTTPException en verify-and-register para {email}: {e.detail}")
        raise
    except BaseAppException as e:
        # Excepciones de negocio (email/RUC/cédula/cuenta duplicados, banco inválido,
        # documentos faltantes, etc.) las traduce app_exception_handler al status HTTP
        # correcto vía EXCEPTION_STATUS_MAP -- no capturarlas aquí como 500 genérico.
        logger.error(f"Error de negocio en verify-and-register para {email}: {e.message}")
        raise
    except Exception:
        logger.exception(f"Error inesperado en verify-and-register para {email}")
        raise HTTPException(status_code=500, detail="Error interno al registrar. Intenta de nuevo.")



@router.post(
    "/resend-verification",
    response_model=VerifyEmailResponse,
    status_code=status.HTTP_200_OK,
    summary="Reenviar código de verificación",
    description="Reenvía el código de verificación si existe una solicitud pendiente.",
)
async def resend_verification(
    request: ResendVerificationRequest,
    db: Session = Depends(get_db),
    email_pre_verification_service: IEmailPreVerificationService = Depends(get_email_pre_verification_service),
) -> VerifyEmailResponse:
    return email_pre_verification_service.resend_verification(db, request.email)


@router.post(
    "/refresh",
    response_model=LoginResponse,
    status_code=status.HTTP_200_OK,
    summary="Renovar access token usando refresh token",
    description="Valida el refresh token, lo revoca (token rotation) y emite un nuevo par access+refresh.",
)
def refresh_token(
    data: RefreshTokenRequest,
    db: Session = Depends(get_db),
    refresh_token_service: IRefreshTokenService = Depends(get_refresh_token_service),
):
    try:
        return refresh_token_service.refresh(db, data.refresh_token)
    except ValueError as e:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=str(e),
            headers={"WWW-Authenticate": "Bearer"},
        )
    except Exception:
        # Conflicto de BD por request simultáneo con el mismo token → tratar como inválido
        logger.warning("Conflicto inesperado en /auth/refresh, token posiblemente ya usado")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token inválido o ya utilizado",
            headers={"WWW-Authenticate": "Bearer"},
        )


@router.post(
    "/logout",
    status_code=status.HTTP_200_OK,
    summary="Cerrar sesión y revocar refresh token",
    description="Revoca el refresh token activo. El access token expirará naturalmente.",
)
def logout(
    data: LogoutRequest,
    db: Session = Depends(get_db),
    fire_cloud_messaging_service: IFireCloudMessagingService = Depends(
        get_fire_cloud_messaging_service
    ),
):
    record = revoke_refresh_token(db, data.refresh_token)
    # Desactivación server-side como red de seguridad: aunque el cliente
    # también llame DELETE /fcm/token por su cuenta, el logout no debe
    # depender de que esa segunda llamada se haga -- misma función que usa
    # el cambio de cuenta sin logout (ver PATCH /fcm/cuenta-dispositivo/desactivar).
    if record is not None and data.device_id is not None:
        fire_cloud_messaging_service.desactivar_cuenta_dispositivo(
            db, record.usuario_id, data.device_id
        )
    db.commit()
    return {"message": "Sesión cerrada exitosamente"}


@router.get(
    "/decode-token",
    response_model=TokenDecodeResponse,
    status_code=status.HTTP_200_OK,
    summary="Decodificar token y validar versión backend",
    description="Decodifica el Bearer token y retorna si el claim backend_version coincide con la versión esperada del backend.",
)
def decode_token(
    credentials: HTTPAuthorizationCredentials = Depends(security_scheme),
) -> TokenDecodeResponse:
    token = credentials.credentials

    try:
        payload = decode_access_token(token)
    except JWTError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token inválido o expirado",
            headers={"WWW-Authenticate": "Bearer"},
        )

    backend_version = payload.get("backend_version")
    subject = payload.get("sub")
    email = payload.get("email")
    exp = payload.get("exp")

    return TokenDecodeResponse(
        backend_version=str(backend_version) if backend_version is not None else None,
        expected_backend_version=BACKEND_TOKEN_VERSION,
        version_matches=(str(backend_version) == BACKEND_TOKEN_VERSION),
        subject=str(subject) if subject is not None else None,
        email=str(email) if email is not None else None,
        expires_at_unix=int(exp) if isinstance(exp, (int, float)) else None,
        claims=payload,
    )
