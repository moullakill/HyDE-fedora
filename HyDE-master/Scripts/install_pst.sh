#!/usr/bin/env bash
#|---/ /+--------------------------------------+---/ /|#
#|--/ /-| Script to apply post install configs |--/ /-|#
#|-/ /--| HyDE Multi-Arch                      |-/ /--|#
#|/ /---+--------------------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

cloneDir="${cloneDir:-${CLONE_DIR:-$(dirname "${scrDir}")}}"
flg_DryRun="${flg_DryRun:-0}"

# ============================================================
# SECTION 1 — Display Manager : SDDM
# ============================================================
_pst_sddm() {
    if ! pkg_installed sddm; then
        print_log -y "[DISPLAYMANAGER]" -b " :: " "sddm non installé"
        return 0
    fi

    print_log -c "[DISPLAYMANAGER]" -b " détecté :: " "sddm"

    [[ "${flg_DryRun}" -ne 1 ]] && sudo mkdir -p /etc/sddm.conf.d

    local conf_file="/etc/sddm.conf.d/backup_the_hyde_project.conf"
    if [[ -f "${conf_file}" ]] && [[ "${HYDE_INSTALL_SDDM:-false}" != "true" ]]; then
        print_log -y "[DISPLAYMANAGER]" -b " :: " "sddm déjà configuré"
        return 0
    fi

    print_log -g "[DISPLAYMANAGER]" -b " :: " "Choisir un thème sddm :" \
        -r "\n[1]" -b " Candy" -r "\n[2]" -b " Corners"
    read -r -p " :: Entrer le numéro d'option : " sddmopt

    case "${sddmopt}" in
        1) sddmtheme="Candy"   ;;
        *) sddmtheme="Corners" ;;
    esac

    if [[ "${flg_DryRun}" -ne 1 ]]; then
        local theme_arc="${cloneDir}/Source/arcs/Sddm_${sddmtheme}.tar.gz"
        sudo tar -xzf "${theme_arc}" -C /usr/share/sddm/themes/
        sudo touch /etc/sddm.conf.d/the_hyde_project.conf
        sudo cp /etc/sddm.conf.d/the_hyde_project.conf "${conf_file}"
        sudo cp "/usr/share/sddm/themes/${sddmtheme}/the_hyde_project.conf" /etc/sddm.conf.d/
    fi

    print_log -g "[DISPLAYMANAGER]" -b " :: " "sddm configuré avec le thème ${sddmtheme}"

    # Avatar utilisateur
    local face_src="${cloneDir}/Source/misc/${USER}.face.icon"
    local face_dst="/usr/share/sddm/faces/${USER}.face.icon"
    if [[ ! -f "${face_dst}" ]] && [[ -f "${face_src}" ]]; then
        [[ "${flg_DryRun}" -ne 1 ]] && sudo cp "${face_src}" "${face_dst}"
        print_log -g "[DISPLAYMANAGER]" -b " :: " "avatar défini pour ${USER}"
    fi
}

# ============================================================
# SECTION 2 — Gestionnaire de fichiers : Dolphin
# ============================================================
_pst_dolphin() {
    if pkg_installed dolphin && pkg_installed xdg-utils; then
        print_log -c "[FILEMANAGER]" -b " détecté :: " "dolphin"
        [[ "${flg_DryRun}" -ne 1 ]] && xdg-mime default org.kde.dolphin.desktop inode/directory
        print_log -g "[FILEMANAGER]" -b " :: " \
            "$(xdg-mime query default inode/directory) défini comme explorateur par défaut"
    else
        print_log -y "[FILEMANAGER]" -b " :: " "dolphin non installé"
        print_log -y "[FILEMANAGER]" -b " :: " \
            "Explorateur actuel : $(xdg-mime query default inode/directory 2>/dev/null || echo 'inconnu')"
    fi
}

# ============================================================
# SECTION 3 — Shell
# ============================================================
_pst_shell() {
    "${scrDir}/restore_shl.sh"
}

# ============================================================
# SECTION 4 — Flatpak
# ============================================================
_pst_flatpak() {
    local flatpak_list="${scrDir}/extra/custom_flat.lst"

    # Vérifier flatpak disponible
    if ! command -v flatpak &>/dev/null && ! pkg_installed flatpak; then
        # Proposer l'installation de flatpak si la distro le supporte
        if [[ "${FLATPAK_AVAILABLE:-true}" == "true" ]]; then
            prompt_timer 30 "Installer flatpak ? [y/n]"
            case "${PROMPT_INPUT:-n}" in
                y | Y)
                    print_log -g "[FLATPAK]" -b " install :: " "flatpak"
                    [[ "${flg_DryRun}" -ne 1 ]] && eval "${PKG_INSTALL} flatpak"
                    ;;
                *)
                    print_log -y "[FLATPAK]" -b " skip :: " "flatpak non installé"
                    return 0
                    ;;
            esac
        else
            print_log -y "[FLATPAK]" -b " :: " "flatpak non disponible sur ${DISTRO}"
            return 0
        fi
    fi

    if [[ ! -f "${flatpak_list}" ]]; then
        print_log -y "[FLATPAK]" -b " :: " "liste custom_flat.lst introuvable, skip"
        return 0
    fi

    # Ajouter le dépôt Flathub si absent
    if [[ "${flg_DryRun}" -ne 1 ]]; then
        flatpak remote-add --if-not-exists flathub \
            https://dl.flathub.org/repo/flathub.flatpakrepo || true
    fi

    echo ""
    print_log -g "[FLATPAK]" -b " liste :: " "applications flatpak"
    awk -F '#' '$1 != "" {print "["++count"]", $1}' "${flatpak_list}"
    prompt_timer 60 "Installer ces flatpaks ? [Y/n]"
    local fpkopt="${PROMPT_INPUT,,}"

    if [[ "${fpkopt}" == "y" ]] || [[ -z "${fpkopt}" ]]; then
        print_log -g "[FLATPAK]" -b " install :: " "flatpaks"
        [[ "${flg_DryRun}" -ne 1 ]] && "${scrDir}/extra/install_fpk.sh"
    else
        print_log -y "[FLATPAK]" -b " skip :: " "installation flatpak ignorée"
    fi
}

# ============================================================
# SECTION 5 — Microsoft VS Code (dépôt externe sur Fedora)
# ============================================================
_pst_vscode_repo() {
    [[ "${DISTRO:-arch}" != "fedora" ]] && return 0

    if pkg_installed code; then
        print_log -y "[VSCODE]" -b " :: " "code déjà installé"
        return 0
    fi

    prompt_timer 30 "Ajouter le dépôt Microsoft VS Code ? [y/n]"
    case "${PROMPT_INPUT:-n}" in
        y | Y)
            print_log -g "[VSCODE]" -b " repo :: " "ajout du dépôt Microsoft"
            if [[ "${flg_DryRun}" -ne 1 ]]; then
                sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
                cat <<'EOF' | sudo tee /etc/yum.repos.d/vscode.repo > /dev/null
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
                sudo dnf install -y code
            fi
            ;;
        *)
            print_log -y "[VSCODE]" -b " skip :: " "dépôt VS Code non ajouté"
            ;;
    esac
}

# ============================================================
# EXÉCUTION PRINCIPALE
# ============================================================
_pst_sddm
_pst_dolphin
_pst_vscode_repo
_pst_shell
_pst_flatpak
