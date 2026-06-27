#!/usr/bin/env bash
#|---/ /+------------------+---/ /|#
#|--/ /-| Global functions |--/ /-|#
#|-/ /--| HyDE Multi-Arch  |-/ /--|#
#|/ /---+------------------+/ /---|#

set -e

# ── Chemins de base ──────────────────────────────────────────
scrDir="$(dirname "$(realpath "$0")")"
cloneDir="${CLONE_DIR:-$(dirname "${scrDir}")}"
confDir="${XDG_CONFIG_HOME:-$HOME/.config}"
cacheDir="${XDG_CACHE_HOME:-$HOME/.cache}/hyde"

export scrDir cloneDir confDir cacheDir

# ── Chargement de pref.conf ──────────────────────────────────
# On cherche pref.conf dans le répertoire du script, ou via HYDE_PREF_CONF
_load_pref_conf() {
    local pref_file="${HYDE_PREF_CONF:-${scrDir}/pref.conf}"

    if [[ ! -f "${pref_file}" ]]; then
        # Tentative dans le répertoire parent
        pref_file="$(dirname "${scrDir}")/pref.conf"
    fi

    if [[ -f "${pref_file}" ]]; then
        # shellcheck disable=SC1090
        source "${pref_file}"
        export DISTRO PKG_MANAGER PKG_INSTALL PKG_REMOVE PKG_UPDATE
        export PKG_QUERY PKG_SEARCH PKG_INFO PKG_IS_INSTALLED PKG_IS_AVAILABLE
        export AUR_HELPER AUR_AVAILABLE
        export SHELL_LIST DEFAULT_SHELL
        export PYTHON_CMD UV_INSTALL_CMD
        return 0
    fi

    # Fallback : détection automatique de la distro si pas de pref.conf
    print_log -warn "pref.conf" "Fichier de préférences non trouvé, détection automatique..."
    _auto_detect_distro
}

# ── Détection automatique (fallback sans pref.conf) ──────────
_auto_detect_distro() {
    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        source /etc/os-release
        local id="${ID,,}"
        case "${id}" in
            arch | artix | endeavouros | garuda | manjaro)
                DISTRO="arch"
                PKG_MANAGER="pacman"
                PKG_INSTALL="sudo pacman -S --noconfirm"
                PKG_REMOVE="sudo pacman -Rns --noconfirm"
                PKG_UPDATE="sudo pacman -Syu"
                PKG_IS_INSTALLED="pacman -Q"
                PKG_IS_AVAILABLE="pacman -Si"
                AUR_AVAILABLE=true
                ;;
            fedora | rhel | centos | rocky | almalinux)
                DISTRO="fedora"
                PKG_MANAGER="dnf"
                PKG_INSTALL="sudo dnf install -y"
                PKG_REMOVE="sudo dnf remove -y"
                PKG_UPDATE="sudo dnf upgrade -y"
                PKG_IS_INSTALLED="rpm -q"
                PKG_IS_AVAILABLE="dnf list --available"
                AUR_AVAILABLE=false
                ;;
            ubuntu | debian | linuxmint | pop)
                DISTRO="debian"
                PKG_MANAGER="apt"
                PKG_INSTALL="sudo apt-get install -y"
                PKG_REMOVE="sudo apt-get remove -y"
                PKG_UPDATE="sudo apt-get update && sudo apt-get upgrade -y"
                PKG_IS_INSTALLED="dpkg -s"
                PKG_IS_AVAILABLE="apt-cache show"
                AUR_AVAILABLE=false
                ;;
            opensuse* | suse)
                DISTRO="opensuse"
                PKG_MANAGER="zypper"
                PKG_INSTALL="sudo zypper install -y"
                PKG_REMOVE="sudo zypper remove -y"
                PKG_UPDATE="sudo zypper update -y"
                PKG_IS_INSTALLED="rpm -q"
                PKG_IS_AVAILABLE="zypper search -x"
                AUR_AVAILABLE=false
                ;;
            *)
                print_log -warn "distro" "Distribution '${id}' non reconnue, utilisation des valeurs par défaut (pacman)."
                DISTRO="arch"
                PKG_MANAGER="pacman"
                PKG_INSTALL="sudo pacman -S --noconfirm"
                PKG_IS_INSTALLED="pacman -Q"
                PKG_IS_AVAILABLE="pacman -Si"
                AUR_AVAILABLE=true
                ;;
        esac
    fi

    # Valeurs par défaut des tableaux si non définis
    declare -gA PKG_MAP=()
    PKG_SKIP=()
    SHELL_LIST=("zsh" "fish")
    DEFAULT_SHELL="zsh"
    PYTHON_CMD="python3"
    UV_INSTALL_CMD=""
}

# ── Résolution du nom de paquet ──────────────────────────────
# Traduit un nom de paquet Arch vers le nom de la distro cible
# via la table PKG_MAP de pref.conf
resolve_pkg() {
    local pkg="$1"

    # Si PKG_MAP n'est pas défini ou vide, retourner le nom brut
    if [[ ${#PKG_MAP[@]} -eq 0 ]]; then
        echo "${pkg}"
        return 0
    fi

    # Chercher dans la map
    if [[ -v PKG_MAP["${pkg}"] ]]; then
        local resolved="${PKG_MAP[${pkg}]}"
        if [[ -z "${resolved}" ]]; then
            # Paquet mappé vers chaîne vide = à ignorer
            return 1
        fi
        echo "${resolved}"
    else
        # Pas de mapping = utiliser le nom tel quel
        echo "${pkg}"
    fi
}

# ── Vérifier si un paquet est dans la liste d'exclusion ──────
pkg_is_skipped() {
    local pkg="$1"
    local skip
    for skip in "${PKG_SKIP[@]:-}"; do
        [[ "${skip}" == "${pkg}" ]] && return 0
    done
    return 1
}

# ── Vérification si un paquet est installé ──────────────────
pkg_installed() {
    local pkg="$1"
    local resolved

    resolved="$(resolve_pkg "${pkg}" 2>/dev/null)" || return 1

    case "${PKG_MANAGER:-pacman}" in
        pacman)
            pacman -Q "${resolved}" &>/dev/null
            ;;
        dnf | yum)
            rpm -q "${resolved}" &>/dev/null
            ;;
        apt | apt-get)
            dpkg -s "${resolved}" &>/dev/null 2>&1 | grep -q "Status: install ok installed"
            ;;
        zypper)
            rpm -q "${resolved}" &>/dev/null
            ;;
        *)
            command -v "${resolved}" &>/dev/null
            ;;
    esac
}

# ── Vérification si un paquet est disponible dans les dépôts ─
pkg_available() {
    local pkg="$1"
    local resolved

    resolved="$(resolve_pkg "${pkg}" 2>/dev/null)" || return 1

    case "${PKG_MANAGER:-pacman}" in
        pacman)
            # Utilise le pacmanCmd HyDE si disponible
            local _pacmanCmd="${pacmanCmd:-sudo pacman}"
            ${_pacmanCmd} -Si "${resolved}" &>/dev/null
            ;;
        dnf | yum)
            dnf list --available "${resolved}" &>/dev/null
            ;;
        apt | apt-get)
            apt-cache show "${resolved}" &>/dev/null
            ;;
        zypper)
            zypper search -x "${resolved}" &>/dev/null
            ;;
        *)
            return 1
            ;;
    esac
}

# ── Vérification AUR ─────────────────────────────────────────
aur_available() {
    local pkg="$1"

    # Si pas d'AUR (distro non-Arch), toujours retourner faux
    if [[ "${AUR_AVAILABLE:-false}" != "true" ]]; then
        return 1
    fi

    local _pacmanCmd="${pacmanCmd:-sudo pacman}"
    ${_pacmanCmd} info "${pkg}" &>/dev/null
}

# ── Commande d'installation principale ──────────────────────
pkg_install_cmd() {
    # Retourne la commande d'installation avec les options courantes
    local extra_opts="${use_default:+}"
    case "${PKG_MANAGER:-pacman}" in
        pacman)
            echo "sudo pacman ${use_default:---noconfirm} -S"
            ;;
        dnf | yum)
            echo "sudo dnf install -y"
            ;;
        apt | apt-get)
            echo "sudo apt-get install -y"
            ;;
        zypper)
            echo "sudo zypper install -y"
            ;;
        *)
            echo "${PKG_INSTALL}"
            ;;
    esac
}

# ── Vérifier et sélectionner dans une liste ─────────────────
# Usage : chk_list "varName" "${list[@]}"
# Met dans varName le premier élément de la liste qui est installé
chk_list() {
    local vrType="$1"
    local inList=("${@:2}")
    local pkg
    for pkg in "${inList[@]}"; do
        if pkg_installed "${pkg}"; then
            printf -v "${vrType}" "%s" "${pkg}"
            # shellcheck disable=SC2163
            export "${vrType}"
            return 0
        fi
    done
    return 1
}

# ── Détection Nvidia ─────────────────────────────────────────
nvidia_detect() {
    readarray -t dGPU < <(lspci -k | grep -E "(VGA|3D)" | awk -F ': ' '{print $NF}')

    if [[ "${1}" == "--verbose" ]]; then
        local indx
        for indx in "${!dGPU[@]}"; do
            print_log -g "[gpu${indx}]" -b " détecté :: " "${dGPU[${indx}]}"
        done
        return 0
    fi

    if [[ "${1}" == "--drivers" ]]; then
        case "${DISTRO:-arch}" in
            arch)
                # Arch : lookup dans la base de données nvidia-db
                local nvcode
                while read -r -d ' ' nvcode; do
                    awk -F '|' -v nvc="${nvcode}" \
                        'substr(nvc,1,length($3)) == $3 {split(FILENAME,driver,"/"); print driver[length(driver)],"\nnvidia-utils"}' \
                        "${scrDir}"/nvidia-db/nvidia*dkms
                done <<<"${dGPU[@]}"
                ;;
            fedora)
                # Fedora : RPM Fusion akmod-nvidia
                echo "${NVIDIA_DRIVER_PKG:-akmod-nvidia}"
                echo "${NVIDIA_UTILS_PKG:-xorg-x11-drv-nvidia-cuda}"
                ;;
            debian | ubuntu)
                echo "nvidia-driver"
                echo "nvidia-cuda-toolkit"
                ;;
            opensuse)
                echo "nvidia-glG05"
                ;;
        esac
        return 0
    fi

    if grep -iq nvidia <<<"${dGPU[@]}"; then
        return 0
    else
        return 1
    fi
}

# ── Activation des dépôts extra ──────────────────────────────
enable_extra_repos() {
    if [[ ${#EXTRA_REPO_CMDS[@]:-0} -eq 0 ]]; then
        return 0
    fi

    local entry label cmd
    for entry in "${EXTRA_REPO_CMDS[@]}"; do
        label="${entry%%|*}"
        cmd="${entry#*|}"

        # Vérifier si le dépôt est déjà actif selon la distro
        local already_active=false
        case "${PKG_MANAGER}" in
            dnf)
                if dnf repolist enabled 2>/dev/null | grep -qi "${label}"; then
                    already_active=true
                fi
                ;;
            apt | apt-get)
                # Vérification basique dans sources.list
                if grep -rq "${label}" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
                    already_active=true
                fi
                ;;
        esac

        if [[ "${already_active}" == "true" ]]; then
            print_log -y "[repo]" -b " déjà actif :: " "${label}"
        else
            print_log -g "[repo]" -b " activation :: " "${label}"
            if [[ "${flg_DryRun:-0}" -ne 1 ]]; then
                eval "${cmd}" || print_log -warn "repo" "Échec de l'activation du dépôt : ${label}"
            else
                print_log -b "[dry-run]" " eval: ${cmd}"
            fi
        fi
    done
}

# ── Timer avec prompt ────────────────────────────────────────
prompt_timer() {
    set +e
    unset PROMPT_INPUT
    local timsec="$1"
    local msg="$2"
    while [[ ${timsec} -ge 0 ]]; do
        echo -ne "\r :: ${msg} (${timsec}s) : "
        read -rt 1 -n 1 PROMPT_INPUT && break
        (( timsec-- )) || true
    done
    export PROMPT_INPUT
    echo ""
    set -e
}

# ── Journalisation colorée ───────────────────────────────────
print_log() {
    local executable="${0##*/}"
    local logFile="${cacheDir}/logs/${HYDE_LOG:-install}/${executable}.log"
    mkdir -p "$(dirname "${logFile}")"
    local section="${log_section:-}"
    {
        [[ -n "${section}" ]] && echo -ne "\e[32m[${section}] \e[0m"
        while (( "$#" )); do
            case "$1" in
                -r | +r)  echo -ne "\e[31m$2\e[0m";         shift 2 ;;
                -g | +g)  echo -ne "\e[32m$2\e[0m";         shift 2 ;;
                -y | +y)  echo -ne "\e[33m$2\e[0m";         shift 2 ;;
                -b | +b)  echo -ne "\e[34m$2\e[0m";         shift 2 ;;
                -m | +m)  echo -ne "\e[35m$2\e[0m";         shift 2 ;;
                -c | +c)  echo -ne "\e[36m$2\e[0m";         shift 2 ;;
                -wt| +w)  echo -ne "\e[37m$2\e[0m";         shift 2 ;;
                -n | +n)  echo -ne "\e[96m$2\e[0m";         shift 2 ;;
                -stat)    echo -ne "\e[30;46m $2 \e[0m :: "; shift 2 ;;
                -crit)    echo -ne "\e[97;41m $2 \e[0m :: "; shift 2 ;;
                -warn)    echo -ne "WARNING :: \e[30;43m $2 \e[0m :: "; shift 2 ;;
                +)        echo -ne "\e[38;5;$2m$3\e[0m";    shift 3 ;;
                -sec)     echo -ne "\e[32m[$2] \e[0m";      shift 2 ;;
                -err)     echo -ne "ERROR :: \e[4;31m$2 \e[0m"; shift 2 ;;
                *)        echo -ne "$1";                     shift   ;;
            esac
        done
        echo ""
    } | if [[ -n "${HYDE_LOG:-}" ]]; then
        tee >(sed 's/\x1b\[[0-9;]*m//g' >> "${logFile}")
    else
        cat
    fi
}

# ── Initialisation ───────────────────────────────────────────
# Chargement de pref.conf au sourçage de global_fn.sh
_load_pref_conf

# Variables de compatibilité avec l'ancien code (Arch)
# Ces listes sont utilisées par install.sh pour les menus interactifs
aurList=("${AUR_HELPER:-yay}" "paru" "yay-bin" "paru-bin")
shlList=("${SHELL_LIST[@]:-zsh fish}")
pacmanCmd="${cloneDir}/Configs/.local/lib/hyde/pm.sh"

export aurList shlList pacmanCmd
