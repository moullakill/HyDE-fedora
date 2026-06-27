#!/usr/bin/env bash
#|---/ /+-------------------------------+---/ /|#
#|--/ /-| Script to remove HyDE configs |--/ /-|#
#|-/ /--| HyDE Multi-Arch               |-/ /--|#
#|/ /---+-------------------------------+/ /---|#

cat <<"EOF"

-------------------------------------------------
        .
       / \                 _  _      ___  ___
      /^  \      _____    | || |_  _|   \| __|
     /  _  \    |_____|   | __ | || | |) | _|
    /  | | ~\             |_||_|\_, |___/|___|
   /.-'   '-.\                  |__/
           Multi-Arch Edition
-------------------------------------------------

.: ATTENTION :: Ceci supprimera tous les fichiers de config HyDE :.

Taper "DONT HYDE" pour continuer...
EOF

read -r PROMPT_INPUT
[[ "${PROMPT_INPUT}" == "DONT HYDE" ]] || exit 0

cat <<"EOF"

         _         _       _ _
 _ _ ___|_|___ ___| |_ ___| | |
| | |   | |   |_ -|  _| .'| | |
|___|_|_|_|_|_|___|_| |__,|_|_|

EOF

scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

# Choisir la liste de config disponible
CfgLst=""
for f in restore_cfg.psv restore_cfg.lst; do
    [[ -f "${scrDir}/${f}" ]] && CfgLst="${scrDir}/${f}" && break
done

if [[ -z "${CfgLst}" ]]; then
    echo "ERROR: aucun fichier restore_cfg.{psv,lst} trouvé dans ${scrDir}"
    exit 1
fi

BkpDir="${HOME}/.config/cfg_backups/$(date +'%y%m%d_%Hh%Mm%Ss')_remove"
mkdir -p "${BkpDir}"

# ── Déplacement des fichiers vers backup ─────────────────────
while IFS= read -r lst; do
    [[ "${lst}" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${lst}" ]] && continue

    local ncols
    ncols="$(awk -F '|' '{print NF}' <<< "${lst}")"

    # Format PSV (4 colonnes) ou LST (5 colonnes)
    if [[ "${ncols}" -eq 4 ]]; then
        pth="$(awk -F '|' '{print $2}' <<< "${lst}")"
        cfg="$(awk -F '|' '{print $3}' <<< "${lst}")"
    elif [[ "${ncols}" -eq 5 ]]; then
        pth="$(awk -F '|' '{print $3}' <<< "${lst}")"
        cfg="$(awk -F '|' '{print $4}' <<< "${lst}")"
    else
        continue
    fi

    pth="$(eval echo "${pth}")"
    [[ -z "${pth}" ]] && continue

    echo "${cfg}" | xargs -n 1 | while IFS= read -r cfg_chk; do
        [[ -z "${cfg_chk}" ]] && continue
        if [[ -d "${pth}/${cfg_chk}" ]] || [[ -f "${pth}/${cfg_chk}" ]]; then
            local tgt="${pth/#${HOME}/}"
            mkdir -p "${BkpDir}${tgt}"
            mv "${pth}/${cfg_chk}" "${BkpDir}${tgt}"
            echo -e "\033[0;34m[supprimé]\033[0m ${pth}/${cfg_chk}"
        fi
    done
done < "${CfgLst}"

# ── Suppression des répertoires HyDE ─────────────────────────
[[ -d "$HOME/.config/hyde" ]]       && rm -rf "$HOME/.config/hyde"
[[ -d "$HOME/.cache/hyde" ]]        && rm -rf "$HOME/.cache/hyde"
[[ -d "$HOME/.local/state/hyde" ]]  && rm -rf "$HOME/.local/state/hyde"

# ── Révocation des services ───────────────────────────────────
print_log -warn "services" "Les services doivent être désactivés manuellement si nécessaire :"
print_log " systemctl disable sddm NetworkManager bluetooth"

cat <<NOTE
-------------------------------------------------------
.: Actions manuelles requises pour compléter la désinstallation :.
-------------------------------------------------------

Supprimer les sauvegardes/icônes/polices/thèmes HyDE manuellement :
  \$HOME/.config/cfg_backups               # sauvegardes précédentes
  \$HOME/.local/share/fonts                # polices
  \$HOME/.local/share/icons                # icônes
  \$HOME/.local/share/themes               # thèmes
  \$HOME/.icons                            # icônes (legacy)
  \$HOME/.themes                           # thèmes (legacy)

Restaurer les configs bootloader/pacman/sddm depuis ces sauvegardes :
  /boot/loader/entries/*.conf.hyde.bkp    # systemd-boot
  /etc/default/grub.hyde.bkp              # grub
  /boot/grub/grub.cfg.hyde.bkp            # grub (Arch)
  /boot/grub2/grub.cfg.hyde.bkp           # grub (Fedora)
  /etc/pacman.conf.hyde.bkp               # pacman (Arch)
  /etc/dnf/dnf.conf.hyde.bkp             # dnf (Fedora)
  /etc/sddm.conf.d/kde_settings.hyde.bkp  # sddm
  /usr/share/sddm/themes                  # thèmes sddm

Désinstaller les paquets manuellement si souhaité :
  ${scrDir}/pkg_core.lst
  ${scrDir}/pkg_extra.lst
NOTE
