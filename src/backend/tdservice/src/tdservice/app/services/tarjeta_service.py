import hashlib
import hmac
import logging
import os
import re
from datetime import UTC, datetime
from decimal import Decimal
from typing import Literal
from uuid import UUID, uuid4

logger = logging.getLogger(__name__)

CardBrand = Literal["VISA", "MASTERCARD", "AMEX", "DINERS", "DISCOVER", "OTHER"]


def luhn_validate(pan: str) -> bool:
    """Valida número de tarjeta usando algoritmo de Luhn."""
    clean = re.sub(r"\D", "", pan)
    if not 13 <= len(clean) <= 19:
        return False
    digits = [int(d) for d in clean]
    checksum = 0
    reverse_digits = digits[::-1]
    for i, d in enumerate(reverse_digits):
        if i % 2 == 1:
            doubled = d * 2
            checksum += doubled - 9 if doubled > 9 else doubled
        else:
            checksum += d
    return checksum % 10 == 0


def detect_card_brand(pan: str) -> CardBrand:
    """Detecta la franquicia de la tarjeta a partir del BIN/IIN sin almacenar el PAN."""
    clean = re.sub(r"\D", "", pan)
    if clean.startswith("4"):
        return "VISA"
    if 51 <= int(clean[:2] or 0) <= 55 or 2221 <= int(clean[:4] or 0) <= 2720:
        return "MASTERCARD"
    if clean.startswith(("34", "37")):
        return "AMEX"
    if clean.startswith(("300", "301", "302", "303", "304", "305", "36", "38")):
        return "DINERS"
    if clean.startswith("6011") or clean.startswith("65"):
        return "DISCOVER"
    return "OTHER"


class CardProcessingResult:
    def __init__(
        self,
        approved: bool,
        status: str,
        gateway_ref: str,
        auth_code: str | None = None,
        error_message: str | None = None,
        brand: str = "OTHER",
        last_four: str = "0000",
    ):
        self.approved = approved
        self.status = status
        self.gateway_ref = gateway_ref
        self.auth_code = auth_code
        self.error_message = error_message
        self.brand = brand
        self.last_four = last_four


class CardGatewayClient:
    """
    Cliente de pasarela de tarjetas de crédito/débito.
    Cumple con PCI-DSS:
    - NUNCA persiste número de tarjeta (PAN) ni CVV.
    - Soporta tarjetas sandbox de prueba (aprobación, rechazo, fondos insuficientes).
    - Permite inyección de credenciales de pasarelas autorizadas vía entorno.
    """

    def __init__(self):
        self.api_url = os.getenv("CARD_GATEWAY_URL", "https://api.gateway.sandbox")
        self.merchant_id = os.getenv("CARD_GATEWAY_MERCHANT_ID", "tb_merchant_sandbox")
        self.api_key = os.getenv("CARD_GATEWAY_API_KEY", "tb_key_sandbox")
        self.webhook_secret = os.getenv("CARD_GATEWAY_WEBHOOK_SECRET", "tb_webhook_secret_sandbox")

    def process_charge(
        self,
        reference: UUID,
        amount: Decimal,
        card_holder: str,
        card_number: str,
        exp_month: int,
        exp_year: int,
        cvv: str,
    ) -> CardProcessingResult:
        clean_pan = re.sub(r"\D", "", card_number)
        clean_cvv = re.sub(r"\D", "", cvv)
        last_four = clean_pan[-4:] if len(clean_pan) >= 4 else "0000"
        brand = detect_card_brand(clean_pan)

        # Validaciones de integridad local antes de procesar
        if not luhn_validate(clean_pan):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-REJ-{uuid4().hex[:12].upper()}",
                error_message="Número de tarjeta inválido (Luhn check fallido)",
                brand=brand,
                last_four=last_four,
            )

        if not (3 <= len(clean_cvv) <= 4):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-REJ-{uuid4().hex[:12].upper()}",
                error_message="Código de seguridad (CVV) inválido",
                brand=brand,
                last_four=last_four,
            )

        now = datetime.now(UTC)
        current_year = now.year % 100
        current_full_year = now.year
        norm_year = 2000 + exp_year if exp_year < 100 else exp_year

        if not (1 <= exp_month <= 12):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-REJ-{uuid4().hex[:12].upper()}",
                error_message="Mes de expiración inválido",
                brand=brand,
                last_four=last_four,
            )

        if norm_year < current_full_year or (norm_year == current_full_year and exp_month < now.month):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-REJ-{uuid4().hex[:12].upper()}",
                error_message="Tarjeta expirada",
                brand=brand,
                last_four=last_four,
            )

        # Reglas estándar de Sandbox para testing con tarjetas conocidas
        # Terminación 0002 -> Fondos insuficientes
        if clean_pan.endswith("0002"):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-FAIL-{uuid4().hex[:12].upper()}",
                error_message="Fondos insuficientes",
                brand=brand,
                last_four=last_four,
            )

        # Terminación 0003 -> Rechazo por sospecha de fraude / denegada por banco
        if clean_pan.endswith("0003"):
            return CardProcessingResult(
                approved=False,
                status="REJECTED",
                gateway_ref=f"GW-REJ-{uuid4().hex[:12].upper()}",
                error_message="Transacción denegada por el banco emisor",
                brand=brand,
                last_four=last_four,
            )

        # Terminación 0004 -> Error de comunicación / timeout en pasarela
        if clean_pan.endswith("0004"):
            return CardProcessingResult(
                approved=False,
                status="FAILED",
                gateway_ref=f"GW-ERR-{uuid4().hex[:12].upper()}",
                error_message="Error de comunicación con la pasarela adquirente",
                brand=brand,
                last_four=last_four,
            )

        # Tarjetas válidas y aprobadas
        auth_code = f"AUTH{uuid4().hex[:6].upper()}"
        gateway_ref = f"GW-APP-{uuid4().hex[:12].upper()}"
        return CardProcessingResult(
            approved=True,
            status="APPROVED",
            gateway_ref=gateway_ref,
            auth_code=auth_code,
            brand=brand,
            last_four=last_four,
        )

    def verify_webhook_signature(self, payload: bytes, signature_header: str | None) -> bool:
        if not signature_header or not self.webhook_secret:
            return False
        expected = hmac.new(self.webhook_secret.encode(), payload, hashlib.sha256).hexdigest()
        return hmac.compare_digest(expected, signature_header)
