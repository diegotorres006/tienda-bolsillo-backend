from decimal import ROUND_HALF_UP, Decimal

MONEY_QUANTIZER = Decimal("0.0001")


def money(value: Decimal | float | str | None) -> Decimal:
    """Normaliza un valor monetario a 4 decimales con redondeo half-up."""
    raw = Decimal(0) if value is None else Decimal(str(value))
    return raw.quantize(MONEY_QUANTIZER, rounding=ROUND_HALF_UP)
