#!/usr/bin/env bash
#|---/ /+-------------------------+---/ /|#
#|--/ /-| Service restore script  |--/ /-|#
#|-/ /--| HyDE Multi-Arch         |-/ /--|#
#|/ /---+-------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun="${flg_DryRun:-0}"

# ── Résolution du nom de service ─────────────────────────────
# Certains services ont des noms différents selon la distro
resolve_svc() {
    local svc="$1"
    # Chercher dans SVC_MAP si défini dans pref.conf
    if [[ ${#SVC_MAP[@]:-0} -gt 0 ]] && [[ -v SVC_MAP["${svc}"] ]]; then
        echo "${SVC_MAP[${svc}]}"
    else
        echo "${svc}"
    fi
}

# ── Vérification de disponibilité d'un service ───────────────
svc_exists() {
    local svc="$1"
    local ctx="${2:-root}"
    if [[ "${ctx}" == "user" ]]; then
        systemctl --user list-unit-files --type=service 2>/dev/null | \
            grep -q "^${svc}.service"
    else
        systemctl list-unit-files --type=service --full --no-legend 2>/dev/null | \
            grep -q "^${svc}.service"
    fi
}

# ── Exécution d'une commande systemctl ───────────────────────
run_systemctl() {
    local svc="$1"
    local ctx="$2"      # root | user
    local cmd="$3"      # enable | enable --now | start | restart …

    local resolved_svc
    resolved_svc="$(resolve_svc "${svc}")"

    # Vérifier que le service existe
    if ! svc_exists "${resolved_svc}" "${ctx}"; then
        print_log -warn "service" "Service '${resolved_svc}.service' introuvable (${ctx}), ignoré"
        return 0
    fi

    read -ra cmd_arr <<< "${cmd}"

    if [[ "${flg_DryRun}" -eq 1 ]]; then
        if [[ "${ctx}" == "user" ]]; then
            print_log -c "[dry-run]" " systemctl --user ${cmd} ${resolved_svc}.service"
        else
            print_log -c "[dry-run]" " sudo systemctl ${cmd} ${resolved_svc}.service"
        fi
        return 0
    fi

    if [[ "${ctx}" == "user" ]]; then
        if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]] || [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
            print_log -warn "service" \
                "DBUS_SESSION_BUS_ADDRESS ou XDG_RUNTIME_DIR absent — service utilisateur ignoré : ${resolved_svc}"
            return 0
        fi
        systemctl --user "${cmd_arr[@]}" "${resolved_svc}.service"
    else
        sudo systemctl "${cmd_arr[@]}" "${resolved_svc}.service"
    fi
}

# ── Compatibilité format legacy (service seul, sans pipes) ───
handle_legacy_service() {
    local svc="$1"
    local resolved_svc
    resolved_svc="$(resolve_svc "${svc}")"

    if systemctl list-units --all -t service --full --no-legend \
            "${resolved_svc}.service" 2>/dev/null | \
            grep -q "^[[:space:]]*${resolved_svc}.service"; then
        print_log -y "[skip]" -b " actif :: " "Service ${resolved_svc}"
    else
        print_log -y "enable " "Service ${resolved_svc}"
        [[ "${flg_DryRun}" -ne 1 ]] && sudo systemctl enable "${resolved_svc}.service"
    fi
}

# ── Traitement principal ─────────────────────────────────────
print_log -sec "services" -stat "restauration" "services système..."

while IFS='|' read -r service context command || [[ -n "${service}" ]]; do
    # Ignorer lignes vides et commentaires
    [[ -z "${service}" || "${service}" =~ ^[[:space:]]*# ]] && continue

    # Nettoyage des espaces
    service="$(echo "${service}" | xargs)"
    context="$(echo "${context:-}" | xargs)"
    command="$(echo "${command:-}" | xargs)"

    if [[ -z "${context}" ]]; then
        # Format legacy
        handle_legacy_service "${service}"
    else
        print_log -y "[exec]" " Service ${service} (${context}) : ${command}"
        run_systemctl "${service}" "${context}" "${command}"
    fi

done < "${scrDir}/restore_svc.lst"

print_log -sec "services" -stat "terminé" "services mis à jour"
