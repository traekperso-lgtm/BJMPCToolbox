#Requires -Version 5.1
<#
.SYNOPSIS
    BJMPC Informatique - Maintenance et réparation Windows 10/11 (menu interactif)
.DESCRIPTION
    Menu pas à pas : SFC, DISM, CHKDSK, services, réseau, Windows Update,
    graphique, caches, Store, nettoyage, etc.
    Chaque action est journalisée dans C:\BJMPC-Logs.
#>

$ErrorActionPreference = 'Continue'
$Script:Version = '1.1'
$Script:LogDir  = Join-Path $env:SystemDrive 'BJMPC-Logs'
$Script:LogFile = Join-Path $LogDir ("Maintenance_{0}_{1}.log" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
$Script:RebootNeeded = $false

# ---------------------------------------------------------------- Prérequis
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Admin)) {
    Write-Host "Relance en administrateur..." -ForegroundColor Yellow
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$Host.UI.RawUI.WindowTitle = "BJMPC Informatique - Maintenance Windows v$Version"

# ---------------------------------------------------------------- Utilitaires
function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try { Add-Content -Path $Script:LogFile -Value $line -Encoding UTF8 -ErrorAction Stop } catch {}
    switch ($Level) {
        'OK'    { Write-Host "  [OK]  $Message" -ForegroundColor Green }
        'WARN'  { Write-Host "  [!]   $Message" -ForegroundColor Yellow }
        'ERROR' { Write-Host "  [X]   $Message" -ForegroundColor Red }
        default { Write-Host "  [..]  $Message" -ForegroundColor Cyan }
    }
}

function Confirm-Action {
    param([string]$Question)
    $r = Read-Host "  $Question (O/N)"
    return ($r -match '^[oOyY]')
}

function Wait-Key {
    Write-Host ""
    Read-Host "  Appuyez sur Entrée pour revenir au menu" | Out-Null
}

function Invoke-Native {
    # Exécute une commande native et journalise la sortie
    param([string]$Exe, [string]$Arguments)
    Write-Log "Exécution : $Exe $Arguments"
    $lines = New-Object System.Collections.ArrayList
    & cmd.exe /c "$Exe $Arguments 2>&1" | ForEach-Object {
        if ($_ -and $_.Trim()) { [void]$lines.Add([string]$_); Write-Host "        $_" -ForegroundColor DarkGray; Add-Content -Path $Script:LogFile -Value "        $_" -Encoding UTF8 }
    }
    $code = $LASTEXITCODE
    $Script:LastNativeOutput = ($lines -join "`n")
    $Script:LastNativeCode   = $code
    Write-Log "Code retour : $code" $(if ($code -eq 0) { 'OK' } else { 'WARN' })
}

function Show-Header {
    param([string]$Title)
    Clear-Host
    Write-Host ""
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host "   BJMPC INFORMATIQUE  -  Maintenance Windows  (v$Script:Version)" -ForegroundColor White
    Write-Host "   PC : $env:COMPUTERNAME   |   Utilisateur : $env:USERNAME" -ForegroundColor Gray
    Write-Host "  ============================================================" -ForegroundColor Cyan
    if ($Title) { Write-Host "   $Title" -ForegroundColor Yellow; Write-Host "" }
}

# ---------------------------------------------------------------- Actions
function Get-SystemSummary {
    Show-Header "Informations système"
    $os  = Get-CimInstance Win32_OperatingSystem
    $cs  = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $up  = (Get-Date) - $os.LastBootUpTime
    Write-Host ("  OS            : {0} (build {1})" -f $os.Caption, $os.BuildNumber)
    Write-Host ("  Machine       : {0} {1}" -f $cs.Manufacturer, $cs.Model)
    Write-Host ("  Processeur    : {0}" -f $cpu.Name.Trim())
    Write-Host ("  RAM           : {0} Go (libre : {1} Go)" -f [math]::Round($cs.TotalPhysicalMemory/1GB,1), [math]::Round($os.FreePhysicalMemory/1MB,1))
    Write-Host ("  Uptime        : {0}j {1}h {2}m" -f $up.Days, $up.Hours, $up.Minutes)
    Write-Host ""
    Write-Host "  Disques logiques :" -ForegroundColor Yellow
    Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
        Write-Host ("    {0}  {1} Go libres / {2} Go  ({3}%)" -f $_.DeviceID, [math]::Round($_.FreeSpace/1GB,1), [math]::Round($_.Size/1GB,1), [math]::Round(100*$_.FreeSpace/$_.Size,0))
    }
    Write-Host ""
    Write-Host "  Santé des disques physiques :" -ForegroundColor Yellow
    try {
        Get-PhysicalDisk | ForEach-Object {
            $c = if ($_.HealthStatus -eq 'Healthy') { 'Green' } else { 'Red' }
            Write-Host ("    {0} [{1}] {2} - {3}" -f $_.FriendlyName, $_.MediaType, $_.HealthStatus, $_.OperationalStatus) -ForegroundColor $c
        }
    } catch { Write-Log "Lecture SMART impossible : $($_.Exception.Message)" 'WARN' }
    Write-Host ""
    $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
               (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    Write-Host ("  Redémarrage en attente : {0}" -f $(if ($pending) { 'OUI' } else { 'non' })) -ForegroundColor $(if ($pending) { 'Yellow' } else { 'Green' })
    Write-Log "Résumé système affiché"
}

function New-RestorePoint {
    # Respecter les réglages Windows. Un point ancien ou étranger ne vaut pas confirmation.
    $Script:RestorePointOk = $false
    $label = 'BJMPC Maintenance ' + [guid]::NewGuid().ToString('N')
    try {
        $previous = @(Get-ComputerRestorePoint -ErrorAction Stop | ForEach-Object { [long]$_.SequenceNumber })
        Checkpoint-Computer -Description $label -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
        $created = @(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object {
            $_.Description -ceq $label -and [long]$_.SequenceNumber -gt 0 -and $previous -notcontains [long]$_.SequenceNumber
        })
        if ($created.Count -ne 1) { throw 'Aucun nouveau point confirmé. Vérifiez la protection système et le délai Windows.' }
        Write-Log ("Point de restauration confirmé : " + $created[0].SequenceNumber) 'OK'
        $Script:RestorePointOk = $true
    } catch {
        Write-Log ("Point non confirmé : " + $_.Exception.Message) 'ERROR'
        return
    }
}

function Get-UserLocalDir {
    # Dossier AppData\Local (ou un autre sous-dossier du profil) de la personne connectée à l'écran.
    param([string]$Sub = 'AppData\Local')
    $up = $env:USERPROFILE
    try { if ($Script:UserProfileDir -and (Test-Path -LiteralPath $Script:UserProfileDir)) { $up = $Script:UserProfileDir } } catch {}
    return (Join-Path $up $Sub)
}

function Invoke-DISM {
    # CheckHealth seul (quelques secondes) : il lit l'état déjà connu du magasin de composants.
    #  - sain : rien d'autre (ni ScanHealth ni RestoreHealth) ;
    #  - altération signalée (réparable ou non) : RestoreHealth directement, qui analyse et répare en une passe ;
    #  - état non déterminé : RestoreHealth proposé par précaution.
    Write-Log "DISM - vérification de l'image Windows (CheckHealth)"
    Invoke-Native 'DISM.exe' '/Online /Cleanup-Image /CheckHealth'
    $out  = [string]$Script:LastNativeOutput
    $code = $Script:LastNativeCode
    $etat = $null
    if ($out -match 'Aucune alt.{1,3}ration|No component store corruption detected') { $etat = 'Healthy' }
    elseif ($out -match 'ne peut pas .tre r.par|cannot be repaired') { $etat = 'NonRepairable' }
    elseif ($out -match 'est r.parable|is repairable') { $etat = 'Repairable' }
    if (-not $etat) {
        # Texte non reconnu (autre langue) : état lu via l'API, indépendante de la langue
        try { $etat = [string](Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState } catch { }
    }
    switch ($etat) {
        'Healthy' {
            if ($code -eq 0) { Write-Log "Image Windows saine : aucune altération signalée, ni ScanHealth ni RestoreHealth nécessaires" 'OK'; return }
            Write-Log "Image signalée saine mais DISM a renvoyé le code $code : réparation proposée par précaution" 'WARN'
        }
        'Repairable'    { Write-Log "Altération signalée et réparable : RestoreHealth suffit (ScanHealth inutile)" 'WARN' }
        'NonRepairable' { Write-Log "Altération signalée comme non réparable sur place : RestoreHealth tente quand même avec Windows Update ; en cas d'échec, réparation par réinstallation sur place (ISO, conserve fichiers et applications)" 'WARN' }
        default         { Write-Log "État de l'image non déterminé : réparation proposée par précaution" 'WARN' }
    }
    if (Confirm-Action "Lancer la réparation (RestoreHealth, nécessite Internet/Windows Update) ?") {
        Invoke-Native 'DISM.exe' '/Online /Cleanup-Image /RestoreHealth'
        if ($Script:LastNativeCode -eq 0) { Write-Log "RestoreHealth terminé : lancez ensuite SFC pour réparer les fichiers système avec l'image corrigée" 'OK' }
        else { Write-Log "RestoreHealth a renvoyé le code $($Script:LastNativeCode) (détails : $env:windir\Logs\DISM\dism.log)" 'WARN' }
    }
}

function Invoke-SFC {
    Write-Log "SFC - vérification des fichiers système (peut durer 10-30 min)"
    Invoke-Native 'sfc.exe' '/scannow'
    Write-Host ""
    Write-Host "  Détails CBS : $env:windir\Logs\CBS\CBS.log" -ForegroundColor DarkGray
}

function Invoke-Chkdsk {
    $drive = $env:SystemDrive
    Write-Host "  1) Analyse en ligne, lecture seule ($drive /scan)"
    Write-Host "  2) Planifier réparation complète au prochain démarrage ($drive /f /r)"
    Write-Host "  3) Autre lecteur (analyse en ligne)"
    Write-Host "  0) Annuler"
    $c = Read-Host "  Choix"
    switch ($c) {
        '1' { Invoke-Native 'chkdsk.exe' "$drive /scan" }
        '2' {
            Invoke-Native 'fsutil.exe' "dirty set $drive"
            Write-Log "CHKDSK complet ($drive) planifié au prochain redémarrage" 'OK'
            $Script:RebootNeeded = $true
        }
        '3' {
            $d = (Read-Host "  Lettre du lecteur (ex : D)").Trim().TrimEnd(':')
            if ($d -match '^[A-Za-z]$') { Invoke-Native 'chkdsk.exe' "${d}: /scan" } else { Write-Log "Lettre invalide" 'WARN' }
        }
        default { return }
    }
}

# --- Services : état par défaut de Windows 11 (liste prudente)
$Script:DefaultServices = [ordered]@{
    'EventLog'          = 'Automatic'
    'RpcSs'             = 'Automatic'
    'DcomLaunch'        = 'Automatic'
    'Winmgmt'           = 'Automatic'
    'Schedule'          = 'Automatic'
    'EventSystem'       = 'Automatic'
    'ProfSvc'           = 'Automatic'
    'Themes'            = 'Automatic'
    'ShellHWDetection'  = 'Automatic'
    'AudioEndpointBuilder' = 'Automatic'
    'Audiosrv'          = 'Automatic'
    'FontCache'         = 'Automatic'
    'Dhcp'              = 'Automatic'
    'Dnscache'          = 'Automatic'
    'NlaSvc'            = 'Automatic'
    'nsi'               = 'Automatic'
    'LanmanWorkstation' = 'Automatic'
    'mpssvc'            = 'Automatic'
    'WinDefend'         = 'Automatic'
    'CryptSvc'          = 'Automatic'
    'Spooler'           = 'Automatic'
    'wuauserv'          = 'Manual'
    'BITS'              = 'Manual'
    'TrustedInstaller'  = 'Manual'
    'msiserver'         = 'Manual'
    'netprofm'          = 'Manual'
    'PlugPlay'          = 'Manual'
}

function Reset-Services {
    Write-Log "Remise des services essentiels à leur état par défaut"
    foreach ($name in $Script:DefaultServices.Keys) {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $svc) { continue }
        $target = $Script:DefaultServices[$name]
        try {
            Set-Service -Name $name -StartupType $target -ErrorAction Stop
            if ($target -eq 'Automatic' -and $svc.Status -ne 'Running') {
                Start-Service -Name $name -ErrorAction SilentlyContinue
            }
            $st = (Get-Service $name).Status
            Write-Log ("{0,-22} -> {1,-9} ({2})" -f $name, $target, $st) 'OK'
        } catch {
            Write-Log ("{0} : {1}" -f $name, $_.Exception.Message) 'WARN'
        }
    }
    Write-Log "Note : WinDefend/TrustedInstaller peuvent refuser la modification selon la protection anti-altération." 'WARN'
}

function Invoke-GuidedService {
    param([ValidateSet('Audiosrv','Spooler','WSearch')][string]$Name, [switch]$Apply)
    $svc = Get-Service -Name $Name -ErrorAction Stop
    $state = [string]$svc.Status
    $mode = [string]$svc.StartType
    $eligible = $state -eq 'Stopped' -and $mode -eq 'Automatic'
    $started = $false
    if ($Apply) {
        if (-not $eligible) { throw "État modifié ou service non admissible. Relancez le diagnostic." }
        Start-Service -Name $Name -ErrorAction Stop
        $svc = Get-Service -Name $Name -ErrorAction Stop
        $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(10))
        $state = [string](Get-Service -Name $Name -ErrorAction Stop).Status
        if ($state -ne 'Running') { throw "Le service ne reste pas en marche." }
        $started = $true
        $eligible = $false
    }
    Write-Log ("{0} · {1} · {2}" -f $Name,$state,$mode)
    $Sync.Result = @{ Name=$Name; State=$state; Mode=$mode; Eligible=$eligible; Started=$started }
}

function Reset-WindowsUpdate {
    # Ne pas purger les transferts BITS ni les sauvegardes des interventions précédentes.
    $stopped = @()
    $copies = @()
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    try {
        foreach ($name in 'wuauserv','bits','cryptsvc') {
            $svc = Get-Service -Name $name -ErrorAction Stop
            if ($svc.Status -eq 'Stopped') { continue }
            if ($svc.Status -ne 'Running') { throw "État transitoire de $name" }
            $stopped += $name
            Stop-Service -Name $name -ErrorAction Stop
        }
        foreach ($p in @("$env:windir\SoftwareDistribution", "$env:windir\System32\catroot2")) {
            if (Test-Path -LiteralPath $p -PathType Container -ErrorAction Stop) {
                $copy = "$p.bak_$stamp"
                Rename-Item -LiteralPath $p -NewName (Split-Path $copy -Leaf) -ErrorAction Stop
                $copies += $p
                Write-Log "Copie conservée · $copy"
            }
        }
        if (-not $copies.Count) { throw 'Aucun dossier à réinitialiser.' }
    } catch {
        foreach ($p in $copies) {
            try { Rename-Item -LiteralPath "$p.bak_$stamp" -NewName (Split-Path $p -Leaf) -ErrorAction Stop }
            catch { Write-Log "Restauration manuelle nécessaire · $p.bak_$stamp" 'ERROR' }
        }
        throw
    } finally {
        $failed = @()
        [array]::Reverse($stopped)
        foreach ($name in $stopped) {
            try { Start-Service -Name $name -ErrorAction Stop }
            catch { $failed += $name }
        }
        if ($failed.Count) { throw ("Contrôlez ces services · " + ($failed -join ', ')) }
    }
    $Script:RebootNeeded = $true
    Write-Log 'Relancez la recherche de mises à jour pour vérifier le résultat.' 'OK'
}

function Reset-Network {
    if (-not (Confirm-Action "Réinitialiser Winsock et TCP/IP ? Vérifiez la sauvegarde des IP fixes, DNS et VPN. La session distante peut être perdue.")) { return }
    $Script:RebootNeeded = $true
    foreach ($arg in 'winsock reset','int ip reset') {
        Invoke-Native 'netsh.exe' $arg
        if ($Script:LastNativeCode -ne 0) { throw "Réinitialisation incomplète · $arg" }
    }
    Write-Log 'Redémarrez puis contrôlez les paramètres réseau.' 'OK'
}

function Reset-Graphics {
    Write-Log "Réinitialisation des options graphiques"

    # 1. Préférences GPU par application (Paramètres > Affichage > Graphiques)
    $gpuKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    if (Test-Path $gpuKey) {
        try {
            (Get-Item $gpuKey).GetValueNames() | ForEach-Object { Remove-ItemProperty -Path $gpuKey -Name $_ -ErrorAction SilentlyContinue }
            Write-Log "Préférences GPU par application effacées" 'OK'
        } catch { Write-Log "Préférences GPU : $($_.Exception.Message)" 'WARN' }
    } else { Write-Log "Aucune préférence GPU personnalisée" }

    # 2. Optimisations plein écran / Game DVR
    $gcs = 'HKCU:\System\GameConfigStore'
    if (Test-Path $gcs) {
        foreach ($n in 'GameDVR_FSEBehaviorMode','GameDVR_HonorUserFSEBehaviorMode','GameDVR_DXGIHonorFSEWindowsCompatible','GameDVR_EFSEFeatureFlags','GameDVR_FSEBehavior') {
            Remove-ItemProperty -Path $gcs -Name $n -ErrorAction SilentlyContinue
        }
        Write-Log "Options plein écran / GameConfigStore réinitialisées" 'OK'
    }

    # 3. Caches de shaders
    $la = Get-UserLocalDir; $ll = Get-UserLocalDir 'AppData\LocalLow'
    $shaderPaths = @(
        "$la\D3DSCache",
        "$la\NVIDIA\DXCache",
        "$la\NVIDIA\GLCache",
        "$la\AMD\DxCache",
        "$la\AMD\GLCache",
        "$la\Intel\ShaderCache",
        "$la\AMD\DxcCache",
        "$la\AMD\VkCache",
        "$ll\NVIDIA\PerDriverVersion\DXCache",
        "$ll\Intel\ShaderCache"
    )
    foreach ($p in $shaderPaths) {
        if (Test-Path $p) {
            Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log "Cache vidé : $p" 'OK'
        }
    }

    # 4. Mise à l'échelle DPI (optionnel)
    if (Confirm-Action "Réinitialiser aussi la mise à l'échelle DPI (100 % au prochain redémarrage de session) ?") {
        $desk = 'HKCU:\Control Panel\Desktop'
        Remove-ItemProperty -Path $desk -Name 'LogPixels','Win8DpiScaling','DpiScalingVer' -ErrorAction SilentlyContinue
        Remove-Item -Path "$desk\PerMonitorSettings" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log "Échelle DPI réinitialisée (déconnexion nécessaire)" 'OK'
    }

    # 5. Redémarrage du pilote d'affichage (écran clignote)
    if (Confirm-Action "Redémarrer la carte graphique (désactiver/réactiver, l'écran va clignoter) ?") {
        Get-PnpDevice -Class Display -Status OK -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                Disable-PnpDevice -InstanceId $_.InstanceId -Confirm:$false -ErrorAction Stop
                Start-Sleep -Seconds 2
                Enable-PnpDevice  -InstanceId $_.InstanceId -Confirm:$false -ErrorAction Stop
                Write-Log "Adaptateur redémarré : $($_.FriendlyName)" 'OK'
            } catch { Write-Log "$($_.FriendlyName) : $($_.Exception.Message)" 'WARN' }
        }
    }

    # 6. Rescan du matériel
    Invoke-Native 'pnputil.exe' '/scan-devices'
}

function Clear-ShellCaches {
    Write-Log "Vidage des caches icônes, miniatures et polices"
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    $la = Get-UserLocalDir
    $exp = "$la\Microsoft\Windows\Explorer"
    Get-ChildItem $exp -Include 'iconcache*','thumbcache*' -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Remove-Item "$la\IconCache.db" -Force -ErrorAction SilentlyContinue
    # Cache de polices
    Stop-Service FontCache -Force -ErrorAction SilentlyContinue
    Remove-Item "$env:windir\ServiceProfiles\LocalService\AppData\Local\FontCache\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$env:windir\System32\FNTCACHE.DAT" -Force -ErrorAction SilentlyContinue
    Start-Service FontCache -ErrorAction SilentlyContinue
    Start-Process explorer.exe
    Write-Log "Caches vidés, explorateur relancé" 'OK'
}

function Reset-Store {
    Write-Log "Réinitialisation du Microsoft Store"
    Start-Process wsreset.exe -Wait -NoNewWindow -ErrorAction SilentlyContinue
    Get-AppxPackage -AllUsers Microsoft.WindowsStore -ErrorAction SilentlyContinue | ForEach-Object {
        Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue
    }
    Write-Log "Store réinitialisé" 'OK'
}

function Register-AllApps {
    Write-Log "Ré-enregistrement des applications intégrées (peut durer plusieurs minutes, erreurs rouges bénignes possibles)"
    Get-AppxPackage -AllUsers | ForEach-Object {
        if ($_.InstallLocation -and (Test-Path "$($_.InstallLocation)\AppXManifest.xml")) {
            Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction SilentlyContinue
        }
    }
    Write-Log "Ré-enregistrement terminé" 'OK'
}

function Repair-WMI {
    Write-Log "Vérification du dépôt WMI"
    Invoke-Native 'winmgmt.exe' '/verifyrepository'
    if (Confirm-Action "Lancer la réparation du dépôt WMI (salvagerepository) ?") {
        Invoke-Native 'winmgmt.exe' '/salvagerepository'
    }
}

function Invoke-Cleanup {
    # Périmètre volontairement restreint. Aucun profil utilisateur ni chemin TEMP fourni par la session.
    $dir = Get-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp') -Force -ErrorAction Stop
    if (-not $dir.PSIsContainer -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Dossier temporaire non vérifiable.'
    }
    $limit = (Get-Date).AddDays(-7)
    $count = 0
    $ignored = 0
    foreach ($f in Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.tmp' -ErrorAction Stop) {
        if ($f.Extension -ne '.tmp' -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $f.LastWriteTime -ge $limit -or $f.CreationTime -ge $limit) { continue }
        try { Remove-Item -LiteralPath $f.FullName -ErrorAction Stop; $count++ }
        catch { $ignored++ }
    }
    Write-Log "$count fichier(s) supprimé(s), $ignored inaccessible(s)." $(if ($ignored) { 'WARN' } else { 'OK' })
}

function Invoke-DefenderScan {
    Write-Log "Mise à jour des signatures et analyse rapide Defender"
    try {
        Update-MpSignature -ErrorAction SilentlyContinue
        Start-MpScan -ScanType QuickScan -ErrorAction Stop
        Write-Log "Analyse rapide terminée" 'OK'
        Get-MpThreatDetection -ErrorAction SilentlyContinue | Select-Object -First 10 | Format-Table -AutoSize | Out-Host
    } catch { Write-Log "Defender indisponible (antivirus tiers ?) : $($_.Exception.Message)" 'WARN' }
}

function Reset-Search {
    Write-Log "Réinitialisation de l'indexation Windows Search"
    # Méthode Microsoft : SetupCompletedSuccessfully = 0 force la reconstruction complète au redémarrage du service.
    # Windows 11 stocke l'index dans Windows.db (SQLite) ; l'ancien Windows.edb n'existe plus que sur les PC mis à niveau.
    try { Stop-Service WSearch -Force -ErrorAction Stop } catch { Write-Log "Arrêt de Windows Search impossible : $($_.Exception.Message)" 'WARN'; return }
    try { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Search' -Name SetupCompletedSuccessfully -Value 0 -Type DWord -ErrorAction Stop }
    catch { Write-Log "Réinitialisation de l'index refusée : $($_.Exception.Message)" 'WARN' }
    $dir = "$env:ProgramData\Microsoft\Search\Data\Applications\Windows"
    foreach ($f in 'Windows.db', 'Windows.db-wal', 'Windows.db-shm', 'Windows.edb') { Remove-Item -LiteralPath (Join-Path $dir $f) -Force -ErrorAction SilentlyContinue }
    try { Start-Service WSearch -ErrorAction Stop; Write-Log "Index effacé : Windows le reconstruit en arrière-plan (quelques heures selon le nombre de fichiers)" 'OK' }
    catch { Write-Log "Windows Search n'a pas redémarré : $($_.Exception.Message)" 'WARN' }
}

# ---------------------------------------------------------------- Windows Search et SysMain disparus
# Certains « optimiseurs » et versions allégées de Windows désactivent, voire SUPPRIMENT, ces deux services (clé de
# service effacée, fonctionnalité Windows Search retirée, préchargement coupé). Ici : diagnostic, puis remise en état
# par la voie la plus officielle disponible : fonctionnalité Windows, SFC pour le fichier, recréation du service par
# le gestionnaire de services (sc.exe) avec la configuration d'origine de Windows 11, et vérification réelle à la fin.
$Script:SearchFeature = 'SearchEngine-Client-Package'

function Get-SvcStartLabel {
    param([string]$Name)
    $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    try { $p = Get-ItemProperty -LiteralPath $k -ErrorAction Stop } catch { return '' }
    switch ([int]$p.Start) { 2 { if ($p.DelayedAutostart -eq 1) { 'automatique (différé)' } else { 'automatique' } } 3 { 'manuel' } 4 { 'désactivé' } default { [string]$p.Start } }
}

function Get-SearchSysMainState {
    # Lecture seule : état des deux services, de leurs fichiers et de ce qui peut les bloquer.
    Write-Log '=== Windows Search et SysMain : diagnostic (lecture seule) ==='
    $sys = Join-Path $env:SystemRoot 'System32'
    $feat = ''
    try { $feat = [string](Get-WindowsOptionalFeature -Online -FeatureName $Script:SearchFeature -ErrorAction Stop).State } catch { $feat = 'inconnu' }
    foreach ($x in @(
        @{ N = 'WSearch'; L = 'Windows Search (indexation)'; F = (Join-Path $sys 'SearchIndexer.exe') },
        @{ N = 'SysMain'; L = 'SysMain (préchargement en mémoire)'; F = (Join-Path $sys 'sysmain.dll') })) {
        $s = Get-Service -Name $x.N -ErrorAction SilentlyContinue
        $file = Test-Path -LiteralPath $x.F
        if (-not $s) { Write-Log ("{0} : SERVICE ABSENT (supprimé) · fichier {1} {2}" -f $x.L, (Split-Path $x.F -Leaf), $(if ($file) { 'présent' } else { 'ABSENT' })) 'WARN'; continue }
        $st = Get-SvcStartLabel $x.N
        $lvl = if ($s.Status -eq 'Running') { 'OK' } else { 'WARN' }
        Write-Log ("{0} : {1}, démarrage {2} · fichier {3}" -f $x.L, $(if ($s.Status -eq 'Running') { 'en marche' } else { 'arrêté' }), $st, $(if ($file) { 'présent' } else { 'ABSENT' })) $lvl
    }
    Write-Log ("Fonctionnalité Windows « Windows Search » ({0}) : {1}" -f $Script:SearchFeature, $feat) $(if ($feat -eq 'Enabled') { 'OK' } else { 'WARN' })
    $grp = @()
    try { $grp = @((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Svchost' -Name LocalSystemNetworkRestricted -ErrorAction Stop).LocalSystemNetworkRestricted) } catch {}
    if ($grp -notcontains 'SysMain') { Write-Log 'SysMain absent du groupe svchost LocalSystemNetworkRestricted : il ne peut pas démarrer.' 'WARN' }
    $pf = $null; try { $pf = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name EnablePrefetcher -ErrorAction Stop).EnablePrefetcher } catch {}
    if ($pf -eq 0) { Write-Log 'Préchargement Windows coupé (EnablePrefetcher = 0 ; défaut : 3).' 'WARN' }
    Write-Log 'Pour réparer : boutons « Réparer Windows Search » et « Réparer SysMain ». Un point de restauration est créé avant.' 'INFO'
}

function Restore-SvcFile {
    # Fichier système manquant : SFC le recopie depuis le magasin de composants.
    param([string]$Path)
    if (Test-Path -LiteralPath $Path) { return $true }
    Write-Log ("Fichier manquant : {0}. Récupération par SFC depuis le magasin de composants…" -f $Path) 'WARN'
    Invoke-Native 'sfc.exe' ('/scanfile="' + $Path + '"')
    if (Test-Path -LiteralPath $Path) { Write-Log 'Fichier récupéré.' 'OK'; return $true }
    Write-Log 'SFC n''a pas pu le récupérer : lancez « Vérifier et réparer » (DISM) puis SFC, ou une réinstallation sur place de Windows (garde fichiers et applications).' 'WARN'
    return $false
}

function Start-SvcChecked {
    param([string]$Name, [string]$Label)
    try { Start-Service -Name $Name -ErrorAction Stop } catch {}
    Start-Sleep -Seconds 3
    $s = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($s -and $s.Status -eq 'Running') { Write-Log ("{0} : en marche, démarrage {1}." -f $Label, (Get-SvcStartLabel $Name)) 'OK'; return $true }
    Write-Log ("{0} : installé ({1}) mais pas démarré pour l'instant ; redémarrez le PC puis relancez le diagnostic." -f $Label, (Get-SvcStartLabel $Name)) 'WARN'
    $Script:RebootNeeded = $true
    return $false
}

function Repair-SearchService {
    Write-Log '=== Réparation de Windows Search ==='
    New-RestorePoint
    if (-not $Script:RestorePointOk) { throw 'Opération annulée avant modification.' }
    $exe = Join-Path $env:SystemRoot 'System32\SearchIndexer.exe'
    # 1. Fonctionnalité Windows retirée : la remettre (voie officielle, recrée service et fichiers)
    $feat = $null
    try { $feat = Get-WindowsOptionalFeature -Online -FeatureName $Script:SearchFeature -ErrorAction Stop } catch {}
    if ($feat -and [string]$feat.State -ne 'Enabled') {
        Write-Log ("Fonctionnalité Windows Search : {0}. Réactivation (peut télécharger depuis Windows Update)…" -f $feat.State) 'WARN'
        try {
            $r = Enable-WindowsOptionalFeature -Online -FeatureName $Script:SearchFeature -All -NoRestart -ErrorAction Stop
            Write-Log 'Fonctionnalité Windows Search réactivée.' 'OK'
            if ($r.RestartNeeded) { $Script:RebootNeeded = $true; Write-Log 'Redémarrage nécessaire pour la terminer.' 'WARN' }
        } catch { Write-Log ("Réactivation refusée : {0}" -f $_.Exception.Message) 'WARN' }
    }
    if (-not (Restore-SvcFile $exe)) { return }
    # 2. Service supprimé : recréé tel que dans Windows 11 (processus propre, LocalSystem, automatique différé)
    if (-not (Get-Service -Name WSearch -ErrorAction SilentlyContinue)) {
        if ($Script:RebootNeeded) { Write-Log 'Service pas encore présent : redémarrez pour terminer la réactivation, puis relancez le diagnostic.' 'WARN'; return }
        Write-Log 'Service WSearch absent : recréation avec la configuration d''origine.' 'WARN'
        Invoke-Native 'sc.exe' ('create WSearch binPath= "' + $exe + ' /Embedding" type= own start= delayed-auto obj= LocalSystem depend= RPCSS/BrokerInfrastructure DisplayName= "Windows Search"')
        if (-not (Get-Service -Name WSearch -ErrorAction SilentlyContinue)) { Write-Log 'Création du service refusée.' 'WARN'; return }
        try { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name Description -Value '@%systemroot%\system32\SearchIndexer.exe,-104' -ErrorAction Stop } catch {}
        Invoke-Native 'sc.exe' 'failure WSearch reset= 86400 actions= restart/30000/restart/60000//'
        # Configuration de l'indexeur reconstruite au premier démarrage
        try { New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows Search' -Force -ErrorAction SilentlyContinue | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Search' -Name SetupCompletedSuccessfully -Value 0 -Type DWord -ErrorAction Stop } catch {}
    } elseif ((Get-SvcStartLabel 'WSearch') -match 'désactivé|manuel') {
        Invoke-Native 'sc.exe' 'config WSearch start= delayed-auto'
    }
    [void](Start-SvcChecked 'WSearch' 'Windows Search')
}

function Repair-SysMainService {
    Write-Log '=== Réparation de SysMain ==='
    New-RestorePoint
    if (-not $Script:RestorePointOk) { throw 'Opération annulée avant modification.' }
    $dll = Join-Path $env:SystemRoot 'System32\sysmain.dll'
    if (-not (Restore-SvcFile $dll)) { return }
    # 1. Appartenance au groupe svchost (sans elle, le service ne peut pas être chargé)
    $hk = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Svchost'
    try {
        $grp = @((Get-ItemProperty $hk -Name LocalSystemNetworkRestricted -ErrorAction Stop).LocalSystemNetworkRestricted)
        if ($grp -notcontains 'SysMain') { Set-ItemProperty $hk -Name LocalSystemNetworkRestricted -Value ([string[]]($grp + 'SysMain')) -Type MultiString -ErrorAction Stop; Write-Log 'SysMain remis dans le groupe svchost LocalSystemNetworkRestricted.' 'OK'; $Script:RebootNeeded = $true }
    } catch { Write-Log ("Groupe svchost : {0}" -f $_.Exception.Message) 'WARN' }
    # 2. Service supprimé : recréé tel que dans Windows 11 (svchost partagé, LocalSystem, automatique)
    if (-not (Get-Service -Name SysMain -ErrorAction SilentlyContinue)) {
        Write-Log 'Service SysMain absent : recréation avec la configuration d''origine.' 'WARN'
        Invoke-Native 'sc.exe' ('create SysMain binPath= "' + $env:SystemRoot + '\system32\svchost.exe -k LocalSystemNetworkRestricted -p" type= share start= auto obj= LocalSystem depend= rpcss/fileinfo DisplayName= "SysMain"')
        if (-not (Get-Service -Name SysMain -ErrorAction SilentlyContinue)) { Write-Log 'Création du service refusée.' 'WARN'; return }
        $pk = 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain\Parameters'
        try {
            New-Item -Path $pk -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -Path $pk -Name ServiceDll -Value '%SystemRoot%\System32\sysmain.dll' -PropertyType ExpandString -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -Path $pk -Name ServiceDllUnloadOnStop -Value 1 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -Path $pk -Name ServiceMain -Value 'SysMtServiceMain' -PropertyType String -Force -ErrorAction Stop | Out-Null
        } catch { Write-Log ("Paramètres du service : {0}" -f $_.Exception.Message) 'WARN'; return }
        try { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain' -Name Description -Value '@%SystemRoot%\system32\sysmain.dll,-1001' -ErrorAction Stop } catch {}
        Invoke-Native 'sc.exe' 'failure SysMain reset= 86400 actions= restart/60000/restart/60000//'
    } elseif ((Get-SvcStartLabel 'SysMain') -match 'désactivé|manuel') {
        Invoke-Native 'sc.exe' 'config SysMain start= auto'
    }
    # 3. Préchargement de Windows coupé par un « optimiseur » : valeur par défaut (3)
    $pp = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters'
    try { if ((Get-ItemProperty $pp -Name EnablePrefetcher -ErrorAction Stop).EnablePrefetcher -eq 0) { Set-ItemProperty $pp -Name EnablePrefetcher -Value 3 -Type DWord; Write-Log 'Préchargement Windows remis par défaut (EnablePrefetcher = 3).' 'OK' } } catch {}
    [void](Start-SvcChecked 'SysMain' 'SysMain')
}

function Reset-PowerPlan {
    Write-Log "Restauration des modes d'alimentation par défaut"
    Invoke-Native 'powercfg.exe' '-restoredefaultschemes'
}

function Invoke-FullSequence {
    Write-Log "=== VÉRIFICATION ET RÉPARATION WINDOWS ==="
    New-RestorePoint
    if (-not $Script:RestorePointOk) { throw 'Opération annulée avant modification.' }
    Invoke-DISM
    if ($Script:LastNativeCode -ne 0) { throw 'Séquence interrompue après DISM. Consultez le journal.' }
    Invoke-SFC
    if ($Script:LastNativeCode -ne 0) { throw 'Séquence interrompue après SFC. Consultez le journal.' }
    Invoke-Native 'chkdsk.exe' "$env:SystemDrive /scan"
    if ($Script:LastNativeCode -ne 0) { throw 'Vérifiez les résultats de CHKDSK.' }
    Write-Log "=== SÉQUENCE TERMINÉE ===" 'OK'
    $Script:RebootNeeded = $true
}

# ---------------------------------------------------------------- Menu
function Show-Menu {
    Show-Header "MENU PRINCIPAL"
    Write-Host "   DIAGNOSTIC" -ForegroundColor Magenta
    Write-Host "    1) Informations système + santé des disques"
    Write-Host "    2) Créer un point de restauration"
    Write-Host ""
    Write-Host "   RÉPARATION SYSTÈME" -ForegroundColor Magenta
    Write-Host "    3) DISM  (réparation de l'image Windows)"
    Write-Host "    4) SFC   (vérification des fichiers système)"
    Write-Host "    5) CHKDSK (vérification / réparation du disque)"
    Write-Host "    6) Réparer / vérifier WMI"
    Write-Host ""
    Write-Host "   RÉINITIALISATIONS" -ForegroundColor Magenta
    Write-Host "    7) Services Windows (état par défaut)"
    Write-Host "    8) Réseau (Winsock et TCP/IP en dernier recours)"
    Write-Host "    9) Windows Update"
    Write-Host "   10) Options graphiques (GPU, shaders, DPI, pilote)"
    Write-Host "   11) Caches icônes / miniatures / polices"
    Write-Host "   12) Microsoft Store"
    Write-Host "   13) Ré-enregistrer les applications Windows"
    Write-Host "   14) Windows Search (index)"
    Write-Host "   15) Modes d'alimentation"
    Write-Host ""
    Write-Host "   ENTRETIEN" -ForegroundColor Magenta
    Write-Host "   16) Nettoyage (fichiers .tmp de Windows de plus de sept jours)"
    Write-Host "   17) Analyse antivirus Defender (rapide)"
    Write-Host ""
    Write-Host "   99) DISM, SFC et analyse du disque" -ForegroundColor Green
    Write-Host "    R) Redémarrer le PC     L) Ouvrir le dossier des logs     0) Quitter" -ForegroundColor Yellow
    Write-Host ""
    if ($Script:RebootNeeded) { Write-Host "   >> Un redémarrage est recommandé pour finaliser certaines actions <<" -ForegroundColor Yellow; Write-Host "" }
}

Write-Log "Session démarrée sur $env:COMPUTERNAME - journal : $Script:LogFile"

do {
    Show-Menu
    $choice = (Read-Host "  Votre choix").Trim().ToUpper()
    switch ($choice) {
        '1'  { Get-SystemSummary; Wait-Key }
        '2'  { Show-Header "Point de restauration"; New-RestorePoint; Wait-Key }
        '3'  { Show-Header "DISM"; Invoke-DISM; Wait-Key }
        '4'  { Show-Header "SFC"; Invoke-SFC; Wait-Key }
        '5'  { Show-Header "CHKDSK"; Invoke-Chkdsk; Wait-Key }
        '6'  { Show-Header "WMI"; Repair-WMI; Wait-Key }
        '7'  { Show-Header "Services"; if (Confirm-Action "Remplacer les réglages de démarrage des services ?") { Reset-Services }; Wait-Key }
        '8'  { Show-Header "Réseau"; if (Confirm-Action "La connexion Internet sera coupée brièvement. Continuer ?") { Reset-Network }; Wait-Key }
        '9'  { Show-Header "Windows Update"; if (Confirm-Action "Interrompre les services et renommer les caches Windows Update ?") { Reset-WindowsUpdate }; Wait-Key }
        '10' { Show-Header "Options graphiques"; Reset-Graphics; Wait-Key }
        '11' { Show-Header "Caches shell"; Clear-ShellCaches; Wait-Key }
        '12' { Show-Header "Microsoft Store"; Reset-Store; Wait-Key }
        '13' { Show-Header "Applications"; if (Confirm-Action "Opération longue. Continuer ?") { Register-AllApps }; Wait-Key }
        '14' { Show-Header "Windows Search"; Reset-Search; Wait-Key }
        '15' { Show-Header "Alimentation"; Reset-PowerPlan; Wait-Key }
        '16' { Show-Header "Nettoyage"; if (Confirm-Action "Supprimer les anciens fichiers .tmp de Windows ?") { Invoke-Cleanup }; Wait-Key }
        '17' { Show-Header "Defender"; Invoke-DefenderScan; Wait-Key }
        '99' { Show-Header "Séquence complète"; if (Confirm-Action "Point de restauration, DISM, SFC, analyse du disque (30 min ou plus) ?") { Invoke-FullSequence }; Wait-Key }
        'L'  { Start-Process explorer.exe $Script:LogDir }
        'R'  { if (Confirm-Action "Redémarrer maintenant ?") { Write-Log "Redémarrage demandé"; Restart-Computer -Force } }
        '0'  { }
        default { Write-Host "  Choix invalide." -ForegroundColor Red; Start-Sleep -Seconds 1 }
    }
} while ($choice -ne '0')

Write-Log "Session terminée"
if ($Script:RebootNeeded) { Write-Host "`n  Pensez à redémarrer le PC pour finaliser les réparations." -ForegroundColor Yellow }
Write-Host "  Journal : $Script:LogFile" -ForegroundColor Gray
