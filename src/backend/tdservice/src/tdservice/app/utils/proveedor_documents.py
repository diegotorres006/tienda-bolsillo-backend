from tdservice.app.models.enums import TipoDocumentoEnum, TipoPersonaEnum


def build_provider_documents_map(
    *,
    documento_ruc=None,
    documento_cedula_representante=None,
    documento_cert_bancario=None,
    documento_nombramiento=None,
    documento_fotos_establecimiento=None,
) -> dict[TipoDocumentoEnum, list]:
    """Normaliza los archivos multiparte de proveedor al mapa esperado por SignupService."""
    documentos: dict[TipoDocumentoEnum, list] = {}
    single_fields = (
        (TipoDocumentoEnum.RUC_DOC, documento_ruc),
        (TipoDocumentoEnum.COPIA_CEDULA, documento_cedula_representante),
        (TipoDocumentoEnum.NOMBRAMIENTO_REPRESENTANTE, documento_nombramiento),
    )
    for doc_type, upload in single_fields:
        if upload is not None and getattr(upload, "filename", None):
            documentos[doc_type] = [upload]

    cert_items = (
        documento_cert_bancario
        if isinstance(documento_cert_bancario, list)
        else ([documento_cert_bancario] if documento_cert_bancario is not None else [])
    )
    certs = [
        cert
        for cert in cert_items
        if cert is not None and getattr(cert, "filename", None)
    ]
    if certs:
        documentos[TipoDocumentoEnum.CERT_BANCARIO] = certs

    fotos = [
        foto
        for foto in (documento_fotos_establecimiento or [])
        if foto is not None and getattr(foto, "filename", None)
    ]
    if fotos:
        documentos[TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO] = fotos
    return documentos


def required_documents_for_provider(tipo_persona: TipoPersonaEnum) -> set[TipoDocumentoEnum]:
    """Documentos que un proveedor debe adjuntar para completar Nivel 1.
    Compartido entre el registro atómico legado (signup_service.py) y el
    envío de Nivel 1 vía POST /identity-updates/provider/{id}
    (identity_update_service.py) para no mantener dos copias del mismo set.

    NOMBRAMIENTO_REPRESENTANTE (Jurídica) es opcional: se puede subir para
    respaldar quién es el representante, pero no bloquea el envío de
    Nivel 1 si todavía no lo tiene a mano.

    FOTOS_ESTABLECIMIENTO es obligatorio para Natural y Jurídica por
    igual: la app apunta a negocios con local físico, no a domicilio."""
    return {
        TipoDocumentoEnum.RUC_DOC,
        TipoDocumentoEnum.CERT_BANCARIO,
        TipoDocumentoEnum.COPIA_CEDULA,
        TipoDocumentoEnum.FOTOS_ESTABLECIMIENTO,
    }
