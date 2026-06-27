#!/usr/bin/env bash
#|---/ /+---------------------------+---/ /|#
#|--/ /-| Script to configure shell |--/ /-|#
#|-/ /--| HyDE Multi-Arch           |-/ /--|#
#|/ /---+---------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun="${flg_DryRun:-0}"

# ── Détection du shell actif ─────────────────────────────────
if chk_list "myShell" "${SHELL_LIST[@]:-zsh fish}"; then
    print_log -sec "SHELL" -stat "détecté" "${myShell}"
else
    print_log -sec "SHELL" -err "erreur" "aucun shell compatible trouvé"
    exit 1
fi

# ── Installation des plugins ZSH ─────────────────────────────
_shl_zsh_plugins() {
    if ! pkg_installed zsh; then
        return 0
    fi

    prompt_timer 120 "Installer les plugins zsh via oh-my-zsh ? [y/n] | q pour quitter "
    PROMPT_INPUT="${PROMPT_INPUT:-y}"

    if [[ "${PROMPT_INPUT}" != "y" ]] && [[ "${PROMPT_INPUT}" != "yes" ]]; then
        return 0
    fi

    # ── Installation de oh-my-zsh ──────────────────────────
    # Sur Arch, on peut utiliser oh-my-zsh-git depuis AUR
    # Sur les autres distros, installation via le script officiel
    local omz_installed=false

    if [[ "${AUR_AVAILABLE:-false}" == "true" ]] && pkg_installed oh-my-zsh-git; then
        omz_installed=true
    elif [[ -f "${HOME}/.oh-my-zsh/oh-my-zsh.sh" ]]; then
        omz_installed=true
    else
        # Trouver oh-my-zsh dans les chemins système selon la distro
        for p in /usr/local/share/oh-my-zsh /usr/share/oh-my-zsh; do
            [[ -f "${p}/oh-my-zsh.sh" ]] && omz_installed=true && break
        done
    fi

    if [[ "${omz_installed}" == "false" ]]; then
        if [[ ! -f "${HOME}/.oh-my-zsh/oh-my-zsh.sh" ]]; then
            print_log -sec "SHELL" -stat "clonage" "oh-my-zsh"
            if [[ "${flg_DryRun}" -ne 1 ]]; then
                if ! sh -c "$(curl -fsSL https://install.ohmyz.sh/)" "" \
                        --unattended --keep-zshrc; then
                    print_log -err "oh-my-zsh" "installation échouée — continuer sans"
                    return 0
                fi
            fi
        else
            print_log -sec "SHELL" -stat "mise à jour" "oh-my-zsh"
            if [[ "${flg_DryRun}" -ne 1 ]]; then
                zsh -c "$(curl -fsSL \
                    https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/upgrade.sh)" \
                    || true
            fi
        fi
        omz_installed=true
    fi

    # ── Résolution du chemin oh-my-zsh ────────────────────
    local Zsh_Path=""
    local zsh_paths=(
        "${HOME}/.oh-my-zsh"
        "/usr/local/share/oh-my-zsh"
        "/usr/share/oh-my-zsh"
    )
    for p in "${zsh_paths[@]}"; do
        [[ -d "${p}" ]] && Zsh_Path="${p}" && break
    done

    if [[ -z "${Zsh_Path}" ]] || [[ "${flg_DryRun}" -eq 1 ]]; then
        if [[ "${flg_DryRun}" -eq 1 ]]; then
            local w_plugin=""
            while IFS= read -r r_plugin; do
                local z_plugin
                z_plugin="$(awk -F '/' '{print $NF}' <<< "${r_plugin}")"
                [[ -z "${z_plugin}" ]] || w_plugin+=" ${z_plugin}"
            done < <(cut -d '#' -f 1 "${scrDir}/restore_zsh.lst" | sed 's/ //g')
            print_log -sec "SHELL" -stat "plugins (dry-run)" "(${w_plugin} )"
        else
            print_log -sec "SHELL" -err "erreur" "oh-my-zsh non installé, plugins ignorés"
        fi
        return 0
    fi

    local Zsh_rc="${ZDOTDIR:-$HOME}/.zshenv"
    local Zsh_Plugins="${Zsh_Path}/custom/plugins"
    local Fix_Completion=""
    local w_plugin=""

    # ── Clonage des plugins depuis git ────────────────────
    while IFS= read -r r_plugin; do
        local z_plugin
        z_plugin="$(awk -F '/' '{print $NF}' <<< "${r_plugin}")"
        [[ -z "${r_plugin}" ]] && continue

        if [[ "${r_plugin:0:4}" == "http" ]] && [[ ! -d "${Zsh_Plugins}/${z_plugin}" ]]; then
            print_log -sec "SHELL" -stat "clone" "${z_plugin}"
            if [[ "${flg_DryRun}" -ne 1 ]]; then
                if [[ -w "${Zsh_Plugins}" ]]; then
                    git clone "${r_plugin}" "${Zsh_Plugins}/${z_plugin}"
                else
                    sudo git clone "${r_plugin}" "${Zsh_Plugins}/${z_plugin}"
                fi
            fi
        fi

        if [[ "${z_plugin}" == "zsh-completions" ]] && \
           [[ "$(grep -c 'fpath+=.*plugins/zsh-completions/src' "${Zsh_rc}" 2>/dev/null)" -eq 0 ]]; then
            Fix_Completion='\nfpath+=${ZSH_CUSTOM:-${ZSH:-/usr/share/oh-my-zsh}/custom}/plugins/zsh-completions/src'
        else
            [[ -z "${z_plugin}" ]] || w_plugin+=" ${z_plugin}"
        fi
    done < <(cut -d '#' -f 1 "${scrDir}/restore_zsh.lst" | sed 's/ //g')

    # ── Mise à jour du tableau de plugins dans .zshenv ────
    if [[ -f "${Zsh_rc}" ]]; then
        print_log -sec "SHELL" -stat "installation" "plugins (${w_plugin} )"
        [[ "${flg_DryRun}" -ne 1 ]] && \
            sed -i "/^hyde_plugins=/c\\hyde_plugins=(${w_plugin} )${Fix_Completion}" "${Zsh_rc}"
    else
        print_log -warn "SHELL" "${Zsh_rc} introuvable, plugins non enregistrés"
    fi
}

# ── Changement du shell par défaut ──────────────────────────
_shl_set_default() {
    local target_shell="${myShell}"
    local shell_bin
    shell_bin="$(command -v "${target_shell}" 2>/dev/null || true)"

    if [[ -z "${shell_bin}" ]]; then
        print_log -sec "SHELL" -err "erreur" "${target_shell} introuvable dans PATH"
        return 1
    fi

    # Vérifier le shell actuel de l'utilisateur
    local current_shell
    current_shell="$(getent passwd "${USER}" | awk -F ':' '{print $NF}')"

    if [[ "${current_shell}" == "${shell_bin}" ]]; then
        print_log -sec "SHELL" -stat "existant" "${target_shell} déjà shell par défaut"
        return 0
    fi

    print_log -sec "SHELL" -stat "changement" "shell → ${target_shell} (${shell_bin})"

    # Vérifier que le shell est dans /etc/shells
    if ! grep -qx "${shell_bin}" /etc/shells 2>/dev/null; then
        print_log -warn "SHELL" "${shell_bin} absent de /etc/shells, ajout..."
        [[ "${flg_DryRun}" -ne 1 ]] && echo "${shell_bin}" | sudo tee -a /etc/shells > /dev/null
    fi

    [[ "${flg_DryRun}" -ne 1 ]] && chsh -s "${shell_bin}"
}

# ── Exécution ────────────────────────────────────────────────
_shl_zsh_plugins
_shl_set_default
