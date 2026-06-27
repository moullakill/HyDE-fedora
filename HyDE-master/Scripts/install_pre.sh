#!/usr/bin/env bash
#|---/ /+-------------------------------------+---/ /|#
#|--/ /-| Script to apply pre install configs |--/ /-|#
#|-/ /--| HyDE Multi-Arch                     |-/ /--|#
#|/ /---+-------------------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun="${flg_DryRun:-0}"

# ============================================================
# SECTION 1 — Bootloader : GRUB
# ============================================================
_pre_grub() {
    local grub_default="${GRUB_DEFAULT_PATH:-/etc/default/grub}"
    local grub_cfg="${GRUB_CFG_PATH:-/boot/grub/grub.cfg}"
    local grub_mkconfig="${GRUB_MKCONFIG_CMD:-sudo grub-mkconfig -o /boot/grub/grub.cfg}"

    # Détection de grub selon la distro
    local grub_pkg="grub"
    case "${DISTRO:-arch}" in
        fedora) grub_pkg="grub2-common" ;;
        debian | ubuntu) grub_pkg="grub-common" ;;
    esac

    if ! pkg_installed "${grub_pkg}" || [[ ! -f "${grub_cfg}" ]]; then
        return 0
    fi

    print_log -sec "bootloader" -b "détecté :: " "grub (${DISTRO})"

    local bkp_default="${grub_default}.hyde.bkp"
    local bkp_cfg="${grub_cfg}.hyde.bkp"

    if [[ -f "${bkp_default}" ]] || [[ -f "${bkp_cfg}" ]]; then
        print_log -y "[bootloader]" -b " exist :: " "grub déjà configuré par HyDE"
        return 0
    fi

    # Sauvegarde
    [[ "${flg_DryRun}" -eq 1 ]] || sudo cp "${grub_default}" "${bkp_default}"
    [[ "${flg_DryRun}" -eq 1 ]] || sudo cp "${grub_cfg}" "${bkp_cfg}"

    # Option Nvidia
    if nvidia_detect && [[ "${flg_Nvidia:-1}" -eq 1 ]]; then
        print_log -g "[bootloader]" -b " configure :: " "nvidia_drm.modeset=1 ajouté"
        local gcld
        gcld="$(grep "^GRUB_CMDLINE_LINUX_DEFAULT=" "${grub_default}" | \
            cut -d'"' -f2 | sed 's/\b nvidia_drm.modeset=.\b//g')"
        [[ "${flg_DryRun}" -eq 1 ]] || \
            sudo sed -i "/^GRUB_CMDLINE_LINUX_DEFAULT=/c\\GRUB_CMDLINE_LINUX_DEFAULT=\"${gcld} nvidia_drm.modeset=1\"" \
                "${grub_default}"
    fi

    # Thème grub
    print_log -g "[bootloader]" " Choisir un thème grub :" \
        -y "\n[1]" -y " Retroboot (sombre)" \
        -y "\n[2]" -y " Pochita (clair)"
    read -r -p " :: Entrée pour ignorer <ou> numéro d'option : " grubopt
    case "${grubopt}" in
        1) grubtheme="Retroboot" ;;
        2) grubtheme="Pochita"  ;;
        *) grubtheme="None"     ;;
    esac

    if [[ "${grubtheme}" != "None" ]]; then
        print_log -g "[bootloader]" -b " set :: " "thème grub : ${grubtheme}"
        local theme_arc="${cloneDir}/Source/arcs/Grub_${grubtheme}.tar.gz"
        [[ "${flg_DryRun}" -eq 1 ]] || \
            sudo tar -xzf "${theme_arc}" -C /usr/share/grub/themes/
        [[ "${flg_DryRun}" -eq 1 ]] || sudo sed -i \
            "/^GRUB_DEFAULT=/c\\GRUB_DEFAULT=saved
/^GRUB_GFXMODE=/c\\GRUB_GFXMODE=1280x1024x32,auto
/^GRUB_THEME=/c\\GRUB_THEME=\"/usr/share/grub/themes/${grubtheme}/theme.txt\"
/^#GRUB_THEME=/c\\GRUB_THEME=\"/usr/share/grub/themes/${grubtheme}/theme.txt\"
/^#GRUB_SAVEDEFAULT=true/c\\GRUB_SAVEDEFAULT=true" "${grub_default}"
        [[ "${flg_DryRun}" -eq 1 ]] || eval "${grub_mkconfig}"
    fi
}

# ============================================================
# SECTION 2 — Bootloader : systemd-boot
# ============================================================
_pre_systemd_boot() {
    if ! pkg_installed systemd; then
        return 0
    fi
    if [[ "$(bootctl status 2>/dev/null | awk '{if ($1 == "Product:") print $2}')" != "systemd-boot" ]]; then
        return 0
    fi
    if ! nvidia_detect; then
        return 0
    fi

    print_log -sec "bootloader" -stat "détecté" "systemd-boot"

    local n_bkp n_conf
    n_bkp="$(find /boot/loader/entries/ -type f -name '*.conf.hyde.bkp' 2>/dev/null | wc -l)"
    n_conf="$(find /boot/loader/entries/ -type f -name '*.conf' 2>/dev/null | wc -l)"

    if [[ "${n_bkp}" -eq "${n_conf}" ]]; then
        print_log -y "[bootloader]" -stat "ignoré" "systemd-boot déjà configuré"
        return 0
    fi

    print_log -g "[bootloader]" -b " :: " "nvidia_drm.modeset=1 ajouté à systemd-boot"
    if [[ "${flg_DryRun}" -ne 1 ]]; then
        find /boot/loader/entries/ -type f -name "*.conf" | while read -r imgconf; do
            sudo cp "${imgconf}" "${imgconf}.hyde.bkp"
            local sdopt
            sdopt="$(grep -w "^options" "${imgconf}" | \
                sed 's/\b quiet\b//g;s/\b splash\b//g;s/\b nvidia_drm.modeset=.\b//g')"
            sudo sed -i "/^options/c${sdopt} quiet splash nvidia_drm.modeset=1" "${imgconf}"
        done
    fi
}

# ============================================================
# SECTION 3 — Configuration du gestionnaire de paquets
# ============================================================
_pre_pkg_manager() {
    case "${PKG_MANAGER:-pacman}" in

        # ── Arch : pacman ──────────────────────────────────
        pacman)
            if [[ -f /etc/pacman.conf ]] && [[ ! -f /etc/pacman.conf.hyde.bkp ]]; then
                print_log -g "[PACMAN]" -b " modify :: " "configuration pacman"
                [[ "${flg_DryRun}" -eq 1 ]] || sudo cp /etc/pacman.conf /etc/pacman.conf.hyde.bkp
                [[ "${flg_DryRun}" -eq 1 ]] || sudo sed -i \
                    "/^#Color/c\\Color\nILoveCandy
                    /^#VerbosePkgLists/c\\VerbosePkgLists
                    /^#ParallelDownloads/c\\ParallelDownloads = 5" /etc/pacman.conf
                [[ "${flg_DryRun}" -eq 1 ]] || sudo sed -i \
                    '/^#\[multilib\]/,+1 s/^#//' /etc/pacman.conf

                print_log -g "[PACMAN]" -b " update :: " "mise à jour des paquets"
                [[ "${flg_DryRun}" -eq 1 ]] || sudo pacman -Syyu
                [[ "${flg_DryRun}" -eq 1 ]] || sudo pacman -Fy
            else
                print_log -sec "PACMAN" -stat "ignoré" "pacman déjà configuré"
            fi

            # Chaotic AUR (optionnel, Arch uniquement)
            if grep -q '\[chaotic-aur\]' /etc/pacman.conf 2>/dev/null; then
                print_log -sec "CHAOTIC-AUR" -stat "ignoré" "Chaotic AUR déjà présent"
            else
                prompt_timer 120 "Installer Chaotic AUR ? [y/n] | q pour quitter "
                case "${PROMPT_INPUT:-}" in
                    y | Y | "")
                        print_log -sec "Chaotic-aur" -stat "Installation" "Chaotic AUR..."
                        if [[ "${flg_DryRun}" -ne 1 ]]; then
                            sudo pacman-key --init
                            "${scrDir}/chaotic_aur.sh" --install
                        fi
                        ;;
                    q | Q)
                        print_log -sec "Chaotic AUR" -crit "Quit" "Abandon..."
                        exit 1
                        ;;
                    *)
                        print_log -sec "Chaotic-aur" -stat "Ignoré" "Installation Chaotic AUR ignorée"
                        ;;
                esac
            fi
            ;;

        # ── Fedora : DNF ───────────────────────────────────
        dnf)
            local dnf_conf="/etc/dnf/dnf.conf"
            if [[ -f "${dnf_conf}" ]] && [[ ! -f "${dnf_conf}.hyde.bkp" ]]; then
                print_log -g "[DNF]" -b " modify :: " "optimisation de dnf.conf"
                [[ "${flg_DryRun}" -eq 1 ]] || sudo cp "${dnf_conf}" "${dnf_conf}.hyde.bkp"

                # Ajouter max_parallel_downloads et fastestmirror si absents
                [[ "${flg_DryRun}" -eq 1 ]] || {
                    grep -q "^max_parallel_downloads" "${dnf_conf}" || \
                        echo "max_parallel_downloads=10" | sudo tee -a "${dnf_conf}" > /dev/null
                    grep -q "^fastestmirror" "${dnf_conf}" || \
                        echo "fastestmirror=True" | sudo tee -a "${dnf_conf}" > /dev/null
                    grep -q "^defaultyes" "${dnf_conf}" || \
                        echo "defaultyes=True" | sudo tee -a "${dnf_conf}" > /dev/null
                }
                print_log -g "[DNF]" -b " update :: " "mise à jour du système"
                [[ "${flg_DryRun}" -eq 1 ]] || sudo dnf upgrade -y
            else
                print_log -sec "DNF" -stat "ignoré" "dnf.conf déjà configuré"
            fi

            # Activation de RPM Fusion
            enable_extra_repos
            ;;

        # ── Debian/Ubuntu : APT ────────────────────────────
        apt | apt-get)
            print_log -g "[APT]" -b " update :: " "mise à jour des listes de paquets"
            [[ "${flg_DryRun}" -eq 1 ]] || sudo apt-get update -y
            [[ "${flg_DryRun}" -eq 1 ]] || sudo apt-get upgrade -y
            enable_extra_repos
            ;;

        # ── openSUSE : zypper ──────────────────────────────
        zypper)
            print_log -g "[ZYPPER]" -b " update :: " "mise à jour du système"
            [[ "${flg_DryRun}" -eq 1 ]] || sudo zypper refresh
            [[ "${flg_DryRun}" -eq 1 ]] || sudo zypper update -y
            enable_extra_repos
            ;;

        *)
            print_log -warn "pkg-manager" "Gestionnaire '${PKG_MANAGER}' non reconnu dans install_pre.sh"
            ;;
    esac
}

# ============================================================
# SECTION 4 — Gestion des headers kernel (pour Nvidia)
# ============================================================
_pre_kernel_headers() {
    if ! nvidia_detect || [[ "${flg_Nvidia:-1}" -ne 1 ]]; then
        return 0
    fi

    case "${DISTRO:-arch}" in
        arch)
            # Arch : headers par kernel installé
            cat /usr/lib/modules/*/pkgbase 2>/dev/null | while read -r kernel; do
                echo "${kernel}-headers" >> "${scrDir}/install_pkg.lst"
            done
            nvidia_detect --drivers >> "${scrDir}/install_pkg.lst"
            ;;
        fedora)
            # Fedora : akmod-nvidia gère les headers automatiquement
            print_log -g "[nvidia]" -b " fedora :: " "akmod-nvidia sera ajouté à la liste"
            {
                nvidia_detect --drivers
            } >> "${scrDir}/install_pkg.lst"
            ;;
        debian | ubuntu)
            local kvers
            kvers="$(uname -r)"
            echo "linux-headers-${kvers}" >> "${scrDir}/install_pkg.lst"
            nvidia_detect --drivers >> "${scrDir}/install_pkg.lst"
            ;;
        opensuse)
            echo "kernel-devel" >> "${scrDir}/install_pkg.lst"
            nvidia_detect --drivers >> "${scrDir}/install_pkg.lst"
            ;;
    esac
}

# ============================================================
# EXÉCUTION PRINCIPALE
# ============================================================
print_log -sec "pre-install" -stat "distro" "${DISTRO:-arch} (${PKG_MANAGER:-pacman})"

_pre_grub
_pre_systemd_boot
_pre_kernel_headers
_pre_pkg_manager

print_log -sec "pre-install" -stat "terminé" "configuration préliminaire appliquée"
