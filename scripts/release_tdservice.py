"""Entrega de un solo servicio con preflight de esquema y reversión acotada."""

import argparse
import base64
import hashlib
import json
import re
import signal
import subprocess
from pathlib import Path
from tempfile import NamedTemporaryFile


class ReleaseError(RuntimeError):
    pass


PYTHON = "/app/.venv/bin/python"
PREFLIGHT = """
from sqlalchemy import text
from tdservice.app.core.database import SessionLocal
from tdservice.app.models import BusinessEmailVerificationHistory
from tdservice.app.utils.subscription_schema import subscription_schema_ready
with SessionLocal() as db:
    db.execute(text('SET TRANSACTION READ ONLY'))
    db.query(BusinessEmailVerificationHistory).limit(0).all()
    raise SystemExit(0 if subscription_schema_ready(db) else 1)
"""
HEALTH = """
import http.client, json, sys, time
for attempt in range(15):
    connection = http.client.HTTPConnection('127.0.0.1', 8083, timeout=2)
    try:
        connection.request('GET', sys.argv[1])
        response = connection.getresponse()
        if response.status == 200 and json.loads(response.read(4096)).get('ok') is True:
            raise SystemExit(0)
    except (OSError, http.client.HTTPException, ValueError, AttributeError):
        pass
    finally:
        connection.close()
    time.sleep(2)
raise SystemExit(1)
"""


def compose(project, files):
    return ["compose", "--project-name", project, *(arg for p in files for arg in ("-f", str(p)))]


def image_override(service, image):
    return json.dumps({"services": {service: {"image": image}}}, indent=2).encode() + b"\n"


def atomic_write(path, content):
    with NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(content)
            handle.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def release(project, service, files, image, revision, *, docker):
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", project) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", service):
        raise ReleaseError("Proyecto o servicio Compose inválido")
    if not re.fullmatch(r"[a-z0-9][a-z0-9._:/-]*@sha256:[a-f0-9]{64}", image) or not re.fullmatch(r"[a-f0-9]{40}", revision):
        raise ReleaseError("La imagen requiere digest y revisión completa")
    files = [p.resolve(strict=True) for p in files]
    overlay = files[0].parent / "compose.tdservice-release.json"
    if len(set(files)) != len(files) or overlay in files or any(not p.is_file() for p in files):
        raise ReleaseError("Los archivos Compose base no son válidos")
    lock = overlay.with_suffix(".lock")
    recovery = lock / "recovery.json"
    try:
        lock.mkdir()
    except FileExistsError as exc:
        raise ReleaseError("Hay una entrega ya en curso o pendiente de reconciliar") from exc
    retain_lock = False

    def container(command):
        ids = docker("contenedor activo", *command, "ps", "--quiet", service).splitlines()
        if len(ids) != 1:
            raise ReleaseError("El servicio debe tener exactamente un contenedor activo")
        return ids[0]

    def runtime_image(container_id):
        return docker("imagen del contenedor", "inspect", container_id, "--format", "{{.Image}}")

    def local_image(ref):
        return docker("imagen local", "image", "inspect", ref, "--format", "{{.Id}}")

    def configured_hash(command):
        values = docker("hash de Compose", *command, "config", "--hash", service).split()
        if len(values) != 2 or values[0] != service:
            raise ReleaseError("No se pudo verificar la configuración del servicio")
        return values[1]

    def runtime_hash(container_id):
        label = '{{index .Config.Labels "com.docker.compose.config-hash"}}'
        return docker("configuración activa", "inspect", container_id, "--format", label)

    def runtime_files(container_id):
        label = '{{index .Config.Labels "com.docker.compose.project.config_files"}}'
        return docker("archivos Compose activos", "inspect", container_id, "--format", label).split(",")

    def health(container_id, endpoint, phase):
        docker(phase, "exec", container_id, PYTHON, "-c", HEALTH, endpoint)

    try:
        if overlay.is_symlink() or (overlay.exists() and not overlay.is_file()):
            raise ReleaseError("La sobreescritura de entrega no es un archivo propio")
        previous_overlay = overlay.read_bytes() if overlay.exists() else None
        if previous_overlay is not None:
            config = json.loads(previous_overlay)
            previous_image = config["services"][service]["image"]
            if (not isinstance(previous_image, str)
                    or not re.fullmatch(r"[a-z0-9._:/-]+(?:@sha256:[a-f0-9]{64})?", previous_image)
                    or config != json.loads(image_override(service, previous_image))):
                raise ReleaseError("La sobreescritura existente no pertenece a este servicio")
        original_files = [p.read_bytes() for p in files]
        baseline_files = [*files, overlay] if previous_overlay is not None else files
        baseline = compose(project, baseline_files)
        running = container(baseline)
        if runtime_files(running) != [str(p) for p in baseline_files]:
            raise ReleaseError("Los archivos Compose activos no coinciden con la configuración verificada")
        previous_hash = configured_hash(baseline)
        if runtime_hash(running) != previous_hash:
            raise ReleaseError("La configuración efectiva no coincide con el servicio activo")
        resolved = json.loads(docker("referencia anterior", *baseline, "config", "--format", "json", service))
        previous_ref = resolved.get("services", {}).get(service, {}).get("image")
        if not isinstance(previous_ref, str) or not previous_ref:
            raise ReleaseError("No hay una única imagen anterior")
        previous_id = runtime_image(running)
        if local_image(previous_ref) != previous_id:
            raise ReleaseError("La referencia anterior no reproduce la imagen activa")
        health(running, "/api/health", "salud anterior")

        docker("descarga de candidato", "pull", image)
        label = '{{index .Config.Labels "org.opencontainers.image.revision"}}'
        if docker("revisión del candidato", "image", "inspect", image, "--format", label) != revision:
            raise ReleaseError("La imagen no corresponde a la revisión del pipeline")
        candidate_id = local_image(image)
        content = image_override(service, image)
        with NamedTemporaryFile(dir=overlay.parent, suffix=".json", delete=False) as handle:
            candidate = Path(handle.name)
            try:
                handle.write(content)
                handle.close()
                preflight_compose = compose(project, [*files, candidate])
                candidate_hash = configured_hash(preflight_compose)
                docker("preflight de esquema", *preflight_compose, "run", "--rm", "--no-deps",
                       "--pull", "never", "--entrypoint", PYTHON, service, "-c", PREFLIGHT)
            finally:
                candidate.unlink(missing_ok=True)

        def unchanged(expected_overlay):
            return (
                not overlay.is_symlink()
                and (overlay.read_bytes() if overlay.exists() else None) == expected_overlay
                and [p.read_bytes() for p in files] == original_files
            )

        if (not unchanged(previous_overlay) or container(baseline) != running
                or configured_hash(baseline) != previous_hash or local_image(previous_ref) != previous_id):
            raise ReleaseError("El estado anterior cambió durante el preflight; no se aplicó el candidato")
        rollback_key = hashlib.sha256(f"{project}/{service}/{previous_id}".encode()).hexdigest()[:32]
        rollback_ref = f"tdservice-local-rollback:{rollback_key}"
        docker("conservar imagen anterior", "image", "tag", previous_id, rollback_ref)
        if local_image(rollback_ref) != previous_id:
            raise ReleaseError("No se pudo preservar la imagen anterior")
        atomic_write(recovery, json.dumps({
            "project": project, "service": service, "previous_id": previous_id,
            "rollback_ref": rollback_ref, "candidate_ref": image, "candidate_id": candidate_id,
            "previous_overlay_b64": base64.b64encode(previous_overlay).decode() if previous_overlay is not None else None,
        }).encode() + b"\n")

        candidate_files = [*files, overlay]
        candidate_compose = compose(project, candidate_files)
        up = ("up", "-d", "--no-deps", "--no-build", "--pull", "never", service)

        def uses_candidate_config(container_id):
            return runtime_hash(container_id) == candidate_hash and runtime_files(container_id) == [
                str(p) for p in candidate_files
            ]

        current = None
        try:
            retain_lock = True
            atomic_write(overlay, content)
            docker("arranque del candidato", *candidate_compose, *up)
            observed = container(candidate_compose)
            if not uses_candidate_config(observed):
                raise ReleaseError("El contenedor no usa la imagen y configuración candidatas")
            current = observed
            if runtime_image(current) != candidate_id:
                raise ReleaseError("El contenedor no usa la imagen y configuración candidatas")
            health(current, "/api/health", "salud del candidato")
            health(current, "/api/health/subscriptions", "esquema del candidato en ejecución")
            retain_lock = False
        except (ReleaseError, OSError, KeyboardInterrupt) as exc:
            if not unchanged(content) or configured_hash(candidate_compose) != candidate_hash:
                raise ReleaseError("No se pudo revertir automáticamente; revisar cambios concurrentes") from exc
            actual = docker("contenedor antes de revertir", *candidate_compose, "ps", "--all", "--quiet", service).splitlines()
            if len(actual) > 1 or (actual and current is not None and actual != [current]):
                raise ReleaseError("No se pudo revertir automáticamente; revisar cambios concurrentes") from exc
            if actual and current is None and actual != [running] and not uses_candidate_config(actual[0]):
                raise ReleaseError("No se pudo revertir automáticamente; revisar cambios concurrentes") from exc
            try:
                try:
                    previous_ref_unchanged = local_image(previous_ref) == previous_id
                except ReleaseError:
                    previous_ref_unchanged = False
                if previous_ref_unchanged:
                    if previous_overlay is None:
                        overlay.unlink()
                    else:
                        atomic_write(overlay, previous_overlay)
                    rollback_compose, rollback_hash = baseline, previous_hash
                    rollback_files = baseline_files
                else:
                    if local_image(rollback_ref) != previous_id:
                        raise ReleaseError("No está disponible la imagen anterior preservada")
                    atomic_write(overlay, image_override(service, rollback_ref))
                    rollback_compose = candidate_compose
                    rollback_files = candidate_files
                    rollback_hash = configured_hash(rollback_compose)
                docker("arranque de reversión", *rollback_compose, *up)
                recovered = container(rollback_compose)
                if (runtime_image(recovered) != previous_id or runtime_hash(recovered) != rollback_hash
                        or runtime_files(recovered) != [str(p) for p in rollback_files]):
                    raise ReleaseError("La imagen anterior no fue restaurada")
                health(recovered, "/api/health", "salud recuperada")
            except (ReleaseError, OSError) as rollback_error:
                raise ReleaseError("Candidato rechazado; reversión no verificada. No reintentar sin revisar") from rollback_error
            retain_lock = False
            raise ReleaseError("Candidato rechazado; imagen anterior restaurada y verificada") from exc
    finally:
        if not retain_lock:
            recovery.unlink(missing_ok=True)
            lock.rmdir()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project")
    parser.add_argument("service")
    parser.add_argument("image")
    parser.add_argument("revision")
    parser.add_argument("files", help="rutas absolutas en orden, separadas por ':'")
    args = parser.parse_args()
    files = [Path(p) for p in args.files.split(":")]
    if not all(p.is_absolute() for p in files):
        parser.error("los archivos Compose deben tener rutas absolutas")

    def docker(phase, *arguments):
        try:
            result = subprocess.run(["docker", *arguments], cwd=files[0].parent, timeout=300, capture_output=True, text=True)
        except (OSError, subprocess.TimeoutExpired) as exc:
            raise ReleaseError(f"No se completó la fase: {phase}") from exc
        if result.returncode:
            raise ReleaseError(f"Falló la fase: {phase}")
        return result.stdout.strip()

    def stop(*_):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, stop)
    if hasattr(signal, "SIGHUP"):
        signal.signal(signal.SIGHUP, stop)
    try:
        release(args.project, args.service, files, args.image, args.revision, docker=docker)
    except ReleaseError as exc:
        parser.exit(1, f"{exc}\n")
    except (OSError, ValueError, TypeError, KeyError, KeyboardInterrupt):
        parser.exit(1, "Entrega interrumpida o configuración inválida; revisar estado local antes de reintentar.\n")
    print("Imagen candidata y salud verificadas")


if __name__ == "__main__":
    main()
