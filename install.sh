#!/usr/bin/env bash

set -euo pipefail

readonly REPOSITORY_URL="https://github.com/soydanielhidalgo/.dotfiles.git"
readonly STOW_PACKAGES=(
  bash btop cava eza fastfetch ghostty git git-delta lazygit nvim ohmyposh shellscripts tmux yazi zsh
)

with_ghostty=false
TMP_FILES=()

cleanup() {
  local file
  for file in "${TMP_FILES[@]:-}"; do
    [[ -n "$file" ]] && rm -f -- "$file"
  done
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: install.sh [--with-ghostty] [--help]

Install this dotfiles setup on Debian, Ubuntu, Linux Mint or Fedora.
Ghostty is optional because its installation uses a third-party package source.
Existing framework directories (~/.oh-my-zsh, ~/.oh-my-bash) are kept as-is.
The installer does not change your login shell, adopt existing files, or delete repository history.
EOF
}

log_error() {
  printf '\e[1;31m%s\e[0m %s\n' "$1" "$2" >&2
}

log_warn() {
  printf '\e[33m%s\e[0m\n' "$1" >&2
}

log_info() {
  printf '\e[1;34m%s\e[0m %s\n' "$1" "$2"
}

run_remote_script() {
  local url="$1"
  local runner="$2"
  local tmp_script
  tmp_script="$(mktemp)"
  TMP_FILES+=("$tmp_script")
  curl -fsSL "$url" -o "$tmp_script"
  "$runner" "$tmp_script"
}

for argument in "$@"; do
  case "$argument" in
  --with-ghostty) with_ghostty=true ;;
  --help | -h)
    usage
    exit 0
    ;;
  *)
    log_error "Unknown option:" "$argument"
    usage >&2
    exit 2
    ;;
  esac
done

if [[ ${EUID} -eq 0 ]]; then
  as_root() { "$@"; }
elif command -v sudo >/dev/null 2>&1; then
  as_root() { sudo "$@"; }
else
  log_warn "This installer needs root privileges or sudo to install packages."
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  log_warn "Cannot identify this Linux distribution (/etc/os-release missing)."
  exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release
distribution="${ID:-}"
if [[ "$distribution" != debian && "$distribution" != ubuntu && "$distribution" != linuxmint && "$distribution" != fedora ]]; then
  log_error "Unsupported distribution:" "${distribution:-unknown}"
  exit 1
fi

if [[ "$distribution" == fedora ]]; then
  if command -v dnf5 >/dev/null 2>&1; then
    package_manager=dnf5
    package_manager_plugins=dnf5-plugins
  else
    package_manager=dnf
    package_manager_plugins=dnf-plugins-core
  fi

  as_root "$package_manager" install -y "$package_manager_plugins"
  as_root "$package_manager" config-manager addrepo --from-repofile=https://cli.github.com/packages/rpm/gh-cli.repo --overwrite

  as_root "$package_manager" install -y bash zsh git stow neovim tmux curl gh make \
    bat eza fd-find fzf git-delta jq ripgrep zoxide btop cava fastfetch

  as_root "$package_manager" copr enable -y atim/lazygit
  as_root "$package_manager" copr enable -y lihaohong/yazi
  as_root "$package_manager" install -y lazygit yazi

  # cliamp installer runs as current user (adjust to as_root if system-wide install is required)
  run_remote_script "https://cliamp.stream/install.sh" sh

  if [[ "$with_ghostty" == true ]]; then
    as_root "$package_manager" copr enable -y scottames/ghostty
    as_root "$package_manager" install -y ghostty
  fi
else
  as_root apt-get update
  as_root apt-get install -y bash zsh git stow neovim tmux curl make \
    bat eza fd-find fzf jq ripgrep zoxide btop cava fastfetch lazygit git-delta

  gh_key_file="$(mktemp)"
  TMP_FILES+=("$gh_key_file")
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$gh_key_file"
  as_root install -D -m 0644 "$gh_key_file" /etc/apt/keyrings/githubcli-archive-keyring.gpg
  as_root install -d -m 0755 /etc/apt/sources.list.d
  printf 'deb [arch=%s signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' \
    "$(dpkg --print-architecture)" |
    as_root tee /etc/apt/sources.list.d/github-cli.list >/dev/null

  yazi_key_file="$(mktemp)"
  TMP_FILES+=("$yazi_key_file")
  curl -fsSL https://yazi-rs.github.io/builds/yazi-keyring.gpg -o "$yazi_key_file"
  as_root install -D -m 0644 "$yazi_key_file" /usr/share/keyrings/yazi-keyring.gpg
  printf '%s\n' \
    'deb [signed-by=/usr/share/keyrings/yazi-keyring.gpg] https://yazi-rs.github.io/builds/ stable main' |
    as_root tee /etc/apt/sources.list.d/yazi.list >/dev/null

  # Single apt-get update after adding both third-party repositories
  as_root apt-get update
  as_root apt-get install -y gh yazi

  # cliamp installer runs as current user (adjust to as_root if system-wide install is required)
  run_remote_script "https://cliamp.stream/install.sh" sh

  if [[ "$with_ghostty" == true ]]; then
    if ! command -v ghostty >/dev/null 2>&1; then
      run_remote_script "https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh" bash
    else
      log_info "Ghostty is already installed," "skipping third-party installer."
    fi
  fi
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$script_dir/.gitmodules" && -f "$script_dir/README.md" ]]; then
  dotfiles_dir="$script_dir"
else
  dotfiles_dir="${DOTFILES_DIR:-$HOME/.dotfiles}"
  if [[ ! -d "$dotfiles_dir/.git" ]]; then
    if [[ -e "$dotfiles_dir" && ! -d "$dotfiles_dir" ]] ||
      [[ -d "$dotfiles_dir" && -n "$(ls -A "$dotfiles_dir")" ]]; then
      log_error "Refusing to clone into non-empty directory:" "$dotfiles_dir"
      exit 1
    fi
    git clone --recurse-submodules "$REPOSITORY_URL" "$dotfiles_dir"
  fi
fi

if [[ ! -f "$dotfiles_dir/README.md" || ! -f "$dotfiles_dir/.gitmodules" ]]; then
  log_error "Not a dotfiles checkout:" "$dotfiles_dir"
  exit 1
fi

# Verify origin remote when an existing git checkout is reused
if current_remote="$(git -C "$dotfiles_dir" remote get-url origin 2>/dev/null)"; then
  if [[ "$current_remote" != "$REPOSITORY_URL" ]]; then
    log_warn "Warning: existing checkout origin ($current_remote) differs from $REPOSITORY_URL."
  fi
fi

git -C "$dotfiles_dir" submodule update --init --recursive

install_framework() {
  local destination="$1"
  local repository="$2"

  if [[ -d "$destination" ]]; then
    log_info "Keeping existing framework:" "$destination"
  else
    git clone --depth 1 "$repository" "$destination"
  fi
}

install_framework "$HOME/.oh-my-zsh" https://github.com/ohmyzsh/ohmyzsh.git
install_framework "$HOME/.oh-my-bash" https://github.com/ohmybash/oh-my-bash.git

if ! command -v oh-my-posh >/dev/null 2>&1; then
  run_remote_script "https://ohmyposh.dev/install.sh" bash
fi

mkdir -p "$HOME/.config" "$HOME/.local/bin" "$HOME/.local/share"
if ! stow -d "$dotfiles_dir" -t "$HOME" "${STOW_PACKAGES[@]}"; then
  log_error "Stow could not link every package." "Resolve the reported file conflicts and rerun install.sh."
  exit 1
fi

printf '\n\e[1;32mInstallation complete.\e[0m Start a new shell, then install Tmux and Neovim plugins as described in \e]8;;https://github.com/soydanielhidalgo/.dotfiles#step-10-install-tmux-plugins-via-tpm\e\\\e[4;32mREADME.md\e[0m\e]8;;\e\\.\n'
printf '\e[1;34mYour login shell was not changed.\e[0m Use chsh manually if you want to switch to Zsh.\n'
