from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException, Request, status
from fastapi.responses import FileResponse, Response
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.core.security import get_current_user
from tdservice.app.models import Usuario
from tdservice.app.models.Cliente import Cliente
from tdservice.app.models.Documento import Documento
from tdservice.app.models.Proveedor import Proveedor
from tdservice.app.schemas.response.documento_usuario import DocumentoUsuarioSchema
from tdservice.app.utils.files import get_upload_base_dir

router = APIRouter(prefix="/documents", tags=["documents"])


def _resolve_document_path(documento: Documento) -> Path:
    if not documento.ruta_archivo:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="El documento no tiene ruta de archivo asociada",
        )

    base_dir = Path(get_upload_base_dir()).resolve()
    stored_path = Path(documento.ruta_archivo)

    candidate_roots = [base_dir, Path.cwd().resolve(), base_dir.parent]
    if stored_path.is_absolute():
        candidate_paths = [stored_path]
    else:
        candidate_paths = [root / stored_path for root in candidate_roots]

    for candidate in candidate_paths:
        if candidate.exists():
            try:
                candidate.resolve().relative_to(base_dir)
            except ValueError:
                pass
            return candidate.resolve()

    filename_matches: list[Path] = []
    for root in candidate_roots:
        if root.exists():
            filename_matches.extend(root.rglob(documento.nombre_archivo))

    if filename_matches:
        return filename_matches[0].resolve()

    raise HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail="El archivo del documento no existe en el almacenamiento",
    )


def _serialize_document(
    documento: Documento,
    owner_type: str,
    request: Request,
) -> DocumentoUsuarioSchema:
    return DocumentoUsuarioSchema(
        id=documento.id,
        tipo_documento=documento.tipo_documento,
        nombre_archivo=documento.nombre_archivo,
        observaciones=documento.observaciones,
        verificado=documento.verificado,
        verificado_por=documento.verificado_por,
        fecha_verificacion=documento.fecha_verificacion,
        estado=documento.estado,
        created_at=documento.created_at,
        updated_at=documento.updated_at,
        owner_type=owner_type,
        download_url=str(
            request.url_for("download_my_document", document_id=documento.id)
        ),
    )


def _collect_user_documents(db: Session, current_user: Usuario) -> list[tuple[str, Documento]]:
    documents: list[tuple[str, Documento]] = []

    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente is not None:
        documents.extend(("CLIENTE", documento) for documento in cliente.documentos)

    proveedor = (
        db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
    )
    if proveedor is not None:
        documents.extend(("PROVEEDOR", documento) for documento in proveedor.documentos)

    if cliente is None and proveedor is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No se encontró un perfil asociado para este usuario",
        )

    documents.sort(key=lambda item: item[1].created_at, reverse=True)
    return documents


def _get_owned_document(
    db: Session,
    current_user: Usuario,
    document_id: int,
) -> tuple[str, Documento]:
    cliente = db.query(Cliente).filter(Cliente.usuario_id == current_user.id).first()
    if cliente is not None:
        documento = (
            db.query(Documento)
            .filter(Documento.id == document_id, Documento.cliente_id == cliente.id)
            .first()
        )
        if documento is not None:
            return "CLIENTE", documento

    proveedor = (
        db.query(Proveedor).filter(Proveedor.usuario_id == current_user.id).first()
    )
    if proveedor is not None:
        documento = (
            db.query(Documento)
            .filter(Documento.id == document_id, Documento.proveedor_id == proveedor.id)
            .first()
        )
        if documento is not None:
            return "PROVEEDOR", documento

    raise HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail="Documento no encontrado para este usuario",
    )


@router.get(
    "/me",
    response_model=list[DocumentoUsuarioSchema],
    status_code=status.HTTP_200_OK,
    summary="Listar mis documentos subidos",
    description="Devuelve los documentos subidos por el usuario autenticado junto con una URL de descarga.",
)
def get_my_documents(
    request: Request,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> list[DocumentoUsuarioSchema]:
    documents = _collect_user_documents(db, current_user)
    return [
        _serialize_document(documento, owner_type, request)
        for owner_type, documento in documents
    ]


@router.get(
    "/me/{document_id}/download",
    status_code=status.HTTP_200_OK,
    summary="Descargar un documento subido por mí",
    description="Retorna el archivo PDF asociado al documento del usuario autenticado.",
)
def download_my_document(
    document_id: int,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
) -> Response:
    _, documento = _get_owned_document(db, current_user, document_id)

    if documento.contenido_pdf is not None:
        return Response(
            content=documento.contenido_pdf,
            media_type=documento.mime_type or "application/pdf",
            headers={
                "Content-Disposition": f'attachment; filename="{documento.nombre_archivo}"'
            },
        )

    file_path = _resolve_document_path(documento)

    return FileResponse(
        path=str(file_path),
        media_type=documento.mime_type or "application/pdf",
        filename=documento.nombre_archivo,
    )