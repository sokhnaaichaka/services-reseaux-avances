#!/usr/bin/env bash
# =====================================================================
# monter-direction.sh — sur cli-linux
# Monte de façon PERMANENTE le partage Windows \\pc-win.glsi.lan\Direction
# dans /mnt/direction-pcwin, par le NOM DNS (pas l'adresse IP).
#
# Identifiants protégés : /root/.smb-pcwin-direction (root, mode 600),
# hors du dépôt. Le mot de passe est demandé au clavier la première fois.
#
# Usage : sudo ./scripts/cli-linux/monter-direction.sh
# Relançable : la ligne fstab est remplacée, jamais dupliquée.
# =====================================================================
set -euo pipefail

SERVEUR="pc-win.glsi.lan"
PARTAGE="Direction"
POINT="/mnt/direction-pcwin"
CRED="/root/.smb-pcwin-direction"
COMPTE_DEFAUT="dirsmb"
MARQUE="# SMARTTECH partage Direction de PC-WIN"
ADMIN="${SUDO_USER:-root}"

[ "$(id -u)" -eq 0 ] || { echo "À lancer avec sudo."; exit 1; }

command -v mount.cifs >/dev/null || apt-get install -y cifs-utils

# 1. Le nom doit se résoudre par le DNS de srv.
getent hosts "$SERVEUR" >/dev/null || { echo "ERREUR : $SERVEUR ne se résout pas (DNS ?)"; exit 1; }
echo "[OK] $SERVEUR -> $(getent hosts "$SERVEUR" | awk '{print $1}')"

# 2. Fichier d'identifiants protégé.
if [ ! -s "$CRED" ]; then
    read -r -p "Compte Windows [$COMPTE_DEFAUT] : " compte
    compte="${compte:-$COMPTE_DEFAUT}"
    read -r -s -p "Mot de passe de $compte : " mdp; echo
    install -o root -g root -m 600 /dev/null "$CRED"
    printf 'username=%s\npassword=%s\n' "$compte" "$mdp" > "$CRED"
    unset mdp
fi
chmod 600 "$CRED"; chown root:root "$CRED"
echo "[OK] identifiants dans $CRED (600, root)"

# 3. Ligne /etc/fstab (montage au démarrage, à la première utilisation).
mkdir -p "$POINT"
uid="$(id -u "$ADMIN")"; gid="$(id -g "$ADMIN")"
opts="credentials=$CRED,vers=3.1.1,sec=ntlmssp,uid=$uid,gid=$gid,file_mode=0640,dir_mode=0750"
opts="$opts,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=20"
ligne="//$SERVEUR/$PARTAGE $POINT cifs $opts 0 0"

[ -f /etc/fstab.avant-tp-synthese ] || cp /etc/fstab /etc/fstab.avant-tp-synthese
# Supprime l'ancienne version (marque + ligne suivante), puis ajoute.
sed -i "\|^$MARQUE\$|,+1d" /etc/fstab
printf '%s\n%s\n' "$MARQUE" "$ligne" >> /etc/fstab
echo "[OK] /etc/fstab : $ligne"

# 4. Montage immédiat et vérification.
systemctl daemon-reload
umount "$POINT" 2>/dev/null || true
mount "$POINT"
ls "$POINT" >/dev/null && echo "[OK] $POINT monté (SMB $(grep " $POINT " /proc/mounts | grep -o 'vers=[0-9.]*'))"
