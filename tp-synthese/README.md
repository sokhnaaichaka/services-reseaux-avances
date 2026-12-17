# TP de synthèse : infrastructure automatisée et portail web intégré

> Le rapport complet est dans [rapport.md](rapport.md) (version PDF : `Rapport TP SYNTHESE.pdf`). Ce README résume l'architecture et explique comment installer et tester.

**Cours :** Services Réseaux Avancés (L3 GLSI-C, DGI-ESP/UCAD, Dr Keba GUEYE), 2026-2027
**Binôme :** Sokhna Aicha KA – Fatou MBAYE
**Scénario :** PME **SMARTTECH**, domaine **`glsi.lan`**
**Rendu :** 16/12/2026 (lien du dépôt, rapport PDF et démonstration de 15 minutes)

Les services des TP précédents (DHCP Kea, DNS BIND9, SSH, RDP, VNC/noVNC) fonctionnent ici ensemble autour d'un nouveau service, le partage de fichiers **SMB/Samba**. Les tâches répétitives sont automatisées à partir d'un fichier unique, `spec/matrice-droits.yaml`, et une seule commande lancée depuis cli-linux prouve que tout fonctionne.

---

## 1. Architecture

```
                         Box / Internet
                               │
                    (Wi-Fi)    │
   ┌───────────────────────────┴──────────────┐
   │ PC-WIN — Windows 11 (hôte VirtualBox)     │
   │  carte « hôte uniquement » 192.168.56.1   │
   │  partage \\pc-win.glsi.lan\Direction      │
   └──────────────┬───────────────────────────┘
                  │  réseau hôte uniquement 192.168.56.0/24
      ┌───────────┴───────────────┬──────────────────────────┐
      │                           │                          │
┌─────┴──────────────────┐  ┌─────┴───────────────────┐
│ srv (Ubuntu)           │  │ cli-linux (Ubuntu)      │
│ enp0s3 : pont → box    │  │ enp0s3 : NAT → Internet │
│ enp0s8 : 192.168.56.10 │  │ enp0s8 : DHCP → .50     │
│ Kea, BIND9, SSH, xrdp, │  │ client SMB, tests       │
│ noVNC, Samba, MariaDB  │  │ monte \\pc-win\Direction│
└────────────────────────┘  └─────────────────────────┘
```

**Règle absolue :** Kea, BIND et Samba n'écoutent **jamais** sur la carte en pont (`enp0s3`).

## 2. Plan d'adressage

| Machine | Interface | Adresse | Obtention | Noms DNS |
|---|---|---|---|---|
| PC-WIN | carte hôte uniquement | 192.168.56.1 | fixe (VirtualBox) | `pc-win.glsi.lan` |
| srv | enp0s8 (hôte uniquement) | 192.168.56.10 | fixe (netplan) | `srv.glsi.lan`, alias `fichiers`, `bureau` |
| srv | enp0s3 (pont) | adresse de la box | DHCP de la box | — |
| cli-linux | enp0s8 (hôte uniquement) | 192.168.56.50 | **réservation Kea** (MAC 08:00:27:71:83:c8) | `cli-linux.glsi.lan` |
| cli-linux | enp0s3 (NAT) | 10.0.2.15 | DHCP VirtualBox | — |
| (clients dynamiques) | — | 192.168.56.100 à .200 | pool Kea | — |

Le DHCP intégré de VirtualBox est désactivé sur le réseau hôte uniquement : Kea est le seul serveur DHCP.

## 3. Services et ports

| Service | Logiciel | Port | Accès |
|---|---|---|---|
| DHCP | Kea 3.0 (baux dans MariaDB) | 67/udp | enp0s8 uniquement |
| DNS | BIND9 | 53 | 127.0.0.1 et 192.168.56.10 |
| SSH | OpenSSH | 22 | **clé uniquement** |
| RDP | xrdp | 3389 | `bureau.glsi.lan` |
| noVNC | websockify + noVNC | 6080 | `http://bureau.glsi.lan:6080/vnc.html` |
| SMB | Samba | 445 | lo et 192.168.56.0/24 uniquement ; NetBIOS (139) désactivé |

## 4. Matrice des droits

Le fichier source est [`spec/matrice-droits.yaml`](spec/matrice-droits.yaml).

| Utilisateur | Groupes | projets | direction | dossier personnel (homes) |
|---|---|---|---|---|
| bouki | glsi | écriture | **refusé** | le sien en écriture, les autres refusés |
| toto | glsi | écriture | **refusé** | le sien en écriture, les autres refusés |
| dg | glsi, direction | écriture | écriture | le sien en écriture, les autres refusés |

Les règles de sécurité Samba (`conf/samba/smb.conf`) sont les suivantes :

- **SMB3 minimum** (`server min protocol = SMB3`) ;
- **signature obligatoire** (`server signing = mandatory`) ;
- **chiffrement exigé** sur `direction` (`server smb encrypt = required`) : le serveur impose le chiffrement même à un client qui ne le demande pas ;
- **aucun accès invité** (`map to guest = never`, `restrict anonymous = 2`, `guest ok = no`) ;
- **écoute limitée** au réseau hôte uniquement (`interfaces = lo enp0s8`, `bind interfaces only`, `hosts allow`).

Côté Windows, le partage **Direction** sur PC-WIN fonctionne ainsi :

- le groupe local `SMB-Direction` contient l'utilisateur local `dirsmb` ;
- **droits de partage :** Administrateurs ont le contrôle total, SMB-Direction le droit de modification ;
- **droits NTFS :** l'héritage est coupé ; Administrateurs et SYSTEM ont le contrôle total, SMB-Direction la modification ;
- **SMBv1** est désactivé ;
- **pare-feu :** le port 445 est ouvert uniquement depuis 192.168.56.0/24.

## 5. Contenu du dépôt

```
tp-synthese/
├── conf/                     fichiers de configuration versionnés
│   ├── kea/kea-dhcp4.conf        (mot de passe MySQL remplacé au déploiement)
│   ├── bind/named.conf.options, named.conf.local, zones/db.glsi.lan, zones/db.192.168.56
│   ├── ssh/sshd_config
│   ├── samba/smb.conf            + smarttech-partages.conf (GÉNÉRÉ depuis le YAML)
│   ├── novnc/novnc.service
│   ├── systemd/10-attendre-enp0s8.conf (attendre enp0s8 au démarrage)
│   ├── xrdp/xsession             (session XFCE pour xrdp)
│   └── cli-linux/60-hote-uniquement.yaml (netplan du client)
├── spec/matrice-droits.yaml  qui accède à quoi (source unique)
├── scripts/
│   ├── deployer-configs.sh   conf/ → /etc, validation, redémarrage (srv)
│   ├── appliquer_matrice.py  YAML → groupes, comptes Linux/Samba, dossiers, ACL, partages (srv)
│   ├── matrice_lib.py        lecture/validation du YAML (partagé script + tests)
│   ├── cli-linux/monter-direction.sh  montage permanent de \\pc-win\Direction
│   └── windows/configurer-pc-win.ps1, restaurer-pc-win.ps1
├── tests/
│   ├── run-tests.sh          UNE commande, tous les tests (cli-linux)
│   ├── gen_tests_matrice.py  génère un test par ligne de la matrice
│   ├── config.env            paramètres (aucun secret)
│   └── resultats/            rapport de tests (captures réseau .pcap non versionnées)
├── rapport.md                rapport du TP (schéma, plan d'adressage, matrice, tests)
├── Rapport TP SYNTHESE.pdf   rapport au format PDF
├── images/                   schéma et captures d'écran
└── .gitignore
```

## 6. Où sont les mots de passe ? (aucun dans le dépôt)

| Secret | Emplacement (hors dépôt) | Droits |
|---|---|---|
| MySQL de Kea | `/etc/kea/kea-db.pass` sur srv, injecté dans `kea-dhcp4.conf` au déploiement | root:_kea 640 |
| Comptes Samba (bouki, toto, dg…) | générés aléatoirement par `appliquer_matrice.py` dans `~aisha/.smarttech/creds/<compte>.cred` sur srv | 600 |
| Compte Windows `dirsmb` | saisi au clavier (`Read-Host -AsSecureString`) | — |
| Montage de Direction sur cli-linux | `/root/.smb-pcwin-direction` | root 600 |

Le fichier `.gitignore` exclut aussi les captures `.pcap`, parce qu'elles contiennent l'échange d'authentification NTLM.

## 7. Procédure de mise en place (dans l'ordre)

### 7.1 Sur srv

```bash
sudo apt install -y kea-admin bind9 bind9-dnsutils samba smbclient acl python3-yaml xrdp websockify
cd ~/services-reseaux-avances/tp-synthese
sudo ./scripts/deployer-configs.sh kea     # demande le mot de passe MySQL la 1re fois
sudo ./scripts/deployer-configs.sh dns
sudo ./scripts/deployer-configs.sh samba   # déclare aussi les noms de srv dans /etc/hosts
sudo ./scripts/appliquer_matrice.py        # crée comptes, dossiers, partages
sudo ./scripts/deployer-configs.sh xrdp    # xorgxrdp, dbus-x11, session XFCE (~/.xsession)
vncserver -localhost yes :3                # session VNC (à relancer après un redémarrage)
sudo ./scripts/deployer-configs.sh novnc
```

### 7.2 Sur cli-linux

```bash
sudo cp ~/tp-synthese/conf/cli-linux/60-hote-uniquement.yaml /etc/netplan/ && sudo chmod 600 /etc/netplan/60-hote-uniquement.yaml && sudo netplan apply
sudo nmcli connection modify enp0s8 ipv4.ignore-auto-dns no && sudo nmcli connection up enp0s8
ip -4 a show enp0s8          # doit afficher 192.168.56.50
resolvectl dns enp0s8        # doit afficher 192.168.56.10
sudo apt install -y dnsutils smbclient cifs-utils curl tcpdump python3-yaml
ssh-keygen -t ed25519        # puis : ssh-copy-id aisha@srv.glsi.lan
scp -r aisha@srv.glsi.lan:services-reseaux-avances/tp-synthese ~/
# tcpdump sans mot de passe, uniquement pour la preuve de chiffrement :
echo "$USER ALL=(root) NOPASSWD: /usr/bin/tcpdump, /usr/bin/kill" | sudo tee /etc/sudoers.d/smarttech-tcpdump
```

### 7.3 Sur PC-WIN (PowerShell en administrateur)

```powershell
ssh-keygen -t ed25519
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh aisha@192.168.56.10 "cat >> ~/.ssh/authorized_keys"
Set-ExecutionPolicy -Scope Process Bypass -Force
.\scripts\windows\configurer-pc-win.ps1     # partage Direction, SMBv1, pare-feu, NRPT
```

### 7.4 Pour finir

- **Sur srv**, une fois que les deux clés sont dans `authorized_keys`, active la connexion par clé uniquement : `sudo ./scripts/deployer-configs.sh ssh`. Le script refuse de continuer s'il ne trouve aucune clé autorisée.
- **Sur cli-linux**, monte le partage Windows : `sudo ./scripts/cli-linux/monter-direction.sh`.

## 8. Tests

Depuis cli-linux, une seule commande :

```bash
cd ~/tp-synthese && ./tests/run-tests.sh
```

| Bloc | Ce qui est vérifié |
|---|---|
| DHCP | adresse 192.168.56.50 dynamique, DNS 192.168.56.10 et domaine glsi.lan reçus |
| DNS | A (srv, pc-win, cli-linux), PTR (.10, .1, .50), CNAME (fichiers, bureau), résolution système |
| SSH | connexion par clé acceptée, mot de passe refusé (`Permission denied (publickey)`) |
| Ports | 22, 53, 445 ouverts ; 3389 et 6080 par `bureau.glsi.lan` ; 139 fermé ; Kea et Samba n'écoutent pas sur le pont |
| Matrice | **un test par couple (utilisateur, partage)** généré depuis le YAML, y compris les refus attendus, plus [homes] |
| Invité | anonyme et `guest` refusés (liste et partages) |
| Protocole | SMB3 minimum (connexion SMB2.1 refusée), signature obligatoire, `map to guest = Never` |
| Chiffrement | capture tcpdump **avant/après** : un marqueur est lisible en clair sur `projets`, absent sur `direction` ; trames SMB3 chiffrées présentes |
| Windows | `\\pc-win.glsi.lan\Direction` monté par son nom, en SMB 3 |

Le rapport est enregistré dans `tests/resultats/rapport-tests-<date>.txt`. Le script renvoie le code 0 seulement si tous les tests réussissent.

## 9. Démonstration : ajout d'un utilisateur en direct

1. Sur srv, ajoute dans `spec/matrice-droits.yaml` :
   ```yaml
     - nom: awa
       groupes: [glsi]
   ```
2. Toujours sur srv, lance `sudo ./scripts/appliquer_matrice.py`. Seuls les éléments nouveaux sont créés : le compte `awa`, ses groupes, son compte Samba. Tout le reste est affiché `[=]` (déjà conforme).
3. Sur cli-linux, lance `./tests/run-tests.sh`. Les tests de `awa` apparaissent automatiquement : écriture sur projets, refus sur direction, son dossier personnel.

## 10. Remise en état de PC-WIN

```powershell
.\scripts\windows\restaurer-pc-win.ps1
```

Ce script supprime la règle NRPT, la règle de pare-feu, le partage, le dossier, l'utilisateur et le groupe. Il remet aussi le réglage SMBv1 d'origine, enregistré dans `C:\ProgramData\SMARTTECH\etat-initial.json`.

Sur srv et cli-linux, après le TP, supprime aussi la règle sudo temporaire : `sudo rm /etc/sudoers.d/tp-temp`.

## 11. Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|---|---|---|
| `ping` vers Internet échoue, téléchargements bloqués | la VM tentait l'IPv6, non routé par la box | tests en IPv4 (`ping -4`, `curl -4`) ; IPv6 désactivé temporairement |
| `apt` bloqué (« verrou dpkg ») et connexion saturée | `unattended-upgrades` installait des centaines de mises à jour | arrêt propre du service et des minuteurs `apt-daily*` pendant le TP |
| cli-linux et srv portaient le même nom et les mêmes clés SSH | cli-linux est un clone de srv | nouveau nom d'hôte, nouvel `/etc/machine-id`, nouvelles clés d'hôte (`ssh-keygen -A`) |
| `install: groupe invalide : 'bind'` | BIND9 n'était pas installé sur srv | `apt install bind9` |
| cli-linux reçoit l'adresse mais pas le DNS ni le domaine | profil NetworkManager `enp0s8` réglé sur `ignore-auto-dns = yes` (ancien TP) | `nmcli connection modify enp0s8 ipv4.ignore-auto-dns no` |
| écritures SMB qui échouent ou se bloquent, `NT_STATUS_CONNECTION_DISCONNECTED` ; journal : `parse_dfs_path_strict: Hostname srv.glsi.lan is not ours` | Samba 4.23 vérifie que le nom demandé est le sien en le résolvant **depuis srv**, or srv utilise le DNS de la box | noms de srv déclarés dans `/etc/hosts` (fait automatiquement par `deployer-configs.sh samba`) |
| RDP : `X server failed to start`, `Cannot open /dev/tty0` | paquet `xorgxrdp` absent | `deployer-configs.sh xrdp` l'installe |
| RDP : écran noir, `A graphical session is already running!` | GNOME refuse une 2e session du même utilisateur | session XFCE via `~/.xsession` (`conf/xrdp/xsession`) + `dbus-x11` |
| Après reboot : Kea en échec (`enp0s8 is not present`), Samba seulement sur 127.0.0.1 | services lancés avant l'activation de enp0s8 | drop-in systemd `conf/systemd/10-attendre-enp0s8.conf` installé par le script pour Kea, BIND, Samba, noVNC |
| `nslookup bureau.glsi.lan` échoue sous Windows | `nslookup` ignore la NRPT | vérifier avec `Resolve-DnsName` ou `nslookup <nom> 192.168.56.10` |
| Kea : bloc de contrôle absent de la nouvelle configuration | repris de l'ancienne configuration | `control-socket` ajouté dans `conf/kea/kea-dhcp4.conf` |
