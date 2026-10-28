from datetime import date


def validate_activity_date(activity: date | None, birth: date | None, natural: bool) -> None:
    if activity is None:
        return
    if activity > date.today():
        raise ValueError("El inicio de actividad no puede estar en el futuro.")
    if natural and birth and activity <= birth:
        raise ValueError("El inicio de actividad debe ser posterior al nacimiento del titular.")
