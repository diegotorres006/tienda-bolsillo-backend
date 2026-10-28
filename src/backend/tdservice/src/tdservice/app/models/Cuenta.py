from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import Enum, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column, relationship

from tdservice.app.core.database import Base
from tdservice.app.models.Banco import Banco
from tdservice.app.models.enums import EstadoCuentaEnum, TipoCuentaEnum
from tdservice.app.models.Transferencia import Transferencia
from tdservice.app.utils.crypto import decrypt_value, encrypt_value, hash_for_lookup

if TYPE_CHECKING:
    from tdservice.app.models.Documento import Documento


class Cuenta(Base):
    """Cuenta bancaria registrada por un usuario (cliente o proveedor)."""

    __tablename__ = "cuentas"

    id: Mapped[int] = mapped_column(primary_key=True)
    banco_id: Mapped[int] = mapped_column(ForeignKey("bancos.id"), nullable=False)
    usuario_id: Mapped[int] = mapped_column(ForeignKey("usuarios.id"), nullable=False)
    # numero_cuenta ya no se guarda en texto plano -- se cifra con AES-GCM
    # (numero_cuenta_encrypted) y se guarda además un HMAC-SHA256
    # (numero_cuenta_hash) que sí es determinístico, para poder mantener el
    # UNIQUE y las búsquedas por igualdad sin poder revertir al valor
    # original desde un dump de la base. Ver utils/crypto.py.
    numero_cuenta_encrypted: Mapped[str] = mapped_column(String(255), nullable=False)
    numero_cuenta_hash: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    tipo_cuenta: Mapped[TipoCuentaEnum] = mapped_column(
        Enum(TipoCuentaEnum, name="tipo_cuenta_enum", create_type=False),
        nullable=False,
    )
    # Mismo tratamiento que numero_cuenta, pero sin columna de hash: nada
    # en el código filtra/busca por nombre_titular o ci_ruc, así que no
    # hace falta sostener un UNIQUE ni comparar por igualdad -- solo cifrar
    # y descifrar.
    nombre_titular_encrypted: Mapped[str] = mapped_column(String(255), nullable=False)
    ci_ruc_encrypted: Mapped[str] = mapped_column(String(100), nullable=False)
    email: Mapped[str | None] = mapped_column(String(100), nullable=True)
    estado: Mapped[EstadoCuentaEnum] = mapped_column(
        Enum(EstadoCuentaEnum, name="estado_cuenta_enum", create_type=False),
        default=EstadoCuentaEnum.ACTIVO,
    )
    created_at: Mapped[datetime | None] = mapped_column(default=datetime.now)
    updated_at: Mapped[datetime | None] = mapped_column(
        default=datetime.now, onupdate=datetime.now
    )

    banco: Mapped[Banco] = relationship("Banco", back_populates="cuentas")
    documentos: Mapped[list[Documento]] = relationship(
        "Documento", back_populates="cuenta"
    )
    transferencias_origen: Mapped[list[Transferencia]] = relationship(
        "Transferencia",
        foreign_keys="Transferencia.cuenta_origen_id",
        back_populates="cuenta_origen",
    )
    transferencias_destino: Mapped[list[Transferencia]] = relationship(
        "Transferencia",
        foreign_keys="Transferencia.cuenta_destino_id",
        back_populates="cuenta_destino",
    )

    @property
    def numero_cuenta(self) -> str:
        """Transparente para el resto del código: se sigue leyendo/escribiendo
        como si fuera texto plano, el cifrado y el hash quedan resueltos acá."""
        return decrypt_value(self.numero_cuenta_encrypted)

    @numero_cuenta.setter
    def numero_cuenta(self, value: str) -> None:
        self.numero_cuenta_encrypted = encrypt_value(value)
        self.numero_cuenta_hash = hash_for_lookup(value)

    @property
    def nombre_titular(self) -> str:
        return decrypt_value(self.nombre_titular_encrypted)

    @nombre_titular.setter
    def nombre_titular(self, value: str) -> None:
        self.nombre_titular_encrypted = encrypt_value(value)

    @property
    def ci_ruc(self) -> str:
        return decrypt_value(self.ci_ruc_encrypted)

    @ci_ruc.setter
    def ci_ruc(self, value: str) -> None:
        self.ci_ruc_encrypted = encrypt_value(value)
