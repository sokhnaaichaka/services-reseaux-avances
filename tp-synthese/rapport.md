<div align="center">

<img src="images/logo-esp.png" alt="Logo ESP" width="120">

*Université Cheikh Anta Diop*<br>
***Ecole Supérieur Polytechnique***<br>
**Département Génie informatique**<br>
*Année Universitaire 2026-2027*<br>
**Licence 3 en Génie Logiciel et Système d’Information (L3 GLSI-C)**

### *TP de synthèse – Services Réseaux Avancés*
### *Infrastructure automatisée et portail web intégré*
*PME SMARTTECH (domaine glsi.lan)*

**Étudiantes : Sokhna Aicha KA – Fatou MBAYE**<br>
Enseignant : Dr Keba GUEYE

</div>

---

## Sommaire

1. [Objectif du TP](#1-objectif-du-tp)
2. [Architecture et plan d'adressage](#2-architecture-et-plan-dadressage)
3. [Intégration des services existants](#3-intégration-des-services-existants)
4. [Partage de fichiers SMB et Samba](#4-partage-de-fichiers-smb-et-samba)
5. [Automatisation](#5-automatisation)
6. [Tests automatisés](#6-tests-automatisés)
7. [Problèmes rencontrés et solutions](#7-problèmes-rencontrés-et-solutions)
8. [Sécurité des mots de passe et remise en état](#8-sécurité-des-mots-de-passe-et-remise-en-état)
9. [Conclusion](#9-conclusion)

> **Contenu du dossier :** ce rapport, le dossier `images/` (captures d'écran), et les fichiers du TP : `conf/` (fichiers de configuration), `spec/matrice-droits.yaml` (matrice des droits), `scripts/` (automatisation) et `tests/` (tests automatisés et rapport de tests).

## 1. Objectif du TP

Dans les TP précédents, nous avons installé séparément plusieurs services : DHCP avec Kea, DNS avec BIND9, SSH, le bureau à distance (RDP) et VNC/noVNC. Dans ce TP, ces services doivent fonctionner ensemble pour une petite entreprise fictive, SMARTTECH, dont le domaine interne est `glsi.lan`.

Un nouveau service vient s'y ajouter : le **partage de fichiers**, dans les deux sens. Un dossier partagé sur le PC Windows doit être accessible depuis Linux, et des dossiers partagés sur le serveur Linux (avec Samba) doivent être accessibles depuis Windows.

Le TP demande aussi deux choses :

- **automatiser** les tâches répétitives à partir d'un seul fichier qui décrit qui a accès à quoi (la « matrice des droits ») ;
- **prouver** que tout fonctionne grâce à des tests lancés par une seule commande.

Tous les fichiers de configuration sont enregistrés dans le dépôt Git, sans aucun mot de passe.

## 2. Architecture et plan d'adressage

### 2.1 Schéma

![Schéma de l'architecture SMARTTECH](images/00-schema.png)

Les trois machines communiquent sur un réseau privé VirtualBox appelé **« hôte uniquement »** (192.168.56.0/24). Nous avons désactivé le DHCP intégré de VirtualBox sur ce réseau, pour que Kea soit le seul serveur DHCP. Chaque machine virtuelle a aussi une deuxième carte réseau pour accéder à Internet.

### 2.2 Plan d'adressage

| Machine | Rôle | Carte réseau | Adresse | Comment elle l'obtient | Nom DNS |
|---|---|---|---|---|---|
| PC-WIN | PC Windows 11, partage Direction | hôte uniquement | 192.168.56.1 | fixe (VirtualBox) | pc-win.glsi.lan |
| srv | serveur | enp0s8 | 192.168.56.10 | fixe | srv.glsi.lan (alias : fichiers, bureau) |
| srv | accès Internet | enp0s3 (pont) | adresse donnée par la box | DHCP de la box | — |
| cli-linux | client de test | enp0s8 | 192.168.56.50 | réservation dans Kea | cli-linux.glsi.lan |
| cli-linux | accès Internet | enp0s3 (NAT) | 10.0.2.15 | DHCP de VirtualBox | — |
| autres clients | — | — | 192.168.56.100 à .200 | plage dynamique de Kea | — |

### 2.3 Services et ports

| Service | Logiciel | Port | Accès |
|---|---|---|---|
| DHCP | Kea 3.0.5 (baux enregistrés dans MariaDB) | 67 | carte enp0s8 uniquement |
| DNS | BIND9 | 53 | réseau hôte uniquement |
| SSH | OpenSSH | 22 | par clé uniquement |
| Bureau à distance | xrdp | 3389 | par le nom bureau.glsi.lan |
| Bureau dans le navigateur | noVNC | 6080 | par le nom bureau.glsi.lan |
| Partage de fichiers | Samba | 445 | réseau hôte uniquement |

**Règle absolue du TP :** Kea n'écoute jamais sur la carte en pont (`enp0s3`), qui est reliée au réseau de la box. Nous avons appliqué la même règle à BIND et à Samba. Le script de déploiement et les tests le vérifient.

## 3. Intégration des services existants

Tous les fichiers de configuration se trouvent dans le dossier `conf/` du dépôt. Pour les installer sur le serveur, nous utilisons le script `scripts/deployer-configs.sh`. Pour chaque service, ce script :

1. copie le fichier à sa place (et garde une copie de l'ancien) ;
2. vérifie que le fichier ne contient pas d'erreur, avec l'outil de contrôle du service ;
3. redémarre le service seulement si la vérification a réussi.

### 3.1 DHCP avec Kea

Points importants du fichier `conf/kea/kea-dhcp4.conf` :

- **Interface d'écoute :** `"interfaces": ["enp0s8"]`. Kea ne distribue des adresses que sur le réseau hôte uniquement. S'il écoutait sur la carte en pont, il pourrait distribuer des adresses aux appareils du réseau de la box.
- **Réservation :** l'adresse 192.168.56.50 est réservée à cli-linux, reconnue par son adresse MAC (`08:00:27:71:83:c8`). Elle reçoit donc toujours la même adresse.
- **Informations envoyées aux clients :** le serveur DNS (192.168.56.10) et le nom de domaine (`glsi.lan`). Nous n'envoyons volontairement pas de passerelle : ce réseau ne mène pas à Internet, et cli-linux doit garder son accès Internet par sa carte NAT.
- **Mot de passe de la base :** les baux sont enregistrés dans la base MariaDB, comme au TP DHCP. Le mot de passe de la base n'est pas écrit dans le fichier du dépôt. Le script de déploiement l'ajoute au moment de l'installation, à partir d'un fichier protégé présent seulement sur le serveur. Nous avons aussi changé ce mot de passe, car l'ancien était visible sur une capture d'un TP précédent.

Installation de Kea sur srv :

```
$ sudo bash scripts/deployer-configs.sh kea
== Kea DHCPv4 ==
  Mot de passe MySQL de l'utilisateur kea :
  [OK] /etc/kea/kea-dhcp4.conf
  [OK] kea-dhcp4 -t : configuration valide
  [OK] isc-kea-dhcp4-server actif
  [OK] Kea n'écoute que sur 192.168.56.10:67
```

Ce que cli-linux reçoit de Kea :

```
DHCP4.OPTION : dhcp_server_identifier = 192.168.56.10
DHCP4.OPTION : ip_address = 192.168.56.50
DHCP4.OPTION : domain_name_servers = 192.168.56.10
DHCP4.OPTION : domain_name = glsi.lan
$ resolvectl dns enp0s8; resolvectl domain enp0s8
Link 3 (enp0s8): 192.168.56.10
Link 3 (enp0s8): glsi.lan
```

### 3.2 DNS avec BIND9

Le serveur DNS gère deux zones :

- **la zone directe `glsi.lan`**, qui associe un nom à une adresse : srv (192.168.56.10), pc-win (192.168.56.1) et cli-linux (192.168.56.50). Elle contient aussi deux alias qui pointent vers srv : `fichiers` (pour les partages) et `bureau` (pour le bureau à distance) ;
- **la zone inverse**, qui fait le contraire : elle retrouve le nom à partir de l'adresse.

Les alias donnent un nom simple à chaque service. Si un jour le service est déplacé sur une autre machine, il suffit de changer l'alias, et les utilisateurs gardent le même nom.

BIND n'accepte que les questions venant du réseau hôte uniquement. Pour les noms Internet, il transmet la question à des serveurs DNS publics.

**Côté Windows**, une règle NRPT (`Add-DnsClientNrptRule`) indique à Windows d'envoyer uniquement les noms en `.glsi.lan` vers notre serveur DNS. Les autres noms continuent de passer par la box, et la configuration réseau du PC ne change pas.

![Windows résout les noms glsi.lan grâce à la règle NRPT](images/03-windows-nslookup-nrpt.png)

Remarque : la commande `nslookup bureau.glsi.lan` seule ne fonctionne pas, parce que `nslookup` ne tient pas compte de la règle NRPT : elle interroge directement le DNS de la box. Pour vérifier, il faut utiliser `Resolve-DnsName`, qui se comporte comme les applications, ou indiquer le serveur : `nslookup bureau.glsi.lan 192.168.56.10`.

### 3.3 SSH par clé uniquement

Dans le fichier `conf/ssh/sshd_config`, les connexions par mot de passe sont désactivées (`PasswordAuthentication no`) : seule la connexion par clé est acceptée (`AuthenticationMethods publickey`). La connexion directe en root est aussi interdite. Ces lignes sont placées au début du fichier, parce que SSH garde la première valeur qu'il lit pour chaque réglage. Un autre fichier lu plus loin ne peut donc pas réactiver les mots de passe.

Nous avons créé une paire de clés sur Windows et sur cli-linux, puis copié leurs clés publiques sur srv. Par sécurité, le script de déploiement refuse d'appliquer cette configuration tant qu'aucune clé n'est enregistrée sur srv : sinon, plus personne ne pourrait se connecter.

### 3.4 Bureau à distance (RDP) et noVNC par le nom bureau.glsi.lan

Les deux accès graphiques passent par le nom `bureau.glsi.lan`.

- **RDP** utilise xrdp, installé au TP RDP. Pour que la session s'ouvre, nous avons dû ajouter deux paquets (`xorgxrdp` et `dbus-x11`) et utiliser le bureau XFCE plutôt que GNOME (voir la partie 7).
- **noVNC** permet d'afficher le bureau du serveur dans un navigateur. Il est lancé automatiquement par un service au démarrage. Il relaie la connexion vers la session VNC, qui n'accepte que les connexions venant du serveur lui-même.

![Connexion RDP à bureau.glsi.lan](images/04-rdp-bureau.png)

![noVNC à l'adresse http://bureau.glsi.lan:6080/vnc.html](images/05-novnc-bureau.png)

Le navigateur signale que noVNC n'utilise pas HTTPS. Une amélioration possible serait d'y ajouter un certificat, ou de passer par un tunnel SSH comme au TP VNC.

## 4. Partage de fichiers SMB et Samba

### 4.1 De Windows vers Linux : le partage Direction

Le script `scripts/windows/configurer-pc-win.ps1` prépare le PC Windows :

- **compte et groupe :** il crée un groupe local `SMB-Direction` et un utilisateur local `dirsmb`, membre de ce groupe. Le mot de passe est tapé au clavier au moment de l'exécution : il n'est écrit nulle part ;
- **dossier :** il crée `C:\Partages\Direction` ;
- **droits NTFS** (les droits sur le dossier lui-même) : seuls les administrateurs, le système et le groupe SMB-Direction y ont accès ;
- **droits de partage** (les droits quand on passe par le réseau) : contrôle total pour les administrateurs, modification pour SMB-Direction ;
- **SMBv1**, l'ancienne version du protocole, peu sûre : il vérifie qu'elle est désactivée ;
- **pare-feu :** il n'autorise le partage de fichiers (port 445) que depuis le réseau hôte uniquement.

Quand on accède au dossier par le réseau, Windows vérifie les deux types de droits, et c'est le plus restrictif qui s'applique. Nous avons donc réglé les deux de la même façon.

![Le partage Direction et ses droits de partage](images/06-windows-partage-direction.png)

![Droits NTFS du dossier C:\Partages\Direction](images/07-windows-ntfs-direction.png)

Dans la sortie de la commande `icacls`, `F` signifie contrôle total et `M` modification. `(OI)(CI)` signifie que le droit s'applique aussi aux fichiers et sous-dossiers. Le groupe « Utilisateurs » n'apparaît plus : quand nous avons essayé d'ouvrir le dossier avec notre compte habituel, Windows a refusé l'accès, ce qui montre que les droits sont bien limités.

**Sur cli-linux**, le script `scripts/cli-linux/monter-direction.sh` rend ce partage accessible dans le dossier `/mnt/direction-pcwin`, en utilisant le nom `pc-win.glsi.lan` et non l'adresse IP. La ligne ajoutée au fichier `/etc/fstab` rend ce montage **permanent** : il est refait automatiquement à chaque démarrage.

```
//pc-win.glsi.lan/Direction /mnt/direction-pcwin cifs credentials=/root/.smb-pcwin-direction,vers=3.1.1,...
```

Le nom d'utilisateur et le mot de passe sont rangés dans un fichier séparé (`/root/.smb-pcwin-direction`) que seul l'administrateur peut lire. Ils n'apparaissent donc pas dans `/etc/fstab`.

### 4.2 De Linux vers Windows : Samba sur srv

Samba partage trois espaces : `projets`, `direction`, et un dossier personnel pour chaque utilisateur (`homes`).

| Exigence du TP | Réglage dans smb.conf | En clair |
|---|---|---|
| SMB3 minimum | `server min protocol = SMB3` | les anciennes versions du protocole sont refusées |
| Signature obligatoire | `server signing = mandatory` | chaque échange est signé, pour éviter qu'il soit modifié en route |
| Chiffrement exigé sur direction | `server smb encrypt = required` | les données de direction circulent chiffrées |
| Aucun accès invité | `map to guest = never`, `guest ok = no` | il faut toujours un compte et un mot de passe |
| Samba limité au réseau hôte uniquement | `interfaces = lo enp0s8`, `hosts allow = 192.168.56.0/24` | Samba n'est pas joignable depuis le réseau de la box |

### 4.3 Matrice des droits

| Utilisateur | Groupes | projets | direction | dossier personnel |
|---|---|---|---|---|
| bouki | glsi | lecture et écriture | refusé | le sien uniquement |
| toto | glsi | lecture et écriture | refusé | le sien uniquement |
| dg | glsi, direction | lecture et écriture | lecture et écriture | le sien uniquement |

Les droits sont appliqués à deux endroits :

- **dans Samba :** la liste des utilisateurs autorisés à se connecter à chaque partage, et la liste de ceux qui peuvent y écrire ;
- **sur les dossiers du serveur :** nous utilisons des ACL. Avec les droits Linux classiques, un dossier n'a qu'un seul groupe propriétaire. Les ACL permettent de donner des droits à plusieurs groupes sur le même dossier, et de les transmettre automatiquement aux nouveaux fichiers.

![Accès à \\fichiers.glsi.lan\projets depuis Windows avec le compte bouki](images/08-windows-acces-projets.png)

### 4.4 Preuve du chiffrement : capture avant et après

Pour prouver que le partage `direction` est chiffré, le test procède ainsi :

1. il crée un fichier qui contient une phrase repère unique, par exemple `SMARTTECH-PREUVE-...` ;
2. il envoie ce fichier sur `projets`, puis sur `direction`, pendant que l'outil `tcpdump` enregistre tout ce qui passe sur le réseau ;
3. dans chaque enregistrement, il cherche si la phrase repère est lisible.

Pour être sûr que c'est bien le serveur qui impose le chiffrement, le client est volontairement réglé pour **ne pas** demander de chiffrement.

| Enregistrement | Phrase repère lisible ? | Messages chiffrés trouvés |
|---|---|---|
| avant : envoi sur projets | oui (5 fois) | 0 |
| après : envoi sur direction | non | 20 |

Sur `projets`, le contenu du fichier est lisible dans l'enregistrement : le trafic est signé, mais pas chiffré. Sur `direction`, il n'est plus lisible, et les messages portent la marque des messages chiffrés de SMB3. Les fichiers d'enregistrement ne sont pas mis dans le dépôt, parce qu'ils contiennent l'échange de connexion.

## 5. Automatisation

### 5.1 La matrice des droits : spec/matrice-droits.yaml

Ce fichier est la **seule source** qui décrit les groupes, les utilisateurs et les droits de chacun sur chaque partage (`lecture` ou `ecriture`). Si un utilisateur n'apparaît pas pour un partage, il n'y a pas accès. Pour ajouter un utilisateur, il suffit d'ajouter quelques lignes dans ce fichier.

### 5.2 Le script scripts/appliquer_matrice.py (sur srv)

Ce script lit la matrice, vérifie qu'elle ne contient pas d'erreur, puis il crée ou met à jour, dans l'ordre :

1. les groupes Linux ;
2. les utilisateurs Linux et leurs groupes. Ces comptes ne peuvent pas ouvrir de session sur le serveur : ils servent seulement au partage de fichiers ;
3. les comptes Samba. Le mot de passe de chaque compte est créé au hasard et rangé hors du dépôt, dans un fichier lisible seulement par l'administratrice ;
4. les dossiers partagés et leurs droits (ACL) ;
5. la configuration Samba des partages, qui est ensuite vérifiée puis rechargée.

Le script est **relançable sans erreur ni doublon**. Avant chaque action, il regarde si elle est déjà faite, et il ne fait que ce qui manque. Une deuxième exécution n'apporte donc aucun changement, comme le montre la sortie ci-dessous. Si un utilisateur est retiré du fichier, son compte Samba est désactivé (pas supprimé).

```
$ sudo python3 scripts/appliquer_matrice.py
3 utilisateurs, 2 groupes, 2 partages
== Groupes ==
  [+] groupe glsi créé
  [+] groupe direction créé
== Utilisateurs Linux ==
  [+] utilisateur bouki créé
  [+] bouki : groupes [] -> ['glsi']
  ...
== Comptes Samba ==
  [+] compte Samba bouki créé
  ...
== Dossiers partagés (ACL POSIX) ==
  [+] dossier /srv/samba/projets créé
  ...
Terminé : 16 modification(s), 0 élément(s) déjà conformes.

$ sudo python3 scripts/appliquer_matrice.py | tail -1
Terminé : 0 modification(s), 14 élément(s) déjà conformes.
```

### 5.3 Les scripts PowerShell

- **`configurer-pc-win.ps1`** prépare le partage Direction (voir 4.1). Avant de modifier quoi que ce soit, il enregistre l'état de départ du PC dans un petit fichier.
- **`restaurer-pc-win.ps1`** remet le PC dans son état de départ à partir de ce fichier : il supprime la règle DNS, la règle de pare-feu, le partage, le dossier, l'utilisateur et le groupe.

## 6. Tests automatisés

Une seule commande, lancée depuis cli-linux, vérifie tout le TP :

```
./tests/run-tests.sh
```

Avant de commencer, le script récupère sur srv la matrice des droits et les identifiants des comptes de test, en passant par SSH avec une clé. Si on modifie la matrice sur srv, les tests en tiennent donc compte immédiatement.

Les tests des droits ne sont pas écrits à la main : ils sont **fabriqués à partir de la matrice**. Pour chaque utilisateur et chaque partage, le script vérifie ce qui est prévu : l'écriture si l'utilisateur a le droit d'écrire, et le **refus** s'il n'a pas accès.

| Partie | Ce qui est vérifié |
|---|---|
| DHCP | cli-linux a reçu 192.168.56.50, le DNS 192.168.56.10 et le domaine glsi.lan |
| DNS | les noms, les adresses (zone inverse) et les alias fichiers et bureau |
| SSH | la connexion par clé fonctionne ; la connexion par mot de passe est refusée |
| Ports | les services sont joignables, et Kea et Samba n'écoutent pas sur la carte en pont |
| Matrice | 12 tests fabriqués à partir de la matrice |
| Invité | les accès sans compte sont refusés |
| Protocole | les anciennes versions de SMB sont refusées ; la signature est obligatoire |
| Chiffrement | la capture avant/après (partie 4.4) |
| Windows | le partage Direction est bien monté sur cli-linux, par son nom |

**Résultat : 50 tests sur 50 réussis.**

![Résultat des tests : 50 / 50](images/10-tests-50-sur-50.png)

Rapport de tests complet. Dans les parties 6 et 8, `[OK]` signifie que le **refus attendu** a bien eu lieu.

```
Rapport de tests — TP de synthèse SMARTTECH
Date : 15/12/2026 23:57:43   Machine : cli-linux

=== 0. Prérequis sur cli-linux ===
  [OK]     outils présents

=== 1. DHCP (Kea) ===
  [OK]     adresse 192.168.56.50 reçue par DHCP sur enp0s8
  [OK]     serveur DNS reçu par DHCP
  [OK]     domaine glsi.lan reçu par DHCP

=== 2. DNS (serveur 192.168.56.10) ===
  [OK]     A     srv.glsi.lan
  [OK]     A     pc-win.glsi.lan
  [OK]     A     cli-linux.glsi.lan
  [OK]     PTR   192.168.56.10
  [OK]     PTR   192.168.56.1
  [OK]     PTR   192.168.56.50
  [OK]     CNAME fichiers.glsi.lan
  [OK]     CNAME bureau.glsi.lan
  [OK]     résolution système de bureau.glsi.lan

=== 3. SSH ===
  [OK]     connexion par clé vers aisha@srv.glsi.lan
  [OK]     authentification par mot de passe refusée par le serveur

=== 4. Ports et écoute ===
  [OK]     port 22/tcp (ssh) ouvert sur srv.glsi.lan
  [OK]     port 53/tcp (dns) ouvert sur srv.glsi.lan
  [OK]     port 445/tcp (smb) ouvert sur srv.glsi.lan
  [OK]     RDP  : bureau.glsi.lan:3389 ouvert
  [OK]     noVNC: bureau.glsi.lan:6080 ouvert
  [OK]     noVNC: http://bureau.glsi.lan:6080/vnc.html répond
  [OK]     port 139/tcp (NetBIOS) fermé
  [OK]     Kea n'écoute que sur 192.168.56.10 (pas sur la carte en pont)
  [OK]     Samba n'écoute que sur lo et le réseau hôte uniquement

=== 5. Matrice des droits (tests générés depuis le YAML) ===
  [OK]     bouki -> projets : écriture
  [OK]     bouki -> direction : accès refusé
  [OK]     toto -> projets : écriture
  [OK]     toto -> direction : accès refusé
  [OK]     dg -> projets : écriture
  [OK]     dg -> direction : écriture
  [OK]     bouki -> homes (son dossier) : écriture
  [OK]     bouki -> homes (dossier de toto) : accès refusé
  [OK]     toto -> homes (son dossier) : écriture
  [OK]     toto -> homes (dossier de dg) : accès refusé
  [OK]     dg -> homes (son dossier) : écriture
  [OK]     dg -> homes (dossier de bouki) : accès refusé

=== 6. Accès invité / anonyme ===
  [OK]     liste des partages en anonyme
  [OK]     partage projets en anonyme
  [OK]     partage projets avec le compte guest
  [OK]     partage direction en anonyme

=== 7. Protocole et signature ===
  [OK]     server min protocol = SMB3
  [OK]     server signing obligatoire (mandatory)
  [OK]     map to guest = Never
  [OK]     connexion refusée en SMB2.1 (SMB3 minimum)

=== 8. Chiffrement du partage direction ===
  [OK]     AVANT (projets, non chiffré) : contenu lisible en clair dans la capture (5 occurrence(s))
  [OK]     APRÈS (direction, même client) : contenu ABSENT en clair de la capture
  [OK]     APRÈS : 20 trame(s) SMB3 chiffrée(s) (en-tête TRANSFORM 0xFD 'SMB'), imposées par le serveur

=== 9. Partage Windows Direction monté sur cli-linux ===
  [OK]     /mnt/direction-pcwin accessible
  [OK]     monté depuis //pc-win.glsi.lan/Direction (par le nom)
  [OK]     protocole SMB 3 utilisé

=== Bilan ===
  50 / 50 tests réussis, 0 échec(s).
```

### Démonstration : ajout d'un utilisateur

1. Sur srv, on ajoute dans la matrice un utilisateur, par exemple `awa`, membre du groupe `glsi`.
2. Toujours sur srv, on relance `sudo python3 scripts/appliquer_matrice.py`. Seul ce qui concerne `awa` est créé ; le reste est indiqué comme déjà en place.
3. Sur cli-linux, on relance `./tests/run-tests.sh`. Les tests de `awa` apparaissent automatiquement : écriture sur projets, refus sur direction, et accès à son dossier personnel.

## 7. Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|---|---|---|
| Les téléchargements ne marchaient pas depuis srv | la machine essayait d'utiliser IPv6, que notre box ne gère pas | forcer IPv4 (`ping -4`, `curl -4`) |
| `apt` restait bloqué et la connexion était très lente | les mises à jour automatiques d'Ubuntu tournaient en arrière-plan | arrêt de ces mises à jour pendant le TP |
| srv et cli-linux avaient le même nom et les mêmes clés SSH | cli-linux est une copie (clone) de srv | nouveau nom, nouvel identifiant de machine et nouvelles clés pour cli-linux |
| Erreur `groupe invalide : 'bind'` | BIND9 n'était pas installé sur srv | installation de BIND9 |
| cli-linux recevait son adresse, mais pas le DNS | un ancien réglage lui faisait ignorer le DNS envoyé par le DHCP | `nmcli connection modify enp0s8 ipv4.ignore-auto-dns no` |
| L'écriture sur les partages Samba échouait ; journal : `Hostname srv.glsi.lan is not ours` | Samba vérifie que le nom demandé est bien le sien, mais srv ne connaissait pas son propre nom en `glsi.lan` | ajout des noms de srv dans `/etc/hosts` (fait par le script de déploiement) |
| `nslookup` ne trouvait pas les noms sous Windows | `nslookup` ne tient pas compte de la règle NRPT | vérification avec `Resolve-DnsName` |
| La session RDP se fermait aussitôt | le paquet `xorgxrdp`, nécessaire à xrdp, manquait | installation de `xorgxrdp` |
| La session RDP restait noire | GNOME refuse d'ouvrir une deuxième session pour le même utilisateur | utilisation du bureau XFCE pour les sessions RDP, et installation de `dbus-x11` |
| Après un redémarrage de srv, Kea ne démarrait pas et Samba n'écoutait plus sur le réseau | ces services démarraient avant que la carte `enp0s8` soit prête | un petit fichier de réglage les fait attendre que la carte ait son adresse ; vérifié par un nouveau redémarrage |

## 8. Sécurité des mots de passe et remise en état

**Aucun mot de passe** ne figure dans le dépôt, sur les captures ou dans ce rapport. Voici où ils sont rangés :

| Mot de passe | Où | Qui peut le lire |
|---|---|---|
| base de données de Kea | `/etc/kea/kea-db.pass` sur srv | root et le service Kea |
| comptes Samba de test | `~/.smarttech/creds/` sur srv | l'administratrice uniquement |
| montage de Direction | `/root/.smb-pcwin-direction` sur cli-linux | root uniquement |
| compte Windows dirsmb | tapé au clavier, jamais enregistré | — |

Le fichier `.gitignore` empêche aussi d'ajouter par erreur ces fichiers ou les captures réseau au dépôt.

**Remise en état du PC Windows :** le script `restaurer-pc-win.ps1` défait tout ce que le TP a modifié sur le PC. Sur srv et cli-linux, nous retirons aussi les autorisations temporaires données pendant le TP, et nous réactivons les mises à jour automatiques.

## 9. Conclusion

L'objectif de ce TP était de faire fonctionner ensemble des services que nous avions installés séparément, autour d'un nouveau service, le partage de fichiers, puis d'automatiser leur gestion et de prouver qu'ils fonctionnent.

**Faire fonctionner les services ensemble.** Chaque service s'appuie maintenant sur les autres. Kea donne à cli-linux son adresse, mais aussi l'adresse du serveur DNS. Le DNS permet ensuite d'accéder à chaque service par un nom plutôt que par une adresse : `bureau.glsi.lan` pour le bureau à distance et noVNC, `fichiers.glsi.lan` et `pc-win.glsi.lan` pour les partages. Windows utilise lui aussi ces noms grâce à la règle NRPT, et l'administration des machines se fait par SSH avec des clés.

**Partager des fichiers de façon sûre.** Le partage fonctionne dans les deux sens : Windows partage le dossier Direction avec Linux, et Samba partage des dossiers avec Windows. Chaque utilisateur n'a accès qu'à ce que la matrice des droits lui accorde. Les échanges utilisent au minimum SMB3 et sont signés, les accès sans compte sont refusés, et les données du partage `direction` circulent chiffrées. La capture réseau le montre : le contenu d'un fichier est lisible sur `projets`, et illisible sur `direction`.

**Automatiser et prouver.** Les droits sont décrits dans un seul fichier, la matrice des droits. Un script l'applique, et peut être relancé sans erreur ni doublon. Les tests, fabriqués à partir de cette même matrice, vérifient tout le TP en une seule commande. Ajouter un utilisateur ne demande donc qu'une modification de la matrice et deux commandes.

Enfin, ce TP nous a appris que des services qui marchent chacun de leur côté ne marchent pas forcément ensemble. Certains problèmes ne sont apparus qu'une fois les services réunis, par exemple Samba qui ne reconnaissait pas son propre nom, ou après un redémarrage, quand certains services démarraient avant que le réseau soit prêt. Ce sont les tests et le redémarrage de vérification qui nous ont permis de les trouver et de les corriger.
