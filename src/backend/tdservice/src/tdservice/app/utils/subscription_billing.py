from decimal import Decimal, ROUND_HALF_UP


SUBSCRIPTION_TAX_RATE = Decimal("0.15")


def subscription_total(price: Decimal) -> Decimal:
    if not price.is_finite() or price < 0:
        raise ValueError("El precio del plan debe ser un importe válido no negativo.")
    return (price * (1 + SUBSCRIPTION_TAX_RATE)).quantize(
        Decimal("0.01"), rounding=ROUND_HALF_UP
    )
