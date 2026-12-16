#!/usr/bin/env bash
# =====================================================================
# deployer-configs.sh — copie les fichiers de conf/ du dépôt vers /etc
# sur srv, les VALIDE, puis redémarre le service concerné.
#
# Usage : sudo ./scripts/deployer-configs.sh [kea|dns|ssh|samba|novnc|xrdp|tout]
#
# - Sauvegarde chaque fichier remplacé : <fichier>.avant-tp-synthese
#   (une seule fois, l'original n'est jamais écrasé).
# - Ne redémarre un service que si la validation réussit.
# - Relançable sans risque.
# =====================================================================
set -euo pipefail

ICI="$(cd "$(dirname "$0")" && pwd)"
CONF="$(dirname "$ICI")/conf"
ADMIN="${SUDO_USER:-root}"
ADMIN_HOME="$(getent passwd "$ADMIN" | cut -d: -f6)"

[ "$(id -u)" -eq 0 ] || { echo "À lancer avec sudo."; exit 1; }

etape() { printf '\n== %s ==\n' "$1"; }
ok()    { printf '  [OK] %s\n' "$1"; }
ko()    { printf '  [ERREUR] %s\n' "$1"; exit 1; }

# Copie avec sauvegarde unique de l'original.
installer() { # source destination proprietaire mode
    local src="$1" dst="$2" own="${3:-root:root}" mode="${4:-644}"
    if [ -f "$dst" ] && [ ! -f "$dst.avant-tp-synthese" ]; then
        cp -p "$dst" "$dst.avant-tp-synthese"
    fi
    install -D -o "${own%%:*}" -g "${own##*:}" -m "$mode" "$src" "$dst"
    ok "$dst"
}

# Fait attendre un service que enp0s8 ait son adresse au démarrage
# (sinon Kea échoue et Samba n'écoute que sur 127.0.0.1 après un reboot).
attente_reseau() { # service
    installer "$CONF/systemd/10-attendre-enp0s8.conf" \
        "/etc/systemd/system/$1.service.d/10-attendre-enp0s8.conf" root:root 644
    systemctl daemon-reload
}

# ---------------------------------------------------------------------
deployer_kea() {
    etape "Kea DHCPv4"
    local pass=/etc/kea/kea-db.pass grp_kea=_kea
    getent group _kea >/dev/null || grp_kea=kea
    # Le mot de passe MySQL n'est jamais dans le dépôt : il est lu dans
    # /etc/kea/kea-db.pass, créé ici la première fois.
    if [ ! -s "$pass" ]; then
        read -r -s -p "  Mot de passe MySQL de l'utilisateur kea : " mdp; echo
        install -o root -g "$grp_kea" -m 640 /dev/null "$pass"
        printf '%s' "$mdp" > "$pass"
        unset mdp
    fi
    local tmp; tmp="$(mktemp)"
    # Remplacement du jeton par le mot de passe (échappé pour sed).
    local mdp_esc; mdp_esc="$(sed -e 's/[\/&|]/\\&/g' "$pass")"
    sed "s|__KEA_DB_PASSWORD__|${mdp_esc}|" "$CONF/kea/kea-dhcp4.conf" > "$tmp"
    installer "$tmp" /etc/kea/kea-dhcp4.conf "root:$grp_kea" 640
    rm -f "$tmp"
    sudo -u "$grp_kea" kea-dhcp4 -t /etc/kea/kea-dhcp4.conf >/dev/null \
        && ok "kea-dhcp4 -t : configuration valide" \
        || { sudo -u "$grp_kea" kea-dhcp4 -t /etc/kea/kea-dhcp4.conf; ko "configuration Kea refusée"; }
    attente_reseau isc-kea-dhcp4-server
    systemctl enable --now isc-kea-dhcp4-server >/dev/null 2>&1 || true
    systemctl restart isc-kea-dhcp4-server
    sleep 2
    systemctl is-active --quiet isc-kea-dhcp4-server && ok "isc-kea-dhcp4-server actif" \
        || ko "Kea ne démarre pas : journalctl -u isc-kea-dhcp4-server -n 30"
    # Vérifie la règle absolue : aucune écoute DHCP hors 192.168.56.10.
    if ss -ulnH 'sport = :67' | awk '{print $4}' | grep -vE '^192\.168\.56\.10(%enp0s8)?:67$' | grep -q .; then
        ss -ulnH 'sport = :67'; ko "Kea écoute ailleurs que sur enp0s8 !"
    fi
    ok "Kea n'écoute que sur 192.168.56.10:67"
}

# ---------------------------------------------------------------------
deployer_dns() {
    etape "DNS BIND9"
    installer "$CONF/bind/named.conf.options" /etc/bind/named.conf.options root:bind 644
    installer "$CONF/bind/named.conf.local"   /etc/bind/named.conf.local   root:bind 644
    installer "$CONF/bind/zones/db.glsi.lan"    /etc/bind/zones/db.glsi.lan    root:bind 644
    installer "$CONF/bind/zones/db.192.168.56" /etc/bind/zones/db.192.168.56 root:bind 644
    named-checkconf && ok "named-checkconf" || ko "named-checkconf"
    named-checkzone glsi.lan /etc/bind/zones/db.glsi.lan >/dev/null && ok "zone glsi.lan valide" || ko "zone glsi.lan"
    named-checkzone 56.168.192.in-addr.arpa /etc/bind/zones/db.192.168.56 >/dev/null && ok "zone inverse valide" || ko "zone inverse"
    attente_reseau named
    systemctl enable named >/dev/null 2>&1 || systemctl enable bind9 >/dev/null 2>&1 || true
    systemctl restart named 2>/dev/null || systemctl restart bind9
    sleep 1
    [ "$(dig +short @192.168.56.10 srv.glsi.lan)" = "192.168.56.10" ] && ok "srv.glsi.lan -> 192.168.56.10" \
        || ko "BIND ne répond pas correctement"
}

# ---------------------------------------------------------------------
deployer_ssh() {
    etape "SSH (clé uniquement)"
    # Sécurité : ne coupe pas l'accès par mot de passe tant qu'aucune clé
    # n'est autorisée pour l'administrateur.
    local ak="$ADMIN_HOME/.ssh/authorized_keys"
    if ! grep -qE '^(ssh-|ecdsa-)' "$ak" 2>/dev/null; then
        ko "aucune clé dans $ak : ajouter d'abord les clés de PC-WIN et cli-linux"
    fi
    ok "$(grep -cE '^(ssh-|ecdsa-)' "$ak") clé(s) autorisée(s) pour $ADMIN"
    local tmp; tmp="$(mktemp)"; cp "$CONF/ssh/sshd_config" "$tmp"
    sshd -t -f "$tmp" && ok "sshd -t : configuration valide" || ko "sshd_config refusé"
    installer "$tmp" /etc/ssh/sshd_config root:root 644; rm -f "$tmp"
    systemctl reload ssh 2>/dev/null || systemctl reload sshd
    sshd -T | grep -E '^(passwordauthentication|pubkeyauthentication|kbdinteractiveauthentication) ' \
        | sed 's/^/  /'
}

# ---------------------------------------------------------------------
# srv doit se reconnaître sous ses noms glsi.lan : sinon Samba 4.2x rejette
# les chemins adressés à srv.glsi.lan ("Hostname srv.glsi.lan is not ours")
# et les écritures échouent. srv utilise le DNS de la box, pas BIND : on
# déclare donc ses propres noms dans /etc/hosts.
noms_srv() {
    local ligne="192.168.56.10 srv.glsi.lan srv fichiers.glsi.lan bureau.glsi.lan"
    if grep -qxF "$ligne" /etc/hosts; then
        ok "/etc/hosts : noms de srv déjà déclarés"
    else
        [ -f /etc/hosts.avant-tp-synthese ] || cp /etc/hosts /etc/hosts.avant-tp-synthese
        sed -i '/^127\.0\.1\.1[[:space:]]/d; /[[:space:]]srv\.glsi\.lan\([[:space:]]\|$\)/d' /etc/hosts
        echo "$ligne" >> /etc/hosts
        ok "/etc/hosts : $ligne"
    fi
    [ "$(hostname)" = "srv" ] || { hostnamectl set-hostname srv; ok "nom d'hôte -> srv"; }
}

deployer_samba() {
    etape "Samba"
    noms_srv
    [ -f /etc/samba/smarttech-partages.conf ] || install -m 644 /dev/null /etc/samba/smarttech-partages.conf
    installer "$CONF/samba/smb.conf" /etc/samba/smb.conf root:root 644
    testparm -s >/dev/null 2>&1 && ok "testparm : configuration valide" \
        || { testparm -s; ko "smb.conf refusé"; }
    # NetBIOS désactivé : nmbd inutile.
    systemctl disable --now nmbd >/dev/null 2>&1 || true
    attente_reseau smbd
    systemctl enable smbd >/dev/null 2>&1
    systemctl restart smbd
    sleep 1
    systemctl is-active --quiet smbd && ok "smbd actif" || ko "smbd ne démarre pas"
    ss -tlnH 'sport = :445' | awk '{print "  écoute : "$4}'
    echo "  -> lancer ensuite : sudo ./scripts/appliquer_matrice.py"
}

# ---------------------------------------------------------------------
deployer_novnc() {
    etape "noVNC (port 6080)"
    installer "$CONF/novnc/novnc.service" /etc/systemd/system/novnc.service root:root 644
    attente_reseau novnc
    systemctl daemon-reload
    systemctl enable --now novnc >/dev/null 2>&1
    systemctl restart novnc
    sleep 1
    systemctl is-active --quiet novnc && ok "novnc actif" || ko "novnc ne démarre pas : journalctl -u novnc"
}

# ---------------------------------------------------------------------
deployer_xrdp() {
    etape "xrdp (session XFCE)"
    dpkg -s xorgxrdp >/dev/null 2>&1 && dpkg -s dbus-x11 >/dev/null 2>&1 \
        || apt-get install -y xorgxrdp dbus-x11
    installer "$CONF/xrdp/xsession" "$ADMIN_HOME/.xsession" "$ADMIN:$ADMIN" 755
    systemctl restart xrdp
    systemctl is-active --quiet xrdp && ok "xrdp actif" || ko "xrdp ne démarre pas"
}

case "${1:-tout}" in
    kea)   deployer_kea ;;
    dns)   deployer_dns ;;
    ssh)   deployer_ssh ;;
    samba) deployer_samba ;;
    novnc) deployer_novnc ;;
    xrdp)  deployer_xrdp ;;
    tout)  deployer_kea; deployer_dns; deployer_samba; deployer_novnc; deployer_xrdp; deployer_ssh ;;
    *) echo "Usage : $0 [kea|dns|ssh|samba|novnc|xrdp|tout]"; exit 1 ;;
esac
echo; echo "Déploiement terminé."
