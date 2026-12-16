<#
.SYNOPSIS
  TP de synthese SMARTTECH - configuration de PC-WIN (Windows 11).

.DESCRIPTION
  - Groupe local SMB-Direction et utilisateur local dirsmb (mot de passe
    demande au clavier, jamais ecrit dans un fichier).
  - Dossier C:\Partages\Direction : droits NTFS (Administrateurs et
    SYSTEM controle total, SMB-Direction modification, rien pour les autres).
  - Partage SMB "Direction" : droits de partage equivalents, enumeration
    basee sur l'acces.
  - SMBv1 desactive.
  - Regle de pare-feu : SMB (TCP 445) autorise depuis 192.168.56.0/24 seulement.
  - Regle NRPT : les noms *.glsi.lan (et la zone inverse) sont resolus
    par 192.168.56.10.

  L'etat initial est enregistre dans C:\ProgramData\SMARTTECH\etat-initial.json
  pour que restaurer-pc-win.ps1 remette le PC exactement en etat.
  Relancable sans erreur.

.EXAMPLE
  PowerShell en administrateur :
    Set-ExecutionPolicy -Scope Process Bypass -Force
    .\configurer-pc-win.ps1
#>
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$Groupe      = "SMB-Direction",
    [string]$Utilisateur = "dirsmb",
    [string]$Dossier     = "C:\Partages\Direction",
    [string]$Partage     = "Direction",
    [string]$Reseau      = "192.168.56.0/24",
    [string]$ServeurDns  = "192.168.56.10"
)
$ErrorActionPreference = "Stop"

function Ok($m)     { Write-Host "  [OK] $m" -ForegroundColor Green }
function Change($m) { Write-Host "  [+]  $m" -ForegroundColor Yellow }
function Etape($m)  { Write-Host "`n== $m ==" -ForegroundColor Cyan }

# Noms des comptes integres, quelle que soit la langue de Windows.
function NomDepuisSid($sid) {
    (New-Object System.Security.Principal.SecurityIdentifier($sid)).Translate(
        [System.Security.Principal.NTAccount]).Value
}
$Admins  = NomDepuisSid "S-1-5-32-544"   # BUILTIN\Administrateurs
$Systeme = NomDepuisSid "S-1-5-18"       # AUTORITE NT\Systeme
$GroupeComplet = "$env:COMPUTERNAME\$Groupe"

# --- 0. Etat initial (enregistre une seule fois) ----------------------
Etape "Etat initial"
$DossierEtat = "C:\ProgramData\SMARTTECH"
$FichierEtat = Join-Path $DossierEtat "etat-initial.json"
if (-not (Test-Path $FichierEtat)) {
    New-Item -ItemType Directory -Force -Path $DossierEtat | Out-Null
    $smb1Feature = $null
    try { $smb1Feature = (Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol).State.ToString() } catch {}
    [ordered]@{
        date             = (Get-Date).ToString("s")
        smb1Serveur      = (Get-SmbServerConfiguration).EnableSMB1Protocol
        smb1Fonction     = $smb1Feature
        groupeExistait   = [bool](Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue)
        userExistait     = [bool](Get-LocalUser  -Name $Utilisateur -ErrorAction SilentlyContinue)
        partageExistait  = [bool](Get-SmbShare   -Name $Partage -ErrorAction SilentlyContinue)
        dossierExistait  = (Test-Path $Dossier)
    } | ConvertTo-Json | Set-Content -Encoding UTF8 $FichierEtat
    Change "etat initial enregistre dans $FichierEtat"
} else { Ok "etat initial deja enregistre ($FichierEtat)" }

# --- 1. Groupe et utilisateur locaux ----------------------------------
Etape "Groupe et utilisateur"
if (-not (Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue)) {
    New-LocalGroup -Name $Groupe -Description "SMARTTECH - acces au partage Direction" | Out-Null
    Change "groupe $Groupe cree"
} else { Ok "groupe $Groupe existe" }

if (-not (Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue)) {
    $mdp = Read-Host "Mot de passe pour $Utilisateur (min. 8 caracteres)" -AsSecureString
    New-LocalUser -Name $Utilisateur -Password $mdp -Description "SMARTTECH - compte de partage" `
        -PasswordNeverExpires -UserMayNotChangePassword -AccountNeverExpires | Out-Null
    Change "utilisateur $Utilisateur cree"
} else { Ok "utilisateur $Utilisateur existe" }

$membres = Get-LocalGroupMember -Group $Groupe | ForEach-Object { $_.Name.Split('\')[-1] }
if ($membres -notcontains $Utilisateur) {
    Add-LocalGroupMember -Group $Groupe -Member $Utilisateur
    Change "$Utilisateur ajoute a $Groupe"
} else { Ok "$Utilisateur est membre de $Groupe" }

# --- 2. Dossier et droits NTFS ----------------------------------------
Etape "Dossier et droits NTFS"
if (-not (Test-Path $Dossier)) {
    New-Item -ItemType Directory -Path $Dossier | Out-Null
    Change "dossier $Dossier cree"
} else { Ok "dossier $Dossier existe" }
# /inheritance:r : plus d'heritage (Utilisateurs n'a plus acces)
# (OI)(CI) : s'applique aux fichiers et sous-dossiers ; F = total ; M = modification
icacls $Dossier /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${GroupeComplet}:(OI)(CI)M" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls a echoue" }
Ok "NTFS : $Admins (F), $Systeme (F), $GroupeComplet (M)"

# --- 3. Partage SMB ------------------------------------------------------
Etape "Partage SMB $Partage"
$s = Get-SmbShare -Name $Partage -ErrorAction SilentlyContinue
if ($s -and $s.Path -ne $Dossier) { Remove-SmbShare -Name $Partage -Force; $s = $null }
if (-not $s) {
    New-SmbShare -Name $Partage -Path $Dossier -FullAccess $Admins -ChangeAccess $GroupeComplet `
        -FolderEnumerationMode AccessBased -Description "SMARTTECH - Direction" | Out-Null
    Change "partage \\$env:COMPUTERNAME\$Partage cree"
} else {
    # Remet les droits de partage attendus (supprime tout autre compte).
    Get-SmbShareAccess -Name $Partage | Where-Object {
        $_.AccountName -ne $Admins -and $_.AccountName -ne $GroupeComplet
    } | ForEach-Object { Revoke-SmbShareAccess -Name $Partage -AccountName $_.AccountName -Force | Out-Null }
    Grant-SmbShareAccess -Name $Partage -AccountName $Admins -AccessRight Full -Force | Out-Null
    Grant-SmbShareAccess -Name $Partage -AccountName $GroupeComplet -AccessRight Change -Force | Out-Null
    Ok "partage $Partage existe, droits remis a jour"
}
Get-SmbShareAccess -Name $Partage | ForEach-Object { Write-Host "     $($_.AccountName) : $($_.AccessRight)" }

# --- 4. SMBv1 desactive -------------------------------------------------
Etape "SMBv1"
if ((Get-SmbServerConfiguration).EnableSMB1Protocol) {
    Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force
    Change "SMBv1 desactive sur le serveur SMB"
} else { Ok "SMBv1 deja desactive (serveur SMB)" }
try {
    $f = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol
    if ($f.State -eq "Enabled") {
        Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart | Out-Null
        Change "fonctionnalite SMB1Protocol desactivee (redemarrage necessaire)"
    } else { Ok "fonctionnalite SMB1Protocol : $($f.State)" }
} catch { Write-Host "  (fonctionnalite SMB1Protocol non verifiable)" }

# --- 5. Pare-feu : SMB depuis le reseau hote uniquement seulement -------
Etape "Pare-feu"
$NomRegle = "SMARTTECH-SMB-445"
if (-not (Get-NetFirewallRule -Name $NomRegle -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name $NomRegle -DisplayName "SMARTTECH - SMB depuis $Reseau" `
        -Direction Inbound -Protocol TCP -LocalPort 445 -RemoteAddress $Reseau `
        -Profile Any -Action Allow | Out-Null
    Change "regle $NomRegle creee (TCP 445 depuis $Reseau)"
} else { Ok "regle $NomRegle existe" }

# --- 6. NRPT : glsi.lan resolu par srv ----------------------------------
Etape "Regle NRPT (DNS cible)"
$Espaces = @(".glsi.lan", "56.168.192.in-addr.arpa")
$existe = Get-DnsClientNrptRule | Where-Object { $_.Comment -eq "SMARTTECH" }
if (-not $existe) {
    Add-DnsClientNrptRule -Namespace $Espaces -NameServers $ServeurDns -Comment "SMARTTECH"
    Change "NRPT : $($Espaces -join ', ') -> $ServeurDns"
} else { Ok "regle NRPT SMARTTECH existe" }
Clear-DnsClientCache

# --- 7. Verifications ----------------------------------------------------
Etape "Verifications"
foreach ($n in "srv.glsi.lan", "bureau.glsi.lan", "cli-linux.glsi.lan") {
    try {
        $r = Resolve-DnsName $n -ErrorAction Stop | Where-Object { $_.Type -eq "A" } | Select-Object -First 1
        Ok "$n -> $($r.IPAddress)"
    } catch { Write-Host "  [!!] $n ne se resout pas" -ForegroundColor Red }
}
Write-Host "`nTermine. Pour annuler : .\restaurer-pc-win.ps1" -ForegroundColor Cyan
