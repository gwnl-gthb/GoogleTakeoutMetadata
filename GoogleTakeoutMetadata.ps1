<#
.SYNOPSIS
    Integre les metadonnees Google Takeout JSON dans les fichiers image.

.DESCRIPTION
    Parcourt un dossier d'export Google Takeout et ecrit les metadonnees
    contenues dans les fichiers .json directement dans les fichiers image
    (EXIF / XMP) via exiftool.

    Prerequis :
        exiftool installe et dans le PATH.
        Telechargement : https://exiftool.org/
        (decompresser et renommer en exiftool.exe, placer dans C:\Windows
         ou un dossier du PATH)

.PARAMETER Folder
    Chemin vers le dossier racine de l'export Google Takeout.

.PARAMETER Output
    Dossier de destination pour les fichiers traites. La structure de
    sous-dossiers du dossier source est reproduite a l'identique.
    Si omis, les fichiers originaux sont modifies sur place.

.PARAMETER DryRun
    Affiche ce qui serait fait sans modifier ni copier aucun fichier.

.PARAMETER Log
    Chemin d'un fichier texte pour sauvegarder le rapport.

.EXAMPLE
    # Modifier les fichiers sur place
    .\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos"

    # Copier vers un dossier cible (fichiers originaux intacts)
    .\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees"

    # Tester sans rien modifier
    .\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees" -DryRun

    # Avec rapport
    .\google_takeout_metadata.ps1 -Folder "C:\Takeout\Google Photos" -Output "C:\Photos_traitees" -Log "C:\rapport.txt"
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Folder,

    [Parameter(Position = 1)]
    [string]$Output,

    [switch]$DryRun,

    [string]$Log
)

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$ImageExtensions = @('.jpg', '.jpeg', '.png', '.gif', '.webp',
                     '.heic', '.heif', '.tiff', '.tif', '.bmp',
                     '.mp4', '.mov', '.avi', '.mkv', '.3gp')

# ---------------------------------------------------------------------------
# Fonctions utilitaires
# ---------------------------------------------------------------------------

function Write-Log {
    param([string]$Message)
    if ($Log) {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        "$timestamp  $Message" | Out-File -FilePath $Log -Append -Encoding UTF8
    }
}

function ConvertFrom-UnixTimestamp {
    param([string]$Timestamp)
    try {
        $epoch = [DateTimeOffset]::FromUnixTimeSeconds([long]$Timestamp)
        return $epoch.UtcDateTime.ToString("yyyy:MM:dd HH:mm:ss")
    } catch {
        return $null
    }
}

function Find-JsonForImage {
    param([System.IO.FileInfo]$ImageFile)

    $candidates = @(
        # photo.jpg.json
        (Join-Path $ImageFile.DirectoryName ($ImageFile.Name + ".json")),
        # photo.json
        (Join-Path $ImageFile.DirectoryName ($ImageFile.BaseName + ".json")),
        # photo.jpg.supplemental-metadata.json  (format Google recent)
        (Join-Path $ImageFile.DirectoryName ($ImageFile.Name + ".supplemental-metadata.json")),
        # photo.supplemental-metadata.json
        (Join-Path $ImageFile.DirectoryName ($ImageFile.BaseName + ".supplemental-metadata.json"))
    )

    # Google tronque parfois le nom a 46 caracteres
    if ($ImageFile.BaseName.Length -ge 46) {
        $truncated = $ImageFile.BaseName.Substring(0, 46)
        $pattern = Join-Path $ImageFile.DirectoryName "$truncated*.json"
        Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue |
            ForEach-Object { $candidates += $_.FullName }
    }

    # Wildcard sur BaseName pour capturer IMG_3922.HEIC.supplemental-metadata(1).json
    # Google place parfois le numero de doublon (1) dans le nom du JSON, pas de l'image
    $wildcardPattern = Join-Path $ImageFile.DirectoryName ($ImageFile.BaseName + "*.json")
    Get-ChildItem -Path $wildcardPattern -ErrorAction SilentlyContinue |
        ForEach-Object { $candidates += $_.FullName }

    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    return $null
}

function Build-ExiftoolArgs {
    param([hashtable]$Meta)

    $result = [System.Collections.Generic.List[string]]::new()

    # --- Date de prise de vue ---
    foreach ($timeKey in @('photoTakenTime', 'creationTime')) {
        if ($Meta.ContainsKey($timeKey) -and $Meta[$timeKey].timestamp) {
            $exifDate = ConvertFrom-UnixTimestamp $Meta[$timeKey].timestamp
            if ($exifDate) {
                if ($timeKey -eq 'photoTakenTime') {
                    $result.Add("-DateTimeOriginal=$exifDate")
                    $result.Add("-SubSecTimeOriginal=00")
                } else {
                    $result.Add("-CreateDate=$exifDate")
                }
                break
            }
        }
    }

    # --- GPS (geoDataExif est plus precis que geoData) ---
    foreach ($geoKey in @('geoDataExif', 'geoData')) {
        if ($Meta.ContainsKey($geoKey)) {
            $geo = $Meta[$geoKey]
            $lat = [double]$geo.latitude
            $lon = [double]$geo.longitude
            $alt = [double]$geo.altitude

            if ($lat -ne 0 -or $lon -ne 0) {
                $latRef = if ($lat -ge 0) { "N" } else { "S" }
                $lonRef = if ($lon -ge 0) { "E" } else { "W" }
                $result.Add("-GPSLatitude=$([Math]::Abs($lat))")
                $result.Add("-GPSLatitudeRef=$latRef")
                $result.Add("-GPSLongitude=$([Math]::Abs($lon))")
                $result.Add("-GPSLongitudeRef=$lonRef")
                if ($alt -ne 0) {
                    $altRef = if ($alt -ge 0) { "0" } else { "1" }
                    $result.Add("-GPSAltitude=$([Math]::Abs($alt))")
                    $result.Add("-GPSAltitudeRef=$altRef")
                }
                break
            }
        }
    }

    # --- Description ---
    if ($Meta.ContainsKey('description') -and $Meta['description'].Trim()) {
        $desc = $Meta['description'].Trim()
        $result.Add("-ImageDescription=$desc")
        $result.Add("-XMP:Description=$desc")
    }

    # --- Titre ---
    if ($Meta.ContainsKey('title') -and $Meta['title'].Trim()) {
        $result.Add("-XMP:Title=$($Meta['title'].Trim())")
    }

    # --- Appareil photo ---
    if ($Meta.ContainsKey('cameraMake') -and $Meta['cameraMake']) {
        $result.Add("-Make=$($Meta['cameraMake'])")
    }
    if ($Meta.ContainsKey('cameraModel') -and $Meta['cameraModel']) {
        $result.Add("-Model=$($Meta['cameraModel'])")
    }

    return $result
}

function Get-DestinationPath {
    param(
        [System.IO.FileInfo]$ImageFile,
        [string]$SourceRoot,
        [string]$DestRoot
    )
    $relative = $ImageFile.FullName.Substring($SourceRoot.Length).TrimStart('\', '/')
    return Join-Path $DestRoot $relative
}

function Copy-ImageOnly {
    param([System.IO.FileInfo]$ImageFile, [string]$Reason)
    if ($UseOutputFolder) {
        $destPath = Get-DestinationPath -ImageFile $ImageFile -SourceRoot $SourceRoot -DestRoot $DestRoot
        $destDir  = Split-Path $destPath -Parent
        if (-not (Test-Path $destDir)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }
        if ($DryRun) {
            Write-Host "  [DRY-RUN][COPIE] $($ImageFile.Name) - copie sans metadonnees ($Reason)" -ForegroundColor DarkYellow
        } else {
            try {
                Copy-Item -Path $ImageFile.FullName -Destination $destPath -Force
                $msg = "[COPIE]  $($ImageFile.Name) - copie sans metadonnees ($Reason)"
                Write-Host "  $msg" -ForegroundColor DarkYellow
                Write-Log $msg
            } catch {
                $msg = "[ERREUR]  $($ImageFile.Name) - copie impossible : $_"
                Write-Host "  $msg" -ForegroundColor Red
                Write-Log $msg
                return $false
            }
        }
        return $true
    }
    return $false
}

# ---------------------------------------------------------------------------
# Verification des prerequis
# ---------------------------------------------------------------------------
if (-not (Get-Command exiftool -ErrorAction SilentlyContinue)) {
    Write-Host "[ERREUR] 'exiftool' introuvable dans le PATH." -ForegroundColor Red
    Write-Host "  Telechargez-le sur : https://exiftool.org/" -ForegroundColor Yellow
    Write-Host "  Renommez en exiftool.exe et placez-le dans C:\Windows ou un dossier du PATH." -ForegroundColor Yellow
    exit 1
}

$FolderPath = Resolve-Path $Folder -ErrorAction SilentlyContinue
if (-not $FolderPath) {
    Write-Host "[ERREUR] Dossier source introuvable : $Folder" -ForegroundColor Red
    exit 1
}
$SourceRoot = $FolderPath.Path.TrimEnd('\', '/')

# Dossier de destination
$UseOutputFolder = $PSBoundParameters.ContainsKey('Output') -and $Output
if ($UseOutputFolder) {
    if (-not (Test-Path $Output)) {
        New-Item -ItemType Directory -Path $Output -Force | Out-Null
        Write-Host "[INFO] Dossier de destination cree : $Output" -ForegroundColor Cyan
    }
    $DestRoot = (Resolve-Path $Output).Path.TrimEnd('\', '/')
}

# ---------------------------------------------------------------------------
# Affichage de l'en-tete
# ---------------------------------------------------------------------------
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  Google Takeout - Integration des metadonnees" -ForegroundColor Cyan
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  Source      : $SourceRoot"
if ($UseOutputFolder) {
    Write-Host "  Destination : $DestRoot" -ForegroundColor Green
} else {
    Write-Host "  Mode        : modification sur place (sans -Output)" -ForegroundColor Yellow
}
if ($DryRun) {
    Write-Host "  DRY-RUN     : aucun fichier ne sera modifie ni copie" -ForegroundColor Yellow
}
Write-Host ""

if ($Log) {
    "=" * 60 | Out-File -FilePath $Log -Encoding UTF8
    "Google Takeout - Integration des metadonnees - $(Get-Date)" |
        Out-File -FilePath $Log -Append -Encoding UTF8
    "Source      : $SourceRoot" | Out-File -FilePath $Log -Append -Encoding UTF8
    if ($UseOutputFolder) {
        "Destination : $DestRoot" | Out-File -FilePath $Log -Append -Encoding UTF8
    }
    "=" * 60 | Out-File -FilePath $Log -Append -Encoding UTF8
}

# ---------------------------------------------------------------------------
# Collecte des images
# ---------------------------------------------------------------------------
$imageFiles = Get-ChildItem -Path $SourceRoot -Recurse -File |
    Where-Object { $ImageExtensions -contains $_.Extension.ToLower() }

if (-not $imageFiles) {
    Write-Host "[INFO] Aucune image trouvee dans : $SourceRoot" -ForegroundColor Yellow
    exit 0
}

Write-Host "[INFO] $($imageFiles.Count) fichier(s) image trouve(s)"
Write-Host ""

$processed  = 0
$copiedOnly = 0
$skipped    = 0
$errors     = 0
$startTime  = Get-Date

# ---------------------------------------------------------------------------
# Boucle principale
# ---------------------------------------------------------------------------
foreach ($img in $imageFiles) {

    $jsonPath = Find-JsonForImage -ImageFile $img

    # Pas de JSON associe : copier tel quel
    if (-not $jsonPath) {
        $copied = Copy-ImageOnly -ImageFile $img -Reason "JSON introuvable"
        if ($copied -or $DryRun) { $copiedOnly++ } else { $skipped++ }
        continue
    }

    # Lire le JSON (compatible PowerShell 5+)
    try {
        $jsonObj = Get-Content -Path $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $meta = @{}
        $jsonObj.PSObject.Properties | ForEach-Object { $meta[$_.Name] = $_.Value }
    } catch {
        $msg = "[ERREUR]  $($img.Name) - lecture JSON : $_"
        Write-Host "  $msg" -ForegroundColor Red
        Write-Log $msg
        $errors++
        continue
    }

    $exiftoolArgs = Build-ExiftoolArgs -Meta $meta

    # JSON sans donnees exploitables : copier tel quel
    if ($exiftoolArgs.Count -eq 0) {
        $copied = Copy-ImageOnly -ImageFile $img -Reason "JSON sans donnees utilisables"
        if ($copied -or $DryRun) { $copiedOnly++ } else { $skipped++ }
        continue
    }

    # Mode DryRun
    if ($DryRun) {
        if ($UseOutputFolder) {
            $dest = Get-DestinationPath -ImageFile $img -SourceRoot $SourceRoot -DestRoot $DestRoot
            Write-Host "  [DRY-RUN] $($img.Name) --> $dest" -ForegroundColor Cyan
        } else {
            Write-Host "  [DRY-RUN] $($img.Name)" -ForegroundColor Cyan
        }
        foreach ($a in $exiftoolArgs) {
            Write-Host "    $a" -ForegroundColor Gray
        }
        $processed++
        continue
    }

    # --- Mode avec dossier de destination ---
    if ($UseOutputFolder) {
        $destPath = Get-DestinationPath -ImageFile $img -SourceRoot $SourceRoot -DestRoot $DestRoot
        $destDir  = Split-Path $destPath -Parent

        if (-not (Test-Path $destDir)) {
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null
        }

        try {
            Copy-Item -Path $img.FullName -Destination $destPath -Force
        } catch {
            $msg = "[ERREUR]  $($img.Name) - copie impossible : $_"
            Write-Host "  $msg" -ForegroundColor Red
            Write-Log $msg
            $errors++
            continue
        }

        try {
            $allArgs = $exiftoolArgs + @("-overwrite_original", "-q", $destPath)
            $cmdResult = & exiftool @allArgs 2>&1

            if ($LASTEXITCODE -eq 0) {
                $msg = "[OK]  $($img.Name) --> $destPath ($($exiftoolArgs.Count) tags)"
                Write-Host "  [OK] $($img.Name)" -ForegroundColor Green
                Write-Log $msg
                $processed++
            } else {
                $msg = "[ERREUR]  $($img.Name) - exiftool code $LASTEXITCODE : $cmdResult"
                Write-Host "  $msg" -ForegroundColor Red
                Write-Log $msg
                Remove-Item $destPath -ErrorAction SilentlyContinue
                $errors++
            }
        } catch {
            $msg = "[ERREUR]  $($img.Name) - $_"
            Write-Host "  $msg" -ForegroundColor Red
            Write-Log $msg
            Remove-Item $destPath -ErrorAction SilentlyContinue
            $errors++
        }

    # --- Mode sur place (sans -Output) ---
    } else {
        try {
            $allArgs = $exiftoolArgs + @("-overwrite_original", "-q", $img.FullName)
            $cmdResult = & exiftool @allArgs 2>&1

            if ($LASTEXITCODE -eq 0) {
                $msg = "[OK]  $($img.Name) ($($exiftoolArgs.Count) tags ecrits)"
                Write-Host "  [OK] $($img.Name)" -ForegroundColor Green
                Write-Log $msg
                $processed++
            } else {
                $msg = "[ERREUR]  $($img.Name) - exiftool code $LASTEXITCODE : $cmdResult"
                Write-Host "  $msg" -ForegroundColor Red
                Write-Log $msg
                $errors++
            }
        } catch {
            $msg = "[ERREUR]  $($img.Name) - $_"
            Write-Host "  $msg" -ForegroundColor Red
            Write-Log $msg
            $errors++
        }
    }
}

# ---------------------------------------------------------------------------
# Resume final
# ---------------------------------------------------------------------------
$elapsed = [Math]::Round(((Get-Date) - $startTime).TotalSeconds, 1)

Write-Host ""
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  Avec metadonnees : $processed"  -ForegroundColor Green
Write-Host "  Sans metadonnees : $copiedOnly"  -ForegroundColor DarkYellow
Write-Host "  Ignores          : $skipped"     -ForegroundColor DarkGray
Write-Host "  Erreurs          : $errors"      -ForegroundColor $(if ($errors) { 'Red' } else { 'Green' })
Write-Host "  Duree            : $($elapsed)s"
Write-Host ("=" * 60) -ForegroundColor Cyan

if ($Log) {
    Write-Log "Avec metadonnees: $processed | Sans metadonnees: $copiedOnly | Ignores: $skipped | Erreurs: $errors | Duree: $($elapsed)s"
}
