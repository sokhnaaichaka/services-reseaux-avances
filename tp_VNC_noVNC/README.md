# TP - Configuration et utilisation de VNC et noVNC

**Établissement :** ESP / UCAD  
**Formation :** Licence 3 GLSI  
**Cours :** Services Réseaux Avancés  
**Année académique :** 2026-2027  
**Machine serveur :** `aisha-VM`  
**Système :** Ubuntu 26.04.1 LTS  

---

## Sommaire

1. [Objectifs du TP](#1-objectifs-du-tp)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Rappels sur VNC et noVNC](#3-rappels-sur-vnc-et-novnc)
4. [Partie 1 - Installation et configuration du serveur VNC](#4-partie-1---installation-et-configuration-du-serveur-vnc)
5. [Partie 2 - Connexion depuis la machine cliente](#5-partie-2---connexion-depuis-la-machine-cliente)
6. [Partie 3 - Sécurisation de VNC avec un tunnel SSH](#6-partie-3---sécurisation-de-vnc-avec-un-tunnel-ssh)
7. [TP noVNC - Installation et configuration](#7-tp-novnc---installation-et-configuration)
8. [Accès à noVNC depuis le navigateur](#8-accès-à-novnc-depuis-le-navigateur)
9. [Sécurisation de l'accès noVNC par SSH](#9-sécurisation-de-laccès-novnc-par-ssh)
10. [Tests et vérifications](#10-tests-et-vérifications)
11. [Difficultés rencontrées et solutions](#11-difficultés-rencontrées-et-solutions)
12. [Questions de réflexion](#12-questions-de-réflexion)
13. [Bilan et conclusion](#13-bilan-et-conclusion)
14. [Commandes essentielles](#14-commandes-essentielles)

---

## 1. Objectifs du TP

Ce TP a pour objectif de mettre en place une solution de contrôle à distance d'une machine Linux. Le travail est organisé autour de deux outils complémentaires :

- **VNC**, pour afficher et piloter à distance un environnement de bureau Linux depuis un poste client ;
- **noVNC**, pour accéder à une session VNC depuis un navigateur Web, sans installer de client VNC natif sur le poste utilisateur.

Le TP consiste à installer et configurer un serveur TigerVNC, préparer un environnement de bureau XFCE, établir une connexion depuis Windows, étudier la sécurisation du trafic avec un tunnel SSH, puis mettre en place noVNC et Websockify.

Les principaux objectifs opérationnels sont les suivants :

- installer TigerVNC et XFCE sur Ubuntu ;
- configurer le démarrage de XFCE dans une session VNC ;
- se connecter au serveur depuis Windows avec TigerVNC Viewer ;
- utiliser un tunnel SSH pour transporter les connexions à distance ;
- installer noVNC et Websockify ;
- accéder au bureau XFCE depuis un navigateur Web ;
- vérifier le fonctionnement de l'ensemble et relever les limites de la configuration.

## 2. Environnement de travail

Le TP a été réalisé avec une seule machine virtuelle Linux. Le poste Windows joue le rôle de machine cliente. Il n'a donc pas été nécessaire de créer une deuxième machine virtuelle Linux.

| Élément | Configuration utilisée |
|---|---|
| Machine serveur | Machine virtuelle `aisha-VM` sous VirtualBox |
| Système serveur | Ubuntu 26.04.1 LTS |
| Noyau indiqué par le système | Linux 7.0.0-44-generic x86_64 |
| Utilisateur Linux | `aisha` |
| Adresse IPv4 de la VM | `192.168.1.30` |
| Interface réseau | `enp0s3` |
| Machine cliente | PC Windows |
| Adresse du client visible dans les journaux SSH | `192.168.1.20` |
| Serveur VNC | TigerVNC 1.15.0 |
| Environnement graphique | XFCE 4.20 |
| Client graphique Windows | TigerVNC Viewer |
| Dépôt noVNC | `/opt/noVNC` |
| Version de Git vérifiée | 2.53.0 |
| Exécutable Websockify | `/usr/bin/websockify` |

### 2.1. Ports utilisés

Un serveur TigerVNC crée un écran virtuel appelé *display*. Le port TCP associé est obtenu en ajoutant le numéro du display à 5900.

| Service ou display | Port TCP | Utilisation pendant le TP |
|---|---:|---|
| SSH | 22 | Connexion distante et tunnels SSH |
| VNC `:2` | 5902 | Première session VNC et premiers tests |
| VNC `:3` | 5903 | Session retenue pour le TP noVNC |
| noVNC / Websockify | 6080 | Interface Web et proxy WebSocket |

La session `:1` était déjà occupée par un serveur X11. La session `:2` était également déjà active lors de la reprise du TP noVNC. La session `:3`, associée au port `5903`, a donc été utilisée pour poursuivre les essais noVNC.

## 3. Rappels sur VNC et noVNC

### 3.1. VNC et le protocole RFB

VNC (*Virtual Network Computing*) est un système de contrôle graphique à distance. Il repose sur le protocole RFB (*Remote Framebuffer*). Le serveur VNC capture l'affichage de la machine distante et transmet les informations graphiques au client. En retour, le client transmet les actions de l'utilisateur, notamment les frappes clavier et les mouvements de souris.

Dans cette architecture, le serveur VNC fonctionne sur la machine à contrôler, tandis que le client VNC fonctionne sur le poste depuis lequel on souhaite prendre le contrôle.

### 3.2. Displays et ports

Chaque session VNC possède un numéro de display. Le port correspondant suit la règle suivante :

```text
Port TCP = 5900 + numéro du display
```

Ainsi :

- `:1` correspond au port `5901` ;
- `:2` correspond au port `5902` ;
- `:3` correspond au port `5903`.

Dans TigerVNC Viewer, on peut généralement saisir l'adresse IP suivie du numéro du display, par exemple `192.168.1.30:3`. Pour préciser directement le port TCP, la forme `192.168.1.30::5903` peut également être utilisée.

### 3.3. XFCE et le fichier xstartup

XFCE est un environnement de bureau léger. Il fournit notamment un gestionnaire de fenêtres, un panneau, un gestionnaire de fichiers et des outils de configuration.

Lors du lancement d'une session VNC, le script `xstartup` indique à TigerVNC quel environnement graphique doit être démarré. Ce fichier doit être correctement enregistré et rendu exécutable.

Le sujet du TP utilise le chemin `~/.vnc/xstartup`. La version de TigerVNC installée sur la VM utilise également le répertoire de configuration `~/.config/tigervnc/`. Les deux emplacements ont donc été rencontrés au cours des manipulations. Cette différence de chemin doit être prise en compte selon la version de TigerVNC utilisée.

### 3.4. noVNC et Websockify

noVNC est un client VNC écrit en JavaScript. Il s'exécute dans un navigateur Web. Un navigateur ne communique pas directement avec un serveur VNC en TCP/RFB comme le ferait un client natif.

Websockify joue le rôle d'intermédiaire. Il reçoit les connexions WebSocket provenant du navigateur et les relaie vers le serveur VNC en TCP. Dans ce TP, le navigateur se connecte au service Web sur le port `6080`, puis Websockify relaie le trafic vers la session VNC `localhost:5903`.

### 3.5. Tunnel SSH

Un tunnel SSH redirige un port local du poste client vers un port de la machine distante. Le trafic entre le client et le serveur SSH est chiffré. Le navigateur ou le client VNC peut ainsi utiliser une adresse locale, tandis que SSH assure le transport vers le serveur.

---

## 4. Partie 1 - Installation et configuration du serveur VNC

### 4.1. Mise à jour du système

La première opération consiste à actualiser les listes de paquets disponibles. La commande indiquée dans le sujet est :

```bash
sudo apt update && sudo apt upgrade -y
```

La sortie du terminal indiquait que des mises à jour étaient disponibles. L'installation des logiciels nécessaires a ensuite été effectuée depuis les dépôts Ubuntu.

![Actualisation des dépôts Ubuntu](images/01-mise-a-jour-systeme.png)

### 4.2. Installation de TigerVNC

TigerVNC a été installé sur la machine Ubuntu avec la commande suivante :

```bash
sudo apt install tigervnc-standalone-server -y
```

Les paquets TigerVNC nécessaires au fonctionnement du serveur ont été installés. La version relevée dans la liste des paquets était `1.15.0`.

![Installation du serveur TigerVNC](images/02-installation-tigervnc.png)

### 4.3. Installation de l'environnement de bureau XFCE

Un environnement graphique est nécessaire pour pouvoir prendre le contrôle du bureau distant. XFCE et ses extensions ont été installés avec :

```bash
sudo apt install xfce4 xfce4-goodies -y
```

Pendant l'installation, Ubuntu a demandé de choisir un gestionnaire de connexion graphique. Le choix de LightDM a été effectué pour poursuivre la configuration.

![Installation des composants XFCE](images/03-installation-xfce.png)

### 4.4. Première initialisation du serveur VNC

Le sujet propose de lancer une première session avec :

```bash
vncserver :1
```

Sur la VM utilisée, cette commande a renvoyé le message indiquant qu'un serveur X11 était déjà actif sur le display `:1`. La consultation de `/tmp/.X11-unix/` a notamment montré les sockets `X0` et `X1`.

Une première session TigerVNC a donc été créée sur le display `:2` :

```bash
vncserver :2
```

Lors de cette initialisation, un mot de passe VNC a été défini. Le mot de passe n'est pas reproduit dans ce rapport.

![Display :1 occupé et création de la session :2](images/04-display-1-occupe-session-2.png)

### 4.5. Configuration du fichier xstartup

Le sujet du TP demande de créer ou de modifier le fichier `~/.vnc/xstartup` afin de lancer XFCE. Le contenu proposé dans le sujet est :

```bash
#!/bin/bash
xrdb $HOME/.Xresources
startxfce4 &
```

Lors de la reprise du TP noVNC, le répertoire `~/.vnc` n'existait pas encore. La première tentative d'enregistrement dans Nano a donc échoué. Le répertoire a été créé avec :

```bash
mkdir -p ~/.vnc
```

Le fichier a ensuite été ouvert, renseigné avec les trois lignes du sujet et rendu exécutable :

```bash
nano ~/.vnc/xstartup
chmod +x ~/.vnc/xstartup
```

![Création du répertoire .vnc](images/11-creation-repertoire-vnc.jpg)

![Contenu du fichier xstartup](images/12-fichier-xstartup.jpg)

Au cours des premiers essais VNC, le fichier de configuration situé dans `~/.config/tigervnc/xstartup` a également été adapté afin d'isoler la session graphique VNC de l'environnement Wayland et du bus D-Bus de la session Ubuntu principale. Le script utilisé à cette étape était :

```bash
#!/bin/bash
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=x11
export GDK_BACKEND=x11
export QT_QPA_PLATFORM=xcb
exec dbus-run-session -- startxfce4
```

Cette adaptation a permis de lancer XFCE dans un environnement X11 dédié à la session VNC. Lors de la reprise du TP noVNC, le fichier `~/.vnc/xstartup` a aussi été créé avec les trois lignes proposées dans le sujet afin de suivre sa procédure.

### 4.6. Redémarrage de la session VNC

Après la configuration de `xstartup`, la session VNC utilisée pour le TP noVNC a été arrêtée puis relancée sur le display `:3` :

```bash
vncserver -kill :3
vncserver :3
```

Le serveur a indiqué un démarrage sur le port `5903`. Une notification XFCE liée au protocole `wlr-layer-shell` de Wayland est apparue pendant les essais. Cette notification n'a toutefois pas empêché l'affichage du bureau XFCE.

## 5. Partie 2 - Connexion depuis la machine cliente

### 5.1. Utilisation de TigerVNC Viewer sous Windows

TigerVNC Viewer a été utilisé sur le poste Windows comme client graphique. Après avoir vérifié le numéro de display et le port correspondant, la session `:3` a été ciblée avec l'adresse :

```text
192.168.1.30:3
```

Cette notation désigne le display `:3`, donc le port TCP `5903`.

### 5.2. Diagnostic de l'écoute réseau

Au premier essai, TigerVNC Viewer a refusé la connexion. La commande suivante a permis d'identifier la cause :

```bash
ss -ltnp | grep 5903
```

Le serveur écoutait uniquement sur `127.0.0.1:5903` et `::1:5903`. Il n'acceptait donc pas les connexions directes provenant du poste Windows.

Pour permettre le test direct depuis Windows, la session `:3` a été redémarrée avec l'option `-localhost no` :

```bash
vncserver -kill :3
vncserver -localhost no :3
```

Une nouvelle vérification a ensuite montré une écoute sur `0.0.0.0:5903` et `[::]:5903`, ce qui signifie que le serveur acceptait les connexions sur ses interfaces réseau.

![Redémarrage de VNC et vérification de l'écoute sur le port 5903](images/13-redemarrage-vnc-et-ecoute-5903.jpg)

### 5.3. Résultat de la connexion et tests d'interaction

Après cette correction, TigerVNC Viewer a pu se connecter à la session `aisha-VM:3`. Le bureau XFCE est apparu dans la fenêtre du client Windows.

Plusieurs contrôles ont été réalisés dans la session distante :

```bash
whoami
hostname
echo "Test de contrôle distant VNC réussi"
```

Les résultats attendus ont été obtenus : l'utilisateur était `aisha`, le nom de la machine était `aisha-VM` et le message de test a été affiché. Le gestionnaire de fichiers Thunar et les paramètres XFCE ont également été ouverts pour vérifier le fonctionnement des applications graphiques.

![Bureau XFCE accessible depuis TigerVNC Viewer](images/14-connexion-tigervnc-viewer.jpg)

![Ouverture de Thunar et des paramètres XFCE](images/06-tests-fonctionnels-xfce.jpg)

**Résultat :** la connexion VNC depuis Windows est fonctionnelle. Le bureau distant peut être affiché et les applications graphiques peuvent être utilisées.

---

## 6. Partie 3 - Sécurisation de VNC avec un tunnel SSH

Le sujet recommande d'utiliser SSH pour transporter le trafic VNC dans une connexion chiffrée. Depuis PowerShell sous Windows, la commande de redirection utilisée pour la première session VNC sur le port `5902` était :

```powershell
ssh -L 5902:localhost:5902 aisha@192.168.1.30
```

La connexion SSH a abouti et le terminal Windows a affiché le message d'accueil d'Ubuntu. La fenêtre PowerShell doit rester ouverte pendant toute l'utilisation du tunnel.

Dans une utilisation complète de ce tunnel, le client VNC du poste Windows doit se connecter au port local redirigé, par exemple `localhost:2` ou `localhost::5902`, plutôt qu'à l'adresse réseau directe de la VM.

![Ouverture du tunnel SSH pour la session VNC sur le port 5902](images/05-tunnel-ssh-vnc.png)

**Observation :** la commande de redirection SSH et l'authentification sur le serveur ont été réalisées. La validation la plus complète du parcours VNC dans un tunnel est également documentée plus loin pour noVNC, avec la redirection du port `6080` et l'affichage effectif du bureau depuis le navigateur.

---

## 7. TP noVNC - Installation et configuration

### 7.1. Installation et vérification de Git

Git n'était pas installé dans la VM au début du TP. Il a été ajouté avec :

```bash
sudo apt install git -y
```

La version a été vérifiée avec :

```bash
git --version
```

Le terminal a affiché :

```text
git version 2.53.0
```

![Vérification de la version de Git](images/07-version-git.jpg)

### 7.2. Récupération du dépôt noVNC

Le dépôt officiel noVNC a été cloné dans `/opt`, comme proposé dans le sujet :

```bash
cd /opt
sudo git clone https://github.com/novnc/noVNC.git
```

Le clonage s'est terminé avec succès. Le répertoire `/opt/noVNC` a ensuite été utilisé pour la suite des opérations.

```bash
cd /opt/noVNC
ls
```

La liste du dépôt contenait notamment les répertoires `app`, `core`, `docs`, `utils` et `vendor`, ainsi que les fichiers `vnc.html` et `vnc_lite.html`.

![Clonage du dépôt noVNC](images/08-clonage-novnc.jpg)

### 7.3. Installation de Websockify

Le sujet propose l'installation de pip puis l'installation de Websockify avec pip :

```bash
sudo apt install python3-pip -y
sudo pip3 install websockify
```

La première commande a installé `python3-pip`. En revanche, la seconde a échoué avec le message `externally-managed-environment`. Cette protection, appliquée par Ubuntu à l'environnement Python géré par le système, empêche une installation globale directe avec pip.

Plutôt que de forcer pip à modifier l'environnement Python système, les paquets disponibles dans les dépôts Ubuntu ont été vérifiés :

```bash
apt-cache policy websockify python3-websockify
```

Les dépôts proposaient la version `0.13.0+dfsg1-2ubuntu1`. Websockify a alors été installé à partir du gestionnaire de paquets Ubuntu :

```bash
sudo apt install websockify -y
```

La présence de l'exécutable a été vérifiée avec :

```bash
which websockify
```

Le chemin retourné était `/usr/bin/websockify`. La commande `websockify --help` a également affiché les options disponibles. L'option `--version` n'étant pas reconnue par cette version, elle n'a pas été utilisée comme contrôle d'installation.

![Blocage de pip par l'environnement Python géré par Ubuntu](images/09-blocage-pip-pep668.jpg)

![Disponibilité de Websockify dans les dépôts Ubuntu](images/10-paquets-websockify-ubuntu.jpg)

**Résultat :** Websockify a été installé et son exécutable est accessible. Le script de lancement noVNC a ensuite confirmé qu'il utilisait `/usr/bin/websockify`.

---

## 8. Accès à noVNC depuis le navigateur

### 8.1. Choix de la session VNC destinée à noVNC

Au moment de la configuration noVNC, la commande `vncserver -list` indiquait que la session `:2` était déjà active. La tentative de lancement sur `:1` signalait également qu'un serveur X11 occupait ce display.

Une nouvelle session a donc été créée sur le display `:3`, correspondant au port `5903` :

```bash
vncserver :3
```

Le fichier `~/.vnc/xstartup` a été préparé selon les consignes du sujet et rendu exécutable. La session a ensuite été redémarrée en autorisant les connexions réseau pour permettre le test direct depuis Windows :

```bash
vncserver -kill :3
vncserver -localhost no :3
```

La vérification suivante a confirmé que le port `5903` écoutait sur toutes les interfaces :

```bash
ss -ltnp | grep 5903
```

### 8.2. Démarrage du proxy noVNC

Depuis le répertoire du dépôt noVNC, le proxy a été lancé avec la commande suivante :

```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5903
```

Le terminal a confirmé :

- l'utilisation de Websockify depuis `/usr/bin/websockify` ;
- le démarrage du serveur Web et du proxy WebSocket sur le port `6080` ;
- la racine Web `/opt/noVNC` ;
- la redirection des connexions du port `6080` vers `localhost:5903`.

Le terminal a également affiché l'avertissement `could not find self.pem`, puis `No SSL/TLS support (no cert file)`. Le service a donc été démarré en HTTP, sans certificat TLS.

![Démarrage de noVNC et de Websockify sur le port 6080](images/15-lancement-novnc-websockify.jpg)

### 8.3. Accès direct depuis le navigateur

Depuis le navigateur Windows, l'adresse suivante a été ouverte :

```text
http://192.168.1.30:6080/vnc.html
```

La page d'accueil noVNC est apparue. Après avoir cliqué sur **Connecter** et saisi le mot de passe VNC, le bureau XFCE s'est affiché dans le navigateur.

![Bureau XFCE affiché dans le navigateur via noVNC](images/16-bureau-novnc-acces-direct.jpg)

**Résultat :** noVNC et Websockify communiquent correctement avec la session TigerVNC `:3` sur le port `5903`.

---

## 9. Sécurisation de l'accès noVNC par SSH

Le sujet propose également de sécuriser l'accès noVNC par un tunnel SSH. Cette étape a été réalisée depuis PowerShell sous Windows avec :

```powershell
ssh -L 6080:localhost:6080 aisha@192.168.1.30
```

La connexion SSH a abouti. La fenêtre PowerShell a été laissée ouverte pour maintenir le tunnel actif.

Dans le navigateur Windows, l'adresse utilisée est alors devenue :

```text
http://localhost:6080/vnc.html
```

Après avoir cliqué sur **Connecter** et saisi le mot de passe VNC, le bureau XFCE est apparu dans le navigateur. Cette séquence valide le parcours noVNC au travers du tunnel SSH.

![Connexion SSH avec redirection du port 6080](images/17-tunnel-ssh-novnc.jpg)

**Preuve visuelle :** la capture finale du bureau XFCE dans le navigateur est présentée dans la section [Tests et vérifications](#10-tests-et-vérifications).

**Résultat :** l'accès noVNC depuis le poste Windows a été établi par l'intermédiaire du tunnel SSH. Le navigateur utilise `localhost:6080`, tandis que SSH redirige le trafic vers le port `6080` de la VM.

---

## 10. Tests et vérifications

Les vérifications suivantes ont été réalisées au cours du TP :

| Test | Commande ou manipulation | Résultat |
|---|---|---|
| Identification de l'utilisateur | `whoami` | `aisha` |
| Identification de la machine | `hostname` | `aisha-VM` |
| Vérification de l'adresse IP | `ip a` | `192.168.1.30` sur `enp0s3` |
| Vérification de la session VNC | `vncserver -list` | Session `:3` active |
| Vérification de l'écoute VNC | `ss -ltnp | grep 5903` | Écoute sur `0.0.0.0:5903` et `[::]:5903` après `-localhost no` |
| Contrôle depuis Windows | TigerVNC Viewer vers `192.168.1.30:3` | Bureau XFCE affiché |
| Test des applications graphiques | Ouverture de Thunar et des paramètres XFCE | Fonctionnement observé |
| Vérification de Git | `git --version` | Version `2.53.0` |
| Vérification de Websockify | `which websockify` et `websockify --help` | Exécutable disponible dans `/usr/bin` |
| Démarrage de noVNC | `./utils/novnc_proxy --vnc localhost:5903` | Port Web `6080` et proxy vers `5903` |
| Accès Web direct | `http://192.168.1.30:6080/vnc.html` | Page noVNC et bureau affichés |
| Accès Web par SSH | `http://localhost:6080/vnc.html` après redirection SSH | Bureau XFCE affiché |

### Preuve visuelle de la connexion noVNC dans le navigateur

La capture suivante montre le bureau XFCE effectivement affiché dans le navigateur après connexion à noVNC par l’intermédiaire du tunnel SSH. La barre d’adresse indique `localhost:6080/vnc.html` : il s’agit du résultat final du test, et non de la seule page d’accueil noVNC.

![Résultat final : bureau XFCE ouvert dans le navigateur via noVNC et le tunnel SSH](images/18-validation-finale-novnc-dans-navigateur-via-tunnel-ssh.jpg)

### Test de stabilité au redémarrage

Le sujet demande de redémarrer la machine afin de vérifier si les services VNC et noVNC démarrent automatiquement. Ce test n'a pas été exécuté pendant cette séance. Les sessions VNC et le proxy noVNC ont été lancés manuellement ; leur démarrage automatique après redémarrage n'est donc pas validé.

Cette vérification reste à effectuer pour compléter le TP. Elle devra notamment confirmer le démarrage de la session TigerVNC et du service noVNC/Websockify après le redémarrage de la VM.

---

## 11. Difficultés rencontrées et solutions

### 11.1. Display `:1` déjà occupé

**Symptôme :** `vncserver :1` renvoie le message indiquant qu'un serveur X11 fonctionne déjà sur ce display.

**Cause :** le display `:1` était déjà occupé par l'environnement graphique existant.

**Solution :** utiliser un autre display. La première session a été lancée sur `:2`, puis la session destinée à noVNC sur `:3` lorsque les displays précédents étaient déjà occupés.

### 11.2. Répertoire `.vnc` absent

**Symptôme :** Nano affiche une erreur d'écriture indiquant que `/home/aisha/.vnc/xstartup` n'existe pas.

**Cause :** le répertoire `~/.vnc` n'avait pas été créé.

**Solution :** créer le répertoire avant d'ouvrir le fichier :

```bash
mkdir -p ~/.vnc
nano ~/.vnc/xstartup
```

Le fichier a ensuite été enregistré et rendu exécutable avec `chmod +x`.

### 11.3. Différence entre le chemin du sujet et celui de TigerVNC

**Constat :** le sujet indique `~/.vnc/xstartup`, tandis que les premières manipulations de TigerVNC sur cette VM utilisaient aussi `~/.config/tigervnc/xstartup`.

**Explication :** le chemin de configuration peut varier selon la version et le conditionnement du serveur VNC. Les deux emplacements ont été rencontrés au cours de cette séance.

**Précaution :** lors d'une nouvelle installation, il faut vérifier le chemin effectivement utilisé par la version de TigerVNC installée, notamment à partir de ses journaux, plutôt que de supposer que les deux fichiers sont interchangeables.

### 11.4. Blocage de l'installation de Websockify avec pip

**Symptôme :** `sudo pip3 install websockify` renvoie `externally-managed-environment`.

**Cause :** Ubuntu protège l'environnement Python géré par le système. Une installation globale avec pip est bloquée afin d'éviter les conflits avec les paquets installés par APT.

**Solution :** vérifier les paquets disponibles dans les dépôts Ubuntu, puis installer Websockify avec APT :

```bash
apt-cache policy websockify python3-websockify
sudo apt install websockify -y
```

Cette méthode a permis d'obtenir l'exécutable `/usr/bin/websockify`, utilisé ensuite par noVNC.

### 11.5. Connexion VNC refusée depuis Windows

**Symptôme :** TigerVNC Viewer renvoie une erreur de connexion refusée sur le port `5903`.

**Diagnostic :** la commande `ss -ltnp | grep 5903` montrait d'abord une écoute limitée à `127.0.0.1:5903` et `[::1]:5903`. Le serveur n'acceptait donc pas de connexion directe depuis une autre machine.

**Solution appliquée pour le test direct :** redémarrer le serveur avec `-localhost no` :

```bash
vncserver -kill :3
vncserver -localhost no :3
```

Le port a ensuite été ouvert sur toutes les interfaces et la connexion depuis Windows a réussi.

### 11.6. Avertissement XFCE lié à Wayland

**Symptôme :** une notification signale que le compositeur Wayland ne prend pas en charge le protocole `wlr-layer-shell` demandé par le démon de notifications XFCE.

**Résultat observé :** l'avertissement n'a pas empêché l'affichage du bureau XFCE dans TigerVNC Viewer ni dans le navigateur via noVNC.

### 11.7. Absence de certificat TLS pour noVNC

**Symptôme :** le script `novnc_proxy` affiche `could not find self.pem` et `No SSL/TLS support (no cert file)`. Le navigateur indique également que la page HTTP n'est pas sécurisée.

**Cause :** aucun certificat TLS n'a été fourni au lancement du proxy.

**Résultat :** le service Web fonctionne en HTTP sur le port `6080`. Le tunnel SSH a ensuite été utilisé pour chiffrer le transport entre le poste Windows et la VM lors de l'accès via `localhost:6080`.

---

## 12. Questions de réflexion

### 12.1. Quelle est l'utilité de Websockify dans l'architecture de noVNC ?

Websockify assure la liaison entre le navigateur et le serveur VNC. Le navigateur communique avec noVNC en WebSocket, alors que le serveur VNC utilise le protocole RFB sur TCP. Websockify reçoit les connexions WebSocket et les relaie vers le serveur VNC en TCP. Il permet ainsi à un client Web de communiquer avec un serveur VNC qui ne fournit pas directement une interface WebSocket.

### 12.2. Quelles sont les différences entre noVNC et les autres clients VNC standards ?

noVNC est un client VNC qui s'exécute dans un navigateur Web. Il est développé en JavaScript et utilise WebSocket pour communiquer avec le proxy Websockify.

Les clients VNC standards, comme TigerVNC Viewer ou RealVNC Viewer, sont des applications natives installées sur le poste client. Ils communiquent directement avec le serveur VNC au moyen du protocole RFB sur TCP, sans nécessiter l'interface Web noVNC.

La différence principale concerne donc le mode d'accès : noVNC utilise un navigateur et un proxy WebSocket, tandis qu'un client natif utilise une application dédiée.

### 12.3. Quels sont les avantages et les inconvénients de noVNC par rapport à une application VNC native ?

**Avantages :**

- aucun logiciel VNC natif n'est nécessaire sur le poste client ;
- l'accès est possible depuis un navigateur Web courant ;
- la solution est utilisable depuis plusieurs systèmes d'exploitation ;
- le déploiement côté client est simple, puisque l'interface est fournie par le serveur Web.

**Inconvénients :**

- un service Web et un proxy WebSocket supplémentaires doivent être installés et maintenus ;
- les performances et certaines fonctionnalités peuvent dépendre du navigateur ;
- la chaîne de communication comporte un composant supplémentaire ;
- le service doit être protégé, notamment par HTTPS ou par un tunnel SSH, afin de sécuriser le transport.

---

## 13. Bilan et conclusion

Ce TP a permis de mettre en place un accès graphique distant à une machine Ubuntu au moyen de TigerVNC. L'environnement XFCE a été rendu accessible depuis un poste Windows avec TigerVNC Viewer. Les tests ont confirmé l'affichage du bureau et l'utilisation de plusieurs applications graphiques.

La seconde partie a consisté à installer noVNC et Websockify. Le dépôt noVNC a été récupéré dans `/opt/noVNC`. Websockify a été installé depuis les dépôts Ubuntu après le blocage de l'installation globale par pip. Le proxy noVNC a ensuite été lancé sur le port `6080` et relié à la session VNC `:3`, sur le port `5903`.

L'accès au bureau depuis le navigateur a été vérifié. Il a également été réalisé au moyen d'un tunnel SSH, en utilisant `localhost:6080`. Le résultat confirme qu'un poste client peut contrôler un bureau Linux à partir d'un navigateur, sans installer de client VNC natif.

Deux limites restent à prendre en compte. D'une part, le test de redémarrage automatique des services n'a pas encore été réalisé. D'autre part, le proxy noVNC a été lancé sans certificat TLS et la session VNC utilisée pour l'accès direct écoutait sur toutes les interfaces. Pour un déploiement durable, il conviendra de restreindre l'exposition réseau et de privilégier un accès protégé par SSH ou HTTPS.

Le TP a donc permis de mettre en œuvre et de tester une chaîne complète de contrôle distant combinant TigerVNC, XFCE, noVNC, Websockify et SSH.

---

## 14. Commandes essentielles

### Installation de base

```bash
sudo apt update
sudo apt install tigervnc-standalone-server -y
sudo apt install xfce4 xfce4-goodies -y
sudo apt install git -y
sudo apt install python3-pip -y
sudo apt install websockify -y
```

### Gestion des sessions VNC

```bash
vncserver -list
vncserver :2
vncserver :3
vncserver -kill :3
vncserver -localhost no :3
```

### Configuration de xstartup

```bash
mkdir -p ~/.vnc
nano ~/.vnc/xstartup
chmod +x ~/.vnc/xstartup
```

### Vérification du réseau VNC

```bash
ip a
ss -ltnp | grep 5903
```

### Installation et lancement de noVNC

```bash
cd /opt
git clone https://github.com/novnc/noVNC.git
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5903
```

### Tunnels SSH depuis Windows

```powershell
# Tunnel pour la session VNC initiale sur le port 5902
ssh -L 5902:localhost:5902 aisha@192.168.1.30

# Tunnel pour l'interface Web noVNC sur le port 6080
ssh -L 6080:localhost:6080 aisha@192.168.1.30
```

### Adresses utilisées

```text
TigerVNC Viewer : 192.168.1.30:3
noVNC en accès direct : http://192.168.1.30:6080/vnc.html
noVNC via tunnel SSH : http://localhost:6080/vnc.html
```

---

**Remarque :** les captures conservées dans le dossier `images/` sont des preuves de manipulations réalisées sur la VM et le poste Windows. Les captures d'exemple provenant du support de cours n'ont pas été reprises dans ce dépôt.
