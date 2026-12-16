# Services Réseaux Avancés

Dépôt regroupant les travaux pratiques du cours **Services Réseaux Avancés**.

## Travaux pratiques

| N° | TP | Dossier | Statut |
|----|----|---------|--------|
| 1 | Mise en place du protocole SSH | [tp_ssh](tp_ssh/) | Réalisé |
| 2 | Bureau à distance avec RDP | [tp_RDP](tp_RDP/) | Réalisé |
| 3 | Configuration et utilisation de VNC et noVNC | [tp_VNC_noVNC](tp_VNC_noVNC/) | Réalisé |
| 4 | Déploiement d'un serveur DHCP avec Kea | [tp_DHCP_Kea](tp_DHCP_Kea/) | Réalisé |
| 5 | Mise en place d'un service DNS avec BIND9 | [TP-DNS](TP-DNS/) | Réalisé |
| 6 | **TP de synthèse** : infrastructure automatisée et portail web intégré (PME SMARTTECH, partage de fichiers Samba) — en binôme | [tp-synthese](tp-synthese/) | Réalisé |

> Cette liste est complétée au fil du semestre, à mesure que de nouveaux TP sont réalisés.

## Organisation du dépôt

```text
services-reseaux-avances/
├── tp_ssh/
│   ├── README.md
│   └── images/
├── tp_RDP/
│   ├── README.md
│   └── images/
├── tp_VNC_noVNC/
│   ├── README.md
│   └── images/
├── tp_DHCP_Kea/
│   ├── README.md
│   └── images/
├── TP-DNS/
│   ├── rapport-dns.md
│   └── images/
├── tp-synthese/
│   ├── rapport.md
│   ├── Rapport TP SYNTHESE.pdf
│   ├── images/
│   ├── conf/       (fichiers de configuration : Kea, DNS, SSH, Samba...)
│   ├── spec/       (matrice des droits)
│   ├── scripts/    (automatisation)
│   ├── tests/      (tests automatisés)
│   └── .gitignore
└── README.md
```

Chaque TP a son propre dossier, avec un rapport en Markdown (objectif, étapes, commandes, captures d'écran, problèmes rencontrés) et un dossier `images/` pour les captures. Le TP de synthèse contient en plus les fichiers de configuration, les scripts et les tests demandés par l'énoncé.

## Environnement

L'environnement de travail dépend du TP (machines virtuelles, systèmes, outils et versions). Il est donc décrit au début du rapport de chaque TP.

## Auteure

**Sokhna Aicha KA** – L3 GLSI-C, ESP/UCAD  
GitHub : [@sokhnaaichaka](https://github.com/sokhnaaichaka)

TP de synthèse réalisé en binôme avec **Fatou MBAYE**.

## Professeur

**Dr Keba GUEYE** – Département Génie Informatique, ESP/UCAD
