#!/bin/sh
set -eu
export LC_ALL=C

fail() { printf '%s\n' "$1" >&2; exit 1; }

rm -f -- staging-release.txt

valid_name() {
    case "$1" in ''|*[!a-zA-Z0-9_.-]*) return 1 ;; esac
}

: "${CI_REGISTRY_IMAGE:?Falta el repositorio de la imagen}"
: "${CI_COMMIT_SHA:?Falta la revisión completa de la imagen}"
: "${CI_PIPELINE_ID:?Falta el identificador del pipeline}"
case "$CI_PIPELINE_ID" in *[!0-9]*) fail 'Identificador del pipeline inválido' ;; esac
: "${STAGING_COMPOSE_PROJECT:?Configura el proyecto Compose activo de staging}"
: "${STAGING_COMPOSE_SERVICE:?Configura el servicio de staging}"
: "${STAGING_COMPOSE_FILES:?Configura los archivos Compose activos en orden}"
: "${STAGING_SSH_KNOWN_HOSTS:?Configura el archivo verificado de claves SSH de staging}"
: "${STAGING_SSH_PRIVATE_KEY:?Falta la identidad SSH de staging}"

release_image=$(cat release-image.txt)
prefix="$CI_REGISTRY_IMAGE/tdservice@sha256:"
case "$release_image" in *[!a-z0-9._:/@-]*) fail 'Artefacto de imagen inválido' ;; esac
case "$release_image" in "$prefix"*) ;; *) fail 'Artefacto de imagen inesperado' ;; esac
digest=${release_image#"$prefix"}
case "$digest" in ''|*[!a-f0-9]*) fail 'Digest inválido' ;; esac
[ "${#digest}" -eq 64 ] || fail 'Digest incompleto'
case "$CI_COMMIT_SHA" in ''|*[!a-f0-9]*) fail 'Revisión inválida' ;; esac
[ "${#CI_COMMIT_SHA}" -eq 40 ] || fail 'Revisión incompleta'

valid_name "$STAGING_COMPOSE_PROJECT" && valid_name "$STAGING_COMPOSE_SERVICE" || fail 'Proyecto o servicio Compose inválido'
case "$STAGING_COMPOSE_FILES" in /*) ;; *) fail 'Los archivos Compose deben tener rutas absolutas' ;; esac
case "$STAGING_COMPOSE_FILES" in *[!a-zA-Z0-9_./:-]*|*::*|*:|*:[!/]*) fail 'Archivos Compose inválidos' ;; esac

valid_name "${STAGING_JUMP_HOST:-}" && valid_name "${STAGING_JUMP_USER:-}" && valid_name "${STAGING_INTERNAL_HOST:-}" || fail 'Configuración SSH de staging inválida'
case "${STAGING_JUMP_PORT:-}" in ''|0*|*[!0-9]*|??????*) fail 'Puerto SSH de salto inválido' ;; esac
[ "$STAGING_JUMP_PORT" -le 65535 ] || fail 'Puerto SSH de salto inválido'
[ -f "$STAGING_SSH_KNOWN_HOSTS" ] && [ -s "$STAGING_SSH_KNOWN_HOSTS" ] || fail 'Archivo de claves SSH vacío o ausente'

umask 077
work=$(mktemp -d /tmp/tdservice-staging.XXXXXX)
trap 'rm -f -- "$work/config" "$work/identity" "$work/known_hosts" "$work/staging-release.txt"; rmdir -- "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
cat "$STAGING_SSH_KNOWN_HOSTS" > "$work/known_hosts"
jump=$STAGING_JUMP_HOST
if [ "$STAGING_JUMP_PORT" -ne 22 ]; then jump="[$jump]:$STAGING_JUMP_PORT"; fi
ssh-keygen -F "$jump" -f "$work/known_hosts" >/dev/null || fail 'Falta la clave SSH verificada del salto'
ssh-keygen -F "$STAGING_INTERNAL_HOST" -f "$work/known_hosts" >/dev/null || fail 'Falta la clave SSH verificada del destino'
printf '%s\n' "$STAGING_SSH_PRIVATE_KEY" | tr -d '\r' > "$work/identity"
cat > "$work/config" <<EOF
Host tb-staging-jump
    HostName $STAGING_JUMP_HOST
    Port $STAGING_JUMP_PORT
Host tb-staging-target
    HostName $STAGING_INTERNAL_HOST
    Port 22
    ProxyJump tb-staging-jump
Host *
    User $STAGING_JUMP_USER
    BatchMode yes
    StrictHostKeyChecking yes
    UserKnownHostsFile $work/known_hosts
    GlobalKnownHostsFile /dev/null
    UpdateHostKeys no
    VerifyHostKeyDNS no
    IdentityFile $work/identity
    IdentityAgent none
    IdentitiesOnly yes
    ForwardAgent no
    ControlPath none
EOF

ssh -F "$work/config" tb-staging-target \
    "python3 - '$STAGING_COMPOSE_PROJECT' '$STAGING_COMPOSE_SERVICE' '$release_image' '$CI_COMMIT_SHA' '$STAGING_COMPOSE_FILES'" \
    < scripts/release_tdservice.py

printf '%s\n%s\n%s\n' "$CI_PIPELINE_ID" "$CI_COMMIT_SHA" "$release_image" > "$work/staging-release.txt"
chmod 644 "$work/staging-release.txt"
mv -- "$work/staging-release.txt" staging-release.txt
