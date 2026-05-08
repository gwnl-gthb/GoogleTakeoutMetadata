# 📸 Google Takeout Metadata Integrator

Script PowerShell permettant d'intégrer les métadonnées JSON issues de
Google Takeout directement dans les fichiers image (EXIF / XMP).

------------------------------------------------------------------------

## 🧾 Description

Ce script parcourt un dossier d'export **Google Takeout** et écrit les
métadonnées contenues dans les fichiers `.json` associés directement
dans les fichiers image correspondants.

Il utilise l'outil **exiftool** pour injecter les métadonnées dans les
images.

------------------------------------------------------------------------

## ⚙️ Prérequis

-   **exiftool** installé et accessible dans le `PATH`

### Installation

1.  Télécharger : https://exiftool.org/
2.  Décompresser l'archive
3.  Renommer le fichier en `exiftool.exe`
4.  Placer le fichier :
    -   soit dans `C:\Windows`
    -   soit dans un dossier déjà présent dans votre `PATH`

------------------------------------------------------------------------

## 🚀 Utilisation

### Paramètres

  -----------------------------------------------------------------------
  Paramètre                      Description
  ------------------------------ ----------------------------------------
  `-Folder`                      Chemin vers le dossier racine de
                                 l'export Google Takeout

  `-Output`                      Dossier de destination des fichiers
                                 traités (structure conservée). Si omis,
                                 modification sur place

  `-DryRun`                      Affiche les actions sans modifier les
                                 fichiers

  `-Log`                         Chemin vers un fichier texte pour
                                 enregistrer le rapport
  -----------------------------------------------------------------------

------------------------------------------------------------------------

## 📌 Exemples

### Modifier les fichiers sur place

``` powershell
.\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos"
```

### Copier vers un dossier cible (sans modifier les originaux)

``` powershell
.\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees"
```

### Tester sans rien modifier

``` powershell
.\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees" -DryRun
```

### Générer un rapport

``` powershell
.\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees" -Log "C:\rapport.txt"
```

------------------------------------------------------------------------

## 🛠️ Fonctionnement

-   Analyse des fichiers `.json` générés par Google Takeout
-   Correspondance avec les fichiers image
-   Injection des métadonnées dans :
    -   EXIF
    -   XMP
-   Conservation de la structure des dossiers (si `-Output` utilisé)

------------------------------------------------------------------------

## ⚠️ Remarques

-   Toujours tester avec `-DryRun` avant un traitement réel
-   Faire une sauvegarde des données avant modification
-   Le traitement peut être long selon la taille du dossier

------------------------------------------------------------------------

## 📄 Licence

Libre d'utilisation et de modification.
