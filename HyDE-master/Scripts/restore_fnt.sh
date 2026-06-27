#!/usr/bin/env bash
# shellcheck disable=SC2154
#|---/ /+------------------------------------+---/ /|#
#|--/ /-| Script to extract fonts and themes |--/ /-|#
#|-/ /--| HyDE Multi-Arch                    |-/ /--|#
#|/ /---+------------------------------------+/ /---|#

scrDir="$(dirname "$(realpath "$0")")"
export log_section="extract"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo -e "\e[31mError: unable to source global_fn.sh...\e[0m"
    exit 1
fi

flg_DryRun="${flg_DryRun:-0}"

# ── Chemins de destination selon la distro ───────────────────
_resolve_font_target() {
    local tgt="$1"

    # NixOS : remplacer les chemins système immuables
    if [[ "${tgt}" =~ /(usr|usr/local)/share/ ]] && \
       [[ -d /run/current-system/sw/share/ ]]; then
        print_log -warn "NixOS" \
            "Chemin système détecté '${tgt}', skip (NixOS gère les fonts via nix)"
        echo ""
        return 1
    fi

    echo "${tgt}"
}

_extract_archive() {
    local archive="$1"
    local tgt="$2"

    if [[ ! -f "${archive}" ]]; then
        print_log -warn "fnt" "Archive introuvable : ${archive}"
        return 1
    fi

    if [[ "${flg_DryRun}" -eq 1 ]]; then
        print_log -b "[dry-run]" " tar -xzf ${archive} -C ${tgt}/"
        return 0
    fi

    if [[ -w "${tgt}" ]]; then
        tar -xzf "${archive}" -C "${tgt}/"
    else
        print_log -warn "droits" "Extraction en root : ${tgt}"
        if ! sudo tar -xzf "${archive}" -C "${tgt}/" 2>/dev/null; then
            print_log -err "extraction" "Échec root pour ${tgt}"
            print_log "L'erreur ci-dessus peut être ignorée si '${tgt}' n'est pas accessible."
            return 1
        fi
    fi
}

# ── Traitement de la liste ───────────────────────────────────
while IFS='|' read -r fnt tgt; do
    # Ignorer commentaires et lignes malformées
    [[ "${fnt}" =~ ^[[:space:]]*# ]] && continue
    if [[ -z "${fnt}" ]] || [[ -z "${tgt}" ]]; then
        continue
    fi

    # Évaluation des variables dans le chemin (ex: $HOME)
    tgt="$(eval "echo ${tgt}")"

    # Résolution du chemin (NixOS guard, etc.)
    tgt="$(_resolve_font_target "${tgt}")" || continue
    [[ -z "${tgt}" ]] && continue

    # Création du répertoire cible
    if [[ ! -d "${tgt}" ]]; then
        if ! mkdir -p "${tgt}" 2>/dev/null; then
            print_log -warn "create" "Création en root : ${tgt}"
            [[ "${flg_DryRun}" -ne 1 ]] && sudo mkdir -p "${tgt}"
        fi
    fi

    # Extraction
    local arc="${cloneDir}/Source/arcs/${fnt}.tar.gz"
    _extract_archive "${arc}" "${tgt}" && \
        print_log "${fnt}.tar.gz" -r " → " "${tgt}"

done < "${scrDir}/restore_fnt.lst"

echo ""
print_log -stat "rebuild" "cache de polices"
if [[ "${flg_DryRun}" -ne 1 ]]; then
    fc-cache -f
fi
