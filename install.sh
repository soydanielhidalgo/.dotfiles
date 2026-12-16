#!/usr/bin/env bash

set -euo pipefail

readonly REPOSITORY_URL="https://github.com/soydanielhidalgo/.dotfiles.git"
readonly STOW_PACKAGES=(
  bash btop cava eza fastfetch ghostty git-delta git lazygit nvim
  ohmyposh shellscripts tmux yazi zsh
)

with_ghostty=false

usage() {
  cat <<'EOF'
Usage: install.sh [--with-ghostty] [--help]

Install this dotfiles setup on Debian/Ubuntu/Linux Mint or Fedora.
Ghostty is optional because its installation uses a third-party package source.
The installer does not change your login shell, adopt existing files, or delete
repository history.
EOF
}

for argument in "$@"; do
  case "$argument" in
    --with-ghostty) with_ghostty=true ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$argument" >&2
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
  printf 'This installer needs root privileges or sudo to install packages.\n' >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  printf 'Cannot identify this Linux distribution (/etc/os-release missing).\n' >&2
  exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release
distribution="${ID:-}"
if [[ "$distribution" != debian && "$distribution" != ubuntu && "$distribution" != linuxmint && "$distribution" != fedora ]]; then
  printf 'Unsupported distribution: %s\n' "${distribution:-unknown}" >&2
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
  as_root "$package_manager" install -y bash zsh git stow neovim tmux curl make \
    bat eza fd-find fzf git-delta jq ripgrep zoxide btop cava fastfetch
  as_root "$package_manager" copr enable -y atim/lazygit
  as_root "$package_manager" copr enable -y lihaohong/yazi
  as_root "$package_manager" install -y lazygit yazi

  if [[ "$with_ghostty" == true ]]; then
    as_root "$package_manager" copr enable -y scottames/ghostty
    as_root "$package_manager" install -y ghostty
  fi
else
  as_root apt-get update
  as_root apt-get install -y bash zsh git stow neovim tmux curl make \
    bat eza fd-find fzf jq ripgrep zoxide btop cava fastfetch lazygit git-delta

  key_file="$(mktemp)"
  trap 'rm -f "$key_file"' EXIT
  curl -fsSL https://yazi-rs.github.io/builds/yazi-keyring.gpg -o "$key_file"
  as_root install -D -m 0644 "$key_file" /usr/share/keyrings/yazi-keyring.gpg
  printf '%s\n' \
    'deb [signed-by=/usr/share/keyrings/yazi-keyring.gpg] https://yazi-rs.github.io/builds/ stable main' |
    as_root tee /etc/apt/sources.list.d/yazi.list >/dev/null
  as_root apt-get update
  as_root apt-get install -y yazi
  rm -f "$key_file"
  trap - EXIT

  if [[ "$with_ghostty" == true ]]; then
    curl -fsSL https://raw.githubusercontent.com/mkasberg/ghostty-ubuntu/HEAD/install.sh |
      bash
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
      printf 'Refusing to clone into non-empty directory: %s\n' "$dotfiles_dir" >&2
      exit 1
    fi
    git clone --recurse-submodules "$REPOSITORY_URL" "$dotfiles_dir"
  fi
fi

if [[ ! -f "$dotfiles_dir/README.md" || ! -f "$dotfiles_dir/.gitmodules" ]]; then
  printf 'Not a dotfiles checkout: %s\n' "$dotfiles_dir" >&2
  exit 1
fi

git -C "$dotfiles_dir" submodule update --init --recursive

install_framework() {
  local destination="$1"
  local repository="$2"

  if [[ -d "$destination" ]]; then
    printf 'Keeping existing framework: %s\n' "$destination"
  else
    git clone "$repository" "$destination"
  fi
}

install_framework "$HOME/.oh-my-zsh" https://github.com/ohmyzsh/ohmyzsh.git
install_framework "$HOME/.oh-my-bash" https://github.com/ohmybash/oh-my-bash.git

if ! command -v oh-my-posh >/dev/null 2>&1; then
  installer="$(mktemp)"
  trap 'rm -f "$installer"' EXIT
  curl -fsSL https://ohmyposh.dev/install.sh -o "$installer"
  bash "$installer"
  rm -f "$installer"
  trap - EXIT
fi

mkdir -p "$HOME/.config" "$HOME/.local/bin" "$HOME/.local/share"
if ! stow -d "$dotfiles_dir" -t "$HOME" "${STOW_PACKAGES[@]}"; then
  printf '%s\n' \
    'Stow could not link every package. Resolve the reported file conflicts and rerun install.sh.' >&2
  exit 1
fi

printf '\nInstallation complete. Start a new shell, then install Tmux and Neovim plugins as described in README.md.\n'
printf 'Your login shell was not changed; use chsh manually if you want to switch to Zsh.\n'
