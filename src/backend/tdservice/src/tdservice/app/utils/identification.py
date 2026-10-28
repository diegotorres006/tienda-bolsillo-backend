from enum import Enum, auto


class ModoValidacion(Enum):
    """
    Define los algoritmos matemáticos utilizados por el SRI y Registro Civil.
    """
    MODULO_10 = auto() # Cédula y RUC Natural (antes 0)
    MODULO_11_PUBLICA = auto() # RUC Público (antes 1)
    MODULO_11_PRIVADA = auto() # RUC Privado (antes 2)

def get_natural_person_ruc_variant(numero: str) -> str | None:
    """
    Retorna la variante cédula↔RUC de persona natural en Ecuador.
    - Cédula (10 dígitos, 3er dígito 0-5)  → devuelve el RUC equivalente (+ '001')
    - RUC natural (13 dígitos, termina '001', 3er dígito 0-5) → devuelve la cédula (primeros 10)
    - Cualquier otro caso → None
    """
    if len(numero) == 10 and numero.isdigit() and 0 <= int(numero[2]) <= 5:
        return numero + "001"
    if len(numero) == 13 and numero.isdigit() and numero.endswith("001") and 0 <= int(numero[2]) <= 5:
        return numero[:10]
    return None


def validate(number: str) -> bool:
    """
    Valida si un número de identificación ecuatoriano (Cédula o RUC) es válido.

    Args:
        number (str): El número de identificación a validar.

    Returns:
        bool: True si el documento es válido, False en caso contrario.
   """

    length = len(number)
    if length not in (10, 13) or not number.isdigit():
        return False

    province_code = int(number[0:2])

    # Serie 30: NUI de personas nacidas en el exterior e inscritas con
    # nacionalidad ecuatoriana (extranjeros nacionalizados). Estructura
    # propia del Registro Civil -- siempre 10 dígitos, mismo checksum
    # MODULO_10 que la cédula de persona natural, pero sin el "tercer
    # dígito" 0-5/6/9 que en el resto del país distingue natural/pública/
    # privada, y sin variante RUC (13 dígitos) definida para esta serie.
    if province_code == 30:
        return length == 10 and __validate_ced_ruc(number, ModoValidacion.MODULO_10)

    # Validación de Provincia (1-24 estándar actual)
    if not (1 <= province_code <= 24):
        return False

    third_digit = int(number[2])
    
    if 0 <= third_digit < 6:
        # Persona Natural
        is_valid = __validate_ced_ruc(number, ModoValidacion.MODULO_10)
        if length == 10:
            return is_valid
        elif length == 13:
            return is_valid and number[10:13] != '000'
            
    elif third_digit == 6:
        # Sociedad Pública (Solo RUC)
        if length == 13 and number[10:13] != '000':
            return __validate_ced_ruc(number, ModoValidacion.MODULO_11_PUBLICA)
            
    elif third_digit == 9:
        # Sociedad Privada (Solo RUC)
        if length == 13 and number[10:13] != '000':
            return __validate_ced_ruc(number, ModoValidacion.MODULO_11_PRIVADA)

    return False

def __validate_ced_ruc(number: str, mode: ModoValidacion) -> bool:
    """
    Función auxiliar privada que ejecuta el algoritmo matemático de verificación.
    """
    if mode == ModoValidacion.MODULO_10:
        base = 10
        check_digit_pos = 9
        multipliers = (2, 1, 2, 1, 2, 1, 2, 1, 2)
    elif mode == ModoValidacion.MODULO_11_PUBLICA:
        base = 11
        check_digit_pos = 8
        multipliers = (3, 2, 7, 6, 5, 4, 3, 2)
    elif mode == ModoValidacion.MODULO_11_PRIVADA:
        base = 11
        check_digit_pos = 9
        multipliers = (4, 3, 2, 7, 6, 5, 4, 3, 2)
    else:
        return False
        
    total = 0
    check_digit = int(number[check_digit_pos])
    
    for i in range(len(multipliers)):
        val = int(number[i]) * multipliers[i]
        
        if mode == ModoValidacion.MODULO_10:
            total += (val - 9) if val >= 10 else val
        else:
            total += val
            
    mod = total % base
    val = base - mod if mod != 0 else 0
    
    return val == check_digit
