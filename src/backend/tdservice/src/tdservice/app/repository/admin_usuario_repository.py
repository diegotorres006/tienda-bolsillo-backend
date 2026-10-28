
from sqlalchemy.orm import Session, selectinload

from tdservice.app.core.permissions import ROLES_INTERNOS
from tdservice.app.models.enums import EstadoUsuarioEnum, RolUsuarioEnum
from tdservice.app.models.Usuario import Usuario, UsuarioRol
from tdservice.app.utils.pagination import paginate


def _eager_query(db: Session):
    return db.query(Usuario).options(selectinload(Usuario.roles))


def get_by_email(db: Session, email: str) -> Usuario | None:
    return _eager_query(db).filter(Usuario.email == email).first()


def get_by_id(db: Session, usuario_id: int) -> Usuario | None:
    return _eager_query(db).filter(Usuario.id == usuario_id).first()


def list_usuarios_internos(
    db: Session,
    page: int,
    limit: int,
    roles: list[RolUsuarioEnum] | None = None,
) -> tuple[list[Usuario], int]:
    roles_filtro = roles if roles else list(ROLES_INTERNOS)
    query = (
        _eager_query(db)
        .join(UsuarioRol, UsuarioRol.usuario_id == Usuario.id)
        .filter(UsuarioRol.rol.in_(roles_filtro))
        .distinct()
    )
    return paginate(query.order_by(Usuario.id.desc()), page, limit)


def create_usuario_interno(
    db: Session, email: str, password_hash: str, roles: list[RolUsuarioEnum]
) -> Usuario:
    usuario = Usuario(
        email=email,
        password_hash=password_hash,
        acepta_terminos=True,
        acepta_uso_datos=True,
        email_verified=True,
        estado=EstadoUsuarioEnum.ACTIVO,
    )
    db.add(usuario)
    db.flush()

    for rol in roles:
        db.add(UsuarioRol(usuario_id=usuario.id, rol=rol, activo=True))

    db.commit()
    db.refresh(usuario)
    return usuario


def set_roles_internos(
    db: Session, usuario: Usuario, roles: list[RolUsuarioEnum]
) -> Usuario:
    """
    Sincroniza los roles internos activos del usuario con la lista dada.
    Reactiva/crea los roles solicitados y desactiva los internos no incluidos,
    sin tocar roles no internos (CLIENTE_FINAL, PROVEEDOR, PARTNER, ADMINISTRADOR).
    """
    roles_deseados = set(roles)
    existentes = {r.rol: r for r in usuario.roles if r.rol in ROLES_INTERNOS}

    for rol in roles_deseados:
        if rol in existentes:
            existentes[rol].activo = True
        else:
            db.add(UsuarioRol(usuario_id=usuario.id, rol=rol, activo=True))

    for rol, fila in existentes.items():
        if rol not in roles_deseados:
            fila.activo = False

    db.commit()
    db.refresh(usuario)
    return usuario


def set_estado(db: Session, usuario: Usuario, estado: EstadoUsuarioEnum) -> Usuario:
    usuario.estado = estado
    db.commit()
    db.refresh(usuario)
    return usuario
