#!/usr/bin/env bash
# shellcheck disable=SC2154
#|---/ /+--------------------------+---/ /|#
#|--/ /-| Main installation script |--/ /-|#
#|-/ /--| HyDE Multi-Arch          |-/ /--|#
#|/ /---+--------------------------+/ /---|#

cat <<"EOF"

-------------------------------------------------
        .
       / \         _       _  _      ___  ___
      /^  \      _| |_    | || |_  _|   \  __|
     /  _  \    |_   _|   | __ | || | |) | _|
    /  | | ~\     |_|     |_||_|\_, |___/|___|
   /.-'   '-.\                  |__/
           Multi-Arch Edition
-------------------------------------------------

EOF

# ── Import des fonctions globales ────────────────────────────
scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

# ── Affichage de la distro détectée ─────────────────────────
print_log -g "[distro]" -b " détectée :: " \
    "${DISTRO_PRETTY:-${DISTRO:-inconnue}} (${PKG_MANAGER:-?})"

# ── Évaluation des options CLI ───────────────────────────────
flg_Install=0
flg_Restore=0
flg_Service=0
flg_DryRun=0
flg_Shell=0
flg_Nvidia=1
flg_ThemeInstall=1

while getopts idrstmnh RunStep; do
    case "${RunStep}" in
        i) flg_Install=1 ;;
        d)
            flg_Install=1
            export use_default="--noconfirm"
            ;;
        r) flg_Restore=1 ;;
        s) flg_Service=1 ;;
        n)
            export flg_Nvidia=0
            print_log -r "[nvidia]" -b " Ignoré :: " "actions Nvidia désactivées"
            ;;
        h)
            export flg_Shell=1
            print_log -r "[shell]" -b " Réévaluer :: " "options shell"
            ;;
        t) flg_DryRun=1 ;;
        m) flg_ThemeInstall=0 ;;
        *)
            cat <<EOF
Usage: $0 [options]
            i : [i]nstaller hyprland sans configs
            d : installer hyprland avec [d]éfauts --noconfirm
            r : [r]estaurer les fichiers de config
            s : activer les [s]ervices système
            n : ignorer/[n]o actions [n]vidia (-irsn pour ignorer nvidia)
            h : réévaluer le s[h]ell
            m : pas de réinstallation de thè[m]e
            t : [t]est sans exécuter (-irst pour dry-run complet)

NOTES :
        sans argument équivaut à -irs
        utiliser pref.conf pour configurer la distro cible

EOF
            exit 1
            ;;
    esac
done

HYDE_LOG="$(date +'%y%m%d_%Hh%Mm%Ss')"
export flg_DryRun flg_Nvidia flg_Shell flg_Install flg_ThemeInstall HYDE_LOG

if [[ "${flg_DryRun}" -eq 1 ]]; then
    print_log -n "[test-run]" -b " activé :: " "test sans exécution"
elif [[ ${OPTIND} -eq 1 ]]; then
    flg_Install=1
    flg_Restore=1
    flg_Service=1
fi

# ============================================================
# ÉTAPE PRÉ-INSTALLATION
# ============================================================
if [[ "${flg_Install}" -eq 1 ]] && [[ "${flg_Restore}" -eq 1 ]]; then
    cat <<"EOF"
                _         _       _ _
 ___ ___ ___   |_|___ ___| |_ ___| | |
| . |  _| -_|  | |   |_ -|  _| .'| | |
|  _|_| |___|  |_|_|_|___|_| |__,|_|_|
|_|

EOF
    "${scrDir}/install_pre.sh"
fi

# ============================================================
# INSTALLATION DES PAQUETS
# ============================================================
if [[ "${flg_Install}" -eq 1 ]]; then
    cat <<"EOF"

 _         _       _ _ _
|_|___ ___| |_ ___| | |_|___ ___
| |   |_ -|  _| .'| | | |   | . |
|_|_|_|___|_| |__,|_|_|_|_|_|_  |
                            |___|

EOF

    # Préparation de la liste de paquets
    shift $(( OPTIND - 1 ))
    custom_pkg="$1"
    cp "${scrDir}/pkg_core.lst" "${scrDir}/install_pkg.lst"
    trap 'mv "${scrDir}/install_pkg.lst" "${cacheDir}/logs/${HYDE_LOG}/install_pkg.lst" 2>/dev/null || true' EXIT

    echo -e "\n#user packages" >> "${scrDir}/install_pkg.lst"
    if [[ -f "${custom_pkg}" ]] && [[ -n "${custom_pkg}" ]]; then
        cat "${custom_pkg}" >> "${scrDir}/install_pkg.lst"
    fi

    # Drivers Nvidia
    if nvidia_detect; then
        if [[ "${flg_Nvidia}" -eq 1 ]]; then
            "${scrDir}/install_pre.sh" --nvidia-headers 2>/dev/null || true
        else
            print_log -warn "Nvidia" "GPU Nvidia détecté mais ignoré"
        fi
    fi
    nvidia_detect --verbose

    # ── Sélection du helper AUR (Arch uniquement) ──────────
    if [[ "${AUR_AVAILABLE:-false}" == "true" ]]; then
        if ! chk_list "aurhlpr" "${aurList[@]}"; then
            print_log -c "\nAUR Helpers :: "
            aurList+=("yay-bin" "paru-bin")
            for i in "${!aurList[@]}"; do
                print_log -sec "$((i + 1))" " ${aurList[$i]} "
            done

            prompt_timer 120 "Numéro d'option [défaut: yay-bin] | q pour quitter "
            case "${PROMPT_INPUT:-}" in
                1) export getAur="yay"      ;;
                2) export getAur="paru"     ;;
                3) export getAur="yay-bin"  ;;
                4) export getAur="paru-bin" ;;
                q)
                    print_log -sec "AUR" -crit "Quit" "Abandon..."
                    exit 1
                    ;;
                *)
                    print_log -sec "AUR" -warn "Défaut yay-bin"
                    export getAur="yay-bin"
                    ;;
            esac
        fi
    else
        print_log -b "[AUR]" -g " skip :: " "AUR non disponible sur ${DISTRO}"
    fi

    # ── Sélection du shell ──────────────────────────────────
    if ! chk_list "myShell" "${SHELL_LIST[@]:-zsh fish}"; then
        print_log -c "Shell :: "
        local_shells=("${SHELL_LIST[@]:-zsh fish}")
        for i in "${!local_shells[@]}"; do
            print_log -sec "$((i + 1))" " ${local_shells[$i]} "
        done
        prompt_timer 120 "Numéro d'option [défaut: ${DEFAULT_SHELL:-zsh}] | q pour quitter "

        case "${PROMPT_INPUT:-}" in
            1) export myShell="${local_shells[0]:-zsh}"  ;;
            2) export myShell="${local_shells[1]:-fish}"  ;;
            q)
                print_log -sec "shell" -crit "Quit" "Abandon..."
                exit 1
                ;;
            *)
                print_log -sec "shell" -warn "Défaut ${DEFAULT_SHELL:-zsh}"
                export myShell="${DEFAULT_SHELL:-zsh}"
                ;;
        esac
        print_log -sec "shell" -stat "ajouté" "${myShell}"
        echo "${myShell}" >> "${scrDir}/install_pkg.lst"
    fi

    if ! grep -q "^#user packages" "${scrDir}/install_pkg.lst"; then
        print_log -sec "pkg" -crit "Erreur" "Marqueur user packages manquant"
        exit 1
    fi

    # Installation
    "${scrDir}/install_pkg.sh" "${scrDir}/install_pkg.lst"
fi

# ============================================================
# RESTAURATION DES CONFIGS
# ============================================================
if [[ "${flg_Restore}" -eq 1 ]]; then
    cat <<"EOF"

             _           _
 ___ ___ ___| |_ ___ ___|_|___ ___
|  _| -_|_ -|  _| . |  _| |   | . |
|_| |___|___|_| |___|_| |_|_|_|_  |
                              |___|

EOF

    if [[ "${flg_DryRun}" -ne 1 ]] && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        hyprctl keyword misc:disable_autoreload 1 -q
    fi

    "${scrDir}/restore_fnt.sh"
    "${scrDir}/restore_cfg.sh"
    "${scrDir}/restore_thm.sh"

    print_log -g "[generate]" " cache :: " "Wallpapers..."
    if [[ "${flg_DryRun}" -ne 1 ]]; then
        export PATH="$HOME/.local/lib/hyde:$HOME/.local/bin:${PATH}"
        "$HOME/.local/lib/hyde/wallpaper/cache.sh" commence -t "" || true
        "$HOME/.local/lib/hyde/theme.switch.sh" -q                || true
        "$HOME/.local/lib/hyde/waybar.py" --update                || true
        print_log "[install] reload :: Hyprland"
    fi
fi

# ============================================================
# POST-INSTALLATION
# ============================================================
if [[ "${flg_Install}" -eq 1 ]] && [[ "${flg_Restore}" -eq 1 ]]; then
    cat <<"EOF"

             _      _         _       _ _
 ___ ___ ___| |_   |_|___ ___| |_ ___| | |
| . | . |_ -|  _|  | |   |_ -|  _| .'| | |
|  _|___|___|_|    |_|_|_|___|_| |__,|_|_|
|_|

EOF
    "${scrDir}/install_pst.sh"
fi

# ============================================================
# MIGRATIONS
# ============================================================
if [[ "${flg_Restore}" -eq 1 ]]; then
    migrationDir="${scrDir}/migrations"
    if [[ ! -d "${migrationDir}" ]]; then
        print_log -warn "Migrations" "Répertoire introuvable : ${migrationDir}"
    elif find "${migrationDir}" -type f | grep -q .; then
        local migrationFile
        migrationFile="$(find "${migrationDir}" -maxdepth 1 -type f -printf '%f\n' | sort -r | head -n 1)"
        if [[ -n "${migrationFile}" ]] && [[ -f "${migrationDir}/${migrationFile}" ]]; then
            print_log -b "[migrations]" " Exécution :: " "${migrationFile}"
            sh "${migrationDir}/${migrationFile}" || \
                print_log -warn "Migration" "Échec de ${migrationFile}"
        fi
    fi
fi

# ============================================================
# SERVICES SYSTÈME
# ============================================================
if [[ "${flg_Service}" -eq 1 ]]; then
    cat <<"EOF"

                 _
 ___ ___ ___ _ _|_|___ ___ ___
|_ -| -_|  _| | | |  _| -_|_ -|
|___|___|_|  \_/|_|___|___|___|

EOF
    "${scrDir}/restore_svc.sh"
fi

# ============================================================
# BILAN FINAL
# ============================================================
if [[ "${flg_Install}" -eq 1 ]]; then
    echo ""
    print_log -g "Installation" " :: " "TERMINÉE !"
fi
print_log -b "Log" " :: " -y "Voir les logs : ${cacheDir}/logs/${HYDE_LOG}"

if { [[ "${flg_Install}" -eq 1 ]] || [[ "${flg_Restore}" -eq 1 ]] || \
     [[ "${flg_Service}" -eq 1 ]]; } && [[ "${flg_DryRun}" -ne 1 ]]; then

    if [[ -z "${HYPRLAND_CONFIG:-}" ]] || [[ ! -f "${HYPRLAND_CONFIG:-}" ]]; then
        print_log -warn "Hyprland config non trouvée — probablement une nouvelle install ou upgrade."
        print_log -warn "Veuillez redémarrer le système pour appliquer les changements."
    fi

    print_log -stat "HyDE" \
        "Il est déconseillé d'utiliser HyDE sans redémarrer. Redémarrer maintenant ? (o/N)"
    read -r answer
    if [[ "${answer}" == [OoYy] ]]; then
        echo "Redémarrage..."
        systemctl reboot
    else
        echo "Le système ne sera pas redémarré."
    fi
fi
