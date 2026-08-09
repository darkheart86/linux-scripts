#!/usr/bin/env bash
set -Eeuo pipefail

# Bootstrap do Hermes Agent para Ubuntu/Debian.
#
# Uso:
#   curl -fsSL https://raw.githubusercontent.com/SEU_USUARIO/SEU_REPO/main/install-hermes.sh | sudo bash
#
# Variáveis opcionais:
#   HERMES_USER=hermes
#   HERMES_INSTALL_URL=https://hermes-agent.nousresearch.com/install.sh
#
# O script:
#   - instala os pré-requisitos do instalador oficial;
#   - cria o usuário dedicado "hermes" (se ainda não existir);
#   - habilita linger para futuros serviços systemd --user;
#   - instala/atualiza o Hermes usando o instalador oficial;
#   - não executa o wizard de configuração;
#   - garante ~/.local/bin no PATH do usuário;
#   - executa uma verificação básica ao final.

HERMES_USER="${HERMES_USER:-hermes}"
HERMES_INSTALL_URL="${HERMES_INSTALL_URL:-https://hermes-agent.nousresearch.com/install.sh}"

log() {
    printf '\n\033[1;34m[hermes-bootstrap]\033[0m %s\n' "$*"
}

die() {
    printf '\n\033[1;31m[erro]\033[0m %s\n' "$*" >&2
    exit 1
}

if [[ "${EUID}" -ne 0 ]]; then
    die "Execute como root, por exemplo: sudo bash install-hermes.sh"
fi

if ! command -v apt-get >/dev/null 2>&1; then
    die "Este script foi preparado para Ubuntu/Debian (apt-get)."
fi

log "Atualizando índice de pacotes..."
export DEBIAN_FRONTEND=noninteractive
apt-get update

log "Instalando pré-requisitos..."
apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    xz-utils

if id "$HERMES_USER" >/dev/null 2>&1; then
    log "Usuário '$HERMES_USER' já existe."
else
    log "Criando usuário dedicado '$HERMES_USER'..."
    adduser \
        --disabled-password \
        --gecos "" \
        "$HERMES_USER"
fi

HERMES_HOME="$(getent passwd "$HERMES_USER" | cut -d: -f6)"
[[ -n "$HERMES_HOME" && -d "$HERMES_HOME" ]] \
    || die "Não foi possível determinar o HOME de '$HERMES_USER'."

log "Habilitando linger para '$HERMES_USER'..."
loginctl enable-linger "$HERMES_USER"

log "Garantindo ~/.local/bin no PATH..."
PROFILE_LINE='export PATH="$HOME/.local/bin:$PATH"'
BASHRC="$HERMES_HOME/.bashrc"

touch "$BASHRC"
chown "$HERMES_USER:$HERMES_USER" "$BASHRC"

if ! grep -Fqx "$PROFILE_LINE" "$BASHRC"; then
    printf '\n%s\n' "$PROFILE_LINE" >> "$BASHRC"
    chown "$HERMES_USER:$HERMES_USER" "$BASHRC"
fi

log "Baixando instalador oficial do Hermes..."
TMP_INSTALLER="$(mktemp)"
trap 'rm -f "$TMP_INSTALLER"' EXIT

curl -fsSL "$HERMES_INSTALL_URL" -o "$TMP_INSTALLER"
chmod 0755 "$TMP_INSTALLER"

log "Instalando Hermes para o usuário '$HERMES_USER'..."
# --skip-setup evita o wizard interativo. A configuração do modelo/provider
# será feita depois, por exemplo apontando para o LM Studio.
runuser -u "$HERMES_USER" -- env \
    -u VIRTUAL_ENV \
    -u CONDA_PREFIX \
    HOME="$HERMES_HOME" \
    USER="$HERMES_USER" \
    LOGNAME="$HERMES_USER" \
    PATH="/usr/local/bin:/usr/bin:/bin:$HERMES_HOME/.local/bin" \
    bash -c 'cd "$HOME" && exec bash "$1" --skip-setup' _ "$TMP_INSTALLER"kip-setup

HERMES_BIN="$HERMES_HOME/.local/bin/hermes"

if [[ ! -x "$HERMES_BIN" ]]; then
    die "A instalação terminou, mas '$HERMES_BIN' não foi encontrado."
fi

log "Verificando instalação..."
runuser -u "$HERMES_USER" -- env \
    HOME="$HERMES_HOME" \
    PATH="$HERMES_HOME/.local/bin:/usr/local/bin:/usr/bin:/bin" \
    "$HERMES_BIN" --version || true

log "Executando hermes doctor..."
runuser -u "$HERMES_USER" -- env \
    HOME="$HERMES_HOME" \
    PATH="$HERMES_HOME/.local/bin:/usr/local/bin:/usr/bin:/bin" \
    "$HERMES_BIN" doctor || true

cat <<EOF

Instalação concluída.

Usuário: $HERMES_USER
HOME:    $HERMES_HOME
CLI:     $HERMES_BIN

Para entrar no usuário:
  sudo -iu $HERMES_USER

Para testar:
  hermes --version
  hermes doctor

Para configurar depois:
  hermes setup
  # ou configurar diretamente o provider/modelo do LM Studio.

EOF
