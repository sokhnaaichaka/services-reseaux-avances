#!/usr/bin/env bash
# =====================================================================
# run-tests.sh — TOUS les tests du TP, en une seule commande, depuis
# cli-linux :
#       ./tests/run-tests.sh
#
#  1. DHCP        adresse et DNS reçus de Kea
#  2. DNS         résolutions directes, inverses, alias
#  3. SSH         accès par clé accepté, mot de passe refusé
#  4. Ports       services ouverts / fermés sur srv, écoute limitée
#  5. Matrice     un test par ligne de spec/matrice-droits.yaml
#  6. Invité      accès anonyme / invité refusé
#  7. Sécurité    SMB3 minimum, signature obligatoire
#  8. Chiffrement direction : refus sans chiffrement + preuve tcpdump
#  9. Windows     partage Direction de PC-WIN monté par son nom
#
# La matrice et les identifiants de test sont récupérés sur srv par SSH
# (clé) : une modification du YAML sur srv est donc prise en compte
# immédiatement. Rapport écrit dans tests/resultats/.
# Code de sortie : 0 si tout réussit, 1 sinon.
# =====================================================================
set -uo pipefail

ICI="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=config.env
source "$ICI/config.env"
RES="$ICI/resultats"
mkdir -p "$RES"
HORO="$(date +%Y%m%d-%H%M%S)"
RAPPORT="$RES/rapport-tests-$HORO.txt"
TRAVAIL="$(mktemp -d)"
CREDS="$TRAVAIL/creds"
trap 'rm -rf "$TRAVAIL"' EXIT

# Tout ce qui s'affiche est aussi écrit dans le rapport.
exec > >(tee "$RAPPORT") 2>&1

REUSSIS=0; ECHECS=0; LISTE_ECHECS=()
section() { printf '\n=== %s ===\n' "$1"; }
reussi()  { REUSSIS=$((REUSSIS+1)); printf '  [OK]     %s\n' "$1"; }
echoue()  { ECHECS=$((ECHECS+1)); LISTE_ECHECS+=("$1"); printf '  [ÉCHEC]  %s\n' "$1"
            [ -n "${2:-}" ] && printf '           -> %s\n' "$(printf '%s' "$2" | tail -n 2 | tr '\n' ' ')"; }

# t "libellé" commande...      : la commande doit RÉUSSIR
t()  { local l="$1"; shift; local out; if out="$("$@" 2>&1)"; then reussi "$l"; else echoue "$l" "$out"; fi; }
# tn "libellé" commande...     : la commande doit ÉCHOUER (refus attendu)
tn() { local l="$1"; shift; local out; if out="$("$@" 2>&1)"; then echoue "$l (aurait dû être refusé)" "$out"; else reussi "$l"; fi; }
# egal "libellé" "obtenu" "attendu"
egal() { if [ "$2" = "$3" ]; then reussi "$1"; else echoue "$1" "obtenu '$2', attendu '$3'"; fi; }

ssh_srv() { ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
                "$SRV_SSH_USER@$SRV" "$@"; }

echo "Rapport de tests — TP de synthèse SMARTTECH"
echo "Date : $(date '+%d/%m/%Y %H:%M:%S')   Machine : $(hostname)"

# ---------------------------------------------------------------------
section "0. Prérequis sur cli-linux"
manque=()
for c in dig smbclient ssh scp curl tcpdump python3 resolvectl ip; do
    command -v "$c" >/dev/null || manque+=("$c")
done
python3 -c 'import yaml' 2>/dev/null || manque+=("python3-yaml")
if [ ${#manque[@]} -gt 0 ]; then
    echo "  Outils manquants : ${manque[*]}"
    echo "  -> sudo apt install -y dnsutils smbclient openssh-client curl tcpdump python3-yaml"
    exit 1
fi
reussi "outils présents"

# ---------------------------------------------------------------------
section "1. DHCP (Kea)"
t "adresse $IP_ATTENDUE reçue par DHCP sur $IFACE" \
    bash -c "ip -4 -o addr show dev $IFACE | grep -q 'inet $IP_ATTENDUE/24 .*dynamic'"
DNS_RECU="$(resolvectl dns "$IFACE" 2>/dev/null | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n1)"
egal "serveur DNS reçu par DHCP" "${DNS_RECU:-aucun}" "$SRV_IP"
t "domaine $DOMAINE reçu par DHCP" bash -c "resolvectl domain $IFACE | grep -qw '$DOMAINE'"
DNS="${DNS_RECU:-$SRV_IP}"

# ---------------------------------------------------------------------
section "2. DNS (serveur $DNS)"
q() { dig +short +time=2 +tries=1 @"$DNS" "$@" | head -n1; }
egal "A     srv.$DOMAINE"        "$(q "srv.$DOMAINE" A)"        "192.168.56.10"
egal "A     pc-win.$DOMAINE"     "$(q "pc-win.$DOMAINE" A)"     "192.168.56.1"
egal "A     cli-linux.$DOMAINE"  "$(q "cli-linux.$DOMAINE" A)"  "192.168.56.50"
egal "PTR   192.168.56.10"       "$(q -x 192.168.56.10)"        "srv.$DOMAINE."
egal "PTR   192.168.56.1"        "$(q -x 192.168.56.1)"         "pc-win.$DOMAINE."
egal "PTR   192.168.56.50"       "$(q -x 192.168.56.50)"        "cli-linux.$DOMAINE."
egal "CNAME fichiers.$DOMAINE"   "$(q "fichiers.$DOMAINE" CNAME)" "srv.$DOMAINE."
egal "CNAME bureau.$DOMAINE"     "$(q "bureau.$DOMAINE" CNAME)"   "srv.$DOMAINE."
egal "résolution système de bureau.$DOMAINE" \
     "$(getent ahostsv4 "bureau.$DOMAINE" | awk 'NR==1{print $1}')" "192.168.56.10"

# ---------------------------------------------------------------------
section "3. SSH"
t  "connexion par clé vers $SRV_SSH_USER@$SRV" ssh_srv true
out="$(ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
          -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive \
          "$SRV_SSH_USER@$SRV" true 2>&1)"
if printf '%s' "$out" | grep -q 'Permission denied (publickey)'; then
    reussi "authentification par mot de passe refusée par le serveur"
else
    echoue "authentification par mot de passe refusée par le serveur" "$out"
fi

# ---------------------------------------------------------------------
section "4. Ports et écoute"
port_ouvert() { timeout 3 bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null; }
for p in 22:ssh 53:dns 445:smb; do
    t  "port ${p%%:*}/tcp (${p##*:}) ouvert sur $SRV" port_ouvert "$SRV_IP" "${p%%:*}"
done
t  "RDP  : bureau.$DOMAINE:3389 ouvert"  port_ouvert "bureau.$DOMAINE" 3389
t  "noVNC: bureau.$DOMAINE:6080 ouvert"  port_ouvert "bureau.$DOMAINE" 6080
egal "noVNC: http://bureau.$DOMAINE:6080/vnc.html répond" \
     "$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://bureau.$DOMAINE:6080/vnc.html")" "200"
tn "port 139/tcp (NetBIOS) fermé" port_ouvert "$SRV_IP" 139

ecoute_kea="$(ssh_srv "ss -ulnH 'sport = :67'" 2>&1 | awk '{print $4}' | sort -u | tr '\n' ' ')"
if [ -n "$ecoute_kea" ] && ! printf '%s' "$ecoute_kea" | tr ' ' '\n' | grep -v '^$' \
        | grep -qvE '^192\.168\.56\.10(%enp0s8)?:67$'; then
    reussi "Kea n'écoute que sur 192.168.56.10 (pas sur la carte en pont)"
else
    echoue "Kea n'écoute que sur 192.168.56.10 (pas sur la carte en pont)" "écoute : ${ecoute_kea:-rien}"
fi
ecoute_smb="$(ssh_srv "ss -tlnH 'sport = :445'" 2>&1 | awk '{print $4}' | sort -u | tr '\n' ' ')"
if [ -n "$ecoute_smb" ] && ! printf '%s' "$ecoute_smb" | tr ' ' '\n' | grep -v '^$' \
        | grep -qvE '^(127\.0\.0\.1|192\.168\.56\.10|\[::1\])(%[a-z0-9]+)?:445$'; then
    reussi "Samba n'écoute que sur lo et le réseau hôte uniquement"
else
    echoue "Samba n'écoute que sur lo et le réseau hôte uniquement" "écoute : ${ecoute_smb:-rien}"
fi

# ---------------------------------------------------------------------
section "5. Matrice des droits (tests générés depuis le YAML)"
mkdir -p "$CREDS"; chmod 700 "$CREDS"
YAML="$TRAVAIL/matrice-droits.yaml"
if ! scp -q -o BatchMode=yes "$SRV_SSH_USER@$SRV:$SRV_DEPOT/tp-synthese/spec/matrice-droits.yaml" "$YAML" \
   || ! scp -q -o BatchMode=yes "$SRV_SSH_USER@$SRV:.smarttech/creds/*.cred" "$CREDS/"; then
    echoue "récupération de la matrice et des identifiants sur srv"
    YAML=""
fi
chmod 600 "$CREDS"/*.cred 2>/dev/null

FICHIER_TEST="$TRAVAIL/essai.txt"; echo "test SMARTTECH $HORO" > "$FICHIER_TEST"
smb() { # utilisateur partage "commandes"
    smbclient "//$SRV/$2" -A "$CREDS/$1.cred" -m SMB3 -c "$3" 2>&1
}
peut() { # utilisateur partage lire|ecrire
    local out rc nom="essai-$1-$$.txt"
    if [ "$3" = lire ]; then out="$(smb "$1" "$2" "ls")"; rc=$?
    else out="$(smb "$1" "$2" "put $FICHIER_TEST $nom; del $nom")"; rc=$?; fi
    [ $rc -eq 0 ] && ! printf '%s' "$out" | grep -q 'NT_STATUS_'
}
if [ -n "$YAML" ]; then
    LIGNES="$(python3 "$ICI/gen_tests_matrice.py" "$YAML")" || { echoue "matrice YAML invalide"; LIGNES=""; }
    while IFS=$'\t' read -r u part droit lib; do
        [ -z "$u" ] && continue
        if [ ! -f "$CREDS/$u.cred" ]; then
            echoue "$u : pas d'identifiants (lancer appliquer_matrice.py sur srv)"; continue
        fi
        case "$droit" in
            ecriture)
                if peut "$u" "$part" lire && peut "$u" "$part" ecrire; then reussi "$u -> $lib : écriture"
                else echoue "$u -> $lib : écriture attendue" "$(smb "$u" "$part" ls | tail -n1)"; fi ;;
            lecture)
                if peut "$u" "$part" lire && ! peut "$u" "$part" ecrire; then reussi "$u -> $lib : lecture seule"
                else echoue "$u -> $lib : lecture seule attendue"; fi ;;
            aucun)
                if ! peut "$u" "$part" lire; then reussi "$u -> $lib : accès refusé"
                else echoue "$u -> $lib : accès refusé attendu"; fi ;;
        esac
    done <<< "$LIGNES"
fi

# Choix d'un compte ayant le droit d'écrire sur projets / direction (pour les tests suivants).
compte_ecriture() { [ -n "${LIGNES:-}" ] && printf '%s\n' "$LIGNES" | awk -F'\t' -v p="$1" '$2==p && $3=="ecriture"{print $1; exit}'; }
U_PROJ="$(compte_ecriture projets)"; U_DIR="$(compte_ecriture direction)"
U_ANY="$(printf '%s\n' "${LIGNES:-}" | awk -F'\t' 'NF{print $1; exit}')"

# ---------------------------------------------------------------------
section "6. Accès invité / anonyme"
anon() { local out; out="$(smbclient "$@" 2>&1)"; local rc=$?
         [ $rc -eq 0 ] && ! printf '%s' "$out" | grep -q 'NT_STATUS_'; }
tn "liste des partages en anonyme"           anon -N -L "//$SRV"
tn "partage projets en anonyme"              anon -N "//$SRV/projets" -c ls
tn "partage projets avec le compte guest"    anon -U 'guest%' "//$SRV/projets" -c ls
tn "partage direction en anonyme"            anon -N "//$SRV/direction" -c ls

# ---------------------------------------------------------------------
section "7. Protocole et signature"
param() { ssh_srv "testparm -s --parameter-name='$1' 2>/dev/null"; }
egal "server min protocol = SMB3"   "$(param 'server min protocol')" "SMB3"
egal "server signing obligatoire (mandatory)" "$(param 'server signing' | sed 's/mandatory/required/')" "required"
egal "map to guest = Never"         "$(param 'map to guest')"        "Never"
if [ -n "$U_ANY" ]; then
    tn "connexion refusée en SMB2.1 (SMB3 minimum)" \
        bash -c "o=\$(smbclient '//$SRV/$U_ANY' -A '$CREDS/$U_ANY.cred' --option='client min protocol=SMB2_02' -m SMB2 -c ls 2>&1); r=\$?; [ \$r -eq 0 ] && ! grep -q NT_STATUS_ <<<\"\$o\""
fi

# ---------------------------------------------------------------------
section "8. Chiffrement du partage direction"
if [ -z "$U_DIR" ]; then
    echoue "aucun compte n'écrit sur direction dans la matrice : test impossible"
else
    # Preuve par capture : un marqueur unique est écrit dans un fichier
    # envoyé, AVEC UN CLIENT QUI NE DEMANDE PAS LE CHIFFREMENT
    # (client smb encrypt=off), sur projets (AVANT) puis sur direction
    # (APRÈS). Sur direction, c'est le serveur qui impose le chiffrement :
    # le marqueur ne doit plus apparaître et les trames doivent porter
    # l'en-tête SMB3 TRANSFORM (octets FD 53 4D 42 = 0xFD 'SMB').
    MARQ="SMARTTECH-PREUVE-$HORO-$RANDOM"
    F="$TRAVAIL/preuve.txt"; for _ in 1 2 3 4 5; do echo "$MARQ"; done > "$F"
    compter() { # fichier motif_hex -> nombre d'occurrences des octets
        python3 -c 'import sys; print(open(sys.argv[1],"rb").read().count(bytes.fromhex(sys.argv[2])))' "$1" "$2"; }
    MARQ_HEX="$(printf '%s' "$MARQ" | od -An -tx1 | tr -d ' \n')"
    capturer() { # fichier_pcap utilisateur partage
        sudo -n tcpdump -i "$IFACE" -s 0 -U -w "$1" "host $SRV_IP and tcp port 445" >/dev/null 2>&1 &
        local pid=$!; sleep 2
        smbclient "//$SRV/$3" -A "$CREDS/$2.cred" -m SMB3 --option='client smb encrypt=off' \
            -c "put $F preuve-$HORO.txt; del preuve-$HORO.txt" >/dev/null 2>&1
        sleep 2; sudo -n kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
        [ -s "$1" ]
    }
    if ! sudo -n tcpdump --version >/dev/null 2>&1; then
        echoue "tcpdump sans mot de passe impossible (voir README : règle sudoers pour tcpdump)"
    else
        AVANT="$RES/capture-avant-projets-$HORO.pcap"
        APRES="$RES/capture-apres-direction-$HORO.pcap"
        if [ -n "$U_PROJ" ] && capturer "$AVANT" "$U_PROJ" projets; then
            n="$(compter "$AVANT" "$MARQ_HEX")"
            if [ "$n" -gt 0 ]; then reussi "AVANT (projets, non chiffré) : contenu lisible en clair dans la capture ($n occurrence(s))"
            else echoue "AVANT : le marqueur devrait être visible en clair sur projets"; fi
        else
            echoue "capture AVANT sur projets impossible"
        fi
        if capturer "$APRES" "$U_DIR" direction; then
            n="$(compter "$APRES" "$MARQ_HEX")"
            egal "APRÈS (direction, même client) : contenu ABSENT en clair de la capture" "$n" "0"
            nchiff="$(compter "$APRES" fd534d42)"
            if [ "$nchiff" -gt 0 ]; then reussi "APRÈS : $nchiff trame(s) SMB3 chiffrée(s) (en-tête TRANSFORM 0xFD 'SMB'), imposées par le serveur"
            else echoue "APRÈS : aucune trame chiffrée SMB3 trouvée"; fi
        else
            echoue "capture APRÈS sur direction impossible"
        fi
        echo "  Captures : $(basename "$AVANT"), $(basename "$APRES") (dans tests/resultats/, non versionnées)"
    fi
fi

# ---------------------------------------------------------------------
section "9. Partage Windows Direction monté sur cli-linux"
t "$POINT_DIRECTION_WIN accessible" ls "$POINT_DIRECTION_WIN"
t "monté depuis //$PC_WIN/Direction (par le nom)" \
    bash -c "grep -qi '^//$PC_WIN/Direction $POINT_DIRECTION_WIN cifs' /proc/mounts"
t "protocole SMB 3 utilisé" bash -c "grep -i ' $POINT_DIRECTION_WIN cifs' /proc/mounts | grep -q 'vers=3'"

# ---------------------------------------------------------------------
section "Bilan"
TOTAL=$((REUSSIS+ECHECS))
echo "  $REUSSIS / $TOTAL tests réussis, $ECHECS échec(s)."
for e in "${LISTE_ECHECS[@]}"; do echo "   - $e"; done
echo "  Rapport : tests/resultats/$(basename "$RAPPORT")"
ln -sf "$(basename "$RAPPORT")" "$RES/dernier-rapport.txt"
[ "$ECHECS" -eq 0 ]
