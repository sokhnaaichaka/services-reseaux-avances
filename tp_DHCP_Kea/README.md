# TP — Déploiement d’un serveur DHCPv4 avec Kea

<p align="center">
<b>Université Cheikh Anta Diop de Dakar (UCAD)</b><br>
<b>École supérieure polytechnique (ESP)</b><br>
<b>Département Génie informatique</b><br><br>
<b>Licence 3 — Génie logiciel et systèmes d’information (L3 GLSI)</b><br>
<b>Année universitaire : 2026–2027</b><br><br>
<b>Étudiante : Sokhna Aicha KA</b><br>
<b>Module : Services Réseaux Avancés</b><br>
<b>Encadrant : Dr Kéba GUEYE</b>
</p>

---

> **État du travail : TP réalisé et vérifié.** Le serveur Kea DHCPv4 3.0.5 fonctionne sur le réseau interne `dhcp-lan`. Le client `client-dhcp1` reçoit l’adresse réservée `192.168.10.100/24`. Une capture Wireshark enregistrée sous `Capture_DHCP_DORA.pcapng` montre les quatre messages Discover, Offer, Request et ACK. Les baux sont stockés dans MariaDB/MySQL et la commande REST `lease4-get-all` retourne le bail du client.

## Sommaire

1. [Objectifs du TP](#1-objectifs-du-tp)
2. [Environnement de travail et topologie](#2-environnement-de-travail-et-topologie)
3. [Paramètres réseau retenus](#3-paramètres-réseau-retenus)
4. [Installation et configuration du serveur Kea](#4-installation-et-configuration-du-serveur-kea)
5. [Création et configuration du client DHCP](#5-création-et-configuration-du-client-dhcp)
6. [Attribution d’adresse et vérification du bail](#6-attribution-dadresse-et-vérification-du-bail)
7. [Réservation DHCP par adresse MAC](#7-réservation-dhcp-par-adresse-mac)
8. [Observation du trafic DHCP avec Wireshark](#8-observation-du-trafic-dhcp-avec-wireshark)
9. [Backend MariaDB/MySQL et API REST](#9-backend-mariadbmysql-et-api-rest)
10. [Difficultés rencontrées et solutions appliquées](#10-difficultés-rencontrées-et-solutions-appliquées)
11. [Bilan des résultats](#11-bilan-des-résultats)
12. [Bilan final](#12-bilan-final)
13. [Commandes et extraits de configuration](#13-commandes-et-extraits-de-configuration)
14. [Conclusion](#14-conclusion)

---

## 1. Objectifs du TP

Le travail consiste à déployer un serveur DHCPv4 avec Kea dans un réseau interne VirtualBox. Le serveur doit distribuer automatiquement des paramètres IPv4, gérer une plage d’adresses, réserver une adresse à un client identifié par son adresse MAC, puis permettre l’observation des échanges DHCP.

La dernière partie du TP demande de remplacer le stockage des baux par un backend MySQL et d’interroger les baux actifs avec l’API REST de `kea-ctrl-agent` au moyen de la commande `lease4-get-all`.

Les objectifs opérationnels étaient donc :

- installer et configurer `kea-dhcp4-server` ;
- définir le sous-réseau, la plage d’adresses et les options réseau ;
- attribuer une adresse fixe à l’interface réseau du serveur ;
- connecter un client au réseau interne et obtenir une adresse par DHCP ;
- associer une adresse IP à l’adresse MAC du client ;
- observer le trafic DHCP avec Wireshark et le filtre `dhcp` ;
- stocker les baux dans MariaDB/MySQL ;
- mettre en place l’API REST et vérifier les baux avec `lease4-get-all`.

## 2. Environnement de travail et topologie

Le serveur et le client ont été réalisés sous Oracle VirtualBox sur un hôte Windows.

| Machine | Rôle | Système | Réseau |
|---|---|---|---|
| `aisha-VM` / `UbuntuVM` | Serveur DHCP Kea et serveur MariaDB | Ubuntu 26.04.1 LTS | Adaptateur 1 NAT ; adaptateur 2 réseau interne `dhcp-lan` |
| `client-dhcp1` | Client DHCPv4 | Ubuntu (clone de la VM serveur) | Adaptateur 1 NAT ; adaptateur 2 réseau interne `dhcp-lan` |

Le clonage du client a été effectué en **clonage intégral**, avec génération de nouvelles adresses MAC pour les interfaces réseau. L’adaptateur interne du client est relié au même réseau VirtualBox `dhcp-lan` que l’interface `enp0s8` du serveur.

### 2.1. Schéma logique

```text
                         Hôte Windows
                              |
                         VirtualBox
                              |
             Réseau interne VirtualBox : dhcp-lan
                    192.168.10.0/24
                              |
              +---------------+---------------+
              |                               |
       Serveur Ubuntu                   Client Ubuntu
         aisha-VM                       client-dhcp1
         enp0s8                         enp0s8
      192.168.10.1/24               08:00:27:71:83:C8
              |                               |
          Kea DHCPv4  -------------------->  DHCP
          UDP 67/68                      192.168.10.100/24

   Un second adaptateur NAT est conservé sur chaque VM pour l’accès réseau externe.
```

## 3. Paramètres réseau retenus

| Paramètre | Valeur |
|---|---|
| Réseau DHCP | `192.168.10.0/24` |
| Interface du serveur sur le réseau interne | `enp0s8` |
| Adresse IPv4 du serveur | `192.168.10.1/24` |
| Interface du client sur le réseau interne | `enp0s8` |
| Plage dynamique | `192.168.10.100 – 192.168.10.200` |
| Passerelle distribuée | `192.168.10.1` |
| Serveurs DNS | `1.1.1.1`, `8.8.8.8` |
| Domaine distribué | `glsi.local` |
| Durée du bail | `3600` secondes |
| Renouvellement (`renew-timer`) | `900` secondes |
| Reliaison (`rebind-timer`) | `1800` secondes |
| MAC du client réservé | `08:00:27:71:83:C8` |
| Adresse configurée pour la réservation | `192.168.10.100` |

Les premières captures montrent les valeurs du sous-réseau, du pool, de la passerelle, des DNS et du domaine :

![Pool d’adresses DHCP](images/03-pool-dhcp.png)

![Passerelle et serveurs DNS](images/04-passerelle-et-dns.png)

![Nom de domaine distribué](images/05-nom-de-domaine-glsi-local.png)

## 4. Installation et configuration du serveur Kea

### 4.1. Installation initiale

Les paquets Ubuntu suivants ont été installés initialement :

```bash
sudo apt install kea-dhcp4-server kea-admin mariadb-server -y
```

La première version installée par les dépôts Ubuntu était Kea **3.0.3**. Le service DHCPv4 a ensuite été démarré et sa configuration a été adaptée dans `/etc/kea/kea-dhcp4.conf`.

### 4.2. Configuration de l’interface du serveur

Le serveur possède deux interfaces VirtualBox :

- `enp0s3`, reliée au NAT, avec l’adresse observée `10.0.2.15/24` ;
- `enp0s8`, reliée au réseau interne `dhcp-lan`.

Au départ, `enp0s8` était active mais ne possédait pas d’adresse IPv4. Kea pouvait démarrer, mais signalait qu’il ne pouvait pas ouvrir de socket DHCP sur cette interface. Une première attribution temporaire de l’adresse n’a pas persisté après l’arrêt de la VM.

Le profil NetworkManager associé à `enp0s8` (`Connexion filaire 1`) a finalement été configuré en IPv4 manuel avec `192.168.10.1/24`. La vérification `ip -br address` a ensuite confirmé l’adresse attendue sur `enp0s8`.

![Adresse fixe du serveur sur enp0s8](images/06-adresse-fixe-serveur.png)

### 4.3. Paramètres principaux de Kea

Le fichier `/etc/kea/kea-dhcp4.conf` a été configuré pour écouter sur `enp0s8`, desservir le sous-réseau `192.168.10.0/24` et distribuer la plage `192.168.10.100–192.168.10.200`.

Les paramètres réseau appliqués sont ceux du tableau précédent. Le backend a d’abord été `memfile`, puis a été basculé vers `mysql` après installation des paquets ISC Kea 3.0.5 et configuration du hook MySQL. Le backend final est confirmé par les journaux du serveur et par la présence du bail dans la table `kea.lease4`.

Le fichier d’origine contenait également des réservations d’exemple du réseau documentaire `192.0.2.0/24`. Elles ne correspondaient pas au sous-réseau du TP `192.168.10.0/24`. Kea a d’abord refusé de démarrer avec le message indiquant qu’une réservation `192.0.2.201` n’appartenait pas au sous-réseau configuré. Les exemples ont été retirés de la liste, puis la réservation réelle du client a été ajoutée.

Après correction de l’adresse IPv4 de `enp0s8` et nettoyage des réservations d’exemple, le service Kea a affiché l’état `active (running)` et les journaux ont confirmé le chargement du sous-réseau et le démarrage du serveur.

![Démarrage initial de Kea avec le backend memfile, avant la migration MySQL](images/07-kea-demarrage-initial-memfile.png)

Le test final de configuration a reconnu les hooks MySQL et `lease_cmds` sans erreur de syntaxe. Le démarrage final a ensuite confirmé le backend MySQL.

![Validation de la configuration et chargement des hooks](images/28-validation-configuration-hooks.png)

![Kea 3.0.5 actif avec le backend MySQL](images/29-kea-actif-backend-mysql.png)

## 5. Création et configuration du client DHCP

Une deuxième machine virtuelle, nommée `client-dhcp1`, a été créée par clonage intégral de la machine Ubuntu. La politique de clonage a généré de nouvelles adresses MAC pour les interfaces réseau.

Les deux adaptateurs du client ont été vérifiés :

- **Adaptateur 1 : NAT**, pour la connectivité externe ;
- **Adaptateur 2 : réseau interne `dhcp-lan`**, câble virtuel connecté.

L’adresse MAC de l’interface interne du client est `08:00:27:71:83:C8`.

![Adaptateur 2 du client relié à dhcp-lan](images/08-client-adaptateur-reseau-interne.png)

![Adaptateur 1 du client en NAT](images/09-client-adaptateur-nat.png)

Le client n’avait pas la commande `dhclient` disponible. La demande DHCP a donc été déclenchée avec NetworkManager, en activant le profil de connexion associé à `enp0s8` :

```bash
sudo nmcli connection up "Connexion filaire 1"
```

## 6. Attribution d’adresse et vérification du bail

Après activation de la connexion du client, la commande `ip -br address` a montré l’adresse IPv4 `192.168.10.100/24` sur `enp0s8`.

Le serveur utilisait alors le backend `memfile`. Le fichier CSV a été consulté avec :

```bash
sudo cat /var/lib/kea/kea-leases4.csv
```

Une ligne de bail correspondait au client :

- adresse IPv4 : `192.168.10.100` ;
- adresse MAC : `08:00:27:71:83:C8` ;
- durée du bail : `3600` secondes.

![Adresse attribuée au client après activation de la connexion](images/11-attribution-initiale-client.png)

![Bail enregistré dans le fichier CSV de Kea](images/12-bail-initial-memfile-csv.png)

## 7. Réservation DHCP par adresse MAC

Une réservation a été ajoutée dans la section `reservations` du sous-réseau. Elle associe l’adresse MAC du client à l’adresse IPv4 `192.168.10.100`, avec le nom d’hôte `client-dhcp1`.

Extrait représentatif de la configuration :

```json
"reservations": [
  {
    "hw-address": "08:00:27:71:83:C8",
    "ip-address": "192.168.10.100",
    "hostname": "client-dhcp1"
  }
]
```

Après redémarrage du service Kea, la connexion du client a été désactivée puis réactivée avec `nmcli`. Le client a de nouveau affiché `192.168.10.100/24` sur `enp0s8`.

La vérification finale a été réalisée après une nouvelle activation de la connexion du client. La commande `ip -4 address show enp0s8` a confirmé `192.168.10.100/24`. La MAC de l’interface, vérifiée avec `ip link show enp0s8`, est bien `08:00:27:71:83:C8`, identique à celle déclarée dans la réservation Kea. La réservation a donc été vérifiée après reconnexion.

![Réservation MAC configurée dans le fichier Kea](images/34-reservation-mac-configuration.png)

![Adresse conservée après reconnexion du client](images/11-attribution-initiale-client.png)

La vérification finale a confirmé la MAC de l’interface `enp0s8` (`08:00:27:71:83:C8`) puis l’adresse réservée `192.168.10.100/24` reçue par le client.

![Adresse MAC de l’interface cliente](images/35-mac-interface-client.png)

![Réservation MAC déclarée dans kea-dhcp4.conf](images/34-reservation-mac-configuration.png)

![Adresse IP réservée vérifiée sur le client](images/36-adresse-ip-reservation-verifiee.png)

## 8. Observation du trafic DHCP avec Wireshark

Wireshark a été utilisé sur le client `client-dhcp1`, sur l’interface interne `enp0s8`. Le filtre d’affichage appliqué était `dhcp` (le filtre `bootp` peut également être rencontré dans des supports plus anciens).

Une première capture de renouvellement ne montrait que DHCP Request et DHCP ACK, car le client possédait déjà un bail. Pour obtenir une attribution initiale complète, la connexion du client a été désactivée, le fichier de bail NetworkManager associé à `enp0s8` a été supprimé, puis une nouvelle capture a été lancée avant la réactivation de la connexion.

La capture finale, enregistrée sous **`Capture_DHCP_DORA.pcapng`**, montre les quatre messages dans l’ordre :

1. **DHCP Discover** : le client recherche un serveur DHCP (`0.0.0.0` vers `255.255.255.255`) ;
2. **DHCP Offer** : le serveur `192.168.10.1` propose une adresse au client ;
3. **DHCP Request** : le client demande l’adresse proposée ;
4. **DHCP ACK** : le serveur confirme l’attribution de `192.168.10.100`.

Cette capture constitue la preuve du cycle DORA complet. Le fichier `.pcapng` doit être conservé avec les pièces du TP et ajouté au dossier de captures du dépôt.

![Capture Wireshark montrant Discover, Offer, Request et ACK](images/33-wireshark-dora-complet.png)

**Note sur le fichier brut :** le fichier `Capture_DHCP_DORA.pcapng` a été enregistré dans Wireshark sur la VM cliente. Il n’a pas été transféré vers le poste Windows pendant cette séance ; cette archive contient donc la capture d’écran de preuve, et non le fichier `.pcapng` lui-même.

## 9. Backend MariaDB/MySQL et API REST

### 9.1. Installation et initialisation de la base

MariaDB a été installé sur le serveur `aisha-VM`. La base `kea` et l’utilisateur `kea` ont été préparés, puis le schéma Kea a été initialisé avec `kea-admin db-init`. Le mot de passe de la base n’est pas reproduit dans ce rapport.

![Service MariaDB actif](images/14-mariadb-service-actif.png)

![Création de la base et attribution des droits, secret masqué](images/15-creation-base-utilisateur-droits.png)

![Initialisation du schéma Kea](images/16-initialisation-schema-kea.png)

### 9.2. Migration vers les paquets ISC Kea 3.0.5

La première installation Ubuntu ne disposait pas du module MySQL nécessaire. Le dépôt ISC Kea 3.0 a été utilisé pour installer les paquets ISC en version **3.0.5**, dont `isc-kea-mysql`, `isc-kea-dhcp4-server` et `isc-kea-admin`. La bibliothèque MySQL est présente à l’emplacement :

![Migration vers les paquets ISC Kea](images/18-migration-paquets-isc.png)

![Paquets ISC Kea 3.0.5 installés](images/19-paquets-isc-kea-installes.png)


```text
/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_mysql.so
```

Le hook MySQL a été déclaré dans `hooks-libraries`. Le fichier de configuration a également été complété avec le hook `libdhcp_lease_cmds.so`, nécessaire à la commande de gestion des baux `lease4-get-all`.

![Chemin de la bibliothèque du hook MySQL](images/20-chemin-hook-mysql.png)

### 9.3. Configuration du backend MySQL

Le bloc `lease-database` a été configuré avec le type `mysql`, la base `kea`, l’utilisateur `kea`, le port `3306` et l’hôte `127.0.0.1`. L’utilisation de `127.0.0.1` en TCP a permis d’éviter le refus AppArmor rencontré lors de la connexion au socket Unix MariaDB sous `localhost`.

Le journal du noyau avait d’abord montré un refus AppArmor sur le socket `/run/mysqld/mysqld.sock`. Le passage à `127.0.0.1` a permis d’utiliser TCP plutôt que ce socket Unix.

![Refus AppArmor observé sur le socket MariaDB](images/27-app-armor-refus-socket-mariadb.png)

Extrait représentatif, sans secret :

```json
"lease-database": {
  "type": "mysql",
  "name": "kea",
  "user": "kea",
  "password": "<SECRET_LOCAL_NON_PUBLIE>",
  "host": "127.0.0.1",
  "port": 3306
}
```

Le test de configuration a été exécuté sous l’utilisateur système `_kea` :

```bash
sudo -u _kea kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
```

Après correction d’une virgule superflue dans la configuration, le test n’a plus signalé l’avertissement `Extraneous comma`. Le service a ensuite été redémarré avec succès : `isc-kea-dhcp4-server` affichait `active (running)`. Les journaux ont confirmé l’ouverture de la base MySQL avec `host=127.0.0.1` et l’enregistrement du backend `mysql`.

![Test de configuration Kea sans erreur de syntaxe bloquante](images/28-validation-configuration-hooks.png)

![Service Kea actif et connecté à MySQL](images/29-kea-actif-backend-mysql.png)

### 9.4. Vérification du bail dans MariaDB

Après que `client-dhcp1` a obtenu son adresse, la table `kea.lease4` a été interrogée. La structure de la table a été vérifiée avec `DESCRIBE kea.lease4`, puis le bail a été extrait avec :

```bash
sudo mysql -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, valid_lifetime, expire, hostname FROM kea.lease4;"
```

Le résultat observé contenait le bail suivant :

| Champ | Valeur observée |
|---|---|
| Adresse IPv4 | `192.168.10.100` |
| Adresse MAC | `0800277183C8` |
| Durée du bail | `3600` secondes |
| Nom d’hôte | `client-dhcp1` |

Cette ligne confirme que le bail est effectivement écrit dans la base MySQL/MariaDB, et non uniquement dans le fichier `memfile`.

![Résultat SQL montrant le bail de client-dhcp1 dans kea.lease4](images/30-bail-enregistre-mariadb.png)

### 9.5. Installation et démarrage de l’agent REST

L’agent de contrôle a été installé avec :

```bash
sudo apt install isc-kea-ctrl-agent
```

La configuration `/etc/kea/kea-ctrl-agent.conf` indiquait l’écoute HTTP sur `127.0.0.1:8000` et l’authentification de base avec l’utilisateur `kea-api`. Le démarrage a d’abord échoué parce que le fichier `/etc/kea/kea-api-password` n’existait pas. Après création du fichier de mot de passe et définition des permissions `root:_kea` avec le mode `640`, le service `isc-kea-ctrl-agent` est passé à `active (running)`.

Les journaux ont confirmé :

- le service HTTP lié à `127.0.0.1`, port `8000` ;
- le démarrage de Kea Control Agent 3.0.5.

![Agent REST actif sur 127.0.0.1:8000](images/31-agent-rest-actif.png)

### 9.6. Interrogation des baux par l’API REST

La commande `lease4-get-all` a été envoyée à l’agent REST avec l’authentification `kea-api`. La réponse JSON a retourné :

```json
"result": 0,
"text": "1 IPv4 lease(s) found."
```

Le bail retourné par l’API correspondait à :

- `hostname` : `client-dhcp1` ;
- `hw-address` : `08:00:27:71:83:C8` ;
- `ip-address` : `192.168.10.100` ;
- `valid-lft` : `3600`.

La réponse de l’API est cohérente avec la ligne vérifiée directement dans `kea.lease4`. Le point de vérification du TP est donc satisfait : l’API REST retourne le bail enregistré dans le backend MySQL.

![Réponse de l’API REST lease4-get-all avec result 0](images/32-api-lease4-get-all.png)

La commande utilisée (mot de passe à remplacer localement et à ne jamais publier) était de la forme :

```bash
curl -s -u kea-api:MOT_DE_PASSE_API -X POST \
  -H "Content-Type: application/json" \
  -d '{ "command": "lease4-get-all", "service": ["dhcp4"] }' \
  http://127.0.0.1:8000/ | python3 -m json.tool
```

## 10. Difficultés rencontrées et solutions appliquées

### 10.1. Réservations d’exemple incompatibles avec le sous-réseau

Le fichier de configuration fourni par défaut contenait plusieurs réservations d’exemple utilisant des adresses `192.0.2.x`. Le sous-réseau réel du TP étant `192.168.10.0/24`, Kea a refusé la configuration en signalant notamment que la réservation `192.0.2.201` n’appartenait pas au sous-réseau.

**Solution appliquée :** sauvegarde du fichier, suppression des réservations d’exemple incompatibles, puis ajout de la réservation réelle du client.

### 10.2. Interface serveur sans adresse IPv4

L’interface `enp0s8` était active mais sans adresse IPv4. Kea démarrait, mais ne pouvait pas ouvrir de socket DHCP utilisable sur cette interface.

**Solution appliquée :** attribution de `192.168.10.1/24`, puis configuration persistante du profil NetworkManager associé à `enp0s8`. Après cette opération, Kea a pu démarrer et écouter sur l’interface du réseau interne.

### 10.3. Absence de la commande `dhclient` sur le client

La commande `dhclient` n’était pas disponible sur le client Ubuntu.

**Solution appliquée :** utilisation du profil NetworkManager `Connexion filaire 1` avec `nmcli connection up` pour activer l’interface et demander une configuration IPv4.

### 10.4. Droits de capture Wireshark

Après installation de Wireshark, l’utilisateur n’était pas autorisé à capturer les paquets locaux. Le groupe `wireshark` et le paquet `virtualbox-guest-x11` ont été configurés ; une reconnexion/redémarrage a ensuite permis de sélectionner l’interface `enp0s8` et de lancer une capture.

### 10.5. Blocage AppArmor sur le fichier de verrouillage Kea

Le service Kea échouait avec des messages `Permission denied` concernant `/run/kea/logger_lockfile`. Les permissions Unix du répertoire étaient correctes et un test `touch` exécuté sous `_kea` réussissait. Les journaux du noyau ont ensuite montré des refus AppArmor (`DENIED`, opération `mknod`) associés au profil `kea-dhcp4`.

**Solution appliquée :** ajout d’une règle locale dans `/etc/apparmor.d/local/usr.sbin.kea-dhcp4` autorisant l’accès nécessaire au répertoire `/run/kea`, puis rechargement du profil avec `apparmor_parser`. Cette correction a supprimé les refus relatifs à `logger_lockfile`.

![Journal du noyau montrant le refus AppArmor sur logger_lockfile](images/26-app-armor-refus-lockfile.png)

### 10.6. Accès à MariaDB et choix de TCP

Après correction du verrouillage, les journaux AppArmor ont révélé un refus de connexion au socket Unix `/run/mysqld/mysqld.sock` lorsque Kea utilisait `localhost`.

**Solution appliquée :** modification du paramètre `host` dans `lease-database`, de `localhost` vers `127.0.0.1`, afin d’utiliser TCP sur le port `3306`. Les journaux Kea ont ensuite confirmé l’ouverture de la base MySQL sur `127.0.0.1` et le backend `mysql`.

### 10.7. Avertissement de virgule dans le fichier JSON

Le test de configuration signalait `Extraneous comma` à la ligne 408/411 du bloc de journalisation. La virgule après le paramètre `pattern` a été retirée, car le paramètre suivant (`flush`) était commenté. Le test `kea-dhcp4 -t` a ensuite été exécuté sans cet avertissement.

### 10.8. Démarrage de l’agent de contrôle REST

Le premier démarrage de `isc-kea-ctrl-agent` a échoué parce que le fichier de mot de passe indiqué dans `kea-ctrl-agent.conf`, `/etc/kea/kea-api-password`, était absent.

**Solution appliquée :** création du fichier, définition de son propriétaire à `root:_kea` et des permissions à `640`, puis redémarrage du service. L’agent a ensuite affiché `active (running)` et a écouté sur `127.0.0.1:8000`.

### 10.9. Obtention d’une capture DORA complète

Les premières captures Wireshark ne montraient que Request et ACK, car le client conservait des informations de bail. Une première vérification du répertoire n’a pas permis de l’afficher. Une recherche ciblée avec `find /var/lib` a ensuite localisé les fichiers de bail NetworkManager, dont celui associé à `enp0s8` : `internal-ed12db4c-e2a5-37b2-aa84-14656c24cc83-enp0s8.lease`. Après désactivation de la connexion et suppression du seul fichier de bail correspondant à `enp0s8`, une nouvelle capture a été lancée avant la réactivation de la connexion.

**Résultat :** Wireshark a affiché les quatre paquets DHCP Discover, Offer, Request et ACK. La capture a été enregistrée sous `Capture_DHCP_DORA.pcapng`.

## 11. Bilan des résultats

| Exigence / manipulation | Résultat observé | État |
|---|---|---|
| Installation de Kea DHCPv4 | Migration vers ISC Kea 3.0.5 | Réalisé |
| Configuration du sous-réseau et du pool | `192.168.10.0/24`, pool `.100–.200` | Réalisé |
| Adresse fixe du serveur | `192.168.10.1/24` sur `enp0s8` | Réalisé et vérifié |
| Attribution IPv4 au client | `192.168.10.100/24` | Réalisé et vérifié |
| Réservation par MAC | `08:00:27:71:83:C8` associée à `.100` | Réalisé et vérifié après reconnexion |
| Cycle DORA avec Wireshark | Discover, Offer, Request et ACK visibles | Réalisé ; fichier `.pcapng` enregistré |
| Base MariaDB `kea` | Base et utilisateur créés, schéma initialisé | Réalisé |
| Backend MySQL Kea | Journaux confirmant le backend `mysql` et connexion sur `127.0.0.1` | Réalisé et vérifié |
| Bail dans `kea.lease4` | `192.168.10.100`, MAC `0800277183C8`, hôte `client-dhcp1` | Réalisé et vérifié |
| Agent REST | `active (running)`, écoute sur `127.0.0.1:8000` | Réalisé et vérifié |
| API `lease4-get-all` | `result: 0`, un bail IPv4 retourné | Réalisé et vérifié |

## 12. Bilan final

Les cinq manipulations principales du support de cours ont été réalisées : installation et configuration du serveur Kea avec pool et réservation MAC ; validation de la configuration et redémarrage du service ; observation du cycle DORA ; vérification de l’adresse réservée ; basculement du backend vers MySQL et interrogation des baux par l’API REST.

Les preuves disponibles sont les sorties de `systemctl status`, le test de configuration Kea, la capture Wireshark `Capture_DHCP_DORA.pcapng`, la requête SQL sur `kea.lease4` et la réponse JSON de `lease4-get-all`.

## 13. Commandes et extraits de configuration

### 13.1. Vérification du service DHCP

Le nom de l’unité dépend des paquets installés : `kea-dhcp4-server` pour les paquets Ubuntu initiaux, puis `isc-kea-dhcp4-server` après migration vers les paquets ISC.

```bash
sudo systemctl status isc-kea-dhcp4-server --no-pager
sudo journalctl -u isc-kea-dhcp4-server -n 50 --no-pager
```

### 13.2. Vérification du bail dans MariaDB/MySQL

```bash
sudo mysql -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, valid_lifetime, expire, hostname FROM kea.lease4;"
```

### 13.3. Extrait de la réservation MAC

```json
{
  "hw-address": "08:00:27:71:83:C8",
  "ip-address": "192.168.10.100",
  "hostname": "client-dhcp1"
}
```

### 13.4. Bloc de stockage MySQL utilisé

Le bloc suivant représente la configuration finale, avec un secret masqué :

```json
"lease-database": {
  "type": "mysql",
  "name": "kea",
  "user": "kea",
  "password": "<SECRET_LOCAL_NON_PUBLIE>",
  "host": "127.0.0.1",
  "port": 3306
}
```

Le hook tenté était :

```json
"hooks-libraries": [
  {
    "library": "/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_mysql.so"
  }
]
```

### 13.5. Requête REST utilisée

La requête suivante a retourné `result: 0` et le bail du client. Le mot de passe est à remplacer localement ; ne jamais le publier :

```bash
curl -s -u kea-api:MOT_DE_PASSE_API -X POST \
  -H "Content-Type: application/json" \
  -d '{ "command": "lease4-get-all", "service": ["dhcp4"] }' \
  http://127.0.0.1:8000/ | python3 -m json.tool
```

### 13.6. Sécurité du dépôt GitHub

Les mots de passe utilisés pendant les essais ne sont pas inclus dans ce rapport ni dans les captures publiées. Ne jamais déposer dans GitHub :

- un fichier `kea-dhcp4.conf` contenant un mot de passe MySQL réel ;
- des exports SQL ou scripts contenant des identifiants ;
- des fichiers de configuration système bruts ;
- des captures laissant apparaître des secrets.

Les trois captures contenant des mots de passe ont été masquées avant leur inclusion dans `images/`. Le mot de passe utilisé pendant la séance doit être remplacé s’il reste actif et a été réutilisé ailleurs.

## 14. Conclusion

Ce TP a permis de déployer et de valider un serveur DHCPv4 avec ISC Kea 3.0.5 dans un réseau interne VirtualBox. Le serveur `aisha-VM` écoute sur `enp0s8` avec l’adresse `192.168.10.1/24`, tandis que le client `client-dhcp1` utilise l’interface interne `enp0s8` et l’adresse MAC `08:00:27:71:83:C8`. Kea lui attribue l’adresse réservée `192.168.10.100/24`.

Le cycle DORA complet a été observé dans Wireshark et enregistré dans `Capture_DHCP_DORA.pcapng`. La réservation MAC a été contrôlée dans le fichier de configuration puis vérifiée après reconnexion du client. Le backend de baux a été basculé vers MariaDB/MySQL : les journaux confirment l’ouverture de la base sur `127.0.0.1`, et le bail apparaît dans la table `kea.lease4`.

L’agent de contrôle REST a également été installé et démarré sur `127.0.0.1:8000`. La commande `lease4-get-all` a retourné `result: 0` et le bail de `client-dhcp1`, avec l’adresse IP, l’adresse MAC, le nom d’hôte et la durée du bail. Les résultats SQL et REST concordent.

Plusieurs difficultés ont été rencontrées et résolues au cours du travail : restrictions AppArmor sur `/run/kea/logger_lockfile`, accès au socket Unix MariaDB, avertissement de virgule dans le fichier de configuration et absence initiale du fichier de mot de passe de l’agent REST. Leur diagnostic progressif a permis de rétablir le fonctionnement des services et de terminer les cinq manipulations demandées.

Le TP est donc **réalisé et vérifié** sur les points demandés par le support de cours.
