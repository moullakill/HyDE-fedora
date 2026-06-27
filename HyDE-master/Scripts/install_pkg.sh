#!/usr/bin/env bash
# shellcheck disable=SC2154
# shellcheck disable=SC1091
#|---/ /+----------------------------------------+---/ /|#
#|--/ /-| Script to install pkgs from input list |--/ /-|#
#|-/ /--| HyDE Multi-Arch                        |-/ /--|#
#|/ /---+----------------------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun="${flg_DryRun:-0}"
export log_section="package"

# ── Activation des dépôts supplémentaires ───────────────────
enable_extra_repos

# ── Initialisation AUR (Arch uniquement) ────────────────────
if [[ "${AUR_AVAILABLE:-false}" == "true" ]]; then
    "${scrDir}/install_aur.sh" "${getAur}" 2>&1
    chk_list "aurhlpr" "${aurList[@]}"
else
    print_log -b "[pkg]" -g " distro :: " "${DISTRO:-unknown} — AUR non disponible, utilisation de ${PKG_MANAGER}"
fi

# ── Lecture de la liste de paquets ──────────────────────────
listPkg="${1:-"${scrDir}/pkg_core.lst"}"
archPkg=()   # Paquets disponibles dans les dépôts officiels
aurhPkg=()   # Paquets AUR (Arch uniquement)
ofs="$IFS"
IFS='|'

# ── Suppression des paquets blacklistés ─────────────────────
if [[ -f "${scrDir}/pkg_black.lst" ]]; then
    grep -v -f <(grep -v '^#' "${scrDir}/pkg_black.lst" | sed 's/#.*//;s/ //g;/^$/d') \
        <(sed 's/#.*//' "${scrDir}/install_pkg.lst") \
        > "${scrDir}/install_pkg_filtered.lst"
    mv "${scrDir}/install_pkg_filtered.lst" "${scrDir}/install_pkg.lst"
fi

# ── Parcours de la liste ─────────────────────────────────────
while IFS='|' read -r pkg deps; do
    # Nettoyage
    pkg="${pkg// /}"
    pkg="$(echo "${pkg}" | sed 's/#.*//' | xargs)"
    [[ -z "${pkg}" ]] && continue

    # ── Résolution du nom de paquet pour la distro cible ──
    # Ignorer si dans la liste de skip
    if pkg_is_skipped "${pkg}"; then
        print_log -y "[skip]" -b " distro-skip :: " "${pkg}"
        continue
    fi

    # Résoudre le nom via PKG_MAP
    resolved_pkg="$(resolve_pkg "${pkg}" 2>/dev/null)" || {
        print_log -y "[skip]" -b " no-map :: " "${pkg} (pas de correspondance pour ${DISTRO})"
        continue
    }

    # ── Vérification des dépendances ──────────────────────
    if [[ -n "${deps}" ]]; then
        deps="${deps%"${deps##*[![:space:]]}"}"
        local_pass=1
        while IFS= read -r cdep; do
            cdep="$(echo "${cdep}" | xargs)"
            [[ -z "${cdep}" ]] && continue
            # Vérifier si la dép est dans la liste OU déjà installée
            in_list=$(cut -d '#' -f 1 "${listPkg}" | \
                awk -F '|' -v chk="${cdep}" '{if($1 ~ chk) {print 1;exit}}')
            if [[ -z "${in_list}" ]] && ! pkg_installed "${cdep}"; then
                print_log -warn "dépendance" "[ ${cdep} ] manquante pour ${pkg}"
                local_pass=0
                break
            fi
        done < <(xargs -n1 <<<"${deps}")

        [[ "${local_pass}" -eq 0 ]] && continue
    fi

    # ── Classification du paquet ──────────────────────────
    if pkg_installed "${pkg}"; then
        print_log -y "[skip]" -b " déjà installé :: " "${pkg}${resolved_pkg:+ (→${resolved_pkg})}"

    elif pkg_available "${pkg}"; then
        # Récupérer l'info de dépôt selon le gestionnaire
        local repo=""
        case "${PKG_MANAGER:-pacman}" in
            pacman)
                repo="$(pacman -Si "${resolved_pkg}" 2>/dev/null | \
                    awk -F ': ' '/Repository / {print $2}' | tr '\n' ' ')"
                ;;
            dnf | yum)
                repo="$(dnf info "${resolved_pkg}" 2>/dev/null | \
                    awk -F ': ' '/From repo/ {print $2; exit}')"
                repo="${repo:-dnf}"
                ;;
            apt | apt-get)
                repo="apt"
                ;;
            zypper)
                repo="zypper"
                ;;
        esac
        print_log -b "[queue]" " ${pkg}" -b " → " -g "${resolved_pkg}" -b " :: " -g "${repo}"
        archPkg+=("${resolved_pkg}")

    elif [[ "${AUR_AVAILABLE:-false}" == "true" ]] && aur_available "${pkg}"; then
        print_log -b "[queue]" " ${pkg}" -b " :: " -g "aur"
        aurhPkg+=("${pkg}")

    else
        print_log -r "[error]" " paquet inconnu :: " "${pkg}${resolved_pkg:+ (→${resolved_pkg})}"
    fi

done < <(cut -d '#' -f 1 "${listPkg}")

IFS="${ofs}"

# ── Fonction générique d'installation ───────────────────────
install_packages() {
    local -n pkg_array="$1"
    local pkg_type="$2"
    local install_cmd="$3"

    if [[ ${#pkg_array[@]} -gt 0 ]]; then
        print_log -b "[install]" " ${pkg_type} packages :: " "${#pkg_array[@]} paquets"
        if [[ "${flg_DryRun}" -eq 1 ]]; then
            for pkg in "${pkg_array[@]}"; do
                print_log -b "[dry-run]" " ${pkg}"
            done
        else
            # Construire la commande avec les options
            local full_cmd
            case "${PKG_MANAGER:-pacman}" in
                pacman)
                    full_cmd="sudo pacman ${use_default:+${use_default}} -S"
                    ;;
                dnf | yum)
                    full_cmd="sudo dnf install -y"
                    ;;
                apt | apt-get)
                    full_cmd="sudo apt-get install -y"
                    ;;
                zypper)
                    full_cmd="sudo zypper install -y"
                    ;;
                *)
                    full_cmd="${install_cmd}"
                    ;;
            esac
            ${full_cmd} "${pkg_array[@]}" || {
                print_log -warn "install" "Certains paquets n'ont pas pu être installés."
            }
        fi
    fi
}

echo ""
install_packages archPkg "${DISTRO:-arch}" "$(pkg_install_cmd)"

# AUR uniquement sur Arch
if [[ "${AUR_AVAILABLE:-false}" == "true" ]] && [[ -n "${aurhlpr:-}" ]]; then
    echo ""
    install_packages aurhPkg "aur" "${aurhlpr}"
fi
