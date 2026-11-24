"""Genera src/backend/tdservice/local.env desde local.example.env sin sobrescribir claves existentes."""
from __future__ import annotations

import argparse
import base64
from pathlib import Path
import secrets


PLACEHOLDERS = {
    "JWT_SECRET_KEY": lambda: secrets.token_urlsafe(48),
    "ACCOUNTS_ENCRYPTION_KEY": lambda: base64.b64encode(secrets.token_bytes(32)).decode("ascii"),
    "ACCOUNTS_HMAC_KEY": lambda: base64.b64encode(secrets.token_bytes(32)).decode("ascii"),
}
SENTINELS = {"CHANGE_ME_LOCAL_JWT_SECRET", "GENERATE_32_BYTE_BASE64_KEY", ""}


def ensure_local_env(repo_root: Path, *, overwrite: bool = False) -> tuple[Path, bool]:
    service_dir = repo_root / "src" / "backend" / "tdservice"
    template_path = service_dir / "local.example.env"
    target_path = service_dir / "local.env"
    if not template_path.is_file():
        raise FileNotFoundError(f"Falta plantilla local: {template_path}")

    if target_path.exists() and not overwrite:
        return target_path, False

    lines: list[str] = []
    for raw_line in template_path.read_text(encoding="utf-8").splitlines():
        if "=" in raw_line and not raw_line.lstrip().startswith("#"):
            key, val = raw_line.split("=", 1)
            k = key.strip()
            if k in PLACEHOLDERS and val.strip() in SENTINELS:
                lines.append(f"{k}={PLACEHOLDERS[k]()}")
                continue
        lines.append(raw_line)

    target_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return target_path, True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--overwrite", action="store_true")
    args = parser.parse_args()
    repo_root = Path(__file__).resolve().parents[1]
    target, created = ensure_local_env(repo_root, overwrite=args.overwrite)
    status = "creado" if created else "conservado"
    print(f"{target}: {status}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
