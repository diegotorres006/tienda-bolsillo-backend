"""
Custom exceptions for the application.
Define la jerarquía de errores de negocio para manejar fallos controlados sin exponer
detalles internos (stack traces) al cliente final.
"""


class BaseAppException(Exception):
    """
    Clase base para todas las excepciones personalizadas de la aplicación.
    Permite capturar errores de negocio de forma genérica en los handlers globales.
    """
    
    def __init__(self, message: str):
        self.message = message
        super().__init__(self.message)


class EmailAlreadyExistsError(BaseAppException):
    pass


class IdentificationNumberAlreadyExistsError(BaseAppException):
    pass


class ClientCodeGenerationError(BaseAppException):
    pass


class DatabaseError(BaseAppException):
    pass

class TermsNotAcceptedError(BaseAppException):
    pass

class DataUsageNotAcceptedError(BaseAppException):
    pass

class InvalidIdentificationNumberError(BaseAppException):
    pass

class ProviderCodeGenerationError(BaseAppException):
    pass


class MissingRequiredDocumentsError(BaseAppException):
    pass


class RUCAlreadyExistsError(BaseAppException):
    pass


class InvalidFileTypeError(BaseAppException):
    pass


class FileTooLargeError(BaseAppException):
    pass

class ResourceNotFoundError(BaseAppException):
    """
    Excepción genérica equivalente a un error HTTP 404.
    Se usa cuando se busca una entidad por ID (Imagen, Usuario, Oferta) y no existe.
    """

class InvalidResetTokenError(BaseAppException):
    """
    Se lanza cuando el token de reseteo de contrasena es invalido o no existe.
    """


class ExpiredResetTokenError(BaseAppException):
    """
    Se lanza cuando el token de reseteo de contrasena ha expirado.
    """


class ResetTokenAlreadyUsedError(BaseAppException):
    """
    Se lanza cuando el token de reseteo de contrasena ya ha sido utilizado.
    """


class EmailNotFoundError(BaseAppException):
    """
    Se lanza cuando no existe un usuario con el email utilizado para resetear la contrasena.
    """


class SendApiEmailError(BaseAppException):
    """
    Se lanza cuando hay un error al enviar el email via proveedor API.
    """


class SMTPEmailError(BaseAppException):
    """
    Excepción lanzada cuando falla el envío de email vía proveedor SMTP/API.
    """

class InvalidBase64ImageError(BaseAppException):
    """
    Raised when the provided base64 image data is invalid or corrupted.
    """


class InvalidRequestDataError(BaseAppException):
    """
    Raised when the request data is invalid or incomplete.
    """


class ClientNotFoundError(BaseAppException):
    """
    Raised when a cliente profile is not found for the authenticated user.
    """


class AccountNumberAlreadyExistsError(BaseAppException):
    """Se lanza cuando el número de cuenta bancaria ya está registrado."""


class BankNotFoundError(BaseAppException):
    """Se lanza cuando el banco referenciado por banco_id no existe o no está activo."""


class LocationCoverageError(BaseAppException):
    """
    Se lanza cuando las coordenadas están fuera del área de cobertura actual
    (actualmente solo Cuenca, Ecuador).
    """


class PendingIdentityUpdateError(BaseAppException):
    """
    Se lanza cuando ya existe una solicitud de actualización de identidad PENDIENTE
    para el perfil, impidiendo crear una nueva hasta que se resuelva la anterior.
    """


class ClienteNivelInsuficienteError(BaseAppException):
    """
    Se lanza cuando un cliente en Nivel 0 (o Nivel 1 todavía no aprobado)
    intenta pedir, pagar o recibir un pedido -- acciones que requieren
    identidad verificada (Nivel 1 aprobado por un admin de soporte).
    """


class ProveedorNivelInsuficienteError(BaseAppException):
    """
    Se lanza cuando un proveedor sin negocio verificado (PERFIL_INCOMPLETO
    o PENDIENTE, no ACTIVO) o sin cuenta bancaria registrada intenta
    ofertar, cobrar o entregar -- acciones que requieren Nivel 1 aprobado
    por soporte.
    """


class SolicitudNotFoundError(BaseAppException):
    """Se lanza cuando no se encuentra una solicitud de actualización por su ID."""


class InvalidSolicitudStateError(BaseAppException):
    """
    Se lanza cuando se intenta aprobar/rechazar una solicitud que no está en
    estado PENDIENTE (ya fue procesada).
    """


class AccountDeletionBlockedError(BaseAppException):
    """
    Se lanza cuando no se puede eliminar la cuenta porque el usuario tiene
    transacciones pendientes, ofertas activas o solicitudes activas.
    """


class AccountSuspensionBlockedError(BaseAppException):
    """
    Se lanza cuando no se puede suspender la cuenta. Mismas condiciones que
    AccountDeletionBlockedError: pausar la cuenta a mitad de una entrega deja
    a la contraparte sin poder completarla, igual que eliminarla.
    """


class BussinesException(Exception):
    """
    Exception used for business-level errors that already contain an HTTP
    status code and a detail message. Kept for backward compatibility with
    existing code which raises `BussinesException(detail=..., status_code=...)`.
    """

    def __init__(self, detail: str, status_code: int = 400):
        self.detail = detail
        self.status_code = status_code
        super().__init__(detail)
