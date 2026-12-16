"""Lecture et validation de spec/matrice-droits.yaml.

Module partagé par scripts/appliquer_matrice.py (sur srv) et par
tests/gen_tests_matrice.py (sur cli-linux) : les deux lisent la matrice
de la même façon, donc les tests vérifient exactement ce que le script
a appliqué.
"""
import re
import sys

try:
    import yaml
except ImportError:  # pragma: no cover
    sys.exit("Module PyYAML absent : sudo apt install -y python3-yaml")

DROITS = ("lecture", "ecriture")
NOM_VALIDE = re.compile(r"^[a-z][a-z0-9_-]{0,31}$")
CHIFFREMENTS = ("facultatif", "obligatoire")


class ErreurMatrice(Exception):
    pass


def charger(chemin):
    """Charge le YAML, le valide et renvoie un dictionnaire normalisé."""
    with open(chemin, encoding="utf-8") as f:
        brut = yaml.safe_load(f) or {}

    groupes = list(brut.get("groupes") or [])
    for g in groupes:
        if not NOM_VALIDE.match(str(g)):
            raise ErreurMatrice(f"nom de groupe invalide : {g!r}")

    utilisateurs = {}
    for u in brut.get("utilisateurs") or []:
        nom = str(u.get("nom", ""))
        if not NOM_VALIDE.match(nom):
            raise ErreurMatrice(f"nom d'utilisateur invalide : {nom!r}")
        if nom in utilisateurs:
            raise ErreurMatrice(f"utilisateur en double : {nom}")
        ses_groupes = list(u.get("groupes") or [])
        for g in ses_groupes:
            if g not in groupes:
                raise ErreurMatrice(f"{nom} : groupe inconnu {g!r} (à déclarer dans 'groupes')")
        utilisateurs[nom] = ses_groupes

    partages = []
    noms_partages = set()
    for p in brut.get("partages") or []:
        nom = str(p.get("nom", ""))
        if not NOM_VALIDE.match(nom) or nom in ("homes", "global", "ipc$"):
            raise ErreurMatrice(f"nom de partage invalide : {nom!r}")
        if nom in noms_partages:
            raise ErreurMatrice(f"partage en double : {nom}")
        if nom in utilisateurs:
            raise ErreurMatrice(f"le partage {nom!r} porte le nom d'un utilisateur (conflit avec [homes])")
        noms_partages.add(nom)
        chemin = str(p.get("chemin", ""))
        if not chemin.startswith("/srv/samba/"):
            raise ErreurMatrice(f"{nom} : le chemin doit être sous /srv/samba/")
        chiffrement = p.get("chiffrement", "facultatif")
        if chiffrement not in CHIFFREMENTS:
            raise ErreurMatrice(f"{nom} : chiffrement doit valoir {CHIFFREMENTS}")
        droits = {}
        for cible, droit in (p.get("droits") or {}).items():
            if droit not in DROITS:
                raise ErreurMatrice(f"{nom} : droit {droit!r} invalide pour {cible} ({DROITS})")
            if cible.startswith("@"):
                if cible[1:] not in groupes:
                    raise ErreurMatrice(f"{nom} : groupe inconnu {cible}")
            elif cible not in utilisateurs:
                raise ErreurMatrice(f"{nom} : utilisateur inconnu {cible}")
            droits[cible] = droit
        partages.append({
            "nom": nom,
            "chemin": chemin,
            "commentaire": str(p.get("commentaire", nom)),
            "chiffrement": chiffrement,
            "droits": droits,
        })

    return {
        "domaine": brut.get("domaine", "glsi.lan"),
        "groupes": groupes,
        "utilisateurs": utilisateurs,
        "partages": partages,
        "homes": bool(brut.get("homes", True)),
    }


def droit_effectif(matrice, utilisateur, partage):
    """Droit d'un utilisateur sur un partage : 'ecriture', 'lecture' ou 'aucun'.

    Le droit le plus fort l'emporte (un groupe en écriture + un autre en
    lecture = écriture).
    """
    groupes = matrice["utilisateurs"][utilisateur]
    meilleur = "aucun"
    for cible, droit in partage["droits"].items():
        concerne = (cible == utilisateur) or (cible.startswith("@") and cible[1:] in groupes)
        if concerne:
            if droit == "ecriture":
                return "ecriture"
            meilleur = "lecture"
    return meilleur
