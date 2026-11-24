"""Verifica TLS, redirección HTTP->HTTPS, salud y CORS del API de pruebas o producción."""
from __future__ import annotations

import argparse
from datetime import UTC, datetime
import json
import socket
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def inspect_tls(host: str, port: int = 443, timeout: float = 8.0) -> dict:
    ctx = ssl.create_default_context()
    with socket.create_connection((host, port), timeout=timeout) as sock:
        with ctx.wrap_socket(sock, server_hostname=host) as ssock:
            cert = ssock.getpeercert()
            protocol = ssock.version()
    not_after = cert.get("notAfter", "")
    expires_at = datetime.strptime(not_after, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=UTC)
    days_left = (expires_at - datetime.now(UTC)).days
    if days_left < 1:
        raise RuntimeError(f"Certificado TLS expirado o por vencer ({not_after})")
    return {
        "host": host,
        "protocol": protocol,
        "not_after": not_after,
        "days_left": days_left,
        "subject": dict(x[0] for x in cert.get("subject", ())),
        "issuer": dict(x[0] for x in cert.get("issuer", ())),
    }


def check_https_endpoint(
    base_url: str,
    *,
    origin: str = "https://pruebas.tiendabolsillo.com",
    require_hsts: bool = True,
    check_http_redirect: bool = True,
    timeout: float = 8.0,
) -> dict:
    parsed = urllib.parse.urlsplit(base_url)
    if parsed.scheme != "https" or not parsed.hostname:
        raise ValueError(f"La URL objetivo debe usar https:// ({base_url})")

    host = parsed.hostname
    port = parsed.port or 443
    tls_info = inspect_tls(host, port, timeout=timeout)

    health_url = f"{base_url.rstrip('/')}/api/health"
    req = urllib.request.Request(health_url, method="GET")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        health_status = resp.status
        headers = {k.lower(): v for k, v in resp.headers.items()}
        body = json.loads(resp.read(4096).decode("utf-8"))

    if health_status != 200 or body.get("ok") is not True:
        raise RuntimeError(f"/api/health devolvió estado {health_status} y cuerpo {body}")

    if require_hsts and "strict-transport-security" not in headers:
        raise RuntimeError("Falta cabecera Strict-Transport-Security (HSTS)")

    # Comprobar CORS preflight para el origen de pruebas configurado
    cors_req = urllib.request.Request(
        health_url,
        method="OPTIONS",
        headers={
            "Origin": origin,
            "Access-Control-Request-Method": "GET",
        },
    )
    cors_origin = ""
    try:
        with urllib.request.urlopen(cors_req, timeout=timeout) as cors_resp:
            cors_origin = cors_resp.headers.get("Access-Control-Allow-Origin", "")
    except urllib.error.HTTPError as exc:
        cors_origin = exc.headers.get("Access-Control-Allow-Origin", "")

    redirect_location = None
    if check_http_redirect:
        http_url = f"http://{host}/api/health"
        opener = urllib.request.build_opener(_NoRedirectHandler())
        try:
            opener.open(urllib.request.Request(http_url, method="GET"), timeout=timeout)
            raise RuntimeError(f"HTTP plano respondió 200 sin redirigir a HTTPS en {http_url}")
        except urllib.error.HTTPError as exc:
            if exc.code in (301, 302, 307, 308):
                redirect_location = exc.headers.get("Location", "")
                if not redirect_location.startswith("https://"):
                    raise RuntimeError(f"Redirección HTTP inesperada: {redirect_location}") from exc
            else:
                raise RuntimeError(f"Respuesta HTTP plana inesperada: {exc.code}") from exc
        except urllib.error.URLError:
            # Puerto 80 cerrado también evita tráfico plano; se registra como no abierto.
            redirect_location = "http_closed"

    return {
        "url": base_url,
        "tls": tls_info,
        "health_ok": True,
        "hsts": headers.get("strict-transport-security"),
        "cors_allow_origin": cors_origin,
        "http_redirect": redirect_location,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="https://api-pruebas.tiendabolsillo.com")
    parser.add_argument("--origin", default="https://pruebas.tiendabolsillo.com")
    parser.add_argument("--no-hsts", action="store_true")
    parser.add_argument("--no-http-redirect", action="store_true")
    args = parser.parse_args()

    try:
        result = check_https_endpoint(
            args.url,
            origin=args.origin,
            require_hsts=not args.no_hsts,
            check_http_redirect=not args.no_http_redirect,
        )
    except Exception as exc:
        print(json.dumps({"ok": False, "url": args.url, "error": str(exc)}, ensure_ascii=False, indent=2))
        return 1

    print(json.dumps({"ok": True, **result}, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
