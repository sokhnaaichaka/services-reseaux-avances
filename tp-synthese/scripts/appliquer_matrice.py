#!/usr/bin/env python3
"""Applique spec/matrice-droits.yaml sur srv.

Crée ou met à jour : groupes Linux, utilisateurs Linux, comptes Samba,
dossiers partagés (avec ACL POSIX) et sections Samba des partages.

Relançable sans erreur ni doublon (idempotent) : chaque étape vérifie
d'abord l'état actuel et n'agit que s'il y a une différence.

Usage (sur srv) :
    sudo ./scripts/appliquer_matrice.py                # appliquer
    sudo ./scripts/appliquer_matrice.py --simulation   # montrer sans rien changer
    sudo ./scripts/appliquer_matrice.py --nouveau-mdp bouki   # régénérer un mot de passe

Mots de passe : générés aléatoirement à la création, jamais affichés ni
versionnés. Ils sont rangés, un fichier par compte, dans
~<admin>/.smarttech/creds/<compte>.cred (droits 600), au format
"credentials" de smbclient/mount.cifs. Les tests de cli-linux les
récupèrent par SSH (clé).
"""
import argparse
import grp
import os
import pwd
import secrets
import shutil
import subprocess
import sys

ICI = os.path.dirname(os.path.abspath(__file__))
RACINE_TP = os.path.dirname(ICI)
sys.path.insert(0, ICI)
import matrice_lib  # noqa: E402

YAML = os.path.join(RACINE_TP, "spec", "matrice-droits.yaml")
SMB_GENERE = "/etc/samba/smarttech-partages.conf"
SMB_COPIE_DEPOT = os.path.join(RACINE_TP, "conf", "samba", "smarttech-partages.conf")
MARQUEUR = "SMARTTECH"          # champ GECOS des comptes gérés par ce script
WORKGROUP = "SMARTTECH"

SIMULATION = False
compteurs = {"modifie": 0, "inchange": 0}


# --------------------------------------------------------------------------
# Outils
# --------------------------------------------------------------------------
def info(msg):
    print(f"  {msg}")


def change(msg):
    compteurs["modifie"] += 1
    print(f"  [+] {msg}")


def ok(msg):
    compteurs["inchange"] += 1
    print(f"  [=] {msg}")


def cmd(args, entree=None, verifier=True):
    """Exécute une commande (ou l'affiche seulement en simulation)."""
    if SIMULATION:
        print(f"      (simulation) {' '.join(args)}")
        return subprocess.CompletedProcess(args, 0, "", "")
    r = subprocess.run(args, input=entree, text=True, capture_output=True)
    if verifier and r.returncode != 0:
        sys.exit(f"ERREUR : {' '.join(args)}\n{r.stderr.strip()}")
    return r


def lire(args):
    """Commande de lecture seule : toujours exécutée, même en simulation."""
    return subprocess.run(args, text=True, capture_output=True)


def groupe_existe(nom):
    try:
        grp.getgrnam(nom)
        return True
    except KeyError:
        return False


def utilisateur(nom):
    try:
        return pwd.getpwnam(nom)
    except KeyError:
        return None


def groupes_secondaires(nom):
    return sorted(g.gr_name for g in grp.getgrall() if nom in g.gr_mem)


def compte_desactive(nom):
    """Vrai si le compte Samba porte le drapeau D (désactivé)."""
    v = lire(["pdbedit", "-v", "-u", nom])
    for ligne in v.stdout.splitlines():
        if ligne.startswith("Account Flags"):
            return "D" in ligne.split("[", 1)[-1]
    return False


def admin():
    """Compte qui a lancé sudo : c'est lui qui garde les fichiers .cred."""
    nom = os.environ.get("SUDO_USER") or "root"
    return pwd.getpwnam(nom)


# --------------------------------------------------------------------------
# Étapes
# --------------------------------------------------------------------------
def appliquer_groupes(m):
    print("\n== Groupes ==")
    for g in m["groupes"]:
        if groupe_existe(g):
            ok(f"groupe {g} existe")
        else:
            cmd(["groupadd", g])
            change(f"groupe {g} créé")


def appliquer_utilisateurs(m):
    print("\n== Utilisateurs Linux ==")
    for nom, groupes in m["utilisateurs"].items():
        u = utilisateur(nom)
        if u is None:
            # -m : dossier personnel (servira pour [homes])
            # nologin : compte de partage, pas de session shell
            cmd(["useradd", "-m", "-s", "/usr/sbin/nologin", "-c", MARQUEUR, nom])
            change(f"utilisateur {nom} créé")
        elif MARQUEUR not in (u.pw_gecos or ""):
            sys.exit(f"ERREUR : {nom} existe déjà mais n'a pas été créé par ce script "
                     f"(champ GECOS sans '{MARQUEUR}'). Choisir un autre nom.")
        else:
            ok(f"utilisateur {nom} existe")

        voulus = sorted(groupes)
        actuels = groupes_secondaires(nom) if u else []
        if actuels != voulus:
            # -G remplace la liste : retire aussi les groupes en trop
            cmd(["usermod", "-G", ",".join(voulus), nom])
            change(f"{nom} : groupes {actuels} -> {voulus}")
        else:
            ok(f"{nom} : groupes {voulus}")


def dossier_creds():
    a = admin()
    d = os.path.join(a.pw_dir, ".smarttech", "creds")
    if not SIMULATION:
        os.makedirs(d, mode=0o700, exist_ok=True)
        for chemin in (os.path.dirname(d), d):
            os.chown(chemin, a.pw_uid, a.pw_gid)
            os.chmod(chemin, 0o700)
    return d, a


def ecrire_cred(chemin, nom, mdp, a):
    contenu = f"username={nom}\npassword={mdp}\ndomain={WORKGROUP}\n"
    fd = os.open(chemin, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(contenu)
    os.chown(chemin, a.pw_uid, a.pw_gid)
    os.chmod(chemin, 0o600)


def lire_mdp(chemin):
    with open(chemin, encoding="utf-8") as f:
        for ligne in f:
            if ligne.startswith("password="):
                return ligne.split("=", 1)[1].rstrip("\n")
    return None


def appliquer_samba_comptes(m, nouveaux_mdp):
    print("\n== Comptes Samba ==")
    d, a = dossier_creds()
    for nom in m["utilisateurs"]:
        cred = os.path.join(d, f"{nom}.cred")
        existe_samba = lire(["pdbedit", "-L", "-u", nom]).returncode == 0
        mdp = lire_mdp(cred) if os.path.exists(cred) else None
        regenerer = nom in nouveaux_mdp or mdp is None

        if regenerer:
            mdp = secrets.token_urlsafe(12)
        if not existe_samba:
            cmd(["smbpasswd", "-a", "-s", nom], entree=f"{mdp}\n{mdp}\n")
            change(f"compte Samba {nom} créé")
        elif regenerer:
            cmd(["smbpasswd", "-s", nom], entree=f"{mdp}\n{mdp}\n")
            change(f"compte Samba {nom} : nouveau mot de passe")
        else:
            ok(f"compte Samba {nom} existe")
        if regenerer and not SIMULATION:
            ecrire_cred(cred, nom, mdp, a)
        # Réactiver le compte s'il avait été désactivé.
        if existe_samba and compte_desactive(nom):
            cmd(["smbpasswd", "-e", nom])
            change(f"compte Samba {nom} réactivé")

    # Comptes gérés par le script mais retirés du YAML : désactivés (pas supprimés).
    for u in pwd.getpwall():
        if MARQUEUR in (u.pw_gecos or "") and u.pw_name not in m["utilisateurs"]:
            if lire(["pdbedit", "-L", "-u", u.pw_name]).returncode == 0:
                if not compte_desactive(u.pw_name):
                    cmd(["smbpasswd", "-d", u.pw_name])
                    change(f"{u.pw_name} absent de la matrice : compte Samba désactivé")
                else:
                    ok(f"{u.pw_name} absent de la matrice : déjà désactivé")


def acl(partage):
    """Construit les ACL POSIX à partir des droits du partage."""
    dossiers = ["u::rwx", "g::---", "o::---"]
    fichiers = ["u::rw-", "g::---", "o::---"]
    for cible, droit in sorted(partage["droits"].items()):
        qui = f"g:{cible[1:]}" if cible.startswith("@") else f"u:{cible}"
        dossiers.append(f"{qui}:{'rwx' if droit == 'ecriture' else 'r-x'}")
        fichiers.append(f"{qui}:{'rw-' if droit == 'ecriture' else 'r--'}")
    dossiers.append("m::rwx")
    fichiers.append("m::rw-")
    return ",".join(dossiers), ",".join(fichiers)


def appliquer_dossiers(m):
    print("\n== Dossiers partagés (ACL POSIX) ==")
    if shutil.which("setfacl") is None:
        sys.exit("ERREUR : setfacl absent -> sudo apt install -y acl")
    for p in m["partages"]:
        chemin = p["chemin"]
        if not os.path.isdir(chemin):
            cmd(["mkdir", "-p", chemin])
            change(f"dossier {chemin} créé")
        cmd(["chown", "root:root", chemin])
        acl_dossier, acl_fichier = acl(p)
        actuel = lire(["getfacl", "-cp", chemin]).stdout
        # On réapplique toujours (opération sans effet si rien ne change),
        # sur le dossier et tout son contenu.
        for racine, sous_dossiers, fichiers in os.walk(chemin):
            cmd(["setfacl", "--set", acl_dossier, racine])
            cmd(["setfacl", "-d", "--set", acl_dossier, racine])
            for f in fichiers:
                cmd(["setfacl", "--set", acl_fichier, os.path.join(racine, f)])
            if SIMULATION:
                break
        apres = lire(["getfacl", "-cp", chemin]).stdout
        if actuel != apres:
            change(f"{chemin} : ACL {acl_dossier}")
        else:
            ok(f"{chemin} : ACL à jour")


def section_samba(p):
    lecteurs = sorted(p["droits"])
    ecrivains = sorted(c for c, d in p["droits"].items() if d == "ecriture")
    lignes = [
        f"[{p['nom']}]",
        f"   comment = {p['commentaire']}",
        f"   path = {p['chemin']}",
        "   browseable = yes",
        "   guest ok = no",
        "   read only = yes",
    ]
    if lecteurs:
        lignes.append(f"   valid users = {' '.join(lecteurs)}")
    else:
        # Personne n'a de droit : le partage est désactivé.
        lignes.append("   available = no")
    if ecrivains:
        lignes.append(f"   write list = {' '.join(ecrivains)}")
    lignes += [
        "   inherit acls = yes",
        "   create mask = 0660",
        "   directory mask = 0770",
    ]
    if p["chiffrement"] == "obligatoire":
        lignes.append("   server smb encrypt = required")
    return "\n".join(lignes)


def appliquer_conf_samba(m):
    print("\n== Configuration Samba des partages ==")
    texte = (
        "# FICHIER GÉNÉRÉ par scripts/appliquer_matrice.py à partir de\n"
        "# spec/matrice-droits.yaml — ne pas modifier à la main.\n\n"
        + "\n\n".join(section_samba(p) for p in m["partages"]) + "\n"
    )
    ancien = open(SMB_GENERE, encoding="utf-8").read() if os.path.exists(SMB_GENERE) else None
    if ancien == texte:
        ok(f"{SMB_GENERE} à jour")
    else:
        if not SIMULATION:
            with open(SMB_GENERE, "w", encoding="utf-8") as f:
                f.write(texte)
        change(f"{SMB_GENERE} écrit")
    # Copie versionnée dans le dépôt (pour le rendu et la démonstration).
    if not SIMULATION:
        with open(SMB_COPIE_DEPOT, "w", encoding="utf-8") as f:
            f.write(texte)
        a = admin()
        os.chown(SMB_COPIE_DEPOT, a.pw_uid, a.pw_gid)

    if not SIMULATION:
        t = lire(["testparm", "-s"])
        if t.returncode != 0:
            sys.exit(f"ERREUR : testparm refuse la configuration\n{t.stderr}")
        if lire(["systemctl", "is-active", "--quiet", "smbd"]).returncode == 0:
            cmd(["smbcontrol", "smbd", "reload-config"])
            info("smbd a rechargé sa configuration")
        else:
            info("smbd n'est pas démarré (sudo systemctl enable --now smbd)")


# --------------------------------------------------------------------------
def main():
    global SIMULATION
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--simulation", action="store_true", help="afficher les actions sans les exécuter")
    ap.add_argument("--nouveau-mdp", action="append", default=[], metavar="COMPTE",
                    help="régénérer le mot de passe Samba d'un compte")
    ap.add_argument("--matrice", default=YAML, help="chemin du fichier YAML")
    args = ap.parse_args()
    SIMULATION = args.simulation

    if os.geteuid() != 0:
        sys.exit("À lancer avec sudo.")

    try:
        m = matrice_lib.charger(args.matrice)
    except (matrice_lib.ErreurMatrice, OSError) as e:
        sys.exit(f"Matrice invalide : {e}")

    print(f"Matrice : {args.matrice}")
    print(f"{len(m['utilisateurs'])} utilisateurs, {len(m['groupes'])} groupes, "
          f"{len(m['partages'])} partages" + ("  [SIMULATION]" if SIMULATION else ""))

    appliquer_groupes(m)
    appliquer_utilisateurs(m)
    appliquer_samba_comptes(m, set(args.nouveau_mdp))
    appliquer_dossiers(m)
    appliquer_conf_samba(m)

    print(f"\nTerminé : {compteurs['modifie']} modification(s), "
          f"{compteurs['inchange']} élément(s) déjà conformes.")


if __name__ == "__main__":
    main()
