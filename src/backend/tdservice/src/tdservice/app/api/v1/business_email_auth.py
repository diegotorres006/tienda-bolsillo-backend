from fastapi import APIRouter, BackgroundTasks, Depends, File, Form, Query, Request, UploadFile, status
from sqlalchemy.orm import Session

from tdservice.app.core.database import get_db
from tdservice.app.schemas.request.business_email import (
    BusinessEmailRequestPayload,
    BusinessEmailVerifyRequest,
)
from tdservice.app.schemas.response.business_email import (
    BusinessEmailRequestResponse,
    BusinessEmailVerifyResponse,
)
from tdservice.app.schemas.response.usuario import UsuarioProveedorSignupResponse
from tdservice.app.services.business_email_verification_service import (
    BusinessEmailVerificationService,
)
from tdservice.app.services.business_registration_email import send_business_registration_email
from tdservice.app.utils.proveedor_documents import build_provider_documents_map

router = APIRouter(prefix="/auth", tags=["Autenticación"])


def _client_ip(request: Request) -> str:
    forwarded_for = request.headers.get("x-forwarded-for")
    if forwarded_for:
        return forwarded_for.split(",")[0].strip() or "unknown"
    return request.client.host if request.client else "unknown"


@router.post("/business-email/request", response_model=BusinessEmailRequestResponse)
def request_business_email_verification(
    request: Request,
    payload: BusinessEmailRequestPayload,
    db: Session = Depends(get_db),
):
    return BusinessEmailVerificationService().request_verification(
        db=db,
        payload=payload,
        client_ip=_client_ip(request),
    )


@router.get("/business-email/status")
def get_business_email_status(
    email: str = Query(...),
    challenge: str = Query(..., min_length=40, max_length=256),
    db: Session = Depends(get_db),
):
    return BusinessEmailVerificationService().get_delivery_status(
        db=db,
        email=email,
        challenge=challenge,
    )


@router.post("/business-email/verify", response_model=BusinessEmailVerifyResponse)
def verify_business_email_code(
    request: Request,
    payload: BusinessEmailVerifyRequest,
    db: Session = Depends(get_db),
):
    return BusinessEmailVerificationService().verify_code(
        db=db,
        payload=payload,
        client_ip=_client_ip(request),
    )


@router.post(
    "/business-register",
    response_model=UsuarioProveedorSignupResponse,
    status_code=status.HTTP_201_CREATED,
)
def complete_business_registration(
    background_tasks: BackgroundTasks,
    email: str = Form(...),
    verification_proof: str = Form(...),
    signup_payload: str = Form(...),
    documento_ruc: UploadFile | None = File(None),
    documento_cedula_representante: UploadFile | None = File(None),
    documento_cert_bancario: list[UploadFile] = File(default=[]),
    documento_nombramiento: UploadFile | None = File(None),
    documento_fotos_establecimiento: list[UploadFile] | None = File(None),
    db: Session = Depends(get_db),
):
    documentos = build_provider_documents_map(
        documento_ruc=documento_ruc,
        documento_cedula_representante=documento_cedula_representante,
        documento_cert_bancario=documento_cert_bancario,
        documento_nombramiento=documento_nombramiento,
        documento_fotos_establecimiento=documento_fotos_establecimiento,
    )
    result = BusinessEmailVerificationService().complete_registration(
        db=db,
        email=email,
        verification_proof=verification_proof,
        signup_payload=signup_payload,
        documentos=documentos,
    )
    background_tasks.add_task(send_business_registration_email, str(result.usuario.email), "account_created")
    if result.solicitud_id is not None:
        background_tasks.add_task(
            send_business_registration_email, str(result.usuario.email), "request_received", result.solicitud_id,
        )
    return result
