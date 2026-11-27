# TP - Configuration et utilisation de Remote Desktop Protocol (RDP)

**Formation :** L3 GLSI  
**Module :** Services Réseaux Avancés  
**Année universitaire :** 2026-2027

## 1. Objectif du TP

Ce TP a pour objectif de mettre en place un accès à distance à un ordinateur Windows à l'aide du protocole Remote Desktop Protocol (RDP). Il porte sur l'activation du Bureau à distance, la gestion des utilisateurs autorisés, le contrôle du pare-feu et l'utilisation de clients RDP depuis différents systèmes.

Les manipulations ont également permis d'étudier deux solutions complémentaires :

- **XRDP**, qui permet à une machine Ubuntu de recevoir des connexions RDP ;
- **VRDP**, le service de bureau à distance proposé par VirtualBox pour accéder à l'écran d'une machine virtuelle.

Ces deux services sont distincts. Ils sont présentés séparément dans ce rapport afin de ne pas confondre leurs ports et leurs modes de fonctionnement.

## 2. Environnement de travail

| Équipement | Système et rôle | Adresse ou port relevé |
|---|---|---|
| Machine Windows physique | Windows 11 Pro ; serveur RDP natif et client RDP | `192.168.1.13` ; RDP standard sur `3389` |
| Machine virtuelle Ubuntu | Ubuntu 26.04.1 LTS ; serveur XRDP et client Remmina | `192.168.1.16` ; XRDP sur `3389` |
| VirtualBox | Service VRDP donnant accès à l'écran de la VM Ubuntu | Port personnalisé `3380` sur l'hôte Windows |
| Client mobile | Client RDP utilisé pour un essai complémentaire | `192.168.1.13` ; adresse de la machine Windows vérifiée avec `ipconfig` |

Les adresses ci-dessus sont celles visibles dans les captures de la séance. Elles correspondent au réseau local utilisé pendant le TP et peuvent changer selon le réseau ou la configuration DHCP.

## 3. Rappels sur le fonctionnement de RDP

RDP permet de prendre le contrôle d'un bureau distant. Le client transmet les actions du clavier et de la souris au serveur. Le serveur renvoie l'affichage de la session distante.

Dans le cas étudié, plusieurs composants interviennent :

- **Le serveur RDP Windows** reçoit les connexions au Bureau à distance de Windows.
- **XRDP** fournit un service compatible RDP sur Ubuntu. Il permet donc à un client Windows ou Linux d'ouvrir une session graphique sur la machine Linux.
- **Remmina** est le client graphique utilisé sous Ubuntu pour établir une connexion RDP vers une autre machine.
- **VRDP** est le service de VirtualBox qui permet d'accéder à l'écran d'une machine virtuelle depuis un client RDP. Il ne s'agit pas du service XRDP installé dans Ubuntu.
- **Le tunnel SSH** transporte une connexion RDP dans une connexion SSH chiffrée. Il permet de joindre un service distant sans exposer directement son port RDP au réseau.

Le port RDP habituel est `3389`. Dans ce TP, le port `3380` est utilisé pour le service VRDP de VirtualBox et le port local `13389` est utilisé pour le tunnel SSH vers XRDP.

## 4. Réalisation des manipulations

### 4.1. Partie 1 - Activer le Bureau à distance sur Windows

#### Vérification de l'édition de Windows

La version du système a été vérifiée dans **Paramètres > Système > Informations système**. La capture confirme l'utilisation de **Windows 11 Professionnel**. Cette édition permet d'activer le système comme serveur Bureau à distance, conformément aux prérequis du sujet.

La commande `ipconfig` a ensuite permis de relever l'adresse IPv4 de la machine Windows : `192.168.1.13`.

![Vérification de Windows 11 Pro et de l'adresse IP](images/01-windows11-pro-et-ipconfig.jpg)

#### Activation du Bureau à distance

L'activation a été réalisée dans **Paramètres > Système > Bureau à distance**. L'interrupteur « Bureau à distance » apparaît activé dans la capture. Le nom de l'ordinateur affiché est `Aisha`.

![Bureau à distance activé dans les paramètres Windows](images/02-activation-bureau-distance.jpg)

#### Création et autorisation d'un utilisateur

Un compte local de test nommé `tprdp` a été créé. Il a ensuite été ajouté au groupe **Utilisateurs du Bureau à distance**. La liste des membres du groupe confirme la présence de ce compte.

Pour reproduire la création du compte sans inscrire le mot de passe en clair dans l'historique de commandes, la forme suivante peut être utilisée dans une invite de commandes exécutée en tant qu'administrateur :

```bat
net user tprdp * /add
net localgroup "Utilisateurs du Bureau à distance" tprdp /add
net localgroup "Utilisateurs du Bureau à distance"
```

La première commande demande le mot de passe de manière interactive. Le mot de passe utilisé pendant la séance n'est pas reproduit dans ce dépôt. Une capture source contenait le mot de passe de test en clair dans une commande ; cette portion a été volontairement écartée de l'image publiée. Si ce mot de passe a été réutilisé ailleurs, il doit être changé.

![Ajout de tprdp au groupe Utilisateurs du Bureau à distance](images/03-groupe-utilisateurs-bureau-distance.jpg)

#### Vérification du pare-feu Windows

Le **Pare-feu Windows Defender avec fonctions avancées de sécurité** a été ouvert. Les règles entrantes Bureau à distance de type TCP et UDP apparaissent activées dans la liste. L'application Bureau à distance apparaît également dans la liste des applications autorisées.

La capture montre que les profils privé et public sont cochés pour l'application. Pour une utilisation hors du laboratoire, il est préférable de limiter l'autorisation au profil privé et aux réseaux de confiance, plutôt que d'ouvrir inutilement l'accès sur les réseaux publics.

![Règles entrantes et autorisations du pare-feu Windows](images/04-regles-pare-feu-rdp.jpg)

### 4.2. Partie 2 - Utiliser un client RDP depuis Windows

Le client natif **Connexion Bureau à distance** (`mstsc`) a été utilisé. Les captures montrent notamment les paramètres de connexion, d'affichage, de ressources locales, d'expérience et d'authentification avancée.

Un essai complémentaire a consisté à utiliser le client Windows pour joindre le serveur XRDP de la machine Ubuntu à travers un tunnel SSH. Cette connexion est détaillée à la section 4.3. Dans ce cas, le client Windows ne se connecte pas directement au serveur Windows `192.168.1.13` : il utilise le service XRDP de la VM Ubuntu. Les captures ne montrent pas de façon certaine un essai distinct de `mstsc` directement vers le serveur Windows natif ; cet accès est documenté par les essais Remmina et mobile décrits plus loin.

### 4.3. Configuration d'un serveur RDP sur Ubuntu avec XRDP

Le sujet principal porte sur un serveur Windows. Pour compléter les essais, un serveur RDP a également été installé sur la machine virtuelle Ubuntu au moyen de XRDP.

#### Installation et vérification du service

Les commandes suivantes ont été utilisées :

```bash
sudo apt update
sudo apt install xrdp -y
sudo nano /etc/xrdp/xrdp.ini
sudo systemctl status xrdp
```

Le fichier `/etc/xrdp/xrdp.ini` a été ouvert pour consultation. Les captures ne permettent pas d'établir qu'un paramètre particulier y a été modifié ; aucune modification non vérifiée n'est donc attribuée à cette étape.

La sortie de `systemctl status xrdp` montre que le service est **active (running)** et **enabled**. Les journaux indiquent une écoute sur le port `3389`. La commande `ip a` a permis d'identifier l'adresse IPv4 de la VM : `192.168.1.16`.

![État actif du service XRDP](images/05-xrdp-service-actif.jpg)

#### Connexion depuis Windows au serveur XRDP

Pour éviter d'exposer directement le port XRDP sur le réseau, un tunnel SSH a été ouvert depuis PowerShell sur Windows :

```powershell
ssh -L 13389:127.0.0.1:3389 aisha@192.168.1.16
```

Cette commande crée une redirection entre le port local `13389` de Windows et le port `3389` de la machine Ubuntu, vu depuis celle-ci à l'adresse `127.0.0.1`. La fenêtre PowerShell doit rester ouverte pendant l'utilisation du tunnel.

Dans le client **Connexion Bureau à distance**, la cible indiquée est ensuite :

```text
127.0.0.1:13389
```

![Tunnel SSH et cible locale du client Bureau à distance](images/06-tunnel-ssh-et-client-windows.jpg)

Le client a atteint l'écran d'authentification XRDP. La session **Xorg** et le nom d'utilisateur `aisha` sont visibles. Un avertissement de certificat est également apparu lors de la connexion : le client utilisait `127.0.0.1`, alors que le certificat affichait le nom `aisha-VM` et n'était pas émis par une autorité reconnue. Dans un laboratoire, ce certificat ne doit être accepté que si l'identité de la machine attendue a été vérifiée.

La capture confirme l'accès à l'écran de connexion XRDP. Elle ne montre pas le bureau après authentification ; le résultat de cette route est donc présenté comme une connexion jusqu'à l'écran d'authentification, et non comme une session graphique entièrement validée.

![Écran de connexion XRDP avec la session Xorg](images/07-ecran-authentification-xrdp.jpg)

### 4.4. Partie 3 - Connexion depuis un client Linux avec Remmina

Le client Remmina et son module RDP ont été installés sur Ubuntu :

```bash
sudo apt update
sudo apt install remmina remmina-plugin-rdp
```

Un profil de connexion a ensuite été créé avec les paramètres suivants :

| Paramètre | Valeur renseignée |
|---|---|
| Nom du profil | Windows TP RDP |
| Protocole | RDP - Remote Desktop Protocol |
| Serveur | `192.168.1.13` |
| Nom d'utilisateur | `tprdp` |

Le mot de passe est saisi dans l'interface et n'est pas reproduit dans le rapport. Le profil apparaît dans Remmina.

![Installation et profil Remmina vers le serveur Windows](images/08-profil-remmina-vers-windows.jpg)

Lors de la tentative de connexion, Windows a signalé qu'un autre utilisateur était déjà connecté et a demandé si la nouvelle connexion devait le déconnecter. Cette notification indique qu'une session existante devait être remplacée. Les captures fournies montrent le profil et cette demande de confirmation, mais ne montrent pas clairement le bureau Windows final dans la session Remmina. La configuration du client est donc documentée, tandis que le résultat final de cette tentative reste à confirmer.

### 4.5. Partie 4 - Activer le service RDP de VirtualBox

VirtualBox propose un service de bureau à distance distinct de XRDP. Il permet d'accéder à l'écran de la machine virtuelle depuis un client RDP.

Dans les paramètres de la machine virtuelle **UbuntuVM**, la rubrique **Affichage > Bureau à distance** a été utilisée. Les valeurs visibles sont les suivantes :

| Paramètre | Valeur observée |
|---|---|
| Activer le serveur | Activé |
| Port serveur | `3380` |
| Méthode de sécurité | TLS |
| Méthode d'authentification | Aucune |
| Délai d'authentification | `5000` |
| Connexions multiples | Non activé |

![Configuration du serveur VRDP et écoute du port 3380](images/09-configuration-vrdp-et-port.jpg)

La commande exécutée sur Windows pour vérifier l'écoute du port est :

```bat
netstat -an | findstr 3380
```

Le résultat montre que le port `3380` est en écoute sur `0.0.0.0` et sur `[::]`. Le client Windows a ensuite été connecté à l'adresse de l'hôte suivie du port :

```text
192.168.1.13:3380
```

La fenêtre de connexion à distance affiche le bureau Ubuntu de la machine virtuelle. Ce test confirme le fonctionnement du service VRDP de VirtualBox.

![Bureau Ubuntu affiché dans le client RDP via VirtualBox](images/10-session-bureau-a-distance-virtualbox.jpg)

**Point de vigilance :** la fenêtre de configuration VirtualBox affiche également un avertissement « Paramètre invalide détecté ». Malgré cet avertissement, le port apparaît en écoute et la connexion RDP a abouti dans le test. Le paramètre signalé doit néanmoins être vérifié avant toute utilisation durable.

La méthode d'authentification observée est « Aucune ». Le choix de TLS ne remplace pas l'authentification de l'utilisateur. Cette configuration convient uniquement à un essai contrôlé et ne doit pas être considérée comme une configuration sécurisée pour un environnement réel.

### 4.6. Test complémentaire depuis un client RDP mobile

Les captures montrent la configuration d'un client RDP mobile avec le compte `tprdp`, puis l'ouverture d'une session affichant le bureau Windows. Lors de la première saisie du nom du PC, une faute de frappe a été faite : `192.162.1.13`. Avant l'enregistrement du profil, cette valeur a été corrigée en `192.168.1.13`. La capture du profil enregistré confirme la bonne adresse, identique à celle relevée avec `ipconfig` sur Windows. Le bureau Windows s'est ensuite affiché dans la session mobile.

![Première saisie mobile puis profil enregistré avec l'adresse corrigée](images/11-profil-mobile-ip-corrigee.jpg)

![Connexion et affichage du bureau Windows depuis un client mobile](images/12-client-mobile-session-windows.jpg)


## 5. Bilan des tests

| Test | Résultat observé | Bilan |
|---|---|---|
| Vérification de l'édition Windows | Windows 11 Pro identifié | Validé |
| Activation du Bureau à distance Windows | Interrupteur activé | Validé |
| Autorisation du compte `tprdp` | Compte présent dans le groupe Utilisateurs du Bureau à distance | Validé |
| Pare-feu Windows | Règles entrantes RDP TCP et UDP visibles comme activées | Validé |
| Service XRDP sur Ubuntu | Service actif, activé et à l'écoute sur `3389` | Validé |
| Tunnel SSH vers XRDP | Tunnel établi ; le client Windows atteint l'écran de connexion Xorg | Partiellement validé : bureau après authentification non illustré |
| Client Linux Remmina | Profil RDP créé ; demande de remplacement d'une session existante affichée | Partiellement validé : bureau final non illustré |
| Service VRDP de VirtualBox | Port `3380` en écoute et bureau Ubuntu visible depuis Windows | Validé |
| Client RDP mobile | Session connectée et bureau Windows visible ; destination retenue : `192.168.1.13` | Validé |

## 6. Difficultés et observations

### Différence entre RDP, XRDP et VRDP

Les manipulations ont fait intervenir trois services différents. Le Bureau à distance natif de Windows, XRDP sur Ubuntu et VRDP dans VirtualBox utilisent tous un client compatible RDP, mais ils ne fournissent pas le même service. Il faut donc toujours associer le bon port à la bonne destination :

- `3389` : service RDP Windows ou service XRDP sur Ubuntu, selon la machine visée ;
- `3380` : service VRDP configuré dans VirtualBox ;
- `13389` : port local temporaire créé par le tunnel SSH vers le port XRDP `3389`.

### Avertissement de certificat avec XRDP

Le client Windows s'est connecté à `127.0.0.1` par le tunnel SSH, tandis que le certificat présenté portait le nom `aisha-VM`. Le nom ne correspondait donc pas à l'adresse utilisée et le certificat n'était pas reconnu comme émis par une autorité de confiance. Avant d'accepter un tel avertissement, il faut vérifier que le tunnel mène bien à la machine attendue.

### Session Windows déjà ouverte

Lors de l'essai avec Remmina, Windows a signalé qu'un autre utilisateur était déjà connecté. Le client a donc demandé une confirmation avant de remplacer la session existante. Ce comportement doit être pris en compte lors des tests avec plusieurs clients ou plusieurs comptes.

### Avertissement dans VirtualBox

La page de configuration VRDP affichait un avertissement de paramètre invalide. Le test réseau a cependant montré le port `3380` en écoute, et l'accès au bureau Ubuntu a réussi. L'avertissement reste à examiner pour disposer d'une configuration propre.

### Correction d'une faute de saisie dans le profil mobile

La première saisie sur le client mobile comportait une faute de frappe (`192.162.1.13`). La capture suivante montre que le profil a été enregistré avec l'adresse corrigée `192.168.1.13`, identique à celle relevée par `ipconfig`. La faute de frappe n'a donc pas été conservée dans le profil final.

## 7. Sécurité et bonnes pratiques

- Utiliser des mots de passe robustes et différents pour les comptes de test.
- Ne jamais déposer de mot de passe, de clé privée ou d'identifiant sensible dans un dépôt GitHub.
- Limiter les règles de pare-feu RDP au profil réseau privé et aux machines autorisées. Éviter l'exposition du Bureau à distance sur un profil public.
- Ne pas publier directement les ports RDP sur Internet. Préférer un VPN ou un tunnel SSH lorsque cela est adapté.
- Pour le tunnel vers XRDP, conserver le serveur SSH actif et utiliser une redirection vers `127.0.0.1:3389` sur la machine distante.
- Dans VirtualBox, ne pas conserver une méthode d'authentification « Aucune » pour un usage réel. Il faut configurer une authentification adaptée et vérifier les paramètres de sécurité avant d'exposer le service.
- Vérifier l'identité de la machine avant d'accepter un certificat RDP non reconnu.

## 8. Conclusion

Ce TP a permis de mettre en œuvre plusieurs modes d'accès distant avec RDP. Le Bureau à distance a été activé sur un poste Windows 11 Pro, un compte a été autorisé et les règles du pare-feu ont été vérifiées. Un serveur XRDP a également été installé sur Ubuntu et son état de fonctionnement a été contrôlé. L'utilisation de Remmina, du client Windows et d'un client mobile a permis d'étudier plusieurs façons d'ouvrir une session distante.

Le test le plus clairement validé par les captures est celui du service VRDP de VirtualBox : le port `3380` était en écoute et le bureau de la machine virtuelle Ubuntu était visible dans le client Bureau à distance de Windows. Les essais XRDP avec tunnel SSH et Remmina sont documentés, mais les captures disponibles ne montrent pas tous les bureaux finaux après authentification. Ces limites sont conservées dans le bilan afin de distinguer les opérations réalisées des résultats qui restent à confirmer.

## 9. Aide-mémoire des commandes

### Sur Ubuntu - serveur XRDP

```bash
sudo apt update
sudo apt install xrdp -y
sudo nano /etc/xrdp/xrdp.ini
sudo systemctl status xrdp
ip a
```

### Sur Windows - création et autorisation du compte RDP

```bat
net user tprdp * /add
net localgroup "Utilisateurs du Bureau à distance" tprdp /add
net localgroup "Utilisateurs du Bureau à distance"
```

### Sur Windows - tunnel SSH vers XRDP

```powershell
ssh -L 13389:127.0.0.1:3389 aisha@192.168.1.16
```

Adresse à entrer dans **Connexion Bureau à distance** pendant que le tunnel reste ouvert :

```text
127.0.0.1:13389
```

### Sur Windows - vérification du port VRDP de VirtualBox

```bat
netstat -an | findstr 3380
```

Adresse utilisée pour le test VRDP :

```text
192.168.1.13:3380
```

---

**Organisation du dossier :** le présent fichier `README.md` constitue le rapport du TP. Les captures nécessaires sont regroupées dans le sous-dossier `images/` et intégrées ci-dessus à l'aide de chemins relatifs.
