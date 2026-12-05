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

> **État du travail : réalisation partielle documentée.** Le serveur DHCPv4 a distribué une adresse IPv4, le bail a été écrit dans le backend CSV (`memfile`) et une réservation MAC a été configurée puis vérifiée après reconnexion. La capture Wireshark montre DHCP Request et DHCP ACK, mais pas les quatre messages DORA. La base MariaDB a été créée et initialisée. En revanche, le basculement effectif de Kea vers MySQL et l’interrogation des baux par l’API REST n’ont pas été validés à la fin de la séance.

## Sommaire

1. [Objectifs du TP](#1-objectifs-du-tp)
2. [Environnement de travail et topologie](#2-environnement-de-travail-et-topologie)
3. [Paramètres réseau retenus](#3-paramètres-réseau-retenus)
4. [Installation et configuration du serveur Kea](#4-installation-et-configuration-du-serveur-kea)
5. [Création et configuration du client DHCP](#5-création-et-configuration-du-client-dhcp)
6. [Attribution d’adresse et vérification du bail](#6-attribution-dadresse-et-vérification-du-bail)
7. [Réservation DHCP par adresse MAC](#7-réservation-dhcp-par-adresse-mac)
8. [Observation du trafic DHCP avec Wireshark](#8-observation-du-trafic-dhcp-avec-wireshark)
9. [Préparation de MariaDB et tentative de basculement MySQL](#9-préparation-de-mariadb-et-tentative-de-basculement-mysql)
10. [Difficultés rencontrées et solutions appliquées](#10-difficultés-rencontrées-et-solutions-appliquées)
11. [Bilan des résultats](#11-bilan-des-résultats)
12. [Travaux restant à effectuer](#12-travaux-restant-à-effectuer)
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
- observer le trafic DHCP avec Wireshark et le filtre `bootp` ;
- préparer MariaDB, initialiser le schéma Kea et tenter le basculement vers MySQL ;
- mettre en place l’API REST et vérifier les baux (étape non terminée).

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

![Sous-réseau DHCP](images/02-sous-reseau-192-168-10-0-24.png)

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

Les paramètres réseau appliqués sont ceux du tableau précédent. Le backend initial des baux était `memfile`, avec un fichier CSV sous `/var/lib/kea/kea-leases4.csv`.

Le fichier d’origine contenait également des réservations d’exemple du réseau documentaire `192.0.2.0/24`. Elles ne correspondaient pas au sous-réseau du TP `192.168.10.0/24`. Kea a d’abord refusé de démarrer avec le message indiquant qu’une réservation `192.0.2.201` n’appartenait pas au sous-réseau configuré. Les exemples ont été retirés de la liste, puis la réservation réelle du client a été ajoutée.

Après correction de l’adresse IPv4 de `enp0s8` et nettoyage des réservations d’exemple, le service Kea a affiché l’état `active (running)` et les journaux ont confirmé le chargement du sous-réseau et le démarrage du serveur.

![Service Kea actif avec le backend memfile](images/07-kea-service-operationnel-memfile.png)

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

![Adresse attribuée au client après activation de la connexion](images/11-client-ip-reservee-apres-reconnexion.png)

![Bail enregistré dans le fichier CSV de Kea](images/12-bail-enregistre-dans-csv.png)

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

Ce test confirme que le client a conservé l’adresse configurée dans la réservation après reconnexion. Il faut toutefois noter que cette adresse avait déjà été attribuée dynamiquement avant l’ajout de la réservation ; la capture démontre la persistance de l’adresse après reconnexion, mais ne constitue pas à elle seule un test sur un bail entièrement neuf.

![Réservation MAC configurée dans le fichier Kea](images/10-reservation-mac-client-dhcp1.png)

![Adresse conservée après reconnexion du client](images/11-client-ip-reservee-apres-reconnexion.png)

## 8. Observation du trafic DHCP avec Wireshark

Wireshark a été installé sur le client. Après activation des droits de capture pour l’utilisateur et redémarrage de la session Ubuntu, une capture a été lancée sur l’interface `enp0s8`.

Le filtre d’affichage utilisé était :

```text
bootp
```

Lors du renouvellement de la connexion du client, la capture a montré deux messages :

1. **DHCP Request** : source `0.0.0.0`, destination `255.255.255.255` ;
2. **DHCP ACK** : serveur `192.168.10.1`, client `192.168.10.100`.

![Capture Wireshark des messages DHCP Request et DHCP ACK](images/13-wireshark-dhcp-request-ack.png)

La capture disponible ne montre pas les messages DHCP Discover et DHCP Offer. Le client possédait déjà un bail et l’opération réalisée correspondait à une reconnexion/renouvellement. **Le cycle DORA complet n’a donc pas été documenté dans les captures conservées.** Une nouvelle capture avec un client sans bail antérieur ou une attribution initiale serait nécessaire pour présenter les quatre messages.

## 9. Préparation de MariaDB et tentative de basculement MySQL

### 9.1. Vérification de MariaDB

Le serveur MariaDB 11.8.6 était installé et son service affichait `active (running)`. Il écoutait sur le port TCP `3306`.

![Service MariaDB actif](images/14-mariadb-service-actif.png)

### 9.2. Création de la base et de l’utilisateur

Une base `kea` a été créée, ainsi qu’un utilisateur local `kea` disposant des privilèges sur cette base. Le mot de passe utilisé pendant la séance n’est pas reproduit dans ce dépôt.

Exemple de commandes à adapter localement avec un secret non publié :

```sql
CREATE DATABASE kea;
CREATE USER 'kea'@'localhost' IDENTIFIED BY '<MOT_DE_PASSE>';
GRANT ALL PRIVILEGES ON kea.* TO 'kea'@'localhost';
FLUSH PRIVILEGES;
```

Les opérations de création de la base et des droits ont retourné `Query OK`.

![Création de la base et attribution des droits — secret masqué](images/15-creation-base-utilisateur-droits.png)

### 9.3. Initialisation du schéma Kea

L’outil `kea-admin db-init` a été utilisé pour initialiser le schéma MySQL. L’opération s’est terminée avec la version de schéma **30.0**.

La commande exécutée localement utilisait un mot de passe en argument ; celui-ci a été masqué dans la capture destinée au dépôt public. Pour reproduire l’opération, utiliser le mot de passe local sans le publier dans le dépôt :

```bash
sudo kea-admin db-init mysql -u kea -p <MOT_DE_PASSE> -n kea
```

![Initialisation du schéma Kea — commande contenant le secret masquée](images/16-initialisation-schema-kea.png)

**Limite :** l’initialisation réussie de la base prouve que les tables Kea ont été créées. Elle ne prouve pas que le processus DHCP utilisait effectivement MySQL pour enregistrer les baux.

### 9.4. Tentative d’activation du backend MySQL dans Kea

La première installation Ubuntu de Kea 3.0.3 n’annonçait que le backend `memfile` dans les diagnostics du serveur. La recherche des paquets Ubuntu n’a pas permis d’identifier le module MySQL correspondant.

Le dépôt officiel ISC Kea 3.0 a ensuite été ajouté pour Ubuntu 26.04 (`resolute`, architecture `x86_64`). La simulation APT a montré le remplacement des paquets Ubuntu Kea 3.0.3 par les paquets ISC 3.0.5, notamment :

- `isc-kea-common` ;
- `isc-kea-admin` ;
- `isc-kea-dhcp4` ;
- `isc-kea-dhcp4-server` ;
- `isc-kea-mysql`.

La migration a été effectuée. Le nom de l’unité systemd a changé : le service est devenu `isc-kea-dhcp4-server`.

![Simulation APT de la migration vers les paquets ISC](images/18-simulation-migration-paquets-isc.png)

![Paquets ISC Kea 3.0.5 installés](images/19-paquets-isc-kea-installes.png)

Le rapport de compilation `kea-dhcp4 -W` indiquait `-Dmysql=enabled` ainsi que la version MySQL 3.4.9. Le paquet `isc-kea-mysql` fournissait la bibliothèque :

```text
/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_mysql.so
```

Cette bibliothèque a été ajoutée dans `hooks-libraries` et le bloc `lease-database` a été configuré avec `type: mysql`, la base `kea`, l’utilisateur `kea`, l’hôte `localhost` et le port `3306`. Le mot de passe n’est pas publié dans ce dépôt.

![Chemin de la bibliothèque du hook MySQL](images/20-chemin-hook-mysql.png)

![Extrait du backend MySQL — mot de passe masqué](images/21-exemple-configuration-backend-mysql-masque.png)

Le diagnostic de Kea a confirmé que la bibliothèque du hook était ouverte puis fermée sans message d’échec de chargement. Toutefois, le même diagnostic indiquait toujours que le backend de baux disponible était `memfile` uniquement. Le backend MySQL n’a donc pas été confirmé comme enregistré et opérationnel.

![Diagnostic : hook MySQL chargé, mais seul memfile annoncé comme backend](images/24-hook-charge-backend-memfile-seul.png)

Après le passage aux paquets ISC, une tentative de redémarrage du service `isc-kea-dhcp4-server` s’est terminée en échec (`Active: failed`, `Result: exit-code`, puis `Start request repeated too quickly`). Le diagnostic détaillé de la cause finale n’a pas été établi pendant la séance.

![Échec du démarrage du service après la migration](images/25-echec-demarrage-service-apres-migration.png)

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

### 10.5. Test de syntaxe et accès au fichier de configuration

L’exécution de `kea-dhcp4 -t` avec certains contextes de lancement a renvoyé `Unable to open file`, alors que le fichier existait et pouvait être lu avec `sudo head` et par l’utilisateur système `_kea`. L’exécution du test avec `sudo -u _kea` a permis d’obtenir les diagnostics de configuration. Les journaux AppArmor contenaient des refus, mais leur lien direct avec l’erreur d’ouverture n’a pas été établi avec certitude.

### 10.6. Backend MySQL non disponible dans la première installation

Les diagnostics de la première installation Ubuntu Kea 3.0.3 annonçaient seulement `memfile`. MariaDB et le schéma `kea` existaient, mais le module de backend MySQL n’était pas présent dans l’installation utilisée.

**Action entreprise :** ajout du dépôt ISC Kea 3.0 et migration cohérente vers les paquets ISC 3.0.5, dont `isc-kea-mysql`. Le rapport de compilation indiquait le support MySQL activé et la bibliothèque du hook a été chargée. Cependant, Kea continuait à n’annoncer que `memfile` dans le diagnostic des backends et le service ISC a ensuite échoué au démarrage. Le problème est donc resté non résolu à la fin de la séance.

## 11. Bilan des résultats

| Exigence / manipulation | Résultat observé | État |
|---|---|---|
| Installation initiale de Kea DHCPv4 | Kea 3.0.3 puis migration des paquets vers ISC 3.0.5 | Réalisé |
| Configuration du sous-réseau et du pool | `192.168.10.0/24`, pool `.100–.200` | Réalisé |
| Adresse fixe du serveur | `192.168.10.1/24` sur `enp0s8` | Réalisé et vérifié |
| Attribution IPv4 au client | `192.168.10.100/24` | Réalisé et vérifié |
| Enregistrement du bail en CSV | Ligne présente dans `kea-leases4.csv` | Réalisé et vérifié |
| Réservation par MAC | MAC `08:00:27:71:83:C8` associée à `.100` | Configurée et vérifiée après reconnexion |
| Wireshark | DHCP Request et DHCP ACK visibles avec le filtre `bootp` | Partiel : Discover et Offer absents de la capture |
| Base MariaDB `kea` | Base et compte créés, privilèges accordés | Réalisé |
| Initialisation du schéma Kea | Schéma version 30.0 | Réalisé |
| Backend MySQL utilisé par le serveur DHCP | Le diagnostic annonçait encore `memfile` uniquement | Non validé |
| API REST `lease4-get-all` | Agent et interrogation non finalisés | Non réalisé |
| Vérification du bail dans MySQL via l’API | Non réalisée | Non réalisé |

## 12. Travaux restant à effectuer

Pour terminer intégralement le TP, les opérations suivantes restent à mener :

1. Examiner les journaux complets de `isc-kea-dhcp4-server` et corriger la cause de son échec de démarrage.
2. Faire reconnaître le backend MySQL par Kea 3.0.5 et vérifier que le service utilise réellement la base `kea`.
3. Attribuer ou renouveler un bail après le basculement, puis vérifier directement sa présence dans la table `lease4` de MariaDB.
4. Installer et configurer `kea-ctrl-agent` sur le port local `8000`.
5. Envoyer une requête REST `lease4-get-all` et vérifier que le bail du client est renvoyé depuis le backend MySQL.
6. Effectuer une capture Wireshark lors d’une attribution initiale afin de documenter les quatre messages Discover, Offer, Request et ACK.

## 13. Commandes et extraits de configuration

### 13.1. Vérification du service DHCP

Le nom de l’unité dépend des paquets installés : `kea-dhcp4-server` pour les paquets Ubuntu initiaux, puis `isc-kea-dhcp4-server` après migration vers les paquets ISC.

```bash
sudo systemctl status isc-kea-dhcp4-server --no-pager
sudo journalctl -u isc-kea-dhcp4-server -n 50 --no-pager
```

### 13.2. Vérification du bail CSV

```bash
sudo cat /var/lib/kea/kea-leases4.csv
```

### 13.3. Extrait de la réservation MAC

```json
{
  "hw-address": "08:00:27:71:83:C8",
  "ip-address": "192.168.10.100",
  "hostname": "client-dhcp1"
}
```

### 13.4. Exemple du bloc de stockage MySQL tenté

Le bloc suivant représente la configuration essayée. Il ne doit pas être considéré comme une preuve de fonctionnement tant que le service n’a pas démarré et que le backend MySQL n’a pas été confirmé :

```json
"lease-database": {
  "type": "mysql",
  "name": "kea",
  "user": "kea",
  "password": "<SECRET_LOCAL_NON_PUBLIE>",
  "host": "localhost",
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

### 13.5. Requête REST attendue pour la suite du TP

Cette requête correspond à la commande demandée par le support de cours. Elle n’a pas été exécutée avec succès pendant la séance :

```bash
curl -X POST -H "Content-Type: application/json" \
  -d '{ "command": "lease4-get-all", "service": ["dhcp4"] }' \
  http://127.0.0.1:8000
```

### 13.6. Sécurité du dépôt GitHub

Les mots de passe utilisés pendant les essais ne sont pas inclus dans ce rapport ni dans les captures publiées. Ne jamais déposer dans GitHub :

- un fichier `kea-dhcp4.conf` contenant un mot de passe MySQL réel ;
- des exports SQL ou scripts contenant des identifiants ;
- des fichiers de configuration système bruts ;
- des captures laissant apparaître des secrets.

Les trois captures contenant des mots de passe ont été masquées avant leur inclusion dans `images/`. Le mot de passe utilisé pendant la séance doit être remplacé s’il reste actif et a été réutilisé ailleurs.

## 14. Conclusion

Ce TP a permis de mettre en place une infrastructure DHCPv4 fonctionnelle avec Kea dans un réseau interne VirtualBox. Le serveur a été configuré sur `192.168.10.1/24`, le client a obtenu l’adresse `192.168.10.100/24`, le bail a été enregistré dans le fichier CSV et une réservation par adresse MAC a été ajoutée. La reconnexion du client a confirmé qu’il retrouvait l’adresse réservée. Une capture Wireshark a également mis en évidence les messages DHCP Request et DHCP ACK.

La partie base de données a été préparée : MariaDB était actif, la base `kea` et son utilisateur ont été créés, puis le schéma Kea a été initialisé. La tentative de basculement vers MySQL a toutefois révélé une difficulté de compatibilité/intégration du backend dans le processus Kea : malgré l’installation des paquets ISC 3.0.5, le chargement du hook et un build indiquant le support MySQL, le diagnostic des backends continuait à n’annoncer que `memfile`. Le service ISC a finalement échoué au démarrage. L’API REST et la lecture des baux depuis MySQL n’ont donc pas pu être validées.

Le bilan est par conséquent **partiel mais documenté** : les opérations DHCP de base, l’attribution d’adresse, le bail CSV, la réservation MAC et une partie de l’observation Wireshark ont été réalisées ; le backend MySQL effectif, l’API REST et la capture DORA complète restent à terminer.
