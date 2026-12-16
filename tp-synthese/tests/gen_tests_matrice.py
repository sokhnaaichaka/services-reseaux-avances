#!/usr/bin/env python3
"""Génère la liste des tests de droits à partir de la matrice YAML.

Sortie : une ligne par test, champs séparés par des tabulations :
    utilisateur  partage_smb  droit_attendu  libelle
droit_attendu ∈ {ecriture, lecture, aucun}

Chaque couple (utilisateur, partage) de la matrice donne un test, y
compris les couples SANS droit (on vérifie alors le refus). Pour [homes],
chaque utilisateur doit écrire dans son dossier et être refusé dans celui
d'un autre.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import matrice_lib  # noqa: E402


def main():
    if len(sys.argv) != 2:
        sys.exit("usage : gen_tests_matrice.py matrice-droits.yaml")
    m = matrice_lib.charger(sys.argv[1])
    users = list(m["utilisateurs"])
    for u in users:
        for p in m["partages"]:
            d = matrice_lib.droit_effectif(m, u, p)
            print(f"{u}\t{p['nom']}\t{d}\t{p['nom']}")
    if m["homes"]:
        for i, u in enumerate(users):
            print(f"{u}\t{u}\tecriture\thomes (son dossier)")
            if len(users) > 1:
                autre = users[(i + 1) % len(users)]
                print(f"{u}\t{autre}\taucun\thomes (dossier de {autre})")


if __name__ == "__main__":
    main()
