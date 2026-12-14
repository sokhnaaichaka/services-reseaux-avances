# TP DNS — Mise en place de deux serveurs DNS avec BIND9

<p align="center">
<strong>Université Cheikh Anta Diop de Dakar</strong><br>
<strong>École supérieure polytechnique (ESP)</strong><br>
Département Génie informatique<br>
Année universitaire 2026–2027<br>
Licence 3 — Génie logiciel et systèmes d'information (L3 GLSI-C)<br>
<strong>Étudiante : Sokhna Aicha KA</strong><br>
Cours : Services Réseaux Avancés — Dr Keba GUEYE
</p>

---

## Présentation du TP

Dans ce TP, j'ai mis en place un petit réseau DNS pour le domaine `groupe12.lab`. Le but était de permettre aux machines de se retrouver grâce à leurs noms, sans devoir retenir leurs adresses IP.

J'ai utilisé deux serveurs DNS : `ns1`, qui contient les fichiers de référence, et `ns2`, qui reçoit une copie de ces fichiers. J'ai ensuite raccordé un client au réseau pour vérifier que les deux serveurs répondaient correctement.

Pour faire fonctionner le service DNS, j'ai utilisé **BIND9**, un logiciel qui permet à un serveur de répondre aux demandes de traduction entre les noms et les adresses IP.

Le rapport suit les étapes réellement effectuées pendant les séances des 13 et 14 décembre 2026. Les éventuels points à vérifier sont indiqués à la fin, afin de ne pas présenter comme corrigé quelque chose qui ne l'a pas encore été.

## Sommaire

- [1. Ce qu'il fallait réaliser](#1-ce-quil-fallait-réaliser)
- [2. Présentation du réseau](#2-présentation-du-réseau)
- [3. Préparation et installation de ns1](#3-préparation-et-installation-de-ns1)
- [4. Réglages de BIND9 sur ns1](#4-réglages-de-bind9-sur-ns1)
- [5. Création des deux zones DNS](#5-création-des-deux-zones-dns)
- [6. Vérification du serveur ns1](#6-vérification-du-serveur-ns1)
- [7. Mise en place de ns2](#7-mise-en-place-de-ns2)
- [8. Préparation du client](#8-préparation-du-client)
- [9. Vérification des réponses DNS](#9-vérification-des-réponses-dns)
- [10. Essai avec ns1 arrêté](#10-essai-avec-ns1-arrêté)
- [11. Problèmes rencontrés et solutions](#11-problèmes-rencontrés-et-solutions)
- [12. Quelques points à vérifier](#12-quelques-points-à-vérifier)
- [13. Conclusion](#13-conclusion)
- [Annexe — Commandes principales](#annexe--commandes-principales)

## 1. Ce qu'il fallait réaliser

L'objectif du TP était de créer un service DNS pour le réseau du groupe. Pour cela, il fallait :

1. Installer BIND9 sur un serveur Ubuntu.
2. Créer la zone directe, qui permet de retrouver une adresse IP à partir d'un nom.
3. Créer la zone inverse, qui permet de retrouver un nom à partir d'une adresse IP.
4. Ajouter plusieurs types d'informations DNS : adresses, alias, serveur de messagerie, texte et noms des serveurs DNS.
5. Préparer un deuxième serveur DNS pour qu'il reçoive une copie des zones du premier.
6. Configurer un ordinateur client pour qu'il utilise nos deux serveurs DNS.
7. Faire des essais pour vérifier que les noms sont bien reconnus et que le deuxième serveur peut répondre lorsque le premier est arrêté.

## 2. Présentation du réseau

### 2.1. Les machines et les logiciels utilisés

Le réseau a été créé dans **Oracle VirtualBox**, qui permet de faire fonctionner plusieurs ordinateurs virtuels sur un même ordinateur physique.

Les éléments utilisés sont :

- **ns1** : premier serveur DNS, avec Ubuntu Server 26.04.1 LTS et BIND9 ;
- **ns2** : deuxième serveur DNS, préparé à partir d'une copie de ns1 ;
- **client-dhcp1** : ordinateur utilisé pour envoyer des demandes DNS et vérifier les réponses ;
- **groupe12-lan** : réseau interne VirtualBox qui relie les machines du TP ;
- **groupe12.lab** : nom du domaine local utilisé pendant les essais.

Les serveurs et le client possèdent aussi une interface NAT. Elle leur permet notamment d'accéder à Internet. L'autre interface est reliée au réseau interne du TP.

![Adaptateur NAT de ns1](images/01-adaptateur-nat-ns1.png)

*Figure 1 — La première carte réseau de ns1 est configurée en NAT.*

![Réseau interne de ns1](images/02-reseau-interne-ns1.png)

*Figure 2 — La deuxième carte réseau de ns1 est reliée au réseau interne `groupe12-lan`.*

### 2.2. Adresses utilisées

Chaque machine possède une adresse IP sur le réseau du TP. Une adresse IP est l'identifiant qui permet de joindre une machine sur le réseau.

| Machine / nom utilisé dans le DNS | Rôle | Adresse IP |
|---|---|---:|
| `ns1.groupe12.lab` | Serveur DNS principal | `192.168.12.10/24` |
| `ns2.groupe12.lab` | Serveur DNS secondaire | `192.168.12.11/24` |
| `dhcp.groupe12.lab` | Nom du serveur DHCP enregistré dans le DNS | `192.168.12.5` |
| `srv-web.groupe12.lab` | Nom du serveur Web enregistré dans le DNS | `192.168.12.20` |
| `client-dhcp1` | Ordinateur utilisé pour les tests | `192.168.12.50/24` |

Les adresses `.5` et `.20` sont présentes dans les fichiers DNS. Dans ce rapport, cela prouve que leurs noms sont enregistrés ; cela ne constitue pas un nouveau test des services DHCP ou Web, qui ont été traités dans d'autres TP.

![Adresse de ns1](images/03-adressage-ns1.png)

*Figure 3 — L'interface interne de ns1 utilise l'adresse `192.168.12.10/24`.*

![Adresse de ns2](images/04-adressage-ns2.png)

*Figure 4 — La copie de ns1 a été renommée ns2 et utilise l'adresse `192.168.12.11/24`.*

### 2.3. Comment les machines sont organisées

Le schéma ci-dessous résume le fonctionnement prévu : le client envoie ses demandes DNS à ns1 ou à ns2. Ns1 garde les fichiers de référence et en transmet une copie à ns2.

```mermaid
flowchart TB
    C[Client — 192.168.12.50]
    N1[ns1 — DNS principal\n192.168.12.10]
    N2[ns2 — DNS secondaire\n192.168.12.11]
    Z1[(Zone directe\ngroupe12.lab)]
    Z2[(Zone inverse\n12.168.192.in-addr.arpa)]
    C -->|Demandes DNS| N1
    C -->|Demandes DNS| N2
    N1 --> Z1
    N1 --> Z2
    N1 -->|Envoi d'une copie des zones| N2
```

## 3. Préparation et installation de ns1

J'ai commencé par préparer la machine `ns1` dans VirtualBox. Elle possède deux cartes réseau : une en NAT et une autre reliée au réseau interne. L'adresse de la carte interne a été fixée à `192.168.12.10/24`.

J'ai ensuite mis à jour la liste des logiciels disponibles, puis installé BIND9 et ses outils avec les commandes suivantes :

```bash
sudo apt update
sudo apt install bind9 bind9-utils bind9-dnsutils -y
```

BIND9 est le programme qui fait fonctionner le serveur DNS. Les utilitaires installés avec lui permettent notamment de vérifier les fichiers et de faire des essais avec la commande `dig`.

![Installation de BIND9 et des utilitaires](images/installation-bind9.png)

*Figure 5 — Installation de BIND9 et des outils nécessaires.*

## 4. Réglages de BIND9 sur ns1

### 4.1. Qui peut interroger le serveur ?

J'ai réglé le fichier `/etc/bind/named.conf.options` pour que les machines du réseau du TP puissent interroger le serveur DNS. La partie appelée `trusted` regroupe les machines autorisées : la machine elle-même (`localhost`) et les ordinateurs du réseau `192.168.12.0/24`.

J'ai également indiqué deux serveurs DNS publics (`8.8.8.8` et `1.1.1.1`) comme relais pour les demandes concernant des noms extérieurs à notre domaine local. Ainsi, ns1 peut aussi chercher des noms comme `google.com`.

Voici les principales lignes de la configuration utilisée :

```conf
acl "trusted" {
    localhost;
    192.168.12.0/24;
};

options {
    directory "/var/cache/bind";
    recursion yes;
    allow-recursion { trusted; };
    allow-query { trusted; };
    listen-on { 127.0.0.1; 192.168.12.10; };
    forwarders {
        8.8.8.8;
        1.1.1.1;
    };
    dnssec-validation auto;
};
```

En termes simples, ces réglages disent à ns1 : « accepte les demandes venant de notre réseau et, pour les noms que tu ne connais pas, demande de l'aide aux serveurs relais indiqués ».

![Options BIND9 sur ns1](images/05-options-bind-ns1.png)

*Figure 6 — Les réglages généraux de BIND9 sur ns1.*

### 4.2. Déclaration des zones

J'ai ensuite indiqué à BIND9 les deux parties du domaine qu'il devait gérer. Ces parties sont appelées des **zones DNS** :

- la zone directe `groupe12.lab` ;
- la zone inverse `12.168.192.in-addr.arpa`, utilisée pour les adresses du réseau `192.168.12.0/24`.

Au départ, ces deux zones sont déclarées sur ns1 comme des zones principales (`master`). Le fichier concerné est `/etc/bind/named.conf.local`.

```conf
zone "groupe12.lab" {
    type master;
    file "/etc/bind/zones/db.groupe12.lab";
};

zone "12.168.192.in-addr.arpa" {
    type master;
    file "/etc/bind/zones/db.192.168.12";
};
```

![Déclaration des zones sur ns1](images/06-declaration-zones-primaires.png)

*Figure 7 — Les deux zones déclarées sur le serveur principal.*

## 5. Création des deux zones DNS

J'ai créé le dossier `/etc/bind/zones` pour y ranger les fichiers contenant les informations de notre domaine.

### 5.1. La zone directe : retrouver l'adresse à partir du nom

Le fichier de la zone directe est :

```text
/etc/bind/zones/db.groupe12.lab
```

Cette zone contient les correspondances entre les noms des machines et leurs adresses IP. Elle contient aussi quelques autres informations utiles au domaine.

Le tableau suivant résume les enregistrements ajoutés :

| Nom | Type | Ce que cela indique |
|---|---|---|
| `@` | NS | Les serveurs DNS du domaine sont ns1 et ns2. |
| `ns1` | A | L'adresse de ns1 est `192.168.12.10`. |
| `ns2` | A | L'adresse de ns2 est `192.168.12.11`. |
| `dhcp` | A | L'adresse associée au nom dhcp est `192.168.12.5`. |
| `srv-web` | A | L'adresse associée au serveur Web est `192.168.12.20`. |
| `ssh` | CNAME | `ssh` est un autre nom pour `srv-web.groupe12.lab`. |
| `novnc` | CNAME | `novnc` est un autre nom pour `srv-web.groupe12.lab`. |
| `@` | MX | Le serveur de messagerie indiqué est `srv-web.groupe12.lab`, avec la priorité 10. |
| `@` | TXT | Une courte phrase descriptive est enregistrée pour le domaine. |

Les types d'enregistrements les plus importants se comprennent ainsi :

- **A** : associe un nom à une adresse IPv4 ;
- **CNAME** : donne un autre nom pour une machine ou un service ;
- **MX** : indique quel serveur est prévu pour recevoir les courriels du domaine ;
- **TXT** : conserve un texte associé au domaine ;
- **NS** : indique quels serveurs DNS connaissent officiellement la zone.

La zone contient aussi un bloc **SOA**. C'est une sorte de fiche d'identité de la zone : il indique notamment le serveur principal et un numéro de série. Ce numéro sert à savoir si la copie de ns2 doit être mise à jour.

Les valeurs visibles dans le fichier sont les suivantes :

| Paramètre SOA | Valeur affichée |
|---|---:|
| TTL par défaut | `604800` secondes |
| Numéro de série | `2026121301` |
| Refresh | `604800` secondes |
| Retry | `86400` secondes |
| Expire | `2419200` secondes |
| TTL négatif | `604800` secondes |

![Fichier de zone directe](images/07-zone-directe.png)

*Figure 8 — Le fichier de la zone directe et les différents enregistrements.*

### 5.2. La zone inverse : retrouver le nom à partir de l'adresse

Le deuxième fichier est :

```text
/etc/bind/zones/db.192.168.12
```

La zone inverse fait le chemin opposé à la zone directe : on part d'une adresse IP pour retrouver le nom qui lui correspond. Pour cela, on utilise des enregistrements **PTR**.

Les correspondances ajoutées sont :

| Adresse IP | Nom retrouvé |
|---|---|
| `192.168.12.5` | `dhcp.groupe12.lab.` |
| `192.168.12.10` | `ns1.groupe12.lab.` |
| `192.168.12.11` | `ns2.groupe12.lab.` |
| `192.168.12.20` | `srv-web.groupe12.lab.` |

![Fichier de zone inverse](images/08-zone-inverse.png)

*Figure 9 — Le fichier de la zone inverse et les correspondances entre les adresses et les noms.*

## 6. Vérification du serveur ns1

Avant de relancer BIND9, j'ai vérifié que les deux fichiers de zone étaient corrects. Pour cela, j'ai utilisé `named-checkzone` :

```bash
sudo named-checkzone groupe12.lab /etc/bind/zones/db.groupe12.lab
sudo named-checkzone 12.168.192.in-addr.arpa /etc/bind/zones/db.192.168.12
```

Les deux vérifications ont affiché `OK`. Elles ont aussi affiché le numéro de série `2026121301`.

![Validation de la zone directe](images/09-validation-zone-directe.png)

*Figure 10 — La vérification de la zone directe se termine par `OK`.*

![Validation de la zone inverse](images/10-validation-zone-inverse.png)

*Figure 11 — La vérification de la zone inverse se termine par `OK`.*

J'ai ensuite vérifié l'ensemble de la configuration avec :

```bash
sudo named-checkconf
```

Au début, une erreur venait d'un point-virgule manquant dans un fichier de configuration. Après correction, la commande n'a plus affiché d'erreur. J'ai alors redémarré BIND9 et vérifié que le service était bien actif.

## 7. Mise en place de ns2

### 7.1. Création de la deuxième machine

Pour ne pas réinstaller Ubuntu, j'ai créé `ns2` en faisant une copie complète de `ns1` dans VirtualBox. Comme il s'agissait d'une copie, j'ai ensuite changé son nom en `ns2` et son adresse IP interne en `192.168.12.11/24`.

J'ai aussi renouvelé l'identifiant de la machine et ses clés SSH afin que le clone ait sa propre identité. Enfin, j'ai arrêté BIND9 sur le clone pendant sa reconfiguration, car il avait au départ les mêmes réglages que le serveur principal.

### 7.2. Autoriser ns2 à recevoir une copie des zones

Sur ns1, j'ai ajouté la ligne suivante dans chacune des deux déclarations de zone :

```conf
allow-transfer { 192.168.12.11; };
```

Cela signifie que ns1 autorise l'adresse de ns2 à recevoir une copie des informations DNS. Les transferts ne sont donc pas ouverts à toutes les machines du réseau.

![Autorisation du transfert sur ns1](images/11-autorisation-transfert-ns1.png)

*Figure 12 — ns1 autorise ns2 (`192.168.12.11`) à recevoir les deux zones.*

Après cette modification, j'ai vérifié la configuration et redémarré le service :

```bash
sudo named-checkconf && sudo systemctl restart bind9 && sudo systemctl is-active bind9
```

Le résultat affiché était `active`.

### 7.3. Régler BIND9 sur ns2

Sur ns2, j'ai adapté le fichier `/etc/bind/named.conf.options` pour que le serveur écoute sur sa propre adresse IP :

```conf
listen-on { 127.0.0.1; 192.168.12.11; };
```

Les autres réglages utiles au réseau du TP ont été conservés.

![Options BIND9 sur ns2](images/12-options-bind-ns2.png)

*Figure 13 — Les réglages de BIND9 sur ns2.*

### 7.4. Indiquer à ns2 où trouver les zones

Dans `/etc/bind/named.conf.local`, j'ai déclaré les deux zones comme des zones secondaires (`secondary`). Contrairement à ns1, ns2 ne modifie pas les fichiers d'origine : il reçoit les copies depuis ns1, dont l'adresse est `192.168.12.10`.

```conf
zone "groupe12.lab" {
    type secondary;
    primaries { 192.168.12.10; };
    file "/var/cache/bind/db.groupe12.lab";
};

zone "12.168.192.in-addr.arpa" {
    type secondary;
    primaries { 192.168.12.10; };
    file "/var/cache/bind/db.192.168.12";
};
```

Les copies reçues sont enregistrées dans `/var/cache/bind`.

![Déclaration des zones secondaires sur ns2](images/13-declaration-zones-secondaires-ns2.png)

*Figure 14 — ns2 est déclaré comme serveur secondaire pour les deux zones.*

### 7.5. Vérifier que le transfert a fonctionné

Après avoir vérifié la configuration avec `named-checkconf`, j'ai redémarré BIND9 sur ns2. Les messages affichés par le service ont confirmé que les deux zones avaient bien été reçues depuis `192.168.12.10` :

- la zone directe `groupe12.lab` ;
- la zone inverse `12.168.192.in-addr.arpa`.

Pour les deux zones, le transfert s'est terminé avec le statut `success` et le numéro de série `2026121301`.

![Transfert des deux zones vers ns2](images/14-transfert-zones-reussi-ns2.png)

*Figure 15 — Les messages indiquent que les deux zones ont été transférées avec succès vers ns2.*

## 8. Préparation du client

### 8.1. Le raccorder au bon réseau

J'ai utilisé la machine virtuelle `client-dhcp1` pour effectuer les essais. Au départ, sa deuxième carte réseau était raccordée à un autre réseau interne, appelé `dhcp-lan`. Elle ne pouvait donc pas joindre ns1 et ns2.

J'ai changé le nom du réseau interne de cette carte pour `groupe12-lan`, afin que le client soit sur le même réseau que les deux serveurs DNS.

![Adaptateur interne du client](images/15-reseau-interne-client.png)

*Figure 16 — La deuxième carte réseau du client est raccordée à `groupe12-lan`.*

### 8.2. Donner une adresse au client

L'interface interne `enp0s8` n'avait pas d'adresse IPv4. Pour réaliser les tests DNS, je lui ai attribué l'adresse `192.168.12.50/24`.

![Adresse IPv4 du client](images/16-adresse-ip-client.png)

*Figure 17 — Le client utilise l'adresse `192.168.12.50/24` sur le réseau du TP.*

### 8.3. Indiquer au client quels DNS utiliser

J'ai configuré le profil réseau `enp0s8` avec les adresses des deux serveurs DNS et le nom de domaine local :

| Réglage | Valeur |
|---|---|
| Adresse du client | `192.168.12.50/24` |
| DNS principal | `192.168.12.10` (ns1) |
| DNS secondaire | `192.168.12.11` (ns2) |
| Domaine de recherche | `groupe12.lab` |

Les commandes utilisées avec NetworkManager étaient :

```bash
sudo nmcli connection modify enp0s8 \
  ipv4.dns "192.168.12.10 192.168.12.11" \
  ipv4.dns-search "groupe12.lab" \
  ipv4.ignore-auto-dns yes

sudo nmcli connection down enp0s8
sudo nmcli connection up enp0s8
```

La commande `resolvectl status` a ensuite confirmé que les deux adresses DNS et le domaine `groupe12.lab` étaient bien enregistrés sur `enp0s8`.

L'autre interface, `enp0s3`, est restée en NAT et a conservé les paramètres DNS du réseau NAT. Cela permet de garder l'accès à Internet tout en utilisant nos DNS pour le réseau du TP.

![État DNS du client](images/17-dns-configure-client.png)

*Figure 18 — Le client affiche ns1 et ns2 comme serveurs DNS de l'interface interne.*

## 9. Vérification des réponses DNS

Pour vérifier le fonctionnement, j'ai utilisé la commande `dig`. Elle permet de poser une question à un serveur DNS et d'afficher sa réponse. Dans les commandes ci-dessous, `@192.168.12.10` signifie que la question est envoyée directement à ns1 ; `@192.168.12.11` l'envoie à ns2.

### 9.1. Vérifier que ns1 et ns2 connaissent le nom de ns1

J'ai demandé l'adresse IP de `ns1.groupe12.lab` aux deux serveurs :

```bash
dig @192.168.12.10 ns1.groupe12.lab A
dig @192.168.12.11 ns1.groupe12.lab A
```

Les deux serveurs ont donné la bonne réponse : `192.168.12.10`.

![A de ns1 via ns1](images/18-test-a-ns1-via-ns1.png)

*Figure 19 — ns1 donne la bonne adresse de `ns1.groupe12.lab`.*

![A de ns1 via ns2](images/19-test-a-ns1-via-ns2.png)

*Figure 20 — ns2 donne également la bonne adresse de `ns1.groupe12.lab`.*

### 9.2. Vérifier le nom du serveur Web

```bash
dig @192.168.12.10 srv-web.groupe12.lab A
```

Le serveur DNS a retourné `192.168.12.20` pour `srv-web.groupe12.lab`.

![Enregistrement A de srv-web](images/20-test-a-srv-web.png)

*Figure 21 — Le nom du serveur Web est associé à `192.168.12.20`.*

### 9.3. Vérifier les deux alias

Un alias est un deuxième nom qui renvoie vers un nom déjà enregistré. Dans notre zone, `ssh` et `novnc` renvoient tous les deux vers `srv-web.groupe12.lab`.

```bash
dig @192.168.12.10 ssh.groupe12.lab CNAME
dig @192.168.12.10 novnc.groupe12.lab CNAME
```

Les deux commandes ont retourné `srv-web.groupe12.lab.` comme destination.

![CNAME SSH](images/21-test-cname-ssh.png)

*Figure 22 — L'alias `ssh.groupe12.lab` renvoie vers `srv-web.groupe12.lab`.*

![CNAME noVNC](images/22-test-cname-novnc.png)

*Figure 23 — L'alias `novnc.groupe12.lab` renvoie également vers `srv-web.groupe12.lab`.*

### 9.4. Vérifier l'enregistrement MX

L'enregistrement MX indique quel serveur est prévu pour recevoir les messages du domaine. J'ai vérifié sa valeur avec :

```bash
dig @192.168.12.10 groupe12.lab MX
```

La réponse indique une priorité de `10` et le serveur `srv-web.groupe12.lab`. La réponse supplémentaire donne aussi son adresse IP : `192.168.12.20`.

![Enregistrement MX](images/23-test-enregistrement-mx.png)

*Figure 24 — Le domaine indique `srv-web.groupe12.lab` comme serveur de messagerie, avec la priorité 10.*

### 9.5. Vérifier l'enregistrement TXT

L'enregistrement TXT permet de garder une courte information sous le nom du domaine. Je l'ai vérifié avec :

```bash
dig @192.168.12.10 groupe12.lab TXT
```

Le serveur a retourné le texte : `Services Reseaux Avances - Groupe 12`.

![Enregistrement TXT](images/24-test-enregistrement-txt.png)

*Figure 25 — Le texte enregistré pour `groupe12.lab` est bien retourné.*

### 9.6. Vérifier les recherches inverses

J'ai ensuite vérifié que chaque adresse IP permettait de retrouver le nom correspondant. La commande `dig -x` sert précisément à faire ce type de recherche.

```bash
dig @192.168.12.10 -x 192.168.12.10
dig @192.168.12.10 -x 192.168.12.11
dig @192.168.12.10 -x 192.168.12.20
```

Les résultats sont les suivants :

| Adresse testée | Nom retourné |
|---|---|
| `192.168.12.10` | `ns1.groupe12.lab.` |
| `192.168.12.11` | `ns2.groupe12.lab.` |
| `192.168.12.20` | `srv-web.groupe12.lab.` |

![PTR de ns1](images/25-test-ptr-ns1.png)

*Figure 26 — L'adresse de ns1 permet de retrouver `ns1.groupe12.lab`.*

![PTR de ns2](images/26-test-ptr-ns2.png)

*Figure 27 — L'adresse de ns2 permet de retrouver `ns2.groupe12.lab`.*

![PTR de srv-web](images/27-test-ptr-srv-web.png)

*Figure 28 — L'adresse du serveur Web permet de retrouver `srv-web.groupe12.lab`.*

### 9.7. Vérifier la recherche d'un nom extérieur et le cache

J'ai aussi vérifié que ns1 pouvait trouver un nom qui ne fait pas partie de notre domaine local, en demandant l'adresse de `google.com` :

```bash
dig @192.168.12.10 google.com A
```

La première demande a réussi (`NOERROR`) et a pris `107 ms`. J'ai ensuite relancé exactement la même commande. La deuxième réponse est arrivée en `9 ms`.

La deuxième demande a été beaucoup plus rapide. C'est cohérent avec le fonctionnement du **cache DNS** : le serveur garde temporairement les réponses déjà obtenues pour éviter de refaire toute la recherche à chaque fois.

![Première requête récursive vers Google](images/28-recursivite-google-premiere-requete.png)

*Figure 29 — Première recherche de `google.com`, en 107 ms.*

![Deuxième requête vers Google](images/29-cache-google-deuxieme-requete.png)

*Figure 30 — Deuxième recherche de `google.com`, en 9 ms.*

### 9.8. Vérifier le client sans préciser le serveur DNS

J'ai enfin lancé les commandes suivantes sans ajouter l'adresse d'un serveur DNS :

```bash
dig ns1.groupe12.lab
dig srv-web.groupe12.lab
```

Les deux noms ont été trouvés : ns1 correspond à `192.168.12.10` et le serveur Web à `192.168.12.20`.

Dans les résultats, `127.0.0.53` apparaît comme serveur interrogé. C'est le petit résolveur local utilisé par Ubuntu. Il transmet les demandes aux serveurs DNS configurés sur la carte réseau. La commande `resolvectl status` a montré que, sur l'interface interne, ces serveurs sont bien `192.168.12.10` et `192.168.12.11`.

![Résolution par le DNS par défaut du client — ns1](images/30-resolution-par-dns-client.png)

*Figure 31 — Le client retrouve ns1 sans qu'il soit nécessaire de préciser l'adresse du serveur DNS dans la commande.*

![Résolution par le DNS par défaut du client — srv-web](images/31-resolution-srv-web-par-dns-client.png)

*Figure 32 — Le client retrouve également le serveur Web avec sa configuration DNS habituelle.*

## 10. Essai avec ns1 arrêté

Pour vérifier que le deuxième serveur pouvait continuer à répondre, j'ai arrêté temporairement BIND9 sur ns1 :

```bash
sudo systemctl stop bind9
sudo systemctl is-active bind9
```

La commande a affiché `inactive`, ce qui confirme que le service DNS de ns1 était arrêté.

![Arrêt du service BIND9 sur ns1](images/32-arret-bind9-ns1.png)

*Figure 33 — Le service BIND9 de ns1 est arrêté pour le test.*

Pendant cet arrêt, j'ai interrogé directement ns2 pour lui demander les informations principales de notre domaine :

```bash
dig +norecurse @192.168.12.11 groupe12.lab SOA
```

La réponse a été positive (`NOERROR`) et contenait le drapeau `aa`. Ce drapeau indique que ns2 possède bien les informations de la zone et répond en tant que serveur faisant autorité. Le numéro de série retourné était `2026121301`.

J'ai aussi demandé directement à ns2 l'adresse de `srv-web.groupe12.lab` :

```bash
dig @192.168.12.11 srv-web.groupe12.lab A
```

La réponse a été `192.168.12.20`, avec le drapeau `aa`. Ces essais montrent que ns2 peut continuer à répondre même lorsque le service DNS de ns1 est arrêté.

![Réponse autoritaire de ns2 pendant l'arrêt de ns1](images/34-reponse-autoritaire-ns2-pendant-arret-ns1.png)

*Figure 34 — ns2 répond avec autorité à une demande SOA alors que le service DNS de ns1 est arrêté.*

Une commande sans serveur DNS précisé a également retourné une réponse pendant cette période. Cependant, le résultat affiche seulement `127.0.0.53`, le résolveur local d'Ubuntu. Il ne permet donc pas de savoir avec certitude si la réponse venait de ns2 ou d'une information déjà gardée en mémoire. Je ne présente donc pas ce résultat comme une preuve du changement automatique de serveur par le client.

![Requête par défaut pendant l'arrêt de ns1](images/33-requete-par-defaut-pendant-arret-ns1.png)

*Figure 35 — Une réponse est obtenue par le résolveur local, mais le serveur DNS utilisé derrière lui n'est pas visible.*

Après les essais, j'ai remis ns1 en marche :

```bash
sudo systemctl start bind9
sudo systemctl is-active bind9
```

Le résultat était `active`. J'ai ensuite interrogé séparément ns1 et ns2 pour vérifier que les deux répondaient de nouveau avec le même numéro de série `2026121301`.

![Redémarrage de ns1](images/35-redemarrage-bind9-ns1.png)

*Figure 36 — Le service DNS de ns1 a été redémarré et est redevenu actif.*

![SOA final de ns1](images/36-soa-final-ns1.png)

*Figure 37 — ns1 répond de nouveau pour la zone `groupe12.lab`.*

![SOA final de ns2](images/37-soa-final-ns2.png)

*Figure 38 — ns2 répond également pour la même zone, avec le même numéro de série.*

## 11. Problèmes rencontrés et solutions

Pendant le TP, quelques difficultés se sont présentées. Voici comment elles ont été réglées :

| Problème rencontré | Ce que j'ai fait |
|---|---|
| Une erreur de syntaxe dans un fichier BIND9 à cause d'un point-virgule manquant. | J'ai corrigé le fichier et relancé `named-checkconf` pour vérifier qu'il n'y avait plus d'erreur. |
| Le deuxième serveur n'avait pas encore été créé. | J'ai fait une copie de ns1 dans VirtualBox, puis j'ai changé son nom et son adresse IP. |
| La copie de ns1 avait gardé certains éléments d'identification de la machine d'origine. | J'ai changé l'identifiant système et créé de nouvelles clés SSH pour ns2. |
| ns2 ne pouvait pas recevoir les zones de ns1. | J'ai ajouté l'autorisation `allow-transfer` pour l'adresse de ns2 dans les deux zones. |
| Le client était raccordé à un autre réseau interne (`dhcp-lan`). | J'ai raccordé sa deuxième carte au même réseau que les serveurs : `groupe12-lan`. |
| Le client n'avait pas d'adresse IPv4 sur son interface interne. | Je lui ai attribué `192.168.12.50/24` pour pouvoir réaliser les tests. |
| Le client utilisait encore le DNS de son réseau NAT pour certaines demandes. | J'ai configuré les DNS `192.168.12.10` et `192.168.12.11` sur son interface interne. |

## 12. Quelques points à vérifier

### 12.1. Adresse de contact dans le SOA

Sur la capture du fichier `db.groupe12.lab`, l'adresse de contact du SOA apparaît ainsi :

```text
admin.roupe12.lab.
```

Il manque peut-être la lettre `g` au début de `groupe12`. Il faut vérifier le fichier réel sur ns1 avant la remise définitive. Si la valeur doit être corrigée, il faudra aussi augmenter le numéro de série de la zone, vérifier le fichier, puis s'assurer que ns2 reçoit bien la nouvelle version.

### 12.2. Durée du cache négatif

La capture de la zone directe affiche un TTL négatif de `604800` secondes, soit 7 jours. Le cours conseille plutôt une durée d'une à trois heures. Cette valeur est donc à revoir si l'on veut se rapprocher de la recommandation du cours. Elle n'a pas été modifiée pendant les essais présentés dans ce rapport.

### 12.3. Limite du test de basculement

Les essais prouvent que ns2 possède une copie de la zone et qu'il peut répondre avec autorité lorsque BIND9 est arrêté sur ns1. En revanche, les captures ne permettent pas de confirmer que le client passe automatiquement de ns1 à ns2 sans intervention. Ce point n'est donc pas présenté comme entièrement testé.

## 13. Conclusion

Ce TP m'a permis de mettre en place un service DNS local pour le domaine `groupe12.lab`. J'ai installé BIND9 sur ns1, créé les zones directe et inverse, puis ajouté les informations nécessaires pour retrouver les machines à partir de leurs noms ou de leurs adresses IP.

J'ai ensuite préparé ns2 à partir d'une copie de ns1 et configuré le transfert des deux zones. Les tests ont montré que ns1 et ns2 répondent correctement aux demandes DNS et que ns2 peut continuer à donner les informations du domaine lorsque le service DNS de ns1 est arrêté.

Enfin, j'ai raccordé un client au réseau du TP, configuré ses deux serveurs DNS et vérifié plusieurs types de réponses : A, CNAME, MX, TXT et PTR. J'ai aussi testé la recherche d'un nom extérieur et observé que la deuxième demande était plus rapide grâce au cache.

Le service DNS principal et le service secondaire fonctionnent donc comme prévu dans les essais réalisés. Les quelques points signalés dans la section précédente restent à vérifier avant de considérer le dossier comme totalement finalisé.

## Annexe — Commandes principales

Voici les commandes que j'ai le plus utilisées pendant le TP, avec leur utilité :

| Commande | À quoi elle sert |
|---|---|
| `sudo apt update` | Met à jour la liste des logiciels disponibles. |
| `sudo apt install bind9 bind9-utils bind9-dnsutils -y` | Installe BIND9 et ses outils. |
| `sudo named-checkconf` | Vérifie la syntaxe des fichiers de configuration BIND9. |
| `sudo named-checkzone groupe12.lab /etc/bind/zones/db.groupe12.lab` | Vérifie le fichier de la zone directe. |
| `sudo named-checkzone 12.168.192.in-addr.arpa /etc/bind/zones/db.192.168.12` | Vérifie le fichier de la zone inverse. |
| `sudo systemctl status bind9` | Affiche l'état du service DNS. |
| `sudo systemctl restart bind9` | Redémarre le service DNS. |
| `dig @192.168.12.10 ns1.groupe12.lab A` | Demande à ns1 l'adresse de ns1. |
| `dig @192.168.12.11 ns1.groupe12.lab A` | Pose la même question à ns2. |
| `dig @192.168.12.10 -x 192.168.12.10` | Recherche le nom associé à l'adresse de ns1. |
| `dig @192.168.12.10 google.com A` | Demande à ns1 de trouver l'adresse de google.com. |
| `resolvectl status` | Affiche les serveurs DNS utilisés par les interfaces du client. |
| `sudo resolvectl flush-caches` | Vide le cache DNS local du client. |
