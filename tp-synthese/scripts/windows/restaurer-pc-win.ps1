<#
.SYNOPSIS
  TP de synthese SMARTTECH - remet PC-WIN dans son etat d'avant le TP.

.DESCRIPTION
  Annule tout ce que configurer-pc-win.ps1 a fait, en s'appuyant sur
  C:\ProgramData\SMARTTECH\etat-initial.json :
  regle NRPT, regle de pare-feu, partage, dossier, utilisateur, groupe,
  et reglage SMBv1 d'origine. Relancable sans erreur.

.PARAMETER ConserverDossier
  Ne supprime pas C:\Partages\Direction (utile pour garder les fichiers).

.EXAMPLE
  PowerShell en administrateur :
    Set-ExecutionPolicy -Scope Process Bypass -Force
    .\restaurer-pc-win.ps1
#>
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$Groupe      = "SMB-Direction",
    [string]$Utilisateur = "dirsmb",
    [string]$Dossier     = "C:\Partages\Direction",
    [string]$Partage     = "Direction",
    [switch]$ConserverDossier
)
$ErrorActionPreference = "Stop"
function Fait($m) { Write-Host "  [-]  $m" -ForegroundColor Yellow }
function Rien($m) { Write-Host "  [=]  $m" }

$FichierEtat = "C:\ProgramData\SMARTTECH\etat-initial.json"
$etat = $null
if (Test-Path $FichierEtat) { $etat = Get-Content $FichierEtat -Raw | ConvertFrom-Json }
else { Write-Host "Etat initial introuvable : on supprime tout ce qui porte la marque SMARTTECH." }

# NRPT
$r = Get-DnsClientNrptRule | Where-Object { $_.Comment -eq "SMARTTECH" }
if ($r) { $r | ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force }; Clear-DnsClientCache; Fait "regle(s) NRPT supprimee(s)" }
else { Rien "pas de regle NRPT SMARTTECH" }

# Pare-feu
if (Get-NetFirewallRule -Name "SMARTTECH-SMB-445" -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name "SMARTTECH-SMB-445"; Fait "regle de pare-feu supprimee"
} else { Rien "pas de regle de pare-feu SMARTTECH" }

# Partage
if ((Get-SmbShare -Name $Partage -ErrorAction SilentlyContinue) -and -not ($etat -and $etat.partageExistait)) {
    Remove-SmbShare -Name $Partage -Force; Fait "partage $Partage supprime"
} else { Rien "partage $Partage : rien a faire" }

# Dossier
if ((Test-Path $Dossier) -and -not $ConserverDossier -and -not ($etat -and $etat.dossierExistait)) {
    Remove-Item -Recurse -Force $Dossier
    $parent = Split-Path $Dossier
    if ((Test-Path $parent) -and -not (Get-ChildItem $parent)) { Remove-Item $parent }
    Fait "dossier $Dossier supprime"
} else { Rien "dossier : conserve ou absent" }

# Utilisateur et groupe
if ((Get-LocalUser -Name $Utilisateur -ErrorAction SilentlyContinue) -and -not ($etat -and $etat.userExistait)) {
    Remove-LocalUser -Name $Utilisateur; Fait "utilisateur $Utilisateur supprime"
} else { Rien "utilisateur $Utilisateur : rien a faire" }
if ((Get-LocalGroup -Name $Groupe -ErrorAction SilentlyContinue) -and -not ($etat -and $etat.groupeExistait)) {
    Remove-LocalGroup -Name $Groupe; Fait "groupe $Groupe supprime"
} else { Rien "groupe $Groupe : rien a faire" }

# SMBv1 : on remet la valeur d'origine (en pratique, il etait deja desactive).
if ($etat) {
    if ([bool]$etat.smb1Serveur -ne (Get-SmbServerConfiguration).EnableSMB1Protocol) {
        Set-SmbServerConfiguration -EnableSMB1Protocol ([bool]$etat.smb1Serveur) -Force
        Fait "SMBv1 serveur remis a $($etat.smb1Serveur)"
    } else { Rien "SMBv1 serveur deja a sa valeur d'origine ($($etat.smb1Serveur))" }
    if ($etat.smb1Fonction -eq "Enabled") {
        Enable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart | Out-Null
        Fait "fonctionnalite SMB1Protocol reactivee (comme a l'origine)"
    }
    Remove-Item $FichierEtat
    $d = Split-Path $FichierEtat
    if (-not (Get-ChildItem $d)) { Remove-Item $d }
}
Write-Host "`nPC-WIN remis en etat." -ForegroundColor Cyan
