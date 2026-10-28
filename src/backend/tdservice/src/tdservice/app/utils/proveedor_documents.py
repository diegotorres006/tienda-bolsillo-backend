from tdservice.app.models.enums import TipoDocumentoEnum, TipoPersonaEnum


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
