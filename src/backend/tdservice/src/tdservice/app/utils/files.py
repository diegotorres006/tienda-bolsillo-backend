import os
import uuid
from pathlib import Path

from fastapi import UploadFile

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.exceptions import FileTooLargeError, InvalidFileTypeError
from tdservice.app.utils.imagen_policy import MIMES_PERMITIDOS, detectar_mime_imagen

# Extensiones de imagen aceptadas (sin webp)
ALLOWED_IMAGE_EXTENSIONS = {'.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tiff', '.heic'}


def validate_pdf_file(file: UploadFile) -> None:
    if file.content_type != "application/pdf":
        raise InvalidFileTypeError(
            f"El archivo {file.filename} no es un PDF. Content-type recibido: {file.content_type}"
        )

    if file.filename:
        file_extension = Path(file.filename).suffix.lower()
        if file_extension != ".pdf":
            raise InvalidFileTypeError(
                f"El archivo {file.filename} no tiene extensión .pdf"
            )


def validate_document_file(file: UploadFile) -> str:
    """
    Valida que el archivo sea un PDF o imagen permitida (sin WebP).
    La detección se hace por magic bytes para evitar spoofing de content-type.

    Returns:
        str: MIME type detectado ('application/pdf', 'image/jpeg', etc.)

    Raises:
        FileTooLargeError: Si supera el límite configurado (DB_CONFIG.max_document_size_bytes).
        InvalidFileTypeError: Si el formato no está permitido o es WebP.
    """
    content = file.file.read()
    file.file.seek(0)

    max_size = DB_CONFIG.max_document_size_bytes
    if len(content) > max_size:
        size_mb = len(content) / (1024 * 1024)
        max_mb = max_size / (1024 * 1024)
        raise FileTooLargeError(
            f"El archivo '{file.filename}' supera el límite de {max_mb:.0f} MB ({size_mb:.1f} MB)."
        )

    # PDF: %PDF
    if content[:4] == b'%PDF':
        return 'application/pdf'

    mime = detectar_mime_imagen(content)

    # Rechazar WebP explícitamente antes del fallback por extensión
    if mime == 'image/webp':
        raise InvalidFileTypeError(
            "Formato WebP no permitido. Use JPG, PNG, GIF, BMP o PDF."
        )

    if mime in MIMES_PERMITIDOS:
        return mime

    # Fallback: verificar extensión del nombre de archivo
    ext = Path(file.filename or '').suffix.lower()
    if ext in ALLOWED_IMAGE_EXTENSIONS:
        mime_map = {
            '.jpg': 'image/jpeg',
            '.jpeg': 'image/jpeg',
            '.png': 'image/png',
            '.gif': 'image/gif',
            '.bmp': 'image/bmp',
            '.tiff': 'image/tiff',
            '.heic': 'image/heic',
        }
        return mime_map.get(ext, f'image/{ext.lstrip(".")}')

    raise InvalidFileTypeError(
        f"Formato no permitido para '{file.filename}'. "
        "Use PDF, JPG, PNG, GIF, BMP o TIFF."
    )


def read_pdf_file_bytes(file: UploadFile) -> bytes:
    """Valida que el archivo sea PDF y retorna su contenido binario."""
    validate_pdf_file(file)
    content = file.file.read()
    file.file.seek(0)
    return content


def read_document_file_bytes(file: UploadFile) -> tuple[bytes, str]:
    """
    Valida que el archivo sea PDF o imagen permitida y retorna (contenido, mime_type).
    """
    mime_type = validate_document_file(file)
    content = file.file.read()
    file.file.seek(0)
    return content, mime_type


def get_upload_base_dir() -> str:
    return os.getenv("UPLOADS_BASE_DIR", "./uploads")


def get_provider_upload_dir(proveedor_id: int) -> Path:
    base_dir = Path(get_upload_base_dir()) / "proveedores" / str(proveedor_id)
    return base_dir


def get_client_upload_dir(cliente_id: int) -> Path:
    base_dir = Path(get_upload_base_dir()) / "clientes" / str(cliente_id)
    return base_dir


def save_provider_document(
    file: UploadFile,
    proveedor_id: int,
    tipo_documento: str,
) -> tuple[str, str]:
    """
    Guarda un documento de proveedor en el sistema de archivos.

    Returns:
        Tupla con (ruta_relativa, nombre_archivo)

    Raises:
        InvalidFileTypeError: Si el archivo no es PDF
    """
    validate_pdf_file(file)

    provider_dir = get_provider_upload_dir(proveedor_id)
    tipo_dir = provider_dir / tipo_documento
    tipo_dir.mkdir(parents=True, exist_ok=True)

    original_filename = file.filename or "documento.pdf"
    file_stem = Path(original_filename).stem
    unique_filename = f"{file_stem}_{uuid.uuid4().hex[:8]}.pdf"

    file_path = tipo_dir / unique_filename

    with open(file_path, "wb") as f:
        content = file.file.read()
        f.write(content)

    file.file.seek(0)

    relative_path = str(file_path.relative_to(Path(get_upload_base_dir())))

    return relative_path, unique_filename


def save_client_document(
    file: UploadFile,
    cliente_id: int,
    tipo_documento: str,
) -> tuple[str, str]:
    """
    Guarda un documento de cliente en el sistema de archivos.

    Returns:
        Tupla con (ruta_relativa, nombre_archivo)
    """
    validate_pdf_file(file)

    client_dir = get_client_upload_dir(cliente_id)
    tipo_dir = client_dir / tipo_documento
    tipo_dir.mkdir(parents=True, exist_ok=True)

    original_filename = file.filename or "documento.pdf"
    file_stem = Path(original_filename).stem
    unique_filename = f"{file_stem}_{uuid.uuid4().hex[:8]}.pdf"

    file_path = tipo_dir / unique_filename

    with open(file_path, "wb") as f:
        content = file.file.read()
        f.write(content)

    file.file.seek(0)

    relative_path = str(file_path.relative_to(Path(get_upload_base_dir())))

    return relative_path, unique_filename
