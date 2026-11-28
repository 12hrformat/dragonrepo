#!/usr/bin/env bash
set -euo pipefail

# System-wide installer for DRAGON Report Generator.
#
# Installs the dragonrepo package from this source tree into an isolated
# virtual environment under /opt/dragonrepo and exposes the `dragonrepo`
# launcher on PATH via /usr/local/bin/dragonrepo.

APP_NAME="dragonrepo"
INSTALL_DIR="/opt/dragonrepo"
VENV_DIR="${INSTALL_DIR}/.venv"
LAUNCHER="/usr/local/bin/dragonrepo"
MIN_PYTHON="3.9"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run with sudo: sudo ./install.sh"
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required."
  exit 1
fi

PY_VERSION="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"

if ! python3 - "$MIN_PYTHON" <<'PY'
import sys
required = tuple(int(part) for part in sys.argv[1].split("."))
raise SystemExit(0 if sys.version_info >= required else 1)
PY
then
  echo "Python ${MIN_PYTHON}+ is required (found ${PY_VERSION})."
  exit 1
fi

echo "Installing ${APP_NAME} with Python ${PY_VERSION}..."

mkdir -p "${INSTALL_DIR}"
find "${INSTALL_DIR}" -mindepth 1 -maxdepth 1 ! -name '.venv' -exec rm -rf {} +

python3 -m venv "${VENV_DIR}"
"${VENV_DIR}/bin/pip" install --upgrade pip >/dev/null
"${VENV_DIR}/bin/pip" install "${SCRIPT_DIR}"

cat > "${INSTALL_DIR}/dragonrepo" <<EOF
#!/usr/bin/env bash
exec "${VENV_DIR}/bin/dragonrepo" "\$@"
EOF
chmod +x "${INSTALL_DIR}/dragonrepo"
ln -sf "${INSTALL_DIR}/dragonrepo" "${LAUNCHER}"

# Enable live command tracking automatically in the installing user's shell.
# sudo runs this script as root, so resolve the real user from SUDO_USER.
install_shell_hook() {
  local target_user="${SUDO_USER:-${USER:-}}"
  local manual_hint='  eval "$(dragonrepo hook)"   # fish: dragonrepo hook fish | source'

  if [[ -z "${target_user}" || "${target_user}" == "root" ]]; then
    echo "Automatic hook setup skipped (no non-root user detected)."
    echo "To enable live tracking, add this to your shell rc file:"
    echo "${manual_hint}"
    return 0
  fi

  local passwd_entry target_home user_shell rc_file hook_line shell_name
  passwd_entry="$(getent passwd "${target_user}" || true)"
  target_home="$(printf '%s\n' "${passwd_entry}" | cut -d: -f6)"
  user_shell="$(printf '%s\n' "${passwd_entry}" | cut -d: -f7)"
  user_shell="${user_shell:-${SHELL:-}}"

  if [[ -z "${target_home}" || ! -d "${target_home}" ]]; then
    echo "Could not find a home directory for ${target_user}; skipping hook setup."
    echo "To enable live tracking, add this to your shell rc file:"
    echo "${manual_hint}"
    return 0
  fi

  case "$(basename -- "${user_shell}")" in
    zsh)
      shell_name="zsh"
      rc_file="${target_home}/.zshrc"
      hook_line='eval "$(dragonrepo hook)"'
      ;;
    bash)
      shell_name="bash"
      rc_file="${target_home}/.bashrc"
      hook_line='eval "$(dragonrepo hook)"'
      ;;
    fish)
      shell_name="fish"
      rc_file="${target_home}/.config/fish/config.fish"
      hook_line='dragonrepo hook fish | source'
      ;;
    *)
      echo "Unsupported shell (${user_shell}); skipping automatic hook setup."
      echo "To enable live tracking, add this to your shell rc file:"
      echo "${manual_hint}"
      return 0
      ;;
  esac

  mkdir -p "$(dirname -- "${rc_file}")"
  touch "${rc_file}"

  if grep -Fq 'dragonrepo hook' "${rc_file}"; then
    echo "Shell hook already configured in ${rc_file}."
    return 0
  fi

  printf '\n# >>> dragonrepo >>>\n%s\n# <<< dragonrepo <<<\n' "${hook_line}" >> "${rc_file}"
  chown "${target_user}" "${rc_file}" 2>/dev/null || true
  echo "Enabled ${shell_name} command tracking in ${rc_file}."
  echo "Open a new terminal (or run: ${hook_line}) to start recording commands."
}

install_shell_hook

echo "Installed ${APP_NAME} with Python ${PY_VERSION}."
echo "Run: dragonrepo"
