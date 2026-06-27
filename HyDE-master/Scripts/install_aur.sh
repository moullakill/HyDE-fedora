#!/usr/bin/env bash
#|---/ /+-------------------------------------------+---/ /|#
#|--/ /-| Script to install AUR helper (Arch only)  |--/ /-|#
#|-/ /--| HyDE Multi-Arch                           |-/ /--|#
#|/ /---+-------------------------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

# ── Sur les distros non-Arch, ce script est un no-op ────────
if [[ "${AUR_AVAILABLE:-false}" != "true" ]]; then
    print_log -sec "AUR" -stat "ignoré" \
        "AUR non disponible sur ${DISTRO:-cette distro} (${PKG_MANAGER:-?})"
    exit 0
fi

# ── Vérifier si un helper AUR est déjà installé ─────────────
# shellcheck disable=SC2154
if chk_list "aurhlpr" "${aurList[@]}"; then
    print_log -sec "AUR" -stat "Détecté" "${aurhlpr}"
    exit 0
fi

aurhlpr="${1:-yay-bin}"

# ── Répertoire de clonage ────────────────────────────────────
local_clone_dir="$HOME/Clone"
if [[ -d "${local_clone_dir}" ]]; then
    print_log -sec "AUR" -stat "existe" "${local_clone_dir}"
    rm -rf "${local_clone_dir:?}/${aurhlpr}"
else
    mkdir -p "${local_clone_dir}"
    echo -e "[Desktop Entry]\nIcon=default-folder-git" > "${local_clone_dir}/.directory"
    print_log -sec "AUR" -stat "créé" "${local_clone_dir}"
fi

# ── Clonage depuis AUR ───────────────────────────────────────
if ! pkg_installed git; then
    print_log -sec "AUR" -stat "manquant" "'git' requis comme dépendance"
    exit 1
fi

git clone "https://aur.archlinux.org/${aurhlpr}.git" "${local_clone_dir}/${aurhlpr}"

cd "${local_clone_dir}/${aurhlpr}" || exit 1

# shellcheck disable=SC2154
if makepkg "${use_default:+${use_default}}" -si; then
    print_log -sec "AUR" -stat "installé" "${aurhlpr}"
    exit 0
else
    print_log -r "[AUR]" -stat "échec" "installation de ${aurhlpr} échouée"
    exit 1
fi
