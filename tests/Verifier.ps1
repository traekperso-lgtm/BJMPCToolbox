# Validation du candidat complet dans un environnement de test non privilégié.
# Seules les définitions de fonctions nécessaires sont chargées, jamais le script complet.
param([Parameter(Mandatory=$true)][string]$Racine)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath $Racine).Path
$count=0
function Check($name,$success) {
    if (-not $success) { throw "ÉCHEC $name" }
    $script:count++
    "OK $name"
}
$functions=@{}
foreach ($file in Get-ChildItem -LiteralPath $root -Filter 'BJMPC-*.ps1') {
    $err=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$err)
    Check $file.Name ($err.Count -eq 0)
    foreach ($item in $ast.EndBlock.Statements) {
        if ($item -is [Management.Automation.Language.FunctionDefinitionAst]) { $functions[$item.Name]=$item.Extent.Text }
    }
}
foreach ($name in @('Get-BackupConfig','Get-BackupIdentity','Invoke-FileBackup','Restore-FileBackup','Resolve-BackupDestination','Set-BackupResult','Set-SyncResult','Remove-DeadPrinters','New-DriverRestorePoint','Save-Orig','Import-Orig','Add-Orig','Restore-All','Resolve-AiProposal','Step-AiPending','Stop-AiAgent','Optimize-Gaming','Invoke-MirrorCopy')) {
    if (-not $functions[$name]) { throw "Fonction absente : $name" }
    . ([scriptblock]::Create($functions[$name]))
}
function Write-Log { }
function Write-Host { }
function Get-Service { [pscustomobject]@{ Status='Running' } }
function Get-PrinterRows { [pscustomobject]@{ Kind='TCP/IP'; Name='Test'; Id='test'; Dead=$true; IsPort=$false; Port='Test' } }
function Export-PrintersBackup { @{ExportOk=$false;ExportAvailable=$false} }
function Remove-Printer { $script:removed=$true }
function Remove-PrinterPort { $script:removed=$true }
function Get-Volume { throw 'indisponible' }
function Get-CimInstance { }
function Confirm-Action { $false }
function Set-GlobalDxSettings { }
function Set-Reg { $script:writes += $args[1] }
function Get-ComputerRestorePoint {
    [pscustomobject]@{SequenceNumber=12;Description='Avant'}
    if ($script:label) { [pscustomobject]@{SequenceNumber=$script:seq;Description=$script:label} }
}
function Checkpoint-Computer { param($Description) $script:label=$Description }
function Invoke-AiTool { $script:called++ }
function Show-AiProposal { $script:proposed++ }
function Add-AiNote {}
function Set-AiIdle {}
function Restore-Record { param($r) if ($r.Key -eq 'b') { throw 'refus simulé' } }
function Get-BackupFolder { $scratch }
function Save-BackupState { param($State) $script:current=$State }
function Copy-BackupTree { @{Code=$script:rc; Files=1} }
function Get-MirrorExtras {
    $script:round++
    $it=@(@{Rel='exemple';Files=1;IsDir=$false})
    if ($script:round -eq 2) { $it=@() }
    @{Error=$script:inventoryError;Total=4;ExtraFiles=1;Items=$it}
}
function Clear-MirrorTrash { throw 'Purge inattendue' }
function Get-MirrorSkipDirs { @() }
function robocopy.exe { $script:roboArgs=$args; $script:LASTEXITCODE=$script:rc }
$Sync=@{Result=$null}
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('BJMPC-Probe-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($scratch)
try {
    $removed=$false
    Remove-DeadPrinters -Names @('Test')
    Check 'PrintBRM absent, imprimante conservée' (-not $removed -and $Sync.Result.Bad -contains 'Test')
    $badVol=@{DestRoot=$scratch;DestVolume='id-test'}
    Check 'Disque non vérifiable, aucun repli sur la lettre' (-not (Resolve-BackupDestination $badVol))
    $writes=@()
    Optimize-Gaming | Out-Null
    Check 'Mode jeu appliqué, capture et bouton Xbox intacts' ($writes.Count -eq 2 -and $writes -contains 'AllowAutoGameMode' -and $writes -contains 'AutoGameModeEnabled')
    $seq=12
    Check 'Identifiant de restauration déjà utilisé, refus' (-not (New-DriverRestorePoint))
    $label=$null; $seq=13
    Check 'Nouvel identifiant et libellé conformes' (New-DriverRestorePoint)
    $Run=$null; $called=0; $proposed=0
    $Ai=@{Pending=(New-Object Collections.ArrayList);Diagnosed=$false;Auto=$true;Stopped=$false;Steps=0}
    $AiToolMap=@{action=@{K='act';Safe=$true};diag=@{K='read'}}
    function Add-AiToolResult { $script:denied++ }
    function Invoke-AiTurn { }
    $denied=0
    [void]$Ai.Pending.Add(@{function=@{name='action'}})
    Step-AiPending
    Check 'Action IA sans diagnostic refusée' ($denied -eq 1 -and $called -eq 0 -and $proposed -eq 0)
    $Ai.Diagnosed=$true
    foreach ($n in 'action','diag') {
        [void]$Ai.Pending.Add(@{function=@{name=$n}})
        Step-AiPending
    }
    Check 'Une proposition et un seul diagnostic malgré une ancienne préférence automatique' ($called -eq 1 -and $proposed -eq 1)
    $tag=@{Row=@{IsEnabled=$true}}
    $Ai.Proposal=$tag
    Stop-AiAgent
    $Ai.Stopped=$false
    Resolve-AiProposal $tag $true
    Check 'Ancienne proposition désactivée après arrêt' ($called -eq 1 -and $tag.Done -and -not $tag.Row.IsEnabled)
    $StateFile=Join-Path $scratch 'etat.json'
    Import-Orig
    foreach ($key in 'a','b','c') { Add-Orig $key @{Type='reg';Value=3} }
    Import-Orig
    Check 'Journal relu et version précédente conservée' ($Orig.Count -eq 3 -and (Test-Path -LiteralPath ($StateFile+'.bak')))
    function Confirm-Action { $true }
    Restore-All | Out-Null
    Import-Orig
    Check 'Une annulation refusée sur trois reste à reprendre' ($Orig.Count -eq 1 -and $Orig.Contains('b'))
    [IO.File]::WriteAllText($StateFile,'[invalide')
    $blocked=$false
    try { Add-Orig 'x' @{Type='reg'} } catch { $blocked=$true }
    Check 'Écriture concurrente détectée sans écrasement' ($blocked -and [IO.File]::ReadAllText($StateFile) -eq '[invalide')
    $blocked=$false
    try { Import-Orig } catch { $blocked=$true }
    Check 'Journal illisible refusé' ($blocked -and -not $OrigReady)
    $BakConfig=Join-Path $scratch 'config.json'
    $BakState=Join-Path $scratch 'copie.json'
    $BakLogDir=Join-Path $scratch 'logs'
    $cfg=@{Computer='test';User='client';Sid='1';Profile=$scratch;DestRoot=$scratch;DestVolume='abc';Mode='folders';Sources=@();Browsers=$true}
    [IO.File]::WriteAllText($BakConfig,(ConvertTo-Json -InputObject $cfg))
    Check 'Configuration favoris seuls relisible' ([bool](Get-BackupConfig))
    function Get-BackupConfig { $cfg }
    function Resolve-BackupDestination { $scratch }
    function Copy-BrowserBookmarks { 0 }
    $rc=0
    $ret=Invoke-FileBackup
    Check 'Aucun favori ni dossier, aucun succès' ($ret -ne 0 -and -not $current.LastSuccess -and $Sync.Result.Bad.Count)
    $cfg.Browsers=$false
    $cfg.Sources=@(@{Label='Docs';Path=$scratch})
    $ret=Invoke-FileBackup
    Check 'Succès complet avec source disponible' ($ret -eq 0 -and $current.LastSuccess -and -not $Sync.Result.Bad.Count)
    $current.LastSuccess='2024-01-01T10:00:00'
    [IO.File]::WriteAllText($BakState,(ConvertTo-Json -InputObject $current))
    foreach ($rc in 8,16) {
        $ret=Invoke-FileBackup
        Check "Code $rc sans progression du dernier succès" ($ret -ne 0 -and ([datetime]$current.LastSuccess).Year -eq 2024 -and $Sync.Result.Bad -contains 'Docs')
    }
    $cfg.Sources[0].Path=Join-Path $scratch 'absent'
    $ret=Invoke-FileBackup
    Check 'Source absente et périmètre changé' ($ret -ne 0 -and -not $current.LastSuccess -and $Sync.Result.Bad.Count)
    Restore-FileBackup
    Check 'Dossier de restauration absent' ($Sync.Result.Bad -contains 'Docs')
    [void][IO.Directory]::CreateDirectory((Join-Path $scratch 'Docs'))
    $rc=8
    Restore-FileBackup
    Check 'Restauration partielle signalée' ($Sync.Result.Bad -contains 'Docs' -and -not $Sync.Result.Ok.Count)
    $BakSuspectMin=500; $round=0; $inventoryError='accès refusé'; $roboArgs=@()
    $res=Invoke-MirrorCopy $scratch $scratch $scratch 'test.log'
    Check 'Inventaire incomplet, miroir arrêté' ($res.Code -ge 8 -and $roboArgs.Count -eq 0 -and -not $res.Moved)
    $inventoryError=''; $round=0
    $res=Invoke-MirrorCopy $scratch $scratch $scratch 'test.log'
    Check 'Robocopy simulé en erreur, sans retrait ni purge' ($res.Code -eq 8 -and $roboArgs -contains '/E' -and $roboArgs -notcontains '/MIR' -and -not $res.Moved)
    $rc=1; $round=0
    $res=Invoke-MirrorCopy $scratch $scratch $scratch 'test.log'
    Check 'Inventaire modifié pendant la copie, aucun retrait' ($res.Code -eq 8 -and $round -eq 2 -and -not $res.Moved)
    Check 'Pas de vidage de corbeille ni suppression des rapports de panne' ($functions['Invoke-Cleanup'] -notmatch 'Clear-RecycleBin|CrashDumps|ReportQueue')
    Check 'Séquence sans nettoyage ni modification des services' ($functions['Invoke-FullSequence'] -notmatch 'Reset-Services|Invoke-Cleanup')
    Check 'Profil global retiré' (-not $functions.ContainsKey('Invoke-FullProfile'))
    Check 'Aucune réinitialisation réseau en séquence complète' ($functions['Invoke-FullSequence'] -notmatch 'Reset-Network')
    Check 'Commandes dédiées de bascule NVMe suspendues' (($functions['Enable-NativeNvme']+$functions['Disable-NativeNvme']) -notmatch 'Set-Reg|Suspend-BitLocker|MarkBootPending')
    Check 'Installation intégrée suspendue' ($functions['Install-ToolboxUpdate'] -notmatch 'Invoke-WebRequest|Copy-Item')
    Check 'Conservation des anciens pilotes' ($functions['Install-DriverSelection'] -notmatch '/delete-driver')
    # Simuler la file WPF et son défilement sans créer de fenêtre.
    . ([scriptblock]::Create($functions['Update-Ui']))
    function Update-AiUi {}
    function Add-Console { param($Text,$Color,[switch]$DeferScroll)
        if (-not $DeferScroll -or [int]$Text -ne $script:next) { throw 'Défilement individuel ou ordre modifié' }
        $script:next++
    }
    $Console=[pscustomobject]@{VerticalOffset=90;ViewportHeight=10;ExtentHeight=100;Scrolls=0}
    $Console | Add-Member ScriptMethod ScrollToEnd { $this.Scrolls++ }
    $Sync=@{Queue=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]');EvtQueue=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')}
    $next=0
    for ($i=0;$i -lt 10000;$i++) { $Sync.Queue.Enqueue(@{K='log';T=[string]$i;C='Cyan'}) }
    while (-not $Sync.Queue.IsEmpty) { Update-Ui }
    Check 'Console simulée, ordre des 10 000 lignes et 34 défilements par lots' ($next -eq 10000 -and $Console.Scrolls -eq 34)
    $Console.VerticalOffset=20
    $Sync.Queue.Enqueue(@{K='log';T='10000';C='Cyan'})
    Update-Ui
    Check 'Lecture des anciennes lignes sans défilement forcé' ($Console.Scrolls -eq 34 -and $next -eq 10001)

    # La règle d’autotest est isolée du code WPF puis appliquée à des rapports synthétiques.
    $tb=[IO.File]::ReadAllText((Join-Path $root 'BJMPC-Toolbox.ps1'))
    $start=$tb.IndexOf('    $required = @(')
    $finish=$tb.IndexOf("    `$out.Add(''); `$out.Add('--- Console",$start)
    if ($start -lt 0 -or $finish -lt $start) { throw 'Validateur absent' }
    $validator=[scriptblock]::Create($tb.Substring($start,$finish-$start))
    $out=New-Object 'System.Collections.Generic.List[string]'
    . $validator
    Check 'Rapport vide refusé' ($failed -and $required.Count -eq 42)
    foreach ($case in 'complet','absent','doublon','erreur') {
        $out.Clear()
        foreach ($label in $required) { $out.Add('OK     '+$label+'  détail') }
        if ($case -eq 'absent') { $out.RemoveAt(7) }
        if ($case -eq 'doublon') { $out.Add($out[2]) }
        if ($case -eq 'erreur') { $out.Add('ECHEC  contrôle additionnel') }
        . $validator
        Check ("Verdict du rapport simulé, cas " + $case) (($out -contains 'BJMPC_SELFTEST_OK') -eq ($case -eq 'complet'))
    }
    $ui = [IO.File]::ReadAllText((Join-Path $root 'BJMPC-Toolbox.ps1'))
    $routesBlock = [regex]::Match($ui,'(?ms)^\$Script:Routes = @\(.*?^\)').Value
    . ([scriptblock]::Create($routesBlock))
    . ([scriptblock]::Create($functions['Find-GuideRoute']))
    Check 'Guide audio' ((Find-GuideRoute 'Plus de son').Service -eq 'Audiosrv')
    Check 'Guide impression' ((Find-GuideRoute 'Mon imprimante').Service -eq 'Spooler')
    Check 'Guide recherche' ((Find-GuideRoute 'indexation').Service -eq 'WSearch')
    Check 'Demandes ambiguës séparées' (@(Find-GuideRoute 'imprimante bloquée').Count -eq 1 -and @(Find-GuideRoute 'son et imprimante').Count -eq 2)
    Check 'Entrée inconnue ignorée' (@(Find-GuideRoute 'Stop-Service *').Count -eq 0)
    Check 'Surveillance passive' ($ui -notmatch 'Start-EventAutoFix|AutoPending|AutoCheck')
    Check 'Pas de réinitialisation généralisée' ($functions['Reset-Network'] -notmatch 'netcfg|advfirewall|proxy|release|renew')
    Check 'Copies et transferts préservés' ($functions['Reset-WindowsUpdate'] -notmatch 'Remove-Item|qmgr')
    Check 'Nettoyage limité' ($functions['Invoke-Cleanup'] -notmatch '-Recurse|env:TEMP' -and $functions['Invoke-Cleanup'] -match 'ReparsePoint')
    Check 'Catalogue sans présélection' ([IO.File]::ReadAllText((Join-Path $root 'BJMPC-Reglages-Win11.ps1')) -notmatch 'Default = \$true')
    & {
        . ([scriptblock]::Create($functions['Invoke-GuidedService']))
        $mockSvc = @{Status='Stopped';StartType='Automatic';Starts=0}
        function Get-Service($Name,$ErrorAction) {
            $s=[pscustomobject]$mockSvc
            $s | Add-Member ScriptMethod WaitForStatus { }
            $s
        }
        function Start-Service($Name,$ErrorAction) { $mockSvc.Starts++; $mockSvc.Status='Running' }
        Invoke-GuidedService -Name Audiosrv
        Check 'Analyse sans démarrage' ($Sync.Result.Eligible -and $mockSvc.Starts -eq 0)
        foreach ($mode in 'Manual','Disabled') {
            $mockSvc.StartType=$mode
            $blocked=$false
            try { Invoke-GuidedService -Name Audiosrv -Apply } catch { $blocked=$true }
            Check "Refus $mode" ($blocked -and $mockSvc.Starts -eq 0)
        }
        $mockSvc.StartType='Automatic'
        Invoke-GuidedService -Name Audiosrv -Apply
        Check 'Démarrage vérifié' ($Sync.Result.Started -and $mockSvc.Starts -eq 1)
        foreach ($name in 'Audiosrv','WinDefend') {
            $blocked=$false
            try { Invoke-GuidedService -Name $name -Apply } catch { $blocked=$true }
            Check "Refus de relance ou hors liste $name" ($blocked -and $mockSvc.Starts -eq 1)
        }
    }
    & {
        . ([scriptblock]::Create($functions['Reset-WindowsUpdate']))
        $probe=@{ Calls=@(); Restored=$false; Broken=$false }
        function Get-Service($Name,$ErrorAction) {
            @{ Status=$(if ($Name -eq 'bits') { 'Stopped' } else { 'Running' }) }
        }
        function Stop-Service($Name,$ErrorAction) { $probe.Calls += "-$Name" }
        function Start-Service($Name,$ErrorAction) { $probe.Calls += "+$Name" }
        function Test-Path($LiteralPath,$PathType,$ErrorAction) { $true }
        function Rename-Item($LiteralPath,$NewName,$ErrorAction) {
            if ($LiteralPath -match 'catroot2$') { throw 'Échec simulé' }
            if ($LiteralPath -match 'SoftwareDistribution.bak_') { $probe.Restored=$true }
        }
        try { Reset-WindowsUpdate } catch { $probe.Broken=$true }
        Check 'Échec de renommage, première copie restaurée' ($probe.Restored -and $probe.Broken)
        Check 'Seuls les services actifs redémarrent' (($probe.Calls -join ',') -eq '-wuauserv,-cryptsvc,+cryptsvc,+wuauserv')
    }
    & {
        . ([scriptblock]::Create($functions['Reset-Network']))
        $probe=@{ Consent=$false; Calls=0; Error=$false }
        function Confirm-Action { $probe.Consent }
        function Invoke-Native { $probe.Calls++; $script:LastNativeCode=1 }
        Reset-Network
        Check 'Refus réseau sans commande' ($probe.Calls -eq 0)
        $probe.Consent=$true
        try { Reset-Network } catch { $probe.Error=$true }
        Check 'Échec réseau sans seconde commande' ($probe.Error -and $probe.Calls -eq 1)
    }
    "Total : $count contrôles réussis"
} finally { [IO.Directory]::Delete($scratch,$true) }
