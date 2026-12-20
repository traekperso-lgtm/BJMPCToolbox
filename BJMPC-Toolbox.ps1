#Requires -Version 5.1
<#
.SYNOPSIS
    BJMPC Toolbox - interface graphique (WPF) pour les scripts de maintenance et d'optimisation Windows 11.
.DESCRIPTION
    Cette application ne duplique aucune logique : elle charge les fonctions de
        BJMPC-Maintenance-Win11.ps1, BJMPC-Optimisation-Win11.ps1, BJMPC-Reglages-Win11.ps1, BJMPC-Outils-Win11.ps1,
        BJMPC-Sauvegarde-Win11.ps1
    (qui doivent rester dans le même dossier) et les exécute en arrière-plan.
    Les questions du script (Read-Host, confirmations) s'affichent sous forme de boîtes de dialogue.
    Chaque modification est enregistrée avant d'être faite (C:\BJMPC-Logs\Backup) : voir Fichiers et restauration > "Historique" et "Journal et points de restauration".

    Interface 2.3 : sept sections dans le menu de gauche (Accueil, Réparer, Optimiser, Personnalisation et divers,
    Logiciels et pilotes, Fichiers et restauration), chacune avec ses onglets. Une page = un onglet.
#>

$ErrorActionPreference = 'Continue'
$Script:AppVersion = '3.4.0'
$Script:Root       = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$Script:LogDir     = Join-Path $env:SystemDrive 'BJMPC-Logs'
$Script:BackupDir  = Join-Path $Script:LogDir 'Backup'
$Script:LogFile    = Join-Path $Script:LogDir ("Toolbox_{0}_{1}.log" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
$Script:StateFile  = Join-Path $Script:BackupDir ("EtatOrigine_{0}.json" -f $env:COMPUTERNAME)

try { New-Item -ItemType Directory -Path $Script:BackupDir -Force -ErrorAction Stop | Out-Null } catch {}

function Write-Crash {
    param([string]$Text)
    try { Add-Content -Path (Join-Path $Script:LogDir 'Toolbox_erreurs.log') -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding UTF8 } catch {}
}

try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
} catch {
    Write-Crash "Chargement de WPF impossible : $($_.Exception.Message)"
    exit 1
}

function Show-Fatal {
    param([string]$Message)
    Write-Crash $Message
    [void][Windows.MessageBox]::Show($Message + "`n`nDétails : $Script:LogDir\Toolbox_erreurs.log", 'BJMPC Toolbox', 'OK', 'Error')
}

# ---------------------------------------------------------------- Prérequis
$isAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {}
if (-not $isAdmin -and -not $env:BJMPC_SELFTEST) {
    Show-Fatal "BJMPC Toolbox doit être lancé en administrateur.`nUtilisez BJMPC-Toolbox.bat (clic droit, Exécuter en tant qu'administrateur)."
    exit 1
}

# Fichiers de la Toolbox venus d'un zip téléchargé : Windows les marque « provenant d'Internet » et affiche un
# avertissement de sécurité à chaque lancement. On retire cette marque, une fois, sur nos propres fichiers seulement.
try {
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:Root -File -ErrorAction Stop | Where-Object { $_.Name -like 'BJMPC-*' -or $_.Name -in 'Verif.bat', 'Apercu.bat', 'LISEZMOI.txt', 'LICENSE.md' })) {
        if (Get-Item -LiteralPath $f.FullName -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue) { Unblock-File -LiteralPath $f.FullName -ErrorAction SilentlyContinue }
    }
} catch {}

function Protect-LogFolder {
    # C:\BJMPC-Logs est créé à la racine du disque : par défaut, n'importe quel utilisateur peut y écrire. Or la Toolbox
    # y range des pilotes (sauvegardes, paquets en cours de contrôle) qu'elle installe ensuite en administrateur.
    # L'écriture est donc réservée aux administrateurs et au système ; tout le monde garde la lecture.
    # Exception : le sous-dossier Sauvegarde (journaux et dernier résultat seulement), car la sauvegarde vers un partage
    # réseau tourne dans la session de l'utilisateur.
    # Fait une seule fois : un dossier déjà protégé (héritage coupé) n'est plus touché. $Path sert aux essais.
    param([string]$Path = $Script:LogDir)
    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $false }
        if ((Get-Acl -LiteralPath $Path -ErrorAction Stop).AreAccessRulesProtected) { return $true }
        # D'abord tout ce qui demande d'écrire et les droits voulus, en dernier seulement la coupure de l'héritage :
        # le dossier n'est jamais sans accès, même si une étape échoue.
        $bak = Join-Path $Path 'Sauvegarde'
        New-Item -ItemType Directory -Path $bak -Force -ErrorAction Stop | Out-Null
        & icacls.exe $Path /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "icacls /grant a échoué (code $LASTEXITCODE)" }
        & icacls.exe $bak /grant '*S-1-5-11:(OI)(CI)M' /Q | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "icacls /grant (Sauvegarde) a échoué (code $LASTEXITCODE)" }
        & icacls.exe $Path /inheritance:r /Q | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "icacls /inheritance a échoué (code $LASTEXITCODE)" }
        # Ancien dossier de travail des pilotes (versions 2.0 et antérieures), dans le dossier temporaire de l'utilisateur.
        try { Remove-Item -LiteralPath (Join-Path $env:TEMP 'bjmpc_drivers') -Recurse -Force -ErrorAction Stop } catch {}
        return $true
    } catch { Write-Crash ("Protection de " + $Path + " : " + $_.Exception.Message); return $false }
}
if ($isAdmin) { [void](Protect-LogFolder) }

# ================================================================ MOTEUR
#region Moteur

$Script:Sync = [hashtable]::Synchronized(@{
    Queue        = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
    Auto         = [hashtable]::Synchronized(@{})
    AutoDefault  = $null
    Prompt       = $null
    PromptAnswer = $null
    PromptEvent  = (New-Object System.Threading.ManualResetEvent $false)
    Cancel       = $false
    Reboot       = $false
    Result       = $null
    Capture      = $null
    Diag         = [hashtable]::Synchronized(@{})
    LogFile      = $Script:LogFile
    Root         = $Script:Root
    EvtQueue     = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')   # surveillance en direct de l'Observateur d'événements
    EvtStop      = $true
    EvtBeat      = $null
})

# Extrait d'un script les fonctions et variables globales, sans exécuter le menu ni la relance admin.
function Get-EngineCode {
    param([string]$Path)
    if (-not (Test-Path $Path)) { throw "Fichier introuvable : $Path" }
    $tokens = $null; $errs = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errs)
    if ($errs -and $errs.Count -gt 0) { throw "Erreur de syntaxe dans $(Split-Path $Path -Leaf) : $($errs[0].Message)" }
    $parts = New-Object 'System.Collections.Generic.List[string]'
    foreach ($s in $ast.EndBlock.Statements) {
        if ($s -is [Management.Automation.Language.FunctionDefinitionAst]) { $parts.Add($s.Extent.Text) }
        elseif ($s -is [Management.Automation.Language.AssignmentStatementAst]) {
            $left = $s.Left.Extent.Text
            if ($left -notmatch '^\$Host\.' -and $left -notmatch 'emptyCount') { $parts.Add($s.Extent.Text) }
        }
    }
    return ($parts -join "`r`n")
}

# Code injecté au début de chaque exécution : remplace la console par l'interface.
$Script:HkcuMapCode = @'
# Réglages « utilisateur » : HKCU désigne la personne connectée à l'écran, même si la Toolbox a été élevée avec un autre
# compte administrateur (sinon ses réglages iraient dans le profil de l'administrateur). Sans session ouverte : HKCU normal.
$Script:UserHive = 'HKEY_CURRENT_USER'
try {
    $__hkUser = [string](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).UserName
    if ($__hkUser) {
        $__hkSid = (New-Object Security.Principal.NTAccount($__hkUser)).Translate([Security.Principal.SecurityIdentifier]).Value
        $__hkMe = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ($__hkSid -and $__hkSid -ne $__hkMe -and (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $__hkSid))) {
            Remove-PSDrive -Name HKCU -Force -ErrorAction Stop
            New-PSDrive -Name HKCU -PSProvider Registry -Root ('HKEY_USERS\' + $__hkSid) -Scope Global -ErrorAction Stop | Out-Null
            $Script:UserHive = 'HKEY_USERS\' + $__hkSid
            # Dossier du profil de cette personne (caches, fichiers temporaires) : pas celui de l'administrateur.
            try { $Script:UserProfileDir = [string](Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $__hkSid) -ErrorAction Stop).ProfileImagePath } catch {}
        }
    }
} catch { $Script:UserHive = 'HKEY_CURRENT_USER' }
if (-not (Get-PSDrive -Name HKCU -ErrorAction SilentlyContinue)) {
    try { New-PSDrive -Name HKCU -PSProvider Registry -Root 'HKEY_CURRENT_USER' -Scope Global -ErrorAction Stop | Out-Null } catch {}
    $Script:UserHive = 'HKEY_CURRENT_USER'
}
Remove-Variable -Name __hkUser, __hkSid, __hkMe -ErrorAction SilentlyContinue
'@

$Script:Prelude = @'
function Get-Auto {
    # Réponse préparée par l'interface pour une question du script (null si aucune).
    param([string]$Text)
    foreach ($k in @($Sync.Auto.Keys)) { if ($Text -match $k) { return [string]$Sync.Auto[$k] } }
    if ($null -ne $Sync.AutoDefault) { return [string]$Sync.AutoDefault }
    return $null
}
function Write-Host {
    param([Parameter(Position = 0, ValueFromRemainingArguments = $true)][object[]]$Object, [object]$ForegroundColor, [object]$BackgroundColor, [switch]$NoNewline, [object]$Separator)
    $sep = if ($PSBoundParameters.ContainsKey('Separator')) { [string]$Separator } else { ' ' }
    $t = if ($Object) { (@($Object) | ForEach-Object { [string]$_ }) -join $sep } else { '' }
    # Les menus numérotés du script sont inutiles quand l'interface a déjà fait le choix.
    if (($Sync.Auto.Count -gt 0 -or $null -ne $Sync.AutoDefault) -and $t -match '^\s*\d+\)\s') { return }
    $Sync.Queue.Enqueue([pscustomobject]@{ K = 'log'; T = $t; C = [string]$ForegroundColor })
    if ($null -ne $Sync.Capture) { [void]$Sync.Capture.Add($t) }
}
function Clear-Host { }
function Out-Host {
    param([Parameter(ValueFromPipeline = $true)]$InputObject)
    begin { $buf = @() }
    process { $buf += $InputObject }
    end { if ($buf.Count -gt 0) { Write-Host (($buf | Out-String -Width 200).TrimEnd()) } }
}
function Ask-Gui {
    param([string]$Kind, [string]$Text, [string]$Default)
    $Sync.PromptAnswer = $null
    [void]$Sync.PromptEvent.Reset()
    $Sync.Prompt = [pscustomobject]@{ Kind = $Kind; Text = $Text; Default = $Default }
    $Sync.Queue.Enqueue([pscustomobject]@{ K = 'prompt' })
    while (-not $Sync.PromptEvent.WaitOne(200)) { if ($Sync.Cancel) { throw 'Opération interrompue.' } }
    if ($Sync.Cancel) { throw 'Opération interrompue.' }
    return [string]$Sync.PromptAnswer
}
function Read-Host {
    param([Parameter(Position = 0)][string]$Prompt, [switch]$AsSecureString)
    $a = Get-Auto $Prompt
    if ($null -ne $a) { return $a }
    return (Ask-Gui 'text' $Prompt '')
}
function Confirm-Action {
    param([string]$Question, [bool]$Default = $false)
    if ($Script:AssumeDefaults) { return $Default }
    $a = Get-Auto $Question
    if ($null -ne $a) { return ($a -eq 'yes') }
    $r = Ask-Gui 'yesno' $Question ([string]$Default)
    return ($r -eq 'yes')
}
function Confirm-Strong {
    param([string]$Question)
    if ($Script:AssumeDefaults) { return $false }
    $a = Get-Auto $Question
    if ($null -ne $a) { return ($a -ceq 'OUI') }
    $r = Ask-Gui 'strong' $Question ''
    return ($r -ceq 'OUI')
}
function Wait-Key { }
function Show-Header {
    param([string]$Title)
    if ($Title) { Write-Host ''; Write-Host ('=== ' + $Title + ' ===') -ForegroundColor Yellow }
}
'@
$Script:Prelude += "`r`n" + $Script:HkcuMapCode
# Même chose pour l'interface elle-même (lectures directes du profil, comme la taille du texte)
try { . ([scriptblock]::Create($Script:HkcuMapCode)) } catch {}

$Script:EngineCode = @{}
$Script:EngineError = $null
try {
    $Script:EngineCode['opt']   = (Get-EngineCode (Join-Path $Script:Root 'BJMPC-Optimisation-Win11.ps1')) + "`r`n" + (Get-EngineCode (Join-Path $Script:Root 'BJMPC-Reglages-Win11.ps1'))
    $Script:EngineCode['maint'] = Get-EngineCode (Join-Path $Script:Root 'BJMPC-Maintenance-Win11.ps1')
    $Script:EngineCode['tools'] = Get-EngineCode (Join-Path $Script:Root 'BJMPC-Outils-Win11.ps1')
    $Script:EngineCode['bak']   = Get-EngineCode (Join-Path $Script:Root 'BJMPC-Sauvegarde-Win11.ps1')
    # Réparation guidée par l'Observateur d'événements : ses réparations appellent les fonctions de Maintenance et d'Outils.
    $Script:EvtCore             = Get-EngineCode (Join-Path $Script:Root 'BJMPC-Evenements-Win11.ps1')
    $Script:EngineCode['evt']   = $Script:EngineCode['maint'] + "`r`n" + $Script:EngineCode['tools'] + "`r`n" + $Script:EvtCore
    $Script:EngineCode['none']  = ''
} catch {
    $Script:EngineError = $_.Exception.Message
}

$Script:Run = $null   # exécution en cours
$Script:RunFlags = @{ Fail = 0; Warn = 0 }

function Start-Run {
    param(
        [string]$Engine = 'none',
        [string]$Code,
        [string]$Title = '',
        [hashtable]$Auto = @{},
        [string]$AutoDefault = '',
        [scriptblock]$OnDone
    )
    if ($Script:Run) { return }
    if ($Script:EngineError) { Show-Fatal $Script:EngineError; return }
    $Script:Sync.Cancel = $false
    $Script:Sync.Result = $null
    $Script:Sync.Auto.Clear()
    foreach ($k in $Auto.Keys) { $Script:Sync.Auto[[string]$k] = [string]$Auto[$k] }
    $Script:Sync.AutoDefault = $(if ($AutoDefault) { $AutoDefault } else { $null })
    [void]$Script:Sync.PromptEvent.Reset()

    # Le moteur d'abord, puis le prélude : les fonctions de l'interface (questions, console) priment sur celles des scripts.
    $init = $Script:EngineCode[$Engine] + "`r`n" + $Script:Prelude + "`r`n"
    if ($Engine -ne 'none') { $init += "`$Script:LogFile = `$Sync.LogFile`r`n" }
    if ($Engine -eq 'opt')  { $init += "Import-Orig`r`n" }
    $wrapped = $init + "try { & {`r`n" + $Code + "`r`n} | Out-Null } catch { Write-Host ('  [X]   ' + `$_.Exception.Message) -ForegroundColor Red } finally { if (`$Script:RebootNeeded) { `$Sync.Reboot = `$true } }"

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Script:Sync)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($wrapped)
    $Script:RunFlags.Fail = 0; $Script:RunFlags.Warn = 0
    $Script:Run = [pscustomobject]@{ PS = $ps; RS = $rs; Handle = $null; Title = $Title; OnDone = $OnDone; Started = Get-Date; Code = $Code; Engine = $Engine }
    Set-Busy $true $Title
    $Script:Run.Handle = $ps.BeginInvoke()
}

function Stop-Run {
    if (-not $Script:Run) { return }
    $Script:Sync.Cancel = $true
    try { [void]$Script:Run.PS.BeginStop($null, $null) } catch {}
}

#endregion

# ================================================================ INTERFACE
#region Fenêtre

$Script:Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="BJMPC Toolbox" Width="1320" Height="860" MinWidth="1020" MinHeight="640"
        Background="#08111C" Foreground="#ECEDEF" FontFamily="Segoe UI" FontSize="14"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#ECEDEF"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#40566C"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="MinHeight" Value="40"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#20374B"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#63E6D1"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnPrimary" TargetType="Button">
      <Setter Property="Foreground" Value="#04141C"/>
      <Setter Property="Background" Value="#63E6D1"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="18,0"/>
      <Setter Property="MinHeight" Value="40"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="Transparent" BorderThickness="2" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#8DE0FF"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#FFFFFF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#C5C9D0"/>
      <Setter Property="Height" Value="44"/>
      <Setter Property="Margin" Value="0,1"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" Background="Transparent" CornerRadius="10" Padding="12,0">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#101318"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="#20374B"/>
                <Setter Property="Foreground" Value="#63E6D1"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#B3C2D3"/>
      <Setter Property="Height" Value="42"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="0,0,4,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" Background="Transparent" BorderBrush="Transparent" BorderThickness="0,0,0,2" Padding="14,0">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#ECEDEF"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="Background" Value="#101318"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="BorderBrush" Value="#63E6D1"/>
                <Setter Property="Foreground" Value="#ECEDEF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="12"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb"><Border Background="#40566C" CornerRadius="5" Margin="2"/></ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="RootGrid">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="250"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <Border Grid.Column="0" Background="#0A0B0D" BorderBrush="#1A1D22" BorderThickness="0,0,1,0">
      <DockPanel Margin="16,24,16,20" LastChildFill="True">
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="8,0,0,22">
          <Border Width="36" Height="36" CornerRadius="10" Background="#63E6D1">
            <TextBlock Text="BJ" Foreground="#04141C" FontFamily="Consolas" FontWeight="SemiBold" FontSize="15" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="BJMPC Toolbox" FontWeight="SemiBold" FontSize="15"/>
            <TextBlock Text="Informatique" Foreground="#8A909B" FontSize="12"/>
          </StackPanel>
        </StackPanel>
        <Border DockPanel.Dock="Bottom" BorderBrush="#293F54" BorderThickness="1" CornerRadius="12" Padding="14,12">
          <StackPanel>
            <StackPanel Orientation="Horizontal">
              <Ellipse Width="8" Height="8" Fill="#62D98B" Margin="0,0,8,0"/>
              <TextBlock Text="Session administrateur" FontWeight="Medium" FontSize="13"/>
            </StackPanel>
            <TextBlock x:Name="PcText" Foreground="#8A909B" FontFamily="Consolas" FontSize="12" Margin="0,4,0,0"/>
          </StackPanel>
        </Border>
        <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <StackPanel x:Name="NavPanel"/>
        </ScrollViewer>
      </DockPanel>
    </Border>

    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="230" MinHeight="90"/>
      </Grid.RowDefinitions>

      <Border Grid.Row="0" Background="#0A0B0D" BorderBrush="#1A1D22" BorderThickness="0,0,0,1" Padding="20,10">
        <DockPanel LastChildFill="True">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
            <Border x:Name="RebootChip" Visibility="Collapsed" Background="#2A2210" CornerRadius="8" Padding="12,4" Margin="0,0,10,0">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="Redémarrage conseillé" Foreground="#F5B94A" VerticalAlignment="Center" FontSize="13"/>
                <Button x:Name="BtnReboot" Content="Redémarrer" Style="{StaticResource Btn}" MinHeight="30" Padding="12,0" Margin="12,0,0,0" FontSize="13"/>
              </StackPanel>
            </Border>
            <Button x:Name="BtnCancel" Content="Interrompre" Style="{StaticResource Btn}" MinHeight="32" Padding="14,0" Visibility="Collapsed" FontSize="13"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="StatusText" Text="Prêt" Foreground="#C5C9D0" VerticalAlignment="Center"/>
            <ProgressBar x:Name="Prog" Width="170" Height="4" Margin="14,0,0,0" IsIndeterminate="False" Visibility="Collapsed" Background="#293F54" Foreground="#63E6D1" BorderThickness="0"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <Grid Grid.Row="1">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <Border Grid.Row="0" BorderBrush="#1A1D22" BorderThickness="0,0,0,1" Padding="22,0">
          <Grid x:Name="TabHost"/>
        </Border>
        <Grid x:Name="PageHost" Grid.Row="1"/>
      </Grid>

      <GridSplitter Grid.Row="2" Height="6" HorizontalAlignment="Stretch" VerticalAlignment="Center" Background="#0A0B0D" ResizeDirection="Rows"/>

      <Border Grid.Row="3" Background="#0A0B0D" BorderBrush="#1A1D22" BorderThickness="0,1,0,0" Padding="16,10,16,14">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <DockPanel Grid.Row="0" Margin="0,0,0,8">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
              <Button x:Name="BtnCopy" Content="Copier" Style="{StaticResource Btn}" MinHeight="28" Padding="12,0" FontSize="12"/>
              <Button x:Name="BtnSave" Content="Enregistrer" Style="{StaticResource Btn}" MinHeight="28" Padding="12,0" Margin="8,0,0,0" FontSize="12"/>
              <Button x:Name="BtnClear" Content="Effacer" Style="{StaticResource Btn}" MinHeight="28" Padding="12,0" Margin="8,0,0,0" FontSize="12"/>
              <Button x:Name="BtnLogs" Content="Dossier des journaux" Style="{StaticResource Btn}" MinHeight="28" Padding="12,0" Margin="8,0,0,0" FontSize="12"/>
            </StackPanel>
            <TextBlock Text="Sortie en direct" FontWeight="SemiBold" VerticalAlignment="Center"/>
          </DockPanel>
          <RichTextBox x:Name="Console" Grid.Row="1" IsReadOnly="True" Background="#000000" Foreground="#C5C9D0" BorderBrush="#1A1D22" BorderThickness="1"
                       FontFamily="Consolas" FontSize="12.5" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="8"/>
        </Grid>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

try {
    $xml = New-Object System.Xml.XmlDocument
    $xml.LoadXml($Script:Xaml)
    $Script:Window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xml))
} catch {
    Show-Fatal "Création de la fenêtre impossible : $($_.Exception.Message)"
    exit 1
}
$Script:NavPanel   = $Script:Window.FindName('NavPanel')
$Script:PageHost   = $Script:Window.FindName('PageHost')
$Script:RootGrid   = $Script:Window.FindName('RootGrid')
$Script:TabHost    = $Script:Window.FindName('TabHost')
$Script:Console    = $Script:Window.FindName('Console')
$Script:StatusText = $Script:Window.FindName('StatusText')
$Script:Prog       = $Script:Window.FindName('Prog')
$Script:BtnCancel  = $Script:Window.FindName('BtnCancel')
$Script:RebootChip = $Script:Window.FindName('RebootChip')
$Script:Window.FindName('PcText').Text = "$env:COMPUTERNAME · Windows 11"
$Script:Window.Title = "BJMPC Toolbox $Script:AppVersion — version de test"

$Script:ActionButtons = New-Object System.Collections.ArrayList
$Script:Pages = @{}
$Script:NavItems = @{}

# ---------------------------------------------------------------- Fabrique d'éléments
function Br { param([string]$Hex) return ([Windows.Media.BrushConverter]::new()).ConvertFromString($Hex) }

function New-Text {
    param([string]$Text, [double]$Size = 14, [string]$Color = '#ECEDEF', [string]$Weight = 'Normal', [switch]$Wrap, [string]$Font = '')
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontSize = $Size
    $t.Foreground = (Br $Color)
    $t.FontWeight = [Windows.FontWeights]::$Weight
    if ($Wrap) { $t.TextWrapping = 'Wrap' }
    if ($Font) { $t.FontFamily = New-Object Windows.Media.FontFamily $Font }
    return $t
}

function New-Tag {
    param([string]$Text, [string]$Kind = 'n')
    $bg = 'Transparent'; $fg = '#B4B9C2'; $bd = '#40566C'
    switch ($Kind) {
        'w' { $bg = '#2A2210'; $fg = '#F5B94A'; $bd = '#2A2210' }
        'a' { $bg = '#102632'; $fg = '#63E6D1'; $bd = '#102632' }
        'g' { $bg = '#10281A'; $fg = '#62D98B'; $bd = '#10281A' }
        'r' { $bg = '#2E1416'; $fg = '#FF7B7B'; $bd = '#2E1416' }
    }
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = 6
    $b.Padding = '8,2'
    $b.Margin = '8,0,0,0'
    $b.Background = (Br $bg)
    $b.BorderBrush = (Br $bd)
    $b.BorderThickness = 1
    $b.VerticalAlignment = 'Center'
    $b.Child = (New-Text $Text 12 $fg)
    return $b
}

function New-Btn {
    param([string]$Text, [hashtable]$Spec, [switch]$Primary)
    $b = New-Object Windows.Controls.Button
    $b.Content = $Text
    [Windows.Automation.AutomationProperties]::SetName($b,$Text)
    $b.Style = $Script:Window.FindResource($(if ($Primary) { 'BtnPrimary' } else { 'Btn' }))
    $b.Tag = $Spec
    $b.Margin = '8,4,0,4'
    $b.Add_Click($Script:OnActionClick)
    [void]$Script:ActionButtons.Add($b)
    return $b
}

function New-Card {
    param([string]$Title, [string]$Sub = '', [string]$TagText = '', [string]$TagKind = 'n', [string]$Margin = '0,0,0,20')
    $card = New-Object Windows.Controls.Border
    $card.Background = (Br '#101E2D')
    $card.BorderBrush = (Br '#293F54')
    $card.BorderThickness = 1
    $card.CornerRadius = 14
    $card.Padding = 22
    $card.Margin = $Margin
    $stack = New-Object Windows.Controls.StackPanel
    $card.Child = $stack
    $head = New-Object Windows.Controls.WrapPanel
    [void]$head.Children.Add((New-Text $Title 17 '#ECEDEF' 'SemiBold' -Wrap))
    if ($TagText) { [void]$head.Children.Add((New-Tag $TagText $TagKind)) }
    [void]$stack.Children.Add($head)
    if ($Sub) {
        $s = New-Text $Sub 13 '#B3C2D3' 'Normal' -Wrap
        $s.Margin = '0,4,0,0'
        [void]$stack.Children.Add($s)
    }
    return @{ Card = $card; Body = $stack }
}

function Add-Row {
    # Une ligne : titre + description à gauche, boutons à droite.
    param($Body, [string]$Title, [string]$Desc, [string]$TagText = '', [string]$TagKind = 'n', $Buttons = @())
    $row = New-Object Windows.Controls.Border
    $row.BorderBrush = (Br '#1A1D22')
    $row.BorderThickness = '0,1,0,0'
    $row.Margin = '0,12,0,0'
    $row.Padding = '0,12,0,0'
    $g = New-Object Windows.Controls.Grid
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::new(1, 'Star')
    $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = [Windows.GridLength]::Auto
    [void]$g.ColumnDefinitions.Add($c1); [void]$g.ColumnDefinitions.Add($c2)
    $left = New-Object Windows.Controls.StackPanel
    $left.Margin = '0,0,16,0'
    $left.VerticalAlignment = 'Center'
    $line = New-Object Windows.Controls.StackPanel
    $line.Orientation = 'Horizontal'
    [void]$line.Children.Add((New-Text $Title 14 '#ECEDEF' 'Medium'))
    if ($TagText) { [void]$line.Children.Add((New-Tag $TagText $TagKind)) }
    [void]$left.Children.Add($line)
    if ($Desc) { [void]$left.Children.Add((New-Text $Desc 13 '#B3C2D3' 'Normal' -Wrap)) }
    [Windows.Controls.Grid]::SetColumn($left, 0)
    [void]$g.Children.Add($left)
    $right = New-Object Windows.Controls.StackPanel
    $right.Orientation = 'Horizontal'
    $right.VerticalAlignment = 'Center'
    foreach ($b in @($Buttons)) { [void]$right.Children.Add($b) }
    [Windows.Controls.Grid]::SetColumn($right, 1)
    [void]$g.Children.Add($right)
    $row.Child = $g
    [void]$Body.Children.Add($row)
}

function New-Check {
    param([string]$Text, [bool]$Checked = $false)
    $c = New-Object Windows.Controls.CheckBox
    $c.Content = $Text
    $c.IsChecked = $Checked
    $c.Foreground = (Br '#C5C9D0')
    $c.Margin = '0,6,0,0'
    $c.FontSize = 13
    return $c
}

$Script:UiZoomKey = 'HKCU:\Software\BJMPC\Toolbox'
$Script:UiZoom = 1.0

function Get-UiAutoScale {
    # Échelle selon la zone utile de l'écran (déjà corrigée de la mise à l'échelle Windows) : 92 % sur un grand écran,
    # jusqu'à 76 % sur un petit portable. Tout est vectoriel : le texte reste net.
    $wa = [System.Windows.SystemParameters]::WorkArea
    $s = [math]::Min($wa.Width / 1500, $wa.Height / 940)
    return [math]::Max(0.76, [math]::Min(0.92, $s))
}

function Set-UiScale {
    # Échelle appliquée = automatique × réglage de l'utilisateur (Ctrl + molette, Ctrl + = / -, Ctrl + 0), mémorisé.
    param([double]$Zoom = $Script:UiZoom, [switch]$Save)
    $Script:UiZoom = [math]::Max(0.7, [math]::Min(1.4, [math]::Round($Zoom, 2)))
    $sc = (Get-UiAutoScale) * $Script:UiZoom
    try { $Script:RootGrid.LayoutTransform = New-Object Windows.Media.ScaleTransform($sc, $sc) } catch {}
    if ($Save) {
        try {
            if (-not (Test-Path $Script:UiZoomKey)) { New-Item -Path $Script:UiZoomKey -Force | Out-Null }
            Set-ItemProperty -Path $Script:UiZoomKey -Name 'UiZoom' -Value ([string]$Script:UiZoom) -ErrorAction Stop
        } catch {}
        try { $Script:StatusText.Text = ('Taille de l''interface : {0} %' -f [int][math]::Round($sc * 100)) } catch {}
    }
}

function Set-WindowToScreen {
    # La fenêtre ne dépasse jamais la zone utile de l'écran (barre des tâches exclue, mise à l'échelle Windows comprise) :
    # la barre de titre (réduire, agrandir, fermer) reste toujours accessible. Petit écran : ouverture agrandie.
    param($Win)
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        try { $z = [double]::Parse([string](Get-ItemProperty -Path $Script:UiZoomKey -Name 'UiZoom' -ErrorAction Stop).UiZoom, [Globalization.CultureInfo]::InvariantCulture); if ($z -gt 0) { $Script:UiZoom = $z } } catch {}
        Set-UiScale
        $k = (Get-UiAutoScale) * $Script:UiZoom
        $Win.MinWidth = [math]::Min([math]::Round(1000 * $k), [math]::Max(640, $wa.Width - 16))
        $Win.MinHeight = [math]::Min([math]::Round(620 * $k), [math]::Max(480, $wa.Height - 16))
        $Win.Width = [math]::Min([math]::Round(1360 * $k), $wa.Width - 16)
        $Win.Height = [math]::Min([math]::Round(900 * $k), $wa.Height - 16)
        $Win.WindowStartupLocation = 'Manual'
        $Win.Left = $wa.Left + [math]::Max(0, ($wa.Width - $Win.Width) / 2)
        $Win.Top = $wa.Top + [math]::Max(0, ($wa.Height - $Win.Height) / 2)
        if ($wa.Width -lt 1000 -or $wa.Height -lt 660) { $Win.WindowState = 'Maximized' }
        $Win.Add_PreviewMouseWheel({
                param($s, $e)
                if (([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -eq 0) { return }
                Set-UiScale ($Script:UiZoom + $(if ($e.Delta -gt 0) { 0.05 } else { -0.05 })) -Save
                $e.Handled = $true
            })
        $Win.Add_PreviewKeyDown({
                param($s, $e)
                if (([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -eq 0) { return }
                switch ([string]$e.Key) {
                    { $_ -in 'OemPlus', 'Add' } { Set-UiScale ($Script:UiZoom + 0.05) -Save; $e.Handled = $true }
                    { $_ -in 'OemMinus', 'Subtract' } { Set-UiScale ($Script:UiZoom - 0.05) -Save; $e.Handled = $true }
                    { $_ -in 'D0', 'NumPad0' } { Set-UiScale 1.0 -Save; $e.Handled = $true }
                }
            })
        # Changement d'écran ou de mise à l'échelle en cours de route : on remet la fenêtre dans l'écran
        $Win.Add_LocationChanged({
                param($s, $e)
                try {
                    if ($s.WindowState -ne 'Normal') { return }
                    $w2 = [System.Windows.SystemParameters]::VirtualScreenTop
                    if ($s.Top -lt $w2) { $s.Top = $w2 }
                } catch {}
            })
    } catch {}
}

function New-Radio {
    param([string]$Text, [string]$Group, [bool]$Checked = $false)
    $r = New-Object Windows.Controls.RadioButton
    $r.Content = $Text
    $r.GroupName = $Group
    $r.IsChecked = $Checked
    $r.Foreground = (Br '#ECEDEF')
    $r.Margin = '0,6,0,0'
    $r.FontSize = 14
    return $r
}

function New-Page {
    param([string]$Key, [string]$Title, [string]$Sub)
    $sv = New-Object Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = 'Auto'
    $sv.HorizontalScrollBarVisibility = 'Disabled'
    $sv.Visibility = 'Collapsed'
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '30,24,30,32'
    $sp.MaxWidth = 1120
    $sp.HorizontalAlignment = 'Stretch'
    $sv.Content = $sp
    $h = New-Text $Title 25 '#ECEDEF' 'SemiBold'
    [void]$sp.Children.Add($h)
    $s = New-Text $Sub 14 '#B3C2D3' 'Normal' -Wrap
    $s.Margin = '0,4,0,24'
    [void]$sp.Children.Add($s)
    [void]$Script:PageHost.Children.Add($sv)
    $Script:Pages[$Key] = $sv
    return $sp
}

# Navigation : le menu de gauche liste les sections ; chaque section a une rangée d'onglets, un onglet = une page.
$Script:Sections = @{}        # clé de section -> @{ Item; Strip; Tabs (clé de page -> onglet); First }
$Script:PageSection = @{}     # clé de page -> clé de section
$Script:CurrentSection = ''

function Add-Section {
    # $Tabs = @(@('clé de page', 'libellé de l''onglet'), …)
    param([string]$Key, [string]$Label, [string]$Glyph, $Tabs)
    $rb = New-Object Windows.Controls.RadioButton
    $rb.GroupName = 'nav'
    $rb.Style = $Script:Window.FindResource('Nav')
    $rb.Tag = $Key
    $rb.MinHeight = 44
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    $ic = New-Object Windows.Controls.TextBlock
    $ic.Text = $Glyph
    $ic.FontFamily = New-Object Windows.Media.FontFamily 'Segoe MDL2 Assets'
    $ic.FontSize = 17
    $ic.Width = 28
    $ic.VerticalAlignment = 'Center'
    $tx = New-Object Windows.Controls.TextBlock
    $tx.Text = $Label
    $tx.FontSize = 14.5
    $tx.VerticalAlignment = 'Center'
    $tx.TextWrapping = 'Wrap'; $tx.MaxWidth = 186
    [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tx)
    $rb.Content = $sp
    $rb.Add_Checked({ param($s, $e) Show-Section ([string]$s.Tag) })
    [void]$Script:NavPanel.Children.Add($rb)

    $strip = New-Object Windows.Controls.StackPanel
    $strip.Orientation = 'Horizontal'; $strip.Visibility = 'Collapsed'
    $map = @{}; $first = ''
    foreach ($t in $Tabs) {
        $pk = [string]$t[0]
        $tb = New-Object Windows.Controls.RadioButton
        $tb.GroupName = 'tab_' + $Key
        $tb.Style = $Script:Window.FindResource('Tab')
        $tb.Content = [string]$t[1]
        $tb.Tag = $pk
        $tb.Add_Checked({ param($s, $e) $k = [string]$s.Tag; if ([string]$Script:PageSection[$k] -eq $Script:CurrentSection) { Show-Page $k } })
        [void]$strip.Children.Add($tb)
        $map[$pk] = $tb
        $Script:PageSection[$pk] = $Key
        $Script:NavItems[$pk] = $tb
        if (-not $first) { $first = $pk }
    }
    [void]$Script:TabHost.Children.Add($strip)
    $Script:Sections[$Key] = @{ Item = $rb; Strip = $strip; Tabs = $map; First = $first }
}

function Show-Section {
    param([string]$Key)
    $sec = $Script:Sections[$Key]
    if (-not $sec) { return }
    $Script:CurrentSection = $Key
    foreach ($k in @($Script:Sections.Keys)) { $Script:Sections[$k].Strip.Visibility = $(if ($k -eq $Key) { 'Visible' } else { 'Collapsed' }) }
    $sel = @($sec.Tabs.Values | Where-Object { $_.IsChecked }) | Select-Object -First 1
    if ($sel) { Show-Page ([string]$sel.Tag) } else { $sec.Tabs[$sec.First].IsChecked = $true }
}

function Open-Page {
    # Ouvre une page depuis n'importe où (bouton, démarrage) : sélectionne son onglet et sa section.
    param([string]$Key)
    $sk = [string]$Script:PageSection[$Key]
    if (-not $sk) { return }
    $sec = $Script:Sections[$sk]
    if ($Script:CurrentSection -eq $sk) {
        if ($sec.Tabs[$Key].IsChecked) { Show-Page $Key } else { $sec.Tabs[$Key].IsChecked = $true }
    } else {
        $sec.Tabs[$Key].IsChecked = $true
        $sec.Item.IsChecked = $true
    }
}

function Show-Page {
    param([string]$Key)
    foreach ($k in @($Script:Pages.Keys)) { $Script:Pages[$k].Visibility = $(if ($k -eq $Key) { 'Visible' } else { 'Collapsed' }) }
    $Script:CurrentPage = $Key
    if ($Key -eq 'journal') { Load-Journal; Load-RestorePoints }
    elseif ($Key -eq 'files') { Refresh-BackupStatus }
    elseif ($Key -eq 'history') { Refresh-History }
    elseif ($Key -eq 'summary') { Refresh-Measures }
    elseif ($Key -eq 'events') { if (-not $Script:Evt.Analyzed -and -not $Script:Run -and -not $Script:EngineError) { Start-EventAnalysis } }
    elseif ($Key -eq 'ai') { if (-not $Script:Ai.State -and -not $Script:Run -and -not $Script:EngineError -and -not $env:BJMPC_SELFTEST) { Start-Run -Engine 'tools' -Code 'Get-AiState' -Title '' -OnDone { param($r) Show-AiState $r } } }
}

# ---------------------------------------------------------------- Console
$Script:ColorMap = @{
    'Green' = '#62D98B'; 'DarkGreen' = '#62D98B'; 'Yellow' = '#F5B94A'; 'DarkYellow' = '#F5B94A'
    'Red' = '#FF7B7B'; 'DarkRed' = '#FF7B7B'; 'Cyan' = '#63E6D1'; 'DarkCyan' = '#63E6D1'
    'DarkGray' = '#7A808B'; 'Gray' = '#B3C2D3'; 'Magenta' = '#C792EA'; 'DarkMagenta' = '#C792EA'
    'White' = '#ECEDEF'; 'Blue' = '#6EA8FF'; 'DarkBlue' = '#6EA8FF'
}
$Script:RecentLines = New-Object System.Collections.ArrayList
$Script:LastProgress = $null

function Add-Console {
    param([string]$Text, [string]$Color = '', [switch]$DeferScroll)
    $clean = ($Text -replace "`r", '' -replace '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
    $hex = '#C5C9D0'
    if ($Color -and $Script:ColorMap.ContainsKey($Color)) { $hex = $Script:ColorMap[$Color] }
    $follow = -not $DeferScroll -and ($Script:Console.VerticalOffset + $Script:Console.ViewportHeight -ge $Script:Console.ExtentHeight - 2)
    $doc = $Script:Console.Document
    $isProgress = ($clean -match '^\s*\[[= ]*[\d.,]+%[= ]*\]\s*$' -or $clean -match '^\s*\d{1,3}(?:[.,]\d+)?\s*%\s*$')
    if ($isProgress -and $Script:LastProgress -and $doc.Blocks.Contains($Script:LastProgress)) {
        [void]$doc.Blocks.Remove($Script:LastProgress)
    }
    $p = New-Object Windows.Documents.Paragraph
    $p.Margin = '0'
    $r = New-Object Windows.Documents.Run $clean
    $r.Foreground = (Br $hex)
    [void]$p.Inlines.Add($r)
    [void]$doc.Blocks.Add($p)
    $Script:LastProgress = $(if ($isProgress) { $p } else { $null })
    while ($doc.Blocks.Count -gt 2500) { [void]$doc.Blocks.Remove($doc.Blocks.FirstBlock) }
    if ($follow) { $Script:Console.ScrollToEnd() }
    if ($clean.Trim()) {
        [void]$Script:RecentLines.Add($clean)
        if ($Script:RecentLines.Count -gt 16) { $Script:RecentLines.RemoveAt(0) }
    }
}

# ---------------------------------------------------------------- Boîtes de dialogue
function Show-PromptDialog {
    param([string]$Kind, [string]$Text, [string]$Context)
    $w = New-Object Windows.Window
    $w.Title = 'BJMPC Toolbox'
    $w.Owner = $Script:Window
    $w.Width = 580
    $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterOwner'
    $w.ResizeMode = 'NoResize'
    $w.ShowInTaskbar = $false
    $w.Background = (Br '#101E2D')
    $w.Foreground = (Br '#ECEDEF')
    $w.FontFamily = New-Object Windows.Media.FontFamily 'Segoe UI'
    $w.Tag = ''
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = 22
    # Menu numéroté (1) ... 2) ...) : un bouton par option, aucune saisie.
    $opts = @()
    if ($Kind -eq 'text' -and $Context) {
        foreach ($l in ($Context -split "`n")) {
            if ($l -match '^\s*(\d+)\)\s+(.+)$') { $opts += ,@($Matches[1], $Matches[2].Trim()) }
            elseif ($l -match '^\s*\[(\d+)\]\s+(.+)$') { $opts += ,@($Matches[1], $Matches[2].Trim()) }
        }
    }
    $useButtons = ($opts.Count -ge 2)
    if ($Context -and -not $useButtons) {
        $ctx = New-Text $Context 12 '#B3C2D3' 'Normal' -Wrap -Font 'Consolas'
        $sv = New-Object Windows.Controls.ScrollViewer
        $sv.MaxHeight = 230
        $sv.VerticalScrollBarVisibility = 'Auto'
        $sv.Content = $ctx
        $bd = New-Object Windows.Controls.Border
        $bd.Background = (Br '#000000'); $bd.BorderBrush = (Br '#1A1D22'); $bd.BorderThickness = 1; $bd.CornerRadius = 8; $bd.Padding = 10; $bd.Margin = '0,0,0,14'
        $bd.Child = $sv
        [void]$sp.Children.Add($bd)
    }
    $q = New-Text $Text 15 '#ECEDEF' 'Medium' -Wrap
    $q.Margin = '0,0,0,12'
    [void]$sp.Children.Add($q)
    $tb = $null
    if ($useButtons) {
        $optClick = { param($s, $e) $s.Tag.Win.Tag = [string]$s.Tag.Val; $s.Tag.Win.Close() }
        foreach ($o in $opts) {
            $ob = New-Object Windows.Controls.Button
            $ob.Content = ("{0}) {1}" -f $o[0], $o[1])
            $ob.Style = $Script:Window.FindResource('Btn')
            $ob.Margin = '0,0,0,8'
            $ob.HorizontalContentAlignment = 'Left'
            $ob.Tag = @{ Win = $w; Val = $o[0] }
            $ob.Add_Click($optClick)
            [void]$sp.Children.Add($ob)
        }
    } elseif ($Kind -eq 'text' -or $Kind -eq 'strong') {
        $tb = New-Object Windows.Controls.TextBox
        $tb.Background = (Br '#20374B'); $tb.Foreground = (Br '#ECEDEF'); $tb.CaretBrush = (Br '#ECEDEF')
        $tb.BorderBrush = (Br '#40566C'); $tb.Padding = '10,8'; $tb.FontSize = 14; $tb.Margin = '0,0,0,14'
        if ($Kind -eq 'strong') {
            $hint = New-Text 'Action sensible : tapez OUI en majuscules pour confirmer.' 12 '#F5B94A' 'Normal' -Wrap
            $hint.Margin = '0,0,0,8'
            [void]$sp.Children.Add($hint)
        }
        [void]$sp.Children.Add($tb)
    }
    $bar = New-Object Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'
    $bar.HorizontalAlignment = 'Right'
    $okText = 'OK'; $noText = 'Annuler'; $okVal = 'ok'; $noVal = 'cancel'
    if ($Kind -eq 'yesno') { $okText = 'Oui'; $noText = 'Non'; $okVal = 'yes'; $noVal = 'no' }
    if ($Kind -eq 'strong') { $okText = 'Confirmer' }
    $bNo = New-Object Windows.Controls.Button
    $bNo.Content = $noText; $bNo.Style = $Script:Window.FindResource('Btn'); $bNo.IsCancel = $true
    $bNo.Tag = @{ Win = $w; Val = $noVal; Box = $null }
    $bOk = New-Object Windows.Controls.Button
    $bOk.Content = $okText; $bOk.Style = $Script:Window.FindResource('BtnPrimary'); $bOk.IsDefault = $true; $bOk.Margin = '10,0,0,0'
    $bOk.Tag = @{ Win = $w; Val = $okVal; Box = $tb }
    $dlgClick = {
        param($s, $e)
        $t = $s.Tag
        if ($t.Box) { $t.Win.Tag = [string]$t.Box.Text } else { $t.Win.Tag = [string]$t.Val }
        $t.Win.Close()
    }
    $bNo.Add_Click({ param($s, $e) $s.Tag.Win.Tag = [string]$s.Tag.Val; if ($s.Tag.Val -eq 'cancel') { $s.Tag.Win.Tag = '' }; $s.Tag.Win.Close() })
    $bOk.Add_Click($dlgClick)
    if ($useButtons) { $bOk.Visibility = 'Collapsed' }
    [void]$bar.Children.Add($bNo); [void]$bar.Children.Add($bOk)
    [void]$sp.Children.Add($bar)
    $w.Content = $sp
    if ($tb) { $w.Add_ContentRendered({ param($s, $e) $s.Content.Children | Where-Object { $_ -is [Windows.Controls.TextBox] } | ForEach-Object { [void]$_.Focus() } }) }
    [void]$w.ShowDialog()
    return [string]$w.Tag
}

function Resolve-Prompt {
    $p = $Script:Sync.Prompt
    $ctx = ($Script:RecentLines | Select-Object -Last 12) -join "`n"
    $Script:RecentLines.Clear()
    $ans = ''
    try { $ans = Show-PromptDialog $p.Kind ([string]$p.Text) $ctx } catch { $ans = '' }
    $Script:Sync.PromptAnswer = $ans
    [void]$Script:Sync.PromptEvent.Set()
}

#endregion

# ================================================================ EXÉCUTION DES ACTIONS
#region Actions

function Set-Busy {
    param([bool]$Busy, [string]$Title = '')
    foreach ($b in $Script:ActionButtons) { $b.IsEnabled = (-not $Busy) }
    if ($Busy) {
        $Script:StatusText.Text = $(if ($Title) { "En cours : $Title" } else { 'Analyse en cours…' })
        $Script:Prog.Visibility = 'Visible'
        $Script:Prog.IsIndeterminate = $true
        $Script:BtnCancel.Visibility = $(if ($Title) { 'Visible' } else { 'Collapsed' })
    } else {
        $Script:StatusText.Text = 'Prêt'
        $Script:Prog.IsIndeterminate = $false
        $Script:Prog.Visibility = 'Collapsed'
        $Script:BtnCancel.Visibility = 'Collapsed'
    }
}

function Update-RebootChip {
    $Script:RebootChip.Visibility = $(if ($Script:Sync.Reboot) { 'Visible' } else { 'Collapsed' })
}

function Invoke-Spec {
    param($Spec)
    if ($Script:Run) { return }
    if ($Spec.Fn) { & $Spec.Fn $Spec; return }
    $auto = @{}
    if ($Spec.AutoFn) { $auto = & $Spec.AutoFn } elseif ($Spec.Auto) { $auto = $Spec.Auto }
    $code = [string]$Spec.Code
    if ($Spec.CodeFn) {
        $code = [string](& $Spec.CodeFn)
        if (-not $code.Trim()) { Add-Console "Rien n'est coché." 'Yellow'; return }
    }
    $conf = [string]$Spec.Confirm
    if ($Spec.ConfirmFn) { $conf = [string](& $Spec.ConfirmFn) }
    if ($conf) {
        $r = [Windows.MessageBox]::Show($Script:Window, $conf, 'BJMPC Toolbox', 'YesNo', 'Question', 'No')
        if ($r -ne 'Yes') { return }
    }
    $engine = if ($Spec.Engine) { [string]$Spec.Engine } else { 'none' }
    $Script:RecentLines.Clear()
    Add-Console ''
    Add-Console ("▶ " + $Spec.Title) 'Cyan'
    Start-Run -Engine $engine -Code $code -Title ([string]$Spec.Title) -Auto $auto -AutoDefault ([string]$Spec.AutoDefault) -OnDone $Spec.OnDone
}

$Script:OnActionClick = {
    param($s, $e)
    try { Invoke-Spec $s.Tag }
    catch { Write-Crash $_.Exception.ToString(); Add-Console ("  [X]   Erreur : " + $_.Exception.Message) 'Red' }
}

function Complete-Run {
    $r = $Script:Run
    try { [void]$r.PS.EndInvoke($r.Handle) } catch {
        if (-not $Script:Sync.Cancel) { $Script:RunFlags.Fail++; Add-Console $_.Exception.Message 'Red' }
    }
    try {
        foreach ($er in @($r.PS.Streams.Error | Select-Object -First 8)) {
            Add-Console ("  [!]   " + $er.ToString().Trim()) 'DarkGray'
        }
    } catch {}
    $res = $Script:Sync.Result
    $errCount = 0
    try { $errCount = @($r.PS.Streams.Error).Count } catch {}
    try { $r.PS.Dispose(); $r.RS.Close(); $r.RS.Dispose() } catch {}
    $Script:Run = $null
    Set-Busy $false
    Update-RebootChip
    $secs = [int]((Get-Date) - $r.Started).TotalSeconds
    $Script:RunFlags.Warn += $errCount
    if ($res -is [hashtable] -and @($res.Bad | Where-Object { $_ }).Count) { $Script:RunFlags.Fail++ }
    if ($r.Title) {
        $status = 'Fin du traitement'; $color = 'Cyan'
        if ($Script:Sync.Cancel) { $status = 'Interrompu'; $color = 'Yellow' }
        elseif ($Script:RunFlags.Fail) { $status = 'Erreur ou résultat incomplet'; $color = 'Red' }
        elseif ($Script:RunFlags.Warn) { $status = 'À vérifier'; $color = 'Yellow' }
        Add-Console ("{0} · {1} ({2} s)" -f $status, $r.Title, $secs) $color
    }
    try { Add-SessionEntry $r $res } catch { Write-Crash ("Session : " + $_.Exception.Message) }
    if ($r.OnDone) { try { & $r.OnDone $res } catch { Add-Console ("  [X]   " + $_.Exception.Message) 'Red' } }
    # La page Sauvegardes a demandé son état pendant qu'une autre opération tournait : on le lit maintenant.
    if ($Script:BakPending -and -not $Script:Run -and $Script:CurrentPage -eq 'files') { try { Refresh-BackupStatus } catch {} }
}

function Update-Ui {
    $item = $null
    $n = 0; $hasLines = $false
    $follow = $Script:Console.VerticalOffset + $Script:Console.ViewportHeight -ge $Script:Console.ExtentHeight - 2
    while ($n -lt 300 -and $Script:Sync.Queue.TryDequeue([ref]$item)) {
        $n++
        if ($item.K -eq 'log') {
            Add-Console ([string]$item.T) ([string]$item.C) -DeferScroll
            $hasLines = $true
            if ([string]$item.T -match '^\s*\[X\]') { $Script:RunFlags.Fail++ } elseif ([string]$item.T -match '^\s*\[!\]') { $Script:RunFlags.Warn++ }
        }
        elseif ($item.K -eq 'prompt') { $Script:Timer.Stop(); try { Resolve-Prompt } finally { $Script:Timer.Start() } }
    }
    if ($hasLines -and $follow) { $Script:Console.ScrollToEnd() }
    if ($Script:Run -and $Script:Run.Handle.IsCompleted -and $Script:Sync.Queue.IsEmpty) { Complete-Run }
    try { Update-AiUi } catch { Write-Crash ("Assistant : " + $_.Exception.ToString()) }
    # Surveillance en direct : nouveaux constats envoyés par le fil de surveillance
    $ev = $null; $m = 0
    while ($m -lt 40 -and $Script:Sync.EvtQueue.TryDequeue([ref]$ev)) { $m++; try { Add-LiveEvent $ev } catch { Write-Crash ("Surveillance : " + $_.Exception.ToString()) } }
    if ($Script:EvtWatch -and $Script:EvtWatch.Handle.IsCompleted) { Stop-EventWatch; Add-Console '  [!]   La surveillance en direct s''est arrêtée. Relancez-la depuis Réparer > Réparation automatique.' 'Yellow' }
}

#endregion

# ================================================================ PAGES
#region Pages

function New-Spec {
    # Auto : réponses préparées aux questions du script (motif de la question => 'yes' / 'no' / valeur).
    param([string]$Engine, [string]$Code, [string]$Title, [hashtable]$Auto = @{}, [string]$Confirm = '', [scriptblock]$OnDone = $null)
    $h = @{ Engine = $Engine; Code = $Code; Title = $Title; Auto = $Auto; Confirm = $Confirm }
    if ($OnDone) { $h.OnDone = $OnDone }
    return $h
}

$Script:AfterChange = { param($r) Refresh-Dashboard }

# ---------------------------------------------------------------- Tableau de bord
$Script:DashCode = @'
function Get-RegVal { param($p, $n) try { (Get-ItemProperty -Path $p -Name $n -ErrorAction Stop).$n } catch { $null } }
function Clean { param($v) $t = ([string]$v -replace '\s+', ' ').Trim(); if ($t -match '^(To be filled|Default string|System (Serial|Product|manufacturer)|O\.E\.M\.|None|Not Applicable|0+|x+)' -or -not $t) { return '' } return $t }
$i = [ordered]@{}
$cs = $null; $bios = $null
try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } catch {}
try { $bios = Get-CimInstance Win32_BIOS -ErrorAction Stop } catch {}
# Appareil : fabricant, modèle, type, numéro de série, nom et compte
try {
    $man = Clean $cs.Manufacturer; $mod = Clean $cs.Model
    $csp = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($man -match 'LENOVO' -and (Clean $csp.Version)) { $mod = (Clean $csp.Version) + " ($mod)" }
    $enc = Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
    $lap = ($cs.PCSystemType -eq 2) -or (@($enc.ChassisTypes | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }).Count -gt 0)
    $typ = if ($cs.Model -match 'Virtual|VMware|KVM|HVM') { 'Machine virtuelle' } elseif ($lap) { 'Portable' } else { 'PC fixe' }
    $sn = Clean $bios.SerialNumber; if (-not $sn) { $sn = 'non renseigné' }
    $who = ([string]$cs.UserName -split '\\')[-1]
    $grp = if ($cs.PartOfDomain) { 'domaine ' + $cs.Domain } else { 'groupe ' + $cs.Workgroup }
    $nm = (@($man, $mod) | Where-Object { $_ }) -join ' '; if (-not $nm) { $nm = 'Modèle non renseigné' }
    $i.Device = @($nm, ("{0} · n° de série {1}`nNom {2} · {3}{4}" -f $typ, $sn, $env:COMPUTERNAME, $grp, $(if ($who) { ' · session ' + $who } else { '' })))
} catch { $i.Device = @($env:COMPUTERNAME, '') }
# Carte mère et micrologiciel
try {
    $bb = Get-CimInstance Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
    $fw = Get-RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control' 'PEFirmwareType'
    $bd = ''; try { if ($bios.ReleaseDate) { $bd = ' du ' + ([datetime]$bios.ReleaseDate).ToString('dd/MM/yyyy') } } catch {}
    $i.Board = @(((@((Clean $bb.Manufacturer), (Clean $bb.Product)) | Where-Object { $_ }) -join ' '), ("BIOS {0}{1}`nDémarrage {2}" -f $bios.SMBIOSBIOSVersion, $bd, $(if ($fw -eq 2) { 'UEFI' } elseif ($fw -eq 1) { 'hérité (Legacy/CSM)' } else { 'inconnu' })))
} catch { $i.Board = @('Inconnue', '') }
# Windows : édition, version, build, installation, activation
try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $dv = Get-RegVal $cv 'DisplayVersion'; $ubr = Get-RegVal $cv 'UBR'
    $act = 'activation inconnue'
    try {
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction Stop | Select-Object -First 1
        if ($lic) { $act = if ($lic.LicenseStatus -eq 1) { 'activé' } else { 'NON activé' } }
    } catch {}
    $i.Os = @((([string]$os.Caption -replace '^Microsoft ', '') + $(if ($dv) { ' ' + $dv } else { '' })), ("Build {0}{1} · {2} · {3}`nInstallé le {4}" -f $os.BuildNumber, $(if ($null -ne $ubr) { '.' + $ubr } else { '' }), $os.OSArchitecture, $act, ([datetime]$os.InstallDate).ToString('dd/MM/yyyy')))
} catch { $i.Os = @('Inconnu', '') }
try { $c = Get-CimInstance Win32_Processor | Select-Object -First 1; $i.Cpu = @((($c.Name -replace '\s+', ' ').Trim()), ("{0} cœurs / {1} threads · {2:N1} GHz max" -f $c.NumberOfCores, $c.NumberOfLogicalProcessors, ($c.MaxClockSpeed / 1000))) } catch { $i.Cpu = @('Inconnu', '') }
try {
    $m = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
    $slots = 0; try { $slots = [int](@(Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction Stop) | Measure-Object -Property MemoryDevices -Sum).Sum } catch {}
    $f = $m | Select-Object -First 1
    $ty = switch ([int]$f.SMBIOSMemoryType) { 20 { 'DDR' } 21 { 'DDR2' } 24 { 'DDR3' } 26 { 'DDR4' } 34 { 'DDR5' } 35 { 'LPDDR5' } default { '' } }
    $i.Ram = @(("{0} Go{1}" -f [math]::Round($cs.TotalPhysicalMemory / 1GB), $(if ($ty) { ' ' + $ty } else { '' })), ("{0} barrette(s){1} · {2} MT/s" -f $m.Count, $(if ($slots -gt 0) { " sur $slots emplacement(s)" } else { '' }), $f.ConfiguredClockSpeed))
} catch { $i.Ram = @('Inconnu', '') }
try {
    $gs = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Basic|Remote|Virtual|Meta|Parsec|Indirect' })
    $g = $gs | Where-Object { $_.CurrentHorizontalResolution } | Select-Object -First 1; if (-not $g) { $g = $gs | Select-Object -First 1 }
    $other = @($gs | Where-Object { $_.Name -ne $g.Name } | ForEach-Object { $_.Name })
    $i.Gpu = @($g.Name, ("Pilote {0}{1}`n{2}" -f $g.DriverVersion, $(if ($g.CurrentHorizontalResolution) { (" · {0} x {1} · {2} Hz" -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution, $g.CurrentRefreshRate) } else { '' }), $(if ($other) { 'Aussi : ' + ($other -join ', ') } else { '' })).Trim())
} catch { $i.Gpu = @('Inconnu', '') }
try {
    $d = @(Get-PhysicalDisk -ErrorAction Stop | Sort-Object DeviceId)
    $lines = @($d | ForEach-Object { "{0} · {1} {2} · {3:N0} Go · {4}" -f $_.FriendlyName, $_.BusType, $(if ([string]$_.MediaType -eq 'SSD') { 'SSD' } elseif ([string]$_.MediaType -eq 'HDD') { 'disque dur' } else { '' }), ($_.Size / 1GB), $(if ([string]$_.HealthStatus -eq 'Healthy') { 'sain' } else { [string]$_.HealthStatus }) })
    $tot = ($d | Measure-Object -Property Size -Sum).Sum
    $i.Disk = @(("{0} disque(s) · {1:N0} Go" -f $d.Count, ($tot / 1GB)), (($lines -replace '\s+·\s+·', ' ·' -replace '  ', ' ') -join "`n"))
} catch { $i.Disk = @('Inconnu', '') }
try {
    $a = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
    if ($a.Count) {
        $f = $a[0]
        $ip = @(Get-NetIPAddress -InterfaceIndex $f.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1).IPAddress
        $i.Net = @($f.InterfaceDescription, ("{0} · {1}{2}`nMAC {3}" -f $f.Name, $f.LinkSpeed, $(if ($ip) { ' · ' + $ip } else { '' }), $f.MacAddress))
    } else { $i.Net = @('Aucune carte active', '') }
} catch { $i.Net = @('Aucune carte active', '') }
# Sécurité matérielle : TPM, Secure Boot, BitLocker sur le disque de Windows
try {
    $tpm = $null; try { $tpm = Get-CimInstance -Namespace 'root\cimv2\security\microsofttpm' -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1 } catch {}
    $tv = if ($tpm) { 'TPM ' + ([string]$tpm.SpecVersion -split ',')[0].Trim() + $(if ($tpm.IsEnabled_InitialValue) { '' } else { ' (désactivé)' }) } else { 'Pas de TPM' }
    $sb = $null; try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
    $sbt = if ($sb -eq $true) { 'Secure Boot actif' } elseif ($sb -eq $false) { 'Secure Boot inactif' } else { 'Secure Boot non pris en charge' }
    $bl = 'BitLocker : inconnu'
    try {
        $v = Get-CimInstance -Namespace 'root\cimv2\security\microsoftvolumeencryption' -ClassName Win32_EncryptableVolume -Filter ("DriveLetter='{0}'" -f $env:SystemDrive) -ErrorAction Stop | Select-Object -First 1
        if ($v) { $bl = if ($v.ProtectionStatus -eq 1) { "BitLocker actif sur $env:SystemDrive (gardez la clé de récupération)" } else { "BitLocker inactif sur $env:SystemDrive" } }
    } catch {}
    $i.Sec = @(("{0} · {1}" -f $tv, $sbt), $bl)
} catch { $i.Sec = @('Inconnu', '') }
$hv = Get-RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode'
$i.Hags = @($(if ($hv -eq 2) { 'activée' } elseif ($hv -eq 1) { 'désactivée' } else { 'non définie (désactivée par défaut)' }), [string]$hv)
$Sync.Result = @{ Info = $i }
'@

$Script:HealthCode = @'
function Get-RegVal { param($p, $n) try { (Get-ItemProperty -Path $p -Name $n -ErrorAction Stop).$n } catch { $null } }
$list = New-Object System.Collections.ArrayList
function Chk { param($l, $g, $d) [void]$list.Add([pscustomobject]@{ Label = $l; Good = [bool]$g; Detail = $d }) }
# --- Vos fichiers et votre filet de sécurité
$bak = $null
try { $bak = Get-Content -LiteralPath (Join-Path $env:SystemDrive 'BJMPC-Logs\Sauvegarde\etat.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch {}
try {
    $activeCfg = Get-Content -LiteralPath (Join-Path $env:ProgramFiles 'BJMPC\Sauvegarde\config.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if (-not $activeCfg.Identity -or $activeCfg.Identity -cne $bak.Config) { $bak = $null }
} catch { $bak = $null }
$bakDays = $null
if ($bak -and $bak.LastSuccess) { try { $bakDays = [int][math]::Floor(((Get-Date) - [datetime]$bak.LastSuccess).TotalDays) } catch {} }
$bakHint = if ($null -eq $bakDays) { 'Aucune sauvegarde : section Fichiers et restauration' } else { "Dernière il y a $bakDays jour(s) : section Fichiers et restauration" }
Chk 'Fichiers personnels sauvegardés depuis moins de 8 jours' ($null -ne $bakDays -and $bakDays -ge 0 -and $bakDays -le 7 -and $bak.Result -eq 'ok') $bakHint
$auto = $false
try { $tk = Get-ScheduledTask -TaskName 'BJMPC Sauvegarde automatique' -TaskPath '\BJMPC\' -ErrorAction Stop; $auto = ([string]$tk.State -ne 'Disabled') } catch {}
Chk 'Sauvegarde automatique programmée' $auto 'À activer : section Fichiers et restauration'
$rpDays = $null
try {
    $rp = Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object CreationTime -Descending | Select-Object -First 1
    if ($rp) { $rpDays = [int][math]::Floor(((Get-Date) - [Management.ManagementDateTimeConverter]::ToDateTime($rp.CreationTime)).TotalDays) }
} catch {}
Chk 'Point de restauration de moins de 30 jours' ($null -ne $rpDays -and $rpDays -le 30) 'À créer : Fichiers et restauration > Journal et points de restauration'
# --- Santé du PC
$pct = -1
try { $ld = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $env:SystemDrive) -ErrorAction Stop; if ($ld.Size) { $pct = [int](100 * $ld.FreeSpace / $ld.Size) } } catch {}
Chk 'Assez de place libre sur le disque de Windows' ($pct -ge 15) ("{0} % libres : Optimisation et confidentialité > Stockage (Nettoyage)" -f $pct)
$sick = @()
try { $sick = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.HealthStatus -ne 'Healthy' }) } catch {}
Chk 'Disques en bonne santé' ($sick.Count -eq 0) 'À contrôler : Santé des disques, plus bas'
$pend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
Chk 'Aucun redémarrage en attente' (-not $pend) 'Redémarrez le PC pour finir une mise à jour'
$crit = 0
try { $crit = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 20 -ErrorAction Stop).Count } catch {}
Chk 'Aucun plantage ni arrêt brutal depuis 7 jours' ($crit -eq 0) ("{0} événement(s) critique(s) : Réparer > Réparation automatique" -f $crit)
# --- Stockage
$o = & fsutil.exe behavior query DisableDeleteNotify 2>$null | Out-String
Chk 'TRIM actif sur le SSD' ($o -match 'NTFS DisableDeleteNotify\s*=\s*0') 'Optimisation et confidentialité > Stockage'
# --- Anciens réglages des versions 1.x, sans effet mesurable sur Windows 11 : à remettre par défaut
$old = @()
if ((Get-RegVal 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex') -eq -1) { $old += 'MMCSS' }
$sm = Get-Service -Name SysMain -ErrorAction SilentlyContinue
if ($sm -and $sm.StartType -eq 'Disabled') { $old += 'SysMain' }
foreach ($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
    if ((Get-RegVal "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($ad.InterfaceGuid)" 'TCPNoDelay') -eq 1) { $old += 'Nagle'; break }
}
if ($old.Count -gt 0) { Chk 'Aucun ancien réglage dépassé' $false (($old -join ', ') + ' : Réparer > Réparer Windows > Registre > Comparer avec Windows 11') }
$Sync.Result = @{ Checks = @($list) }
'@

$Script:Tiles = @{}
$Script:DashInfo = $null
$Script:HealthPanel = $null
$Script:HealthNote = $null
$Script:UpdAutoDone = $false
$Script:IdLabels = [ordered]@{ Device = 'Appareil'; Board = 'Carte mère et BIOS'; Os = 'Windows'; Cpu = 'Processeur'; Ram = 'Mémoire'; Gpu = 'Carte graphique'; Disk = 'Stockage'; Net = 'Réseau'; Sec = 'Sécurité' }

function Add-Tile {
    param($Parent, [string]$Key, [string]$Label, [string]$Margin)
    $b = New-Object Windows.Controls.Border
    $b.Background = (Br '#101E2D'); $b.BorderBrush = (Br '#293F54'); $b.BorderThickness = 1; $b.CornerRadius = 14; $b.Padding = 16
    $b.Margin = $Margin
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $Label.ToUpper() 12 '#B3C2D3'))
    $v = New-Text '…' 15 '#ECEDEF' 'Medium' -Wrap
    $v.Margin = '0,6,0,0'
    $s = New-Text '' 12.5 '#B3C2D3' 'Normal' -Wrap
    $s.Margin = '0,3,0,0'
    [void]$sp.Children.Add($v); [void]$sp.Children.Add($s)
    $b.Child = $sp
    [void]$Parent.Children.Add($b)
    $Script:Tiles[$Key] = @{ V = $v; S = $s }
}

function Refresh-Dashboard {
    Start-Run -Engine 'none' -Code $Script:DashCode -Title '' -OnDone {
        param($res)
        if (-not $res) { return }
        $Script:DashInfo = $res.Info
        if ($Script:HagsText -and $res.Info.Contains('Hags')) {
            $on = ([string]$res.Info['Hags'][1] -eq '2')
            $Script:HagsText.Text = 'État actuel : ' + [string]$res.Info['Hags'][0]
            $Script:HagsText.Foreground = (Br $(if ($on) { '#62D98B' } else { '#F5B94A' }))
        }
        foreach ($k in @($Script:IdLabels.Keys)) {
            $t = $Script:Tiles[$k.ToLower()]
            if ($t -and $res.Info.Contains($k)) { $t.V.Text = [string]$res.Info[$k][0]; $t.S.Text = [string]$res.Info[$k][1] }
        }
    }
}

function Copy-DeviceCard {
    if (-not $Script:DashInfo) { Add-Console 'Fiche pas encore prête : patientez quelques secondes.' 'Yellow'; return }
    $l = @(('Fiche de l''appareil - {0} - {1}' -f $env:COMPUTERNAME, (Get-Date).ToString('dd/MM/yyyy HH:mm')), '')
    foreach ($k in @($Script:IdLabels.Keys)) {
        if (-not $Script:DashInfo.Contains($k)) { continue }
        $l += ('{0} : {1}' -f $Script:IdLabels[$k], [string]$Script:DashInfo[$k][0])
        foreach ($x in @(([string]$Script:DashInfo[$k][1]) -split "`n")) { if ($x.Trim()) { $l += ('    ' + $x.Trim()) } }
    }
    try { [Windows.Clipboard]::SetText(($l -join [Environment]::NewLine)); Add-Console '  [OK]  Fiche de l''appareil copiée dans le presse-papiers.' 'Green' } catch { Add-Console ('Copie impossible : ' + $_.Exception.Message) 'Yellow' }
}

function Refresh-Health {
    try { $Script:HealthNote.Text = 'Analyse en cours…' } catch {}
    Start-Run -Engine 'none' -Code $Script:HealthCode -Title '' -OnDone {
        param($res)
        if (-not $res) { return }
        $checks = @($res.Checks)
        $bad = @($checks | Where-Object { -not $_.Good }).Count
        $Script:HealthNote.Text = if ($bad -eq 0) { 'Tout est en ordre.' } else { '{0} point(s) à regarder :' -f $bad }
        $Script:HealthPanel.Children.Clear()
        foreach ($c in $checks) {
            $row = New-Object Windows.Controls.StackPanel
            $row.Orientation = 'Horizontal'; $row.Margin = '0,6,0,0'
            $dot = New-Object Windows.Shapes.Ellipse
            $dot.Width = 8; $dot.Height = 8; $dot.Margin = '0,0,12,0'
            $dot.Fill = (Br $(if ($c.Good) { '#62D98B' } else { '#F5B94A' }))
            [void]$row.Children.Add($dot)
            [void]$row.Children.Add((New-Text $c.Label 14 $(if ($c.Good) { '#C5C9D0' } else { '#ECEDEF' })))
            $st = New-Text $(if ($c.Good) { 'OK' } else { [string]$c.Detail }) 13 $(if ($c.Good) { '#62D98B' } else { '#F5B94A' })
            $st.Margin = '12,0,0,0'
            [void]$row.Children.Add($st)
            [void]$Script:HealthPanel.Children.Add($row)
        }
    }
}


# Chaque demande est résolue localement. Seules les commandes constantes du catalogue partent au moteur.
$Script:Routes = @(
    @{ Title='Son'; Match='\b(son|audio|casque|enceintes?|haut.parleurs?|micro)\b'; Page='care'; Service='Audiosrv'; Impact='Le son des applications ouvertes peut reprendre. Réduisez le volume au préalable.' }
    @{ Title='Impression'; Match='imprim|impression|spouleur'; Page='printers'; Service='Spooler'; Impact='Les documents en attente peuvent être imprimés immédiatement. Vérifiez le destinataire et la confidentialité.' }
    @{ Title='Recherche'; Match='recherche|indexation|search'; Page='maint'; Service='WSearch'; Impact='L''indexation peut reprendre et solliciter le disque.' }
    @{ Title='Internet'; Match='internet|wi.fi|wifi|connexion|réseau|reseau|dns|ethernet'; Page='care'; Hint='Testez la connexion et le DNS avant de modifier les cartes réseau.' }
    @{ Title='PC lent'; Match='\blent|\brame\b|plantage|crash|écrans? bleus?'; Page='events'; Hint='Comparez les heures des incidents avec les erreurs relevées par Windows.' }
    @{ Title='Sauvegarde'; Match='sauveg|copier|backup'; Page='files'; Hint='Vérifiez le disque de destination et la date du dernier succès avant une intervention.' }
    @{ Title='Stockage'; Match='place|espace|stockage|disque|ssd|nvme'; Page='sys'; Hint='Consultez la santé du disque avant tout nettoyage. Sauvegardez en cas de doute.' }
    @{ Title='Windows Update'; Match='mise[s]? à jour|update|dism|sfc'; Page='maint'; Hint='Examinez le code erreur et commencez par le contrôle de l''image Windows.' }
    @{ Title='Pilotes'; Match='pilote|driver|périphérique'; Page='drivers'; Hint='Analysez les pilotes et sauvegardez avant de changer une version.' }
    @{ Title='Restauration'; Match='restaur|annul|retour arrière'; Page='journal'; Hint='Vérifiez les modifications enregistrées et les points de restauration disponibles.' }
)
function Find-GuideRoute {
    param([string]$Query)
    foreach ($route in $Script:Routes) { if ($Query -match $route.Match) { $route } }
}
function Reset-Guide {
    $Script:Guide.Request = $null
    $Script:Guide.Apply.Visibility = 'Collapsed'
    $Script:Guide.Open.Visibility = 'Collapsed'
    $Script:Guide.Note.Text = 'Exemples  ·  Plus de son, imprimante bloquée, PC lent, manque de place…'
}
function Show-GuideResult {
    param($Result)
    $g = $Script:Guide
    $q = $g.Request
    if (-not $q) { return }
    $g.Apply.Visibility = 'Collapsed'
    if ($Script:Sync.Cancel -or $Script:RunFlags.Fail -or -not $Result -or $Result.Name -ne $q.Route.Service) {
        $g.Note.Text = 'État non confirmé. Consultez le journal puis refaites le diagnostic.'
    } elseif ($Result.Started) {
        $g.Note.Text = 'Service en marche après intervention. Reproduisez le test initial pour confirmer la résolution.'
    } elseif ($Result.Eligible) {
        $g.Note.Text = "$($Result.Name) est arrêté malgré un démarrage automatique. " + $q.Route.Impact
        $q.Ready = $true
        if (-not $env:BJMPC_SELFTEST) { $g.Apply.Visibility = 'Visible' }
    } elseif ($Result.State -eq 'Running') {
        $g.Note.Text = "$($Result.Name) fonctionne déjà. Aucune modification. Poursuivez avec les outils de diagnostic."
    } else {
        $g.Note.Text = "$($Result.Name) · $($Result.State) / $($Result.Mode). Démarrage non proposé. Vérifiez la stratégie du poste."
    }
}
function Start-Guide {
    param($Route, [switch]$Apply)
    $g = $Script:Guide
    if ($Script:Run) { return }
    if ($Apply) {
        if (-not $g.Request.Ready -or $env:BJMPC_SELFTEST) { return }
        $Route = $g.Request.Route
        $question = "Démarrer le service $($Route.Service) sans modifier sa configuration ? " + $Route.Impact
        if ([Windows.MessageBox]::Show($Script:Window,$question,'Confirmation de dépannage','YesNo','Warning','No') -ne 'Yes') { return }
        if ($Script:Run) { return }
    }
    Reset-Guide
    $g.Request = @{Route=$Route; Ready=$false}
    $g.Open.Visibility = 'Visible'
    $g.Open.Content = "Ouvrir les outils · $($Route.Title)"
    [Windows.Automation.AutomationProperties]::SetName($g.Open,$g.Open.Content)
    if (-not $Route.Service) { $g.Note.Text = $Route.Hint; return }
    $code = switch ($Route.Service) {
        'Audiosrv' { 'Invoke-GuidedService -Name Audiosrv' }
        'Spooler'  { 'Invoke-GuidedService -Name Spooler' }
        'WSearch'  { 'Invoke-GuidedService -Name WSearch' }
        default { throw 'Service inconnu' }
    }
    $title = 'Diagnostic'
    if ($Apply) { $code += ' -Apply'; $title = 'Démarrage et vérification' }
    $g.Note.Text = "$title en cours…"
    Start-Run -Engine 'maint' -Code $code -Title "$title · $($Route.Title)" -OnDone { param($r) Show-GuideResult $r }
    if (-not $Script:Run) { $g.Note.Text = 'Moteur indisponible.' }
}
function Search-Guide {
    Reset-Guide
    $found = @(Find-GuideRoute $Script:Guide.Input.Text)
    if ($found.Count -eq 1) { Start-Guide $found[0]; return }
    if ($found.Count) { $Script:Guide.Note.Text = 'Précisez un seul besoin parmi ces résultats · ' + ($found.Title -join ', ') }
    else { $Script:Guide.Note.Text = 'Besoin non reconnu. Choisissez un thème ci-dessous ou ouvrez l''assistant IA.' }
}
function Add-Guide {
    param($Panel)
    $card = New-Card 'Quel problème rencontrez-vous ?' 'Décrivez un symptôme ou choisissez un thème. Une réparation nécessite toujours votre accord dans ce guide.' 'Guide local' 'g'
    $card.Card.Background = Br '#102B37'
    $card.Card.BorderBrush = Br '#307477'
    $line = New-Object Windows.Controls.DockPanel
    $line.Margin = '0,14,0,6'
    $go = New-Btn 'Me guider' @{Fn={ Search-Guide }} -Primary
    [Windows.Controls.DockPanel]::SetDock($go,'Right')
    [void]$line.Children.Add($go)
    $box = New-Object Windows.Controls.TextBox
    $box.MaxLength=180; $box.Padding='12,7'; $box.Margin='0,4'; $box.FontSize=16
    $box.Foreground=Br '#F1F7FA'; $box.Background=Br '#091622'; $box.CaretBrush=Br '#F1F7FA'
    $box.VerticalContentAlignment='Center'
    [Windows.Automation.AutomationProperties]::SetName($box,'Décrire un symptôme puis appuyer sur Entrée')
    [void]$line.Children.Add($box)
    [void]$card.Body.Children.Add($line)
    $note = New-Text '' 14 '#D3E5ED' 'Normal' -Wrap
    $note.Margin='0,4,0,10'
    [void]$card.Body.Children.Add($note)
    $actions = New-Object Windows.Controls.WrapPanel
    $actions.Margin='-8,0,0,6'
    $apply = New-Btn 'Démarrer le service…' @{Fn={ Start-Guide -Apply }} -Primary
    $open = New-Btn 'Ouvrir les outils' @{Fn={ Open-Page $Script:Guide.Request.Route.Page }}
    [void]$actions.Children.Add($apply); [void]$actions.Children.Add($open)
    [void]$card.Body.Children.Add($actions)
    $choices = New-Object Windows.Controls.WrapPanel
    $choices.Margin='-8,0,0,0'
    foreach ($route in $Script:Routes) {
        $b = New-Btn $route.Title @{Route=$route; Fn={param($spec) Start-Guide $spec.Route}}
        [void]$choices.Children.Add($b)
    }
    [void]$choices.Children.Add((New-Btn 'Assistant IA' @{Fn={ Open-Page 'ai' }}))
    [void]$card.Body.Children.Add($choices)
    [void]$Panel.Children.Add($card.Card)
    $Script:Guide = @{Input=$box; Note=$note; Apply=$apply; Open=$open}
    Reset-Guide
    $box.Add_TextChanged({ Reset-Guide })
    $box.Add_KeyDown({param($sender,$eventArgs) if ($eventArgs.Key -eq 'Return') { $eventArgs.Handled=$true; Search-Guide }})
    $Script:Window.Add_PreviewKeyDown({
        param($sender,$eventArgs)
        if ($eventArgs.Key -eq 'K' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') {
            Open-Page 'dash'; [void]$Script:Guide.Input.Focus(); $Script:Guide.Input.SelectAll(); $eventArgs.Handled=$true
        }
    })
}

function Build-Dashboard {
    $p = New-Page 'dash' 'Accueil' 'Diagnostic guidé  ·  Ctrl + K pour décrire un problème. Les outils avancés restent accessibles dans le menu.'
    Add-Guide $p
    $idc = New-Card 'Identité de l''appareil' 'Fabricant, modèle, numéro de série, carte mère, Windows et matériel : de quoi remplir une fiche client. Lecture seule.' 'Lecture seule' 'g'
    $ib = New-Object Windows.Controls.WrapPanel
    $ib.Margin = '-8,10,0,0'
    [void]$ib.Children.Add((New-Btn 'Actualiser' @{ Fn = { Refresh-Dashboard } }))
    [void]$ib.Children.Add((New-Btn 'Copier la fiche' @{ Fn = { Copy-DeviceCard } }))
    [void]$ib.Children.Add((New-Btn 'Profil matériel détaillé' (New-Spec 'opt' 'Show-HardwareProfile' 'Profil matériel')))
    [void]$ib.Children.Add((New-Btn 'Informations système et disques' (New-Spec 'maint' 'Get-SystemSummary' 'Informations système')))
    [void]$idc.Body.Children.Add($ib)
    [void]$p.Children.Add($idc.Card)

    $hw = New-Object Windows.Controls.Primitives.UniformGrid
    $hw.Columns = 3
    $hw.Margin = '0,0,0,10'
    $n = 0
    foreach ($k in @($Script:IdLabels.Keys)) {
        $col = $n % 3
        Add-Tile $hw $k.ToLower() $Script:IdLabels[$k] $(switch ($col) { 0 { '0,0,10,10' } 1 { '5,0,5,10' } default { '10,0,0,10' } })
        $n++
    }
    [void]$p.Children.Add($hw)

    # ---- Mise à jour de la Toolbox (dépôt GitHub)
    $upc = New-Card ('BJMPC Toolbox ' + $Script:AppVersion) 'Vérification manuelle sur GitHub. Installation intégrée suspendue avant validation des paquets signés.'
    $chk = New-Spec 'tools' '' ''
    $chk.CodeFn = { 'Get-ToolboxUpdate -Current ' + (ConvertTo-PsLiteral ([string]$Script:AppVersion)) }
    $chk.OnDone = { param($r) try { if ($r.Error) { $Script:UpdNote.Text = 'Vérification impossible (Internet ?) : ' + [string]$r.Error } elseif ($r.Newer) { $Script:UpdNote.Text = ('Version {0} disponible (en place : {1}).' -f $r.Latest, $r.Current) } else { $Script:UpdNote.Text = ('À jour ({0}).' -f $r.Current) } } catch {} }
    Add-Row $upc.Body 'Version' 'Lecture du script de référence sur GitHub au clic.' '' 'n' @((New-Btn 'Vérifier' $chk))
    $Script:UpdNote = New-Text '' 13 '#63E6D1' 'Normal' -Wrap
    [void]$upc.Body.Children.Add($Script:UpdNote)
    [void]$p.Children.Add($upc.Card)
}

# ---------------------------------------------------------------- Outils et diagnostics
function Add-DiagnosticCards {
    # Cartes de diagnostic (lecture seule) de la page Réparer > Dépannage et diagnostic.
    param($p)
    function ToolSpec { param([string]$Code, [string]$Title, [string]$Confirm = '') return (New-Spec 'tools' $Code $Title @{} $Confirm) }

    $hw = New-Card 'Matériel' 'Santé des disques, erreurs système liées au matériel, rapports énergétiques.' 'Lecture seule' 'g'
    Add-Row $hw.Body 'Santé des disques (SMART)' 'État, température, usure du SSD, heures de fonctionnement, erreurs de lecture et d''écriture.' '' 'n' @((New-Btn 'Analyser' (ToolSpec 'Get-StorageHealth' 'Santé des disques') -Primary))
    Add-Row $hw.Body 'Erreurs matérielles récentes' 'Disque, mémoire (WHEA), alimentation (Kernel-Power) et pilote graphique, avec des pistes de diagnostic.' '' 'n' @(
        (New-Btn '7 jours' (ToolSpec 'Get-HardwareErrors -Days 7' 'Erreurs matérielles (7 jours)')),
        (New-Btn '30 jours' (ToolSpec 'Get-HardwareErrors -Days 30' 'Erreurs matérielles (30 jours)')))
    Add-Row $hw.Body 'Rapport d''efficacité énergétique' 'Analyse d''environ 20 secondes, rapport HTML ouvert automatiquement.' '' 'n' @((New-Btn 'Générer' (ToolSpec 'New-EnergyReport' 'Rapport énergétique')))
    Add-Row $hw.Body 'Rapport de batterie' 'Portables : capacité d''origine, capacité actuelle, cycles.' '' 'n' @((New-Btn 'Générer' (ToolSpec 'New-BatteryReport' 'Rapport de batterie')))
    [void]$p.Children.Add($hw.Card)

    $nt = New-Card 'Réseau' 'Latence, perte de paquets, résolution DNS et état du Wi-Fi.' 'Lecture seule' 'g'
    Add-Row $nt.Body 'Qualité de la connexion' 'Ping du routeur et de deux serveurs publics (8 essais chacun), temps de résolution DNS.' '' 'n' @((New-Btn 'Tester' (ToolSpec 'Test-NetworkQuality' 'Qualité de la connexion') -Primary))
    Add-Row $nt.Body 'Connexion Wi-Fi actuelle' 'Réseau, canal, débit, puissance du signal.' '' 'n' @((New-Btn 'Afficher' (ToolSpec 'Get-WifiInfo' 'Wi-Fi')))
    Add-Row $nt.Body 'Rapport Wi-Fi des 3 derniers jours' 'Coupures, déconnexions et durée des sessions, au format HTML.' '' 'n' @((New-Btn 'Générer' (ToolSpec 'New-WlanReport' 'Rapport Wi-Fi')))
    [void]$p.Children.Add($nt.Card)

    $sc = New-Card 'Sécurité et mises à jour' 'Contrôle de l''état de protection du PC, sans rien modifier.' 'Lecture seule' 'g'
    Add-Row $sc.Body 'Audit de sécurité' 'TPM, Secure Boot, BitLocker, Defender, pare-feu, UAC, SMBv1, Bureau à distance, redémarrage en attente, espace libre.' '' 'n' @((New-Btn 'Lancer l''audit' (ToolSpec 'Get-SecurityAudit' 'Audit de sécurité') -Primary))
    Add-Row $sc.Body 'Analyse antivirus rapide (Defender)' 'Met à jour les signatures puis analyse les emplacements sensibles.' '' 'n' @((New-Btn 'Analyser' (New-Spec 'maint' 'Invoke-DefenderScan' 'Analyse Defender')))
    Add-Row $sc.Body 'Mises à jour Windows en attente' 'Liste des mises à jour disponibles (recherche d''environ une minute).' '' 'n' @((New-Btn 'Rechercher' (ToolSpec 'Get-PendingUpdates' 'Mises à jour Windows')))
    [void]$p.Children.Add($sc.Card)

    $sw = New-Card 'Système et licence' 'Programmes au démarrage, licence et informations système pour un dossier client.'
    Add-Row $sw.Body 'Programmes au démarrage' 'Liste dans la console ; la désactivation se fait dans les paramètres de Windows.' '' 'n' @(
        (New-Btn 'Lister' (ToolSpec 'Get-StartupItems' 'Programmes au démarrage')),
        (New-Btn 'Ouvrir les paramètres' @{ Fn = { try { Start-Process 'ms-settings:startupapps' } catch {} } }))
    Add-Row $sw.Body 'Licence Windows' 'Édition, état d''activation et clé OEM inscrite dans le BIOS.' '' 'n' @((New-Btn 'Afficher' (ToolSpec 'Get-LicenseInfo' 'Licence Windows')))
    Add-Row $sw.Body 'Informations système complètes' 'Exporte le résultat de systeminfo dans un fichier texte.' '' 'n' @((New-Btn 'Exporter' (ToolSpec 'Export-SystemInfo' 'Informations système (export)')))
    [void]$p.Children.Add($sw.Card)
}

# ---------------------------------------------------------------- Maintenance
function Build-Maintenance {
    $p = New-Page 'maint' 'Réparer Windows' 'Dans l''ordre recommandé : l''image Windows d''abord, puis les fichiers système, puis le disque.'
    $seq = New-Card 'Réparation guidée' '' '' 'n'
    $seqSpec = New-Spec 'maint' 'Invoke-FullSequence' 'Séquence complète' @{ 'RestoreHealth' = 'yes' } 'Créer un point de restauration, lancer DISM et SFC puis analyser le disque ? Comptez au moins 30 minutes. Le réseau reste inchangé.'
    $seqSpec.AutoDefault = 'no'
    $seqBtn = New-Btn 'DISM, SFC et analyse du disque…' $seqSpec -Primary
    $seqBtn.HorizontalAlignment = 'Left'; $seqBtn.Margin = '0,12,0,0'
    [void]$seq.Body.Children.Add($seqBtn)
    Add-Row $seq.Body '1. DISM : image Windows' 'CheckHealth (quelques secondes) : si l''image est saine, rien d''autre n''est lancé ; si une altération est signalée, RestoreHealth répare directement (Internet nécessaire), sans ScanHealth.' '' 'n' @(
        (New-Btn 'Vérifier seulement' (New-Spec 'maint' 'Invoke-DISM' 'DISM (vérification)' @{ 'RestoreHealth' = 'no' })),
        (New-Btn 'Vérifier et réparer' (New-Spec 'maint' 'Invoke-DISM' 'DISM (vérification et réparation)' @{ 'RestoreHealth' = 'yes' })))
    Add-Row $seq.Body '2. SFC : fichiers système' '/scannow, de 10 à 30 minutes. Détails dans CBS.log.' '' 'n' @((New-Btn 'Lancer' (New-Spec 'maint' 'Invoke-SFC' 'SFC')))
    Add-Row $seq.Body '3. CHKDSK : disque' 'Analyse en ligne, ou réparation complète au prochain démarrage.' '' 'n' @(
        (New-Btn 'Analyse en ligne' (New-Spec 'maint' 'Invoke-Chkdsk' 'CHKDSK (analyse)' @{ '^\s*Choix' = '1' })),
        (New-Btn 'Réparer au redémarrage' (New-Spec 'maint' 'Invoke-Chkdsk' 'CHKDSK (planification)' @{ '^\s*Choix' = '2' } 'Planifier une réparation complète du disque système au prochain redémarrage ?')),
        (New-Btn 'Autre lecteur…' (New-Spec 'maint' 'Invoke-Chkdsk' 'CHKDSK (autre lecteur)' @{ '^\s*Choix' = '3' })))
    Add-Row $seq.Body '4. WMI : dépôt' 'Vérification, puis réparation sur confirmation.' '' 'n' @((New-Btn 'Vérifier' (New-Spec 'maint' 'Repair-WMI' 'WMI')))
    [void]$p.Children.Add($seq.Card)

    $rst = New-Card 'Réinitialisations' 'Quand un composant de Windows ne répond plus. Créez d''abord un point de restauration (Fichiers et restauration > Journal et points de restauration).'
    Add-Row $rst.Body 'Services Windows' 'Remet les services essentiels à leur démarrage par défaut.' '' 'n' @((New-Btn 'Réinitialiser' (New-Spec 'maint' 'Reset-Services' 'Services Windows' @{} 'Les démarrages spécifiques au poste peuvent être remplacés. Continuer ?')))
    Add-Row $rst.Body 'Réseau' 'Winsock et TCP/IP. À réserver au dernier recours.' 'Coupe la connexion' 'w' @((New-Btn 'Réinitialiser' (New-Spec 'maint' 'Reset-Network' 'Réseau' @{ 'Réinitialiser Winsock' = 'yes' } 'Réinitialiser Winsock et TCP/IP ? Sauvegardez IP fixes, DNS et VPN. Une session distante peut être perdue.')))
    Add-Row $rst.Body 'Windows Update' 'Caches renommés et conservés. Transferts BITS préservés.' 'Redémarrage' 'n' @((New-Btn 'Réinitialiser' (New-Spec 'maint' 'Reset-WindowsUpdate' 'Windows Update' @{} 'Fermez les installations en cours. Arrêter les services et renommer les caches de mise à jour ?')))
    Add-Row $rst.Body 'Options graphiques' 'Préférences GPU, caches de shaders, DPI, pilote d''affichage.' 'L''écran clignote' 'w' @((New-Btn 'Réinitialiser' (New-Spec 'maint' 'Reset-Graphics' 'Options graphiques')))
    Add-Row $rst.Body 'Caches icônes, miniatures, polices' 'L''explorateur est relancé automatiquement.' '' 'n' @((New-Btn 'Vider' (New-Spec 'maint' 'Clear-ShellCaches' 'Caches')))
    Add-Row $rst.Body 'Microsoft Store' 'wsreset puis ré-enregistrement du Store.' '' 'n' @((New-Btn 'Réinitialiser' (New-Spec 'maint' 'Reset-Store' 'Microsoft Store')))
    Add-Row $rst.Body 'Applications Windows' 'Ré-enregistre toutes les applications intégrées.' 'Opération longue' 'n' @((New-Btn 'Ré-enregistrer' (New-Spec 'maint' 'Register-AllApps' 'Applications Windows' @{} 'Opération longue. Continuer ?')))
    Add-Row $rst.Body 'Windows Search' 'L''index est reconstruit en arrière-plan.' '' 'n' @((New-Btn 'Reconstruire' (New-Spec 'maint' 'Reset-Search' 'Windows Search')))
    Add-Row $rst.Body 'Modes d''alimentation' 'Restaure les plans par défaut de Windows.' '' 'n' @((New-Btn 'Restaurer' (New-Spec 'maint' 'Reset-PowerPlan' 'Modes d''alimentation' @{} 'Les plans personnalisés peuvent être supprimés. Continuer ?')))
    [void]$p.Children.Add($rst.Card)

    $wss = New-Card 'Windows Search et SysMain disparus' 'Certains « optimiseurs » et Windows allégés désactivent ou suppriment ces services : recherche lente ou vide dans le menu Démarrage et l''Explorateur, applications plus lentes à s''ouvrir. Le diagnostic dit ce qui manque ; la réparation remet la fonctionnalité Windows, récupère le fichier par SFC si besoin, recrée le service avec sa configuration d''origine de Windows 11 et vérifie qu''il démarre. Un point de restauration est créé avant.' 'Point de restauration' 'n'
    Add-Row $wss.Body 'Diagnostic' 'État des deux services, de leurs fichiers, de la fonctionnalité Windows Search et du préchargement. Lecture seule.' '' 'n' @((New-Btn 'Analyser' (New-Spec 'maint' 'Get-SearchSysMainState' 'Windows Search et SysMain : diagnostic') -Primary))
    Add-Row $wss.Body 'Windows Search' 'Réactive la fonctionnalité si elle a été retirée, réinstalle le service s''il a disparu, le remet en automatique (différé) et le démarre. L''index se reconstruit ensuite en arrière-plan.' '' 'n' @((New-Btn 'Réparer Windows Search' (New-Spec 'maint' 'Repair-SearchService' 'Réparation de Windows Search' @{} 'Réparer ou réinstaller Windows Search ? Un point de restauration est créé avant ; un redémarrage peut être demandé.')))
    Add-Row $wss.Body 'SysMain' 'Réinstalle le service s''il a disparu (avec sa place dans le groupe svchost), le remet en automatique, rétablit le préchargement de Windows et le démarre.' '' 'n' @((New-Btn 'Réparer SysMain' (New-Spec 'maint' 'Repair-SysMainService' 'Réparation de SysMain' @{} 'Réparer ou réinstaller SysMain ? Un point de restauration est créé avant ; un redémarrage peut être demandé.')))
    [void]$p.Children.Add($wss.Card)

    # Deuxième onglet de la section Réparer : les petites actions du quotidien.
    $p = New-Page 'care' 'Dépannage et diagnostic' 'Bilan rapide, petits dépannages du quotidien et diagnostics en lecture seule (matériel, réseau, sécurité, système). Le nettoyage du disque est dans Optimisation et confidentialité > Stockage.'

    $hc = New-Card 'Bilan rapide' 'Sauvegardes, points de restauration, place libre, santé des disques, redémarrage en attente, plantages récents. Vert : en ordre ; orange : à regarder, avec l''endroit où agir.' 'Lecture seule' 'g'
    $hb = New-Object Windows.Controls.WrapPanel
    $hb.Margin = '-8,10,0,0'
    [void]$hb.Children.Add((New-Btn 'Faire le bilan' @{ Fn = { Refresh-Health } } -Primary))
    [void]$hb.Children.Add((New-Btn 'État détaillé des réglages' (New-Spec 'opt' 'Show-State' 'État des optimisations')))
    [void]$hc.Body.Children.Add($hb)
    $Script:HealthNote = New-Text 'Cliquez sur « Faire le bilan ».' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:HealthNote.Margin = '0,8,0,0'
    [void]$hc.Body.Children.Add($Script:HealthNote)
    $Script:HealthPanel = New-Object Windows.Controls.StackPanel
    $Script:HealthPanel.Margin = '0,4,0,0'
    [void]$hc.Body.Children.Add($Script:HealthPanel)
    [void]$p.Children.Add($hc.Card)

    $dp = New-Card 'Dépannage rapide' 'Petites actions courantes en atelier.' 'Modifie le système' 'w'
    Add-Row $dp.Body 'Redémarrer l''Explorateur' 'Règle les problèmes de barre des tâches, de menu Démarrage ou de bureau figé. L''écran clignote une seconde.' '' 'n' @((New-Btn 'Redémarrer' (New-Spec 'tools' 'Restart-ExplorerShell' 'Explorateur Windows')))
    Add-Row $dp.Body 'Redémarrer les services audio' 'Si le son disparaît ou crépite sans raison.' '' 'n' @((New-Btn 'Redémarrer' (New-Spec 'tools' 'Restart-AudioServices' 'Services audio')))
    Add-Row $dp.Body 'Synchroniser l''horloge' 'Recale l''heure sur le serveur de temps Windows.' '' 'n' @((New-Btn 'Synchroniser' (New-Spec 'tools' 'Sync-Clock' 'Horloge')))
    Add-Row $dp.Body 'Diagnostic de la mémoire (RAM)' 'Ouvre l''outil Windows, qui propose de redémarrer le PC pour tester la mémoire.' 'Redémarrage' 'n' @((New-Btn 'Ouvrir' (New-Spec 'tools' 'Start-MemoryDiagnostic' 'Diagnostic de la mémoire')))
    Add-Row $dp.Body 'Vider le cache DNS' 'Utile après un changement de DNS ou un site inaccessible.' '' 'n' @((New-Btn 'Vider' (New-Spec 'tools' 'Clear-DnsCache' 'Cache DNS')))
    [void]$p.Children.Add($dp.Card)
    Add-DiagnosticCards $p

    # ---- Section Imprimantes : page « Blocages et nettoyage »
    $pp = New-Page 'printers' 'Imprimantes' 'File d''impression bloquée, Word ou Excel figés par une imprimante disparue, imprimantes et ports morts. Une sauvegarde complète des imprimantes est faite avant toute suppression.'
    $pq = New-Card 'File d''impression' 'Travaux bloqués qui empêchent toute impression.' 'Modifie le système' 'w'
    Add-Row $pq.Body 'Vider la file d''impression' 'Supprime les travaux bloqués puis relance le spouleur.' '' 'n' @((New-Btn 'Vider' (New-Spec 'tools' 'Clear-PrintQueue' 'File d''impression' @{} 'Supprimer tous les travaux d''impression en attente ?')))
    [void]$pp.Children.Add($pq.Card)
    # Blocages à l'ouverture de Word/Excel et à l'impression : imprimantes réseau (TCP/IP, WSD, IPP) mortes
    $pc = New-Card 'Imprimantes et blocages d''impression' 'Word, Excel ou l''impression qui restent figés jusqu''à un clic sur « Annuler » viennent presque toujours d''une imprimante réseau éteinte ou déplacée, que Windows attend. L''analyse teste chaque adresse (lecture seule). Les imprimantes USB, virtuelles (PDF, XPS, OneNote) et partagées ne sont jamais touchées ; une sauvegarde complète est faite avant tout retrait.' 'Modifie le système' 'w'
    $ps = New-Spec 'tools' 'Get-PrinterDiagnostic' 'Analyse des imprimantes' @{} '' { param($r) Show-PrinterList $r }
    $pr = New-Spec 'tools' '' 'Nettoyage des imprimantes'
    $pr.CodeFn = {
        $q = { param($v) "'" + (([string]$v) -replace "(['\u2018\u2019\u201A\u201B])", '$1$1' -replace '[\x00-\x1F]', '') + "'" }
        $n = @($Script:PrnChecks | Where-Object { $_.IsChecked -and $_.Tag -and -not $_.Tag.IsPort } | ForEach-Object { & $q $_.Tag.Id })
        $o = @($Script:PrnChecks | Where-Object { $_.IsChecked -and $_.Tag -and $_.Tag.IsPort } | ForEach-Object { & $q $_.Tag.Id })
        if (($n.Count + $o.Count) -eq 0) { return '' }
        return ('Remove-DeadPrinters -Names @(' + ($n -join ',') + ') -Ports @(' + ($o -join ',') + ')')
    }
    $pr.ConfirmFn = { "Retirer {0} imprimante(s) ou port(s) qui ne répondent plus ? Une sauvegarde complète des imprimantes est faite d'abord (restaurable depuis cette carte) ; ce qui répond de nouveau à ce moment-là est conservé." -f @($Script:PrnChecks | Where-Object { $_.IsChecked }).Count }
    $pr.OnDone = { param($r) $Script:PrnPanel.Children.Clear(); $Script:PrnChecks.Clear(); [void]$Script:PrnPanel.Children.Add((New-Text 'Terminé. Relancez l''analyse pour actualiser.' 13 '#B3C2D3')); try { Refresh-PrinterBackups } catch {} }
    $pb = New-Object Windows.Controls.WrapPanel
    $pb.Margin = '0,14,0,8'
    $p1 = New-Btn 'Analyser les imprimantes' $ps -Primary; $p1.Margin = '0,4,0,4'
    [void]$pb.Children.Add($p1)
    [void]$pb.Children.Add((New-Btn 'Retirer la sélection' $pr -Primary))
    [void]$pb.Children.Add((New-ToggleButton 'Tout cocher' 'prn' $true))
    [void]$pb.Children.Add((New-ToggleButton 'Tout décocher' 'prn' $false))
    [void]$pc.Body.Children.Add($pb)
    $Script:PrnNote = New-Text '' 13 '#C9A227' 'Normal' -Wrap
    $Script:PrnNote.Margin = '0,0,0,8'
    [void]$pc.Body.Children.Add($Script:PrnNote)
    $ph = New-TableRow $Script:PrnCols @('Imprimante', 'Type', 'Adresse', 'État') -Header
    $ph.Margin = '0,0,18,0'
    [void]$pc.Body.Children.Add($ph)
    $Script:PrnPanel = New-Object Windows.Controls.StackPanel
    [void]$pc.Body.Children.Add((New-ScrollList $Script:PrnPanel 260))
    $Script:PrnBackupBox = New-Object Windows.Controls.ComboBox
    $Script:PrnBackupBox.MinWidth = 340; $Script:PrnBackupBox.Padding = '8,4'; $Script:PrnBackupBox.Margin = '0,0,8,0'
    $prs = New-Spec 'tools' '' 'Restauration des imprimantes'
    $prs.CodeFn = {
        $i = $Script:PrnBackupBox.SelectedItem
        if (-not $i -or -not $i.Tag) { Add-Console 'Aucune sauvegarde sélectionnée.' 'Yellow'; return '' }
        $n = [string]$i.Tag
        if ($n -notmatch '^[A-Za-z0-9][A-Za-z0-9_.\-]*$') { return '' }
        return ("Restore-PrintersBackup -Name '" + $n + "'")
    }
    $prs.ConfirmFn = { "Remettre les imprimantes comme dans la sauvegarde « {0} » ? Les files du même nom sont remplacées." -f $(try { [string]$Script:PrnBackupBox.SelectedItem.Tag } catch { '' }) }
    $prow = New-Object Windows.Controls.StackPanel
    $prow.Orientation = 'Horizontal'; $prow.Margin = '0,12,0,0'
    [void]$prow.Children.Add($Script:PrnBackupBox)
    [void]$prow.Children.Add((New-Btn 'Restaurer cette sauvegarde' $prs))
    [void]$pc.Body.Children.Add($prow)
    Refresh-PrinterBackups
    [void]$pp.Children.Add($pc.Card)
    [void](New-TweakCard $pp 'Impression' 'Option contre les blocages liés à l''imprimante par défaut choisie automatiquement par Windows.')
    # Pilotes d'imprimante : universel Microsoft (IPP, « Windows Ready Print ») ou pilote du fabricant
    # ---- Section Imprimantes : page « Pilotes »
    $pd = New-Page 'prndrv' 'Pilotes d''imprimante' 'Pilote universel de Microsoft (IPP) ou pilote du fabricant, et mode d''impression protégé de Windows 11.'
    $dc = New-Card 'Pilotes d''imprimante : Microsoft ou fabricant' 'Depuis juillet 2026, Windows installe les imprimantes réseau avec le pilote universel de Microsoft (IPP) : bacs, recto verso, qualité, numérisation ou agrafage peuvent disparaître, et le mode d''impression protégé refuse les pilotes du fabricant. L''analyse (lecture seule) indique le pilote de chaque imprimante et le pilote du fabricant déjà présent sur le PC. La bascule garde la même imprimante (nom, par défaut, partage), lui redonne le pilote du fabricant sur un port réseau TCP/IP classique, après une sauvegarde ; retour en un clic.' 'Modifie le système' 'w'
    $db = New-Object Windows.Controls.WrapPanel
    $db.Margin = '0,14,0,8'
    $d1 = New-Btn 'Analyser les pilotes' (New-Spec 'tools' 'Get-PrinterDriverReport' 'Analyse des pilotes d''imprimante' @{} '' { param($r) Show-PrinterDrivers $r }) -Primary; $d1.Margin = '0,4,0,4'
    [void]$db.Children.Add($d1)
    [void]$db.Children.Add((New-Btn 'Désactiver le mode d''impression protégé' (New-Spec 'tools' 'Set-ProtectedPrintMode -Mode Off' 'Mode d''impression protégé désactivé' @{} 'Désactiver le mode d''impression protégé de Windows ? Il refuse les pilotes de fabricant ; le désactiver les autorise de nouveau (comme avant Windows 11 24H2). Réversible depuis cette carte.' { param($r) Show-PrinterDriversStale })))
    [void]$db.Children.Add((New-Btn 'Remettre le mode protégé comme avant' (New-Spec 'tools' 'Set-ProtectedPrintMode -Mode Restore' 'Mode d''impression protégé rétabli' @{} '' { param($r) Show-PrinterDriversStale })))
    [void]$dc.Body.Children.Add($db)
    $Script:PrnDrvPanel = New-Object Windows.Controls.StackPanel
    [void]$dc.Body.Children.Add($Script:PrnDrvPanel)
    $dn = New-Text 'Le pilote du fabricant n''est jamais téléchargé par la Toolbox : installez-le depuis le site du constructeur (pilote complet), puis relancez l''analyse.' 12 '#B3C2D3' 'Normal' -Wrap
    $dn.Margin = '0,8,0,0'
    [void]$dc.Body.Children.Add($dn)
    [void]$pd.Children.Add($dc.Card)

    # Lecture automatique des CD audio et des DVD (Windows Media Player hérité ou Lecteur multimédia)
    $ac = New-Card 'Lecture automatique des CD audio et DVD' 'Rétablit l''ouverture automatique d''un disque inséré. L''analyse (lecture seule) cherche ce qui la bloque : réglage désactivé, stratégie, détection du lecteur ou service arrêté, et propose les lecteurs que Windows connaît pour chaque type de disque. Toute modification est annulable depuis le Journal.' 'Modifie le système' 'w'
    $as2 = New-Spec 'opt' 'Get-DiscAutoplayState' 'Analyse de la lecture automatique' @{} '' { param($r) Show-DiscAutoplay $r }
    $ar2 = New-Spec 'opt' '' 'Lecture automatique des CD et DVD'
    $ar2.CodeFn = {
        $q = { param($v) "'" + (([string]$v) -replace "(['\u2018\u2019\u201A\u201B])", '$1$1' -replace '[\x00-\x1F]', '') + "'" }
        $c = ''; $d = ''
        try { $c = [string]$Script:DiscCdBox.SelectedItem.Tag } catch {}
        try { $d = [string]$Script:DiscDvdBox.SelectedItem.Tag } catch {}
        return ('Restore-DiscAutoplay -CdHandler ' + (& $q $c) + ' -DvdHandler ' + (& $q $d))
    }
    $ar2.ConfirmFn = { 'Rétablir la lecture automatique des CD audio et DVD ? Les réglages qui la bloquent sont corrigés et le lecteur choisi ci-dessous est défini pour votre compte Windows. Chaque modification est annulable depuis le Journal.' }
    $ar2.OnDone = { param($r) try { $Script:DiscNote.Text = 'Terminé. Relancez l''analyse pour actualiser ; un redémarrage peut être nécessaire.' } catch {} }
    $ab = New-Object Windows.Controls.WrapPanel
    $ab.Margin = '0,14,0,8'
    $a1 = New-Btn 'Analyser' $as2 -Primary; $a1.Margin = '0,4,0,4'
    [void]$ab.Children.Add($a1)
    [void]$ac.Body.Children.Add($ab)
    $Script:DiscPanel = New-Object Windows.Controls.StackPanel
    [void]$ac.Body.Children.Add($Script:DiscPanel)
    $Script:DiscCdBox = New-Object Windows.Controls.ComboBox
    $Script:DiscCdBox.MinWidth = 420; $Script:DiscCdBox.Padding = '8,4'; $Script:DiscCdBox.Margin = '0,4,0,10'
    $Script:DiscDvdBox = New-Object Windows.Controls.ComboBox
    $Script:DiscDvdBox.MinWidth = 420; $Script:DiscDvdBox.Padding = '8,4'; $Script:DiscDvdBox.Margin = '0,4,0,10'
    [void]$ac.Body.Children.Add((New-Text 'Lecteur pour les CD audio' 13 '#C5C9D0' 'Normal'))
    [void]$ac.Body.Children.Add($Script:DiscCdBox)
    [void]$ac.Body.Children.Add((New-Text 'Lecteur pour les DVD vidéo' 13 '#C5C9D0' 'Normal'))
    [void]$ac.Body.Children.Add($Script:DiscDvdBox)
    [void]$ac.Body.Children.Add((New-Text 'Windows 11 n''inclut pas de lecteur de DVD vidéo : Windows Media Player et le Lecteur multimédia ne lisent pas toujours un DVD vidéo (les CD audio, eux, fonctionnent). Pour les DVD, un lecteur tiers comme VLC apparaît dans la liste s''il est installé.' 12 '#B3C2D3' 'Normal' -Wrap))
    $Script:DiscNote = New-Text '' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:DiscNote.Margin = '0,8,0,0'
    [void]$ac.Body.Children.Add($Script:DiscNote)
    $abr = New-Object Windows.Controls.WrapPanel
    $abr.Margin = '0,12,0,0'
    [void]$abr.Children.Add((New-Btn 'Rétablir la lecture automatique' $ar2 -Primary))
    [void]$ac.Body.Children.Add($abr)
    [void]$p.Children.Add($ac.Card)


}

# ---------------------------------------------------------------- Gaming
$Script:GamingChecks = @{}
function Build-Gaming {
    $p = New-Page 'gaming' 'Jeux et alimentation' 'Les réglages de Windows qui comptent vraiment pour les jeux, et le mode d''alimentation. Chaque réglage mémorise sa valeur d''origine.'
    # ---- HAGS : un réglage à part entière, avec son état et ses deux boutons
    $hg = New-Card 'Planification GPU matérielle (HAGS)' 'La carte graphique gère elle-même sa file de travail. Requise pour la génération d''images (DLSS 3 et suivants) dans beaucoup de jeux. À désactiver seulement si un jeu ou un logiciel de capture saccade depuis son activation. Redémarrage nécessaire ; sans effet si le pilote graphique ne la propose pas.' 'Redémarrage' 'n'
    $Script:HagsText = New-Text 'État actuel : lecture…' 14 '#C5C9D0' 'Medium'
    $Script:HagsText.Margin = '0,12,0,0'
    [void]$hg.Body.Children.Add($Script:HagsText)
    $hbar = New-Object Windows.Controls.WrapPanel
    $hbar.Margin = '0,12,0,0'
    $hOn = New-Btn 'Activer HAGS' (New-Spec 'opt' 'Set-Hags -Mode on' 'HAGS (activation)' @{} '' $Script:AfterChange) -Primary
    $hOn.Margin = '0,4,0,4'
    [void]$hbar.Children.Add($hOn)
    [void]$hbar.Children.Add((New-Btn 'Désactiver HAGS' (New-Spec 'opt' 'Set-Hags -Mode off' 'HAGS (désactivation)' @{} 'Désactiver la planification GPU matérielle ? La génération d''images DLSS ne fonctionnera plus dans les jeux qui l''exigent.' $Script:AfterChange)))
    [void]$hbar.Children.Add((New-Btn 'Ouvrir le réglage dans Windows' @{ Fn = { try { Start-Process 'ms-settings:display-advancedgraphics' } catch {} } }))
    [void]$hg.Body.Children.Add($hbar)
    [void]$p.Children.Add($hg.Card)

    $c = New-Card 'Réglages de jeu de Windows' 'Mode Jeu, capture et bouton Xbox inchangés, jeux fenêtrés optimisés avec fréquence variable. Les options ci-dessous se cochent ou non.'
    $Script:GamingChecks.Hags = New-Check 'Activer aussi la planification GPU matérielle (HAGS, voir ci-dessus)' $false
    $Script:GamingChecks.Mouse = New-Check 'Désactiver l''accélération de la souris (précision du pointeur, effet à la prochaine session)' $false
    $Script:GamingChecks.Mpo = New-Check 'Désactiver MPO (Multiplane Overlay) : seulement en cas de scintillement ou de bug d''affichage OLED/VRR (peut rester sans effet sur Windows 11 24H2 et plus récent)' $false
    [void]$c.Body.Children.Add($Script:GamingChecks.Hags)
    [void]$c.Body.Children.Add($Script:GamingChecks.Mouse)
    [void]$c.Body.Children.Add($Script:GamingChecks.Mpo)
    $gs = New-Spec 'opt' 'Optimize-Gaming' 'Profil Gaming' @{} '' $Script:AfterChange
    $gs.AutoFn = { @{
            'planification GPU'          = $(if ($Script:GamingChecks.Hags.IsChecked) { 'yes' } else { 'no' })
            'accélération de la souris'  = $(if ($Script:GamingChecks.Mouse.IsChecked) { 'yes' } else { 'no' })
            'Multiplane'                 = $(if ($Script:GamingChecks.Mpo.IsChecked) { 'yes' } else { 'no' })
        } }
    $gb = New-Btn 'Appliquer les réglages de jeu' $gs -Primary
    $gb.HorizontalAlignment = 'Left'; $gb.Margin = '0,14,0,0'
    [void]$c.Body.Children.Add($gb)
    [void]$p.Children.Add($c.Card)

    $pw = New-Card 'Mode d''alimentation' 'Sur les processeurs récents, « Équilibré » donne déjà pratiquement toute la puissance en jeu : c''est le bon choix pour un portable ou un PC de bureautique. Les autres modes servent surtout aux PC fixes de jeu. L''annulation revient au plan d''origine.'
    Add-Row $pw.Body 'Équilibré' 'Le réglage par défaut de Windows.' 'Recommandé' 'g' @((New-Btn 'Activer' (New-Spec 'opt' 'Set-BuiltinPowerPlan -Mode balanced' 'Plan Équilibré' @{} '' $Script:AfterChange)))
    Add-Row $pw.Body 'Performances pour PC fixe de jeu (BJMPC Gaming)' 'Copie du plan avec boost CPU agressif. Vérifiez températures et consommation. Aucun gain garanti.' 'PC fixe' 'n' @((New-Btn 'Créer et activer' (New-Spec 'opt' 'Optimize-Power' 'Plan d''alimentation' @{} 'Activer un profil processeur plus énergivore sur secteur ?' $Script:AfterChange)))
    Add-Row $pw.Body 'Plans intégrés de Windows' '« Performances optimales » est créé s''il n''existe pas.' '' 'n' @(
        (New-Btn 'Hautes performances' (New-Spec 'opt' 'Set-BuiltinPowerPlan -Mode high' 'Plan Hautes performances' @{} '' $Script:AfterChange)),
        (New-Btn 'Performances optimales' (New-Spec 'opt' 'Set-BuiltinPowerPlan -Mode ultimate' 'Plan Performances optimales' @{} '' $Script:AfterChange)))
    [void]$p.Children.Add($pw.Card)

    [void](New-TweakCard $p 'Barre de jeu et capture' 'Le profil de jeu conserve vos préférences de capture. Cette option applique la désactivation complète (stratégie) pour tous les comptes.')
    # ---- NVIDIA : écritures sur le SSD et services en arrière-plan
    $nv = New-Card 'NVIDIA : services en arrière-plan et écritures sur le SSD' 'Les pilotes 621.14 et 621.24 font réécrire en continu un journal par « NVIDIA Display Container LS » (jusqu''à 30 Go par heure sur le SSD). Correctif ciblé : seul le greffon fautif est coupé, le Panneau de configuration et NVIDIA App continuent de marcher. Mode à la demande : plus aucun service NVIDIA ne tourne en arrière-plan ; ils sont lancés quand vous ouvrez l''application. Les réglages appliqués (G-SYNC, couleurs, profils de jeux) restent actifs. Tout s''annule.' 'Annulable' 'g'
    $Script:NvNote = New-Text 'Cliquez sur « Analyser » : services, version du pilote et écritures réelles mesurées pendant 20 secondes.' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:NvNote.Margin = '0,8,0,4'
    [void]$nv.Body.Children.Add($Script:NvNote)
    $nb1 = New-Object Windows.Controls.WrapPanel
    $nb1.Margin = '-8,6,0,0'
    [void]$nb1.Children.Add((New-Btn 'Analyser' (New-Spec 'opt' 'Get-NvidiaState' 'NVIDIA : analyse' @{} '' { param($r) Show-NvidiaState $r }) -Primary))
    [void]$nb1.Children.Add((New-Btn 'Couper les écritures du journal' (New-Spec 'opt' 'Set-NvidiaLogFix' 'NVIDIA : journal coupé' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nb1.Children.Add((New-Btn 'Rétablir le journal' (New-Spec 'opt' 'Set-NvidiaLogFix -Off' 'NVIDIA : journal rétabli' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nv.Body.Children.Add($nb1)
    $nb2 = New-Object Windows.Controls.WrapPanel
    $nb2.Margin = '-8,2,0,0'
    [void]$nb2.Children.Add((New-Btn 'Mode à la demande' (New-Spec 'opt' 'Set-NvidiaOnDemand' 'NVIDIA : services à la demande' @{} 'Arrêter les services NVIDIA et les passer en démarrage manuel ? NVIDIA App, la superposition Alt+Z et le Panneau de configuration ne s''ouvriront plus seuls : utilisez « Ouvrir NVIDIA App » de cette carte. Les réglages déjà appliqués restent actifs.' { param($r) Show-NvidiaStale })))
    [void]$nb2.Children.Add((New-Btn 'Ouvrir NVIDIA App' (New-Spec 'opt' 'Start-NvidiaApp' 'NVIDIA App' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nb2.Children.Add((New-Btn 'Ouvrir le Panneau de configuration' (New-Spec 'opt' 'Start-NvidiaApp -ControlPanel' 'Panneau de configuration NVIDIA' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nb2.Children.Add((New-Btn 'Arrêter les services NVIDIA' (New-Spec 'opt' 'Stop-NvidiaServices' 'NVIDIA : services arrêtés' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nb2.Children.Add((New-Btn 'Revenir au démarrage automatique' (New-Spec 'opt' 'Set-NvidiaOnDemand -Off' 'NVIDIA : démarrage automatique' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nv.Body.Children.Add($nb2)
    $nb3 = New-Object Windows.Controls.WrapPanel
    $nb3.Margin = '-8,2,0,0'
    [void]$nb3.Children.Add((New-Btn 'Désactiver Display Container LS' (New-Spec 'opt' 'Set-NvidiaDisplayContainer' 'NVIDIA : Display Container LS désactivé' @{} 'Désactiver le service « NVIDIA Display Container LS » ? NVIDIA App et les jeux continuent de fonctionner, vos réglages (G-SYNC, couleurs, profils) restent appliqués et les écritures du journal sur le SSD s''arrêtent. Seul l''ancien Panneau de configuration NVIDIA (et son icône près de l''horloge) ne s''ouvrira plus. Annulable avec « Réactiver Display Container LS ».' { param($r) Show-NvidiaStale })))
    [void]$nb3.Children.Add((New-Btn 'Réactiver Display Container LS' (New-Spec 'opt' 'Set-NvidiaDisplayContainer -Off' 'NVIDIA : Display Container LS réactivé' @{} '' { param($r) Show-NvidiaStale })))
    [void]$nv.Body.Children.Add($nb3)
    [void]$p.Children.Add($nv.Card)
}

# ---------------------------------------------------------------- Réseau
$Script:NetChecks = @{}
function Build-Network {
    $p = New-Page 'net' 'Réseau et DNS' 'Stabilité des cartes Wi-Fi et Ethernet, et DNS chiffré. La pile TCP de Windows 11 est laissée à ses valeurs par défaut. Retour arrière possible.'
    $c = New-Card 'Cartes réseau' 'Pour un Wi-Fi ou un Ethernet qui décroche ou se met en veille : Windows ne peut plus éteindre la carte, les modes Wi-Fi 6/7 sont activés, les économies d''énergie du pilote (U-APSD, MIMO, Ethernet vert) sont coupées. Les cartes redémarrent : la connexion est coupée quelques secondes.'
    $Script:NetChecks.Single = New-Check 'Le Wi-Fi passe par un seul routeur ou point d''accès (pas de réseau maillé) : réduit les recherches d''un autre point d''accès' $false
    [void]$c.Body.Children.Add($Script:NetChecks.Single)
    $ns = New-Spec 'opt' 'Optimize-Network' 'Réseau' @{} 'Les cartes vont redémarrer. Une session distante sera coupée. Appliquer les changements ?' $Script:AfterChange
    $ns.AutoFn = { @{ 'UN SEUL routeur' = $(if ($Script:NetChecks.Single.IsChecked) { 'yes' } else { 'no' }); 'cartes réseau vont redémarrer' = 'yes' } }
    $nb = New-Btn 'Régler les cartes réseau' $ns -Primary
    $nb.HorizontalAlignment = 'Left'; $nb.Margin = '0,14,0,0'
    [void]$c.Body.Children.Add($nb)
    [void]$p.Children.Add($c.Card)

    [void](New-TweakCard $p 'Pile réseau' 'Ordre de préférence des protocoles.')

    $d = New-Card 'DNS chiffré : France et pays voisins' 'DNS over HTTPS en IPv4 et IPv6 : votre fournisseur d''accès ne voit plus les sites demandés. Fournisseurs européens sans conservation des requêtes, sans publicité.' 'DoH' 'a'
    $Script:DnsStrict = New-Check 'Mode strict : jamais de DNS en clair (si le fournisseur ne répond pas, plus d''Internet jusqu''au retour au DNS d''origine)' $false
    $Script:DnsStrict.Margin = '0,0,0,8'
    [void]$d.Body.Children.Add($Script:DnsStrict)
    $mkDns = {
        param([string]$Key, [string]$Title)
        $sp = New-Spec 'opt' ('Set-DnsPreset -Provider ' + $Key) $Title @{} '' $Script:AfterChange
        $sp.CodeFn = [scriptblock]::Create("'Set-DnsPreset -Provider $Key' + `$(if (`$Script:DnsStrict.IsChecked) { ' -Strict' } else { '' })")
        return $sp
    }
    Add-Row $d.Body 'DNS4ALL' 'SIDN (registre du .nl, Pays-Bas) · 194.0.5.3 · aucune donnée personnelle conservée · secours : FDN' 'Conseillé' 'g' @((New-Btn 'Appliquer' (& $mkDns 'dns4all' 'DNS DNS4ALL') -Primary))
    Add-Row $d.Body 'FDN' 'Association française (1992) · 80.67.169.12 · aucune journalisation, aucun filtrage' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'fdn' 'DNS FDN')))
    Add-Row $d.Body 'DNS4EU sans filtre' 'Projet de l''Union européenne · 86.54.11.100 · journaux anonymisés' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'dns4eu' 'DNS DNS4EU')))
    Add-Row $d.Body 'DNS4EU anti-pub' '86.54.11.13 · bloque publicités et sites dangereux · journaux anonymisés' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'dns4eunoads' 'DNS DNS4EU anti-pub')))
    Add-Row $d.Body 'Digitale Gesellschaft' 'Association suisse · 185.95.218.42 · aucune journalisation · toujours en mode strict (ne répond qu''en chiffré)' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'digitale' 'DNS Digitale Gesellschaft')))
    Add-Row $d.Body 'Revenir au DNS d''origine' 'Remet les serveurs DNS d''avant et retire le chiffrement ajouté.' '' 'n' @((New-Btn 'Revenir' (New-Spec 'opt' 'Restore-DnsOrigin' 'DNS d''origine' @{} '' $Script:AfterChange)))
    [void]$p.Children.Add($d.Card)

    $o = New-Card 'Autres DNS chiffrés' 'Grands fournisseurs hors d''Europe ou à filtrage : rapides, mais ils voient vos requêtes. Même chiffrement et même mode strict.' 'DoH' 'a'
    Add-Row $o.Body 'Cloudflare' '1.1.1.1 · très rapide · journaux effacés sous 24 h' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'cloudflare' 'DNS Cloudflare')))
    Add-Row $o.Body 'AdGuard' '94.140.14.14 · bloque aussi les publicités' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'adguard' 'DNS AdGuard')))
    Add-Row $o.Body 'Google' '8.8.8.8 · très rapide, mais Google voit vos requêtes' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'google' 'DNS Google')))
    Add-Row $o.Body 'OpenDNS' '208.67.222.222 · filtrage de base (Cisco)' '' 'n' @((New-Btn 'Appliquer' (& $mkDns 'opendns' 'DNS OpenDNS')))
    [void]$p.Children.Add($o.Card)
    $t = New-Text 'Contrôle : Paramètres > Réseau et Internet > votre connexion > Propriétés : les serveurs DNS doivent indiquer « Chiffré ». Tests de latence et de perte : Réparer > Dépannage et diagnostic.' 13 '#B3C2D3' 'Normal' -Wrap
    [void]$p.Children.Add($t)
}

# ---------------------------------------------------------------- Système
$Script:HibRadios = @()
$Script:SysChecks = @{}

function Show-StorageReport {
    param($Res)
    $Script:StorPanel.Children.Clear()
    if (-not $Res) { [void]$Script:StorPanel.Children.Add((New-Text 'Analyse impossible.' 13 '#FF8A80' 'Normal' -Wrap)); return }
    foreach ($d in @($Res.Disks)) {
        $ok = ([string]$d.Health -eq 'Healthy')
        $extra = @()
        if ($null -ne $d.Temp) { $extra += ("{0} °C" -f $d.Temp) }
        if ($null -ne $d.Wear) { $extra += ("usure {0} %" -f $d.Wear) }
        $line = "{0}  {1} · {2} · {3} Go · santé {4}{5}" -f $(if ($ok) { '✔' } else { '✖' }), $d.Name, $d.Kind, $d.SizeGB, $(if ($ok) { 'bonne' } else { [string]$d.Health }), $(if ($extra.Count) { ' · ' + ($extra -join ' · ') } else { '' })
        [void]$Script:StorPanel.Children.Add((New-Text $line 13 $(if ($ok) { '#C5C9D0' } else { '#FF8A80' }) 'Normal' -Wrap))
    }
    $vols = @($Res.Volumes | ForEach-Object { "{0}: {1} {2} Go ({3} % libre)" -f $_.Letter, $_.Fs, $_.SizeGB, $_.FreePct })
    if ($vols.Count) { $t = New-Text ('Volumes : ' + ($vols -join ' · ')) 12 '#B3C2D3' 'Normal' -Wrap; $t.Margin = '0,6,0,0'; [void]$Script:StorPanel.Children.Add($t) }
    $trim = $(if ($Res.Trim -eq $true) { 'actif' } elseif ($Res.Trim -eq $false) { 'COUPÉ' } else { 'inconnu' })
    $task = $(if ($Res.Task -eq $true) { 'active' } elseif ($Res.Task -eq $false) { 'DÉSACTIVÉE' } else { 'inconnue' })
    $t = New-Text ("TRIM : {0} · optimisation planifiée des lecteurs : {1}" -f $trim, $task) 12 '#B3C2D3' 'Normal' -Wrap; $t.Margin = '0,2,0,0'
    [void]$Script:StorPanel.Children.Add($t)
    if ($Res.Nvme) { Show-NvmeInfo $Res.Nvme }
    $notes = @($Res.Notes)
    if ($notes.Count -eq 0) { $t = New-Text '✔  Aucune anomalie détectée.' 13 '#7CE3A1' 'Normal' -Wrap; $t.Margin = '0,8,0,0'; [void]$Script:StorPanel.Children.Add($t) }
    foreach ($n in $notes) { $t = New-Text ('⚠  ' + [string]$n) 13 '#F5B94A' 'Normal' -Wrap; $t.Margin = '0,6,0,0'; [void]$Script:StorPanel.Children.Add($t) }
}

function Show-NvmeInfo {
    param($S)
    if (-not $S) { $Script:NvmeNote.Text = 'Vérification impossible.'; return }
    $drv = $(if ($S.NativeRunning -and $S.ScsiNvmeDisks -eq 0) { 'pile native nvmedisk.sys ACTIVE' }
        elseif ($S.NativeRunning) { "pile native active, mais $($S.ScsiNvmeDisks) disque(s) NVMe encore sur disk.sys" }
        else { 'pile SCSI standard (stornvme + disk.sys)' })
    $ctl = @($S.Controllers | ForEach-Object { "{0} [{1}]" -f $_.Name, $_.Service }) -join ' · '
    $txt = "État : {0}. Contrôleurs : {1}." -f $drv, $(if ($ctl) { $ctl } else { 'aucun NVMe' })
    if ($null -eq $S.BitLocker) { $txt += ' BitLocker non déterminé.' }
    elseif ($S.BitLocker) { $txt += ' BitLocker actif.' }
    else { $txt += ' Protection BitLocker inactive.' }
    if ($S.Reason) { $txt += ' ' + [string]$S.Reason }
    $Script:NvmeNote.Text = $txt
}

function Build-System {
    $p = New-Page 'sys' 'Stockage' 'SSD NVMe, SSD SATA, disques durs et USB. Lecture d''abord, puis réglages au choix : chacun mémorise sa valeur d''origine et s''annule depuis cette page ou le Journal.'

    $a = New-Card 'Vos disques' 'Type, santé, température, usure, TRIM, optimisation planifiée et pilote NVMe. Lecture seule.'
    $ab = New-Btn 'Analyser' (New-Spec 'opt' 'Get-StorageReport' 'Analyse du stockage' @{} '' { param($r) Show-StorageReport $r }) -Primary
    $ab.HorizontalAlignment = 'Left'; $ab.Margin = '0,10,0,6'
    [void]$a.Body.Children.Add($ab)
    $Script:StorPanel = New-Object Windows.Controls.StackPanel
    [void]$a.Body.Children.Add($Script:StorPanel)
    [void]$p.Children.Add($a.Card)

    $c = New-Card 'Entretien' 'Rétablit le TRIM s''il a été coupé (NTFS et ReFS) et réactive l''optimisation planifiée de Windows si elle a été désactivée. Rien d''autre n''est modifié.'
    $Script:SysChecks.Retrim = New-Check 'Optimiser maintenant chaque lecteur interne avec la bonne méthode (TRIM pour un SSD, défragmentation pour un disque dur, jamais l''inverse)' $false
    [void]$c.Body.Children.Add($Script:SysChecks.Retrim)
    $spec = New-Spec 'opt' 'Invoke-StorageMaintenance' 'Entretien du stockage' @{} '' $Script:AfterChange
    $spec.CodeFn = { 'Invoke-StorageMaintenance' + $(if ($Script:SysChecks.Retrim.IsChecked) { ' -OptimizeNow' } else { '' }) }
    $b = New-Btn 'Lancer l''entretien' $spec -Primary
    $b.HorizontalAlignment = 'Left'; $b.Margin = '0,14,0,0'
    [void]$c.Body.Children.Add($b)
    [void]$p.Children.Add($c.Card)

    $w = New-Card 'Économies d''énergie du stockage' 'Sur secteur seulement, dans le mode d''alimentation actif : la batterie d''un portable n''est pas touchée. Essais ciblés uniquement. Mesurez avant et après puis revenez au réglage initial en absence de bénéfice.' 'Facultatif' 'n'
    Add-Row $w.Body 'NVMe et PCI Express' 'Liaison PCI Express toujours active (ASPM coupé) : peut réduire les délais de réveil des SSD NVMe.' '' 'n' @((New-Btn 'Appliquer' (New-Spec 'opt' 'Set-StoragePower -Kind pcie' 'Stockage : liaison PCI Express active' @{} '' $Script:AfterChange)))
    Add-Row $w.Body 'SSD et disques SATA' 'Liaison SATA toujours active (HIPM/DIPM coupés) : peut réduire les saccades au réveil du lien. Sans effet s''il n''y a pas de disque SATA.' '' 'n' @((New-Btn 'Appliquer' (New-Spec 'opt' 'Set-StoragePower -Kind sata' 'Stockage : liaison SATA active' @{} '' $Script:AfterChange)))
    Add-Row $w.Body 'Disques durs' 'Les disques à plateaux ne s''arrêtent plus après inactivité : plus d''attente de redémarrage du disque. Sans effet s''il n''y a pas de disque dur.' '' 'n' @((New-Btn 'Appliquer' (New-Spec 'opt' 'Set-StoragePower -Kind hdd' 'Stockage : disques durs toujours prêts' @{} '' $Script:AfterChange)))
    Add-Row $w.Body 'Revenir aux valeurs d''origine' 'Annule tous les réglages de cette page (alimentation, TRIM ReFS, optimisation planifiée).' '' 'n' @((New-Btn 'Revenir' (New-Spec 'opt' 'Restore-StorageSettings' 'Stockage : valeurs d''origine' @{} '' $Script:AfterChange)))
    [void]$p.Children.Add($w.Card)

    $n = New-Card 'Pilote NVMe natif de Windows (nvmedisk.sys)' 'Diagnostic uniquement. La bascule et son annulation dédiée sont suspendues.' 'Expert' 'w'
    $Script:NvmeNote = New-Text 'Cliquez sur « Vérifier » pour afficher la configuration.' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:NvmeNote.Margin = '0,8,0,4'
    [void]$n.Body.Children.Add($Script:NvmeNote)
    $nb = New-Object Windows.Controls.WrapPanel
    $nb.Margin = '-8,4,0,0'
    [void]$nb.Children.Add((New-Btn 'Vérifier' (New-Spec 'opt' 'Show-NvmeState' 'Pilote NVMe : vérification' @{} '' { param($r) Show-NvmeInfo $r })))
    [void]$n.Body.Children.Add($nb)
    [void]$p.Children.Add($n.Card)

    # Nettoyage (déplacé depuis Réparer en 3.2)
    $ent = New-Card 'Nettoyage' 'Libérer de la place sans toucher aux fichiers personnels.'
    Add-Row $ent.Body 'Nettoyage' 'Uniquement les fichiers .tmp de plus de sept jours à la racine du dossier Temp de Windows.' '' 'n' @((New-Btn 'Nettoyer' (New-Spec 'maint' 'Invoke-Cleanup' 'Nettoyage' @{} 'Supprimer définitivement ces fichiers temporaires anciens ?')))
    $wo = New-Check 'Supprimer aussi l''ancienne installation de Windows (Windows.old) : retour à la version précédente impossible ensuite' $false
    $wo.Margin = '0,10,0,0'
    $woSpec = New-Spec 'tools' 'Invoke-DiskCleanup' 'Nettoyage de disque Windows'
    $woSpec.CodeFn = { if ($wo.IsChecked) { 'Invoke-DiskCleanup -WindowsOld' } else { 'Invoke-DiskCleanup' } }.GetNewClosure()
    $woSpec.ConfirmFn = { if ($wo.IsChecked) { 'Windows.old sera supprimé définitivement : vous ne pourrez plus revenir à la version précédente de Windows. Continuer ?' } else { '' } }.GetNewClosure()
    Add-Row $ent.Body 'Nettoyage de disque Windows' 'Outil officiel avec une sélection prudente (fichiers temporaires, caches, journaux). Téléchargements, corbeille et vidages mémoire ne sont jamais touchés. Une fenêtre de Windows s''ouvre pendant le nettoyage.' '' 'n' @((New-Btn 'Nettoyer' $woSpec))
    [void]$ent.Body.Children.Add($wo)
    Add-Row $ent.Body 'Caches des navigateurs' 'Edge, Chrome, Brave, Firefox : dossiers de cache uniquement. Historique, cookies et mots de passe conservés. Fermez les navigateurs avant.' '' 'n' @((New-Btn 'Vider' (New-Spec 'tools' 'Clear-BrowserCaches' 'Caches des navigateurs' @{} 'Les navigateurs ouverts doivent être fermés pour que leurs caches soient vidés. Continuer ?')))
    Add-Row $ent.Body 'Caches de shaders (jeux)' 'Utile après un changement de pilote graphique ou en cas de saccades et de plantages dans un jeu. Les caches DirectX, NVIDIA et AMD sont reconstruits au prochain lancement des jeux ; seuls des fichiers temporaires sont supprimés.' '' 'n' @((New-Btn 'Vider' (New-Spec 'tools' 'Clear-ShaderCache' 'Caches de shaders')))
    Add-Row $ent.Body 'Compte résiduel defaultuser0' 'Laissé par certaines installations de Windows. Supprime le compte seulement, jamais de dossier.' '' 'n' @((New-Btn 'Supprimer' (New-Spec 'tools' 'Remove-DefaultUser0' 'Compte defaultuser0' @{} 'Supprimer le compte utilisateur résiduel defaultuser0 ? Cette suppression ne peut pas être annulée par le Journal.')))
    [void]$p.Children.Add($ent.Card)

    $t = New-Text 'Volontairement absent : cache d''écriture forcé, vidage du cache désactivé, mode « meilleures performances » des clés USB et noms courts 8.3 : ces réglages font perdre des données au moindre débranchement ou coupure, ou cassent d''anciens logiciels.' 12.5 '#B3C2D3' 'Normal' -Wrap
    $t.Margin = '0,4,0,0'
    [void]$p.Children.Add($t)
}

function Build-Boot {
    $p = New-Page 'boot' 'Démarrage' 'Démarrage rapide, hibernation, et ce que Windows affiche au démarrage et lors d''un écran bleu. Chaque réglage mémorise sa valeur d''origine.'
    $c = New-Card 'Démarrage rapide et hibernation' 'Le démarrage rapide garde une partie de Windows en mémoire à l''arrêt : plus rapide, mais les pilotes ne sont pas rechargés et certains soucis persistent après un « arrêt ».'
    $opts = @(
        @('1', 'Désactiver le démarrage rapide seulement (arrêt complet, pilotes rechargés)'),
        @('2', 'Désactiver aussi l''hibernation (libère plusieurs Go : hiberfil.sys)'),
        @('3', 'Ne rien changer au démarrage rapide ni à l''hibernation'))
    $Script:HibRadios = @()
    foreach ($o in $opts) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.GroupName = 'hib'; $rb.Content = $o[1]; $rb.Tag = $o[0]; $rb.Margin = '0,4,0,4'
        $rb.Foreground = (Br '#C5C9D0'); $rb.IsChecked = ($o[0] -eq '3')
        [void]$c.Body.Children.Add($rb)
        $Script:HibRadios += $rb
    }
    $spec = New-Spec 'opt' 'Optimize-Storage' 'Démarrage rapide et hibernation' @{} '' $Script:AfterChange
    $spec.AutoFn = {
        $sel = $Script:HibRadios | Where-Object { $_.IsChecked } | Select-Object -First 1
        @{ 'ReTrim' = 'no'; '^\s*Choix' = $(if ($sel) { [string]$sel.Tag } else { '3' }) }
    }
    $b = New-Btn 'Appliquer' $spec -Primary
    $b.HorizontalAlignment = 'Left'; $b.Margin = '0,14,0,0'
    [void]$c.Body.Children.Add($b)
    [void]$p.Children.Add($c.Card)
    [void](New-TweakCard $p 'Démarrage et diagnostic' 'Affichage au démarrage, écran bleu et horloge matérielle.')
}

# ---------------------------------------------------------------- Affichage
$Script:MonPanel = $null
$Script:DistSlider = $null
$Script:DistLabel = $null
$Script:TextSlider = $null
$Script:TextLabel = $null

$Script:AnalyzeCode = @'
Initialize-DpiApi | Out-Null
$Script:DiagOverride = $Sync.Diag
$d = __DIST__
$list = @()
foreach ($m in @(Get-DisplayModel)) {
    $list += [pscustomobject]@{ Name = $m.Name; DevicePath = $m.DevicePath; Width = $m.Width; Height = $m.Height; DiagIn = $m.DiagIn; Ppi = $m.Ppi; Source = $m.Source; Suspect = $m.Suspect; CurPct = $m.CurPct; RecPct = $m.RecPct; MinPct = $m.MinPct; MaxPct = $m.MaxPct; Sug = (Get-SuggestedScale $m $d) }
}
$Sync.Result = $list
'@

$Script:ApplyScaleCode = @'
Initialize-DpiApi | Out-Null
$m = @(Get-DisplayModel) | Where-Object { $_.DevicePath -eq '__PATH__' } | Select-Object -First 1
if (-not $m) { Write-Log 'Écran introuvable.' 'ERROR' } else { [void](Set-MonitorScale $m __PCT__) }
'@

function Analyze-Monitors {
    $dist = [int]$Script:DistSlider.Value
    $code = $Script:AnalyzeCode.Replace('__DIST__', [string]$dist)
    Start-Run -Engine 'opt' -Code $code -Title '' -OnDone { param($res) Show-Monitors $res }
}

function Show-Monitors {
    param($List)
    $Script:MonPanel.Children.Clear()
    $items = @($List)
    if ($items.Count -eq 0 -or -not $items[0]) {
        [void]$Script:MonPanel.Children.Add((New-Text 'Aucun écran exploitable détecté, ou l''API d''échelle est indisponible (voir la console).' 13 '#F5B94A' 'Normal' -Wrap))
        return
    }
    $steps = @(100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500)
    foreach ($m in $items) {
        $c = New-Card ("{0}  ·  {1} × {2}" -f $m.Name, $m.Width, $m.Height) '' '' 'n' '0,0,0,16'
        if ($m.DiagIn -gt 0) {
            $info = "{0:N1} pouces ({1}) · {2:N0} PPI" -f $m.DiagIn, $m.Source, $m.Ppi
            $t = New-Text $info 15 '#63E6D1' 'Medium' -Font 'Consolas'
        } else {
            $t = New-Text 'Taille inconnue (pas d''EDID exploitable) : saisissez la diagonale ci-dessous.' 14 '#F5B94A' 'Normal' -Wrap
        }
        $t.Margin = '0,10,0,0'
        [void]$c.Body.Children.Add($t)
        if ($m.Suspect -and $m.DiagIn -gt 0 -and $m.Source -notmatch 'saisie') {
            $w = New-Text 'Taille EDID douteuse (arrondie ou ratio incohérent) : vérifiez la diagonale réelle ci-dessous.' 13 '#F5B94A' 'Normal' -Wrap
            $w.Margin = '0,4,0,0'
            [void]$c.Body.Children.Add($w)
        }
        $sub = "Échelle actuelle {0} %  ·  recommandée par Windows {1} %  ·  suggestion {2} % (à {3} cm)" -f $m.CurPct, $m.RecPct, $m.Sug, [int]$Script:DistSlider.Value
        $s = New-Text $sub 13 '#B3C2D3' 'Normal' -Wrap
        $s.Margin = '0,6,0,10'
        [void]$c.Body.Children.Add($s)
        $wrap = New-Object Windows.Controls.WrapPanel
        foreach ($pct in $steps) {
            if ($pct -lt $m.MinPct -or $pct -gt $m.MaxPct) { continue }
            $label = "$pct %"
            $notes = @()
            if ($pct -eq $m.CurPct) { $notes += 'actuel' }
            if ($pct -eq $m.RecPct) { $notes += 'Windows' }
            if ($pct -eq $m.Sug) { $notes += 'suggestion' }
            if ($notes.Count -gt 0) { $label = "$pct %  ·  " + ($notes -join ', ') }
            $code = $Script:ApplyScaleCode.Replace('__PATH__', ([string]$m.DevicePath -replace "(['\u2018\u2019\u201A\u201B])", '$1$1')).Replace('__PCT__', [string]$pct)
            $spec = New-Spec 'opt' $code ("Échelle {0} % sur {1}" -f $pct, $m.Name) @{} '' { param($r) Analyze-Monitors }
            $b = New-Btn $label $spec -Primary:($pct -eq $m.Sug)
            $b.Margin = '0,4,8,4'
            [void]$wrap.Children.Add($b)
        }
        [void]$c.Body.Children.Add($wrap)

        $diag = New-Object Windows.Controls.StackPanel
        $diag.Orientation = 'Horizontal'; $diag.Margin = '0,12,0,0'
        $diag.Children.Add((New-Text 'Diagonale réelle (pouces)' 13 '#C5C9D0')) | Out-Null
        $tb = New-Object Windows.Controls.TextBox
        $tb.Width = 70; $tb.Margin = '12,0,0,0'; $tb.Padding = '8,6'
        $tb.Background = (Br '#20374B'); $tb.Foreground = (Br '#ECEDEF'); $tb.CaretBrush = (Br '#ECEDEF'); $tb.BorderBrush = (Br '#40566C')
        $diag.Children.Add($tb) | Out-Null
        $spec2 = @{ Box = $tb; Path = [string]$m.DevicePath; Fn = {
            param($sp)
            $v = ([string]$sp.Box.Text) -replace ',', '.'
            $dd = 0.0
            if ([double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$dd) -and $dd -ge 10 -and $dd -le 100) {
                $Script:Sync.Diag[$sp.Path] = $dd
                Add-Console ("Diagonale fixée à {0} pouces pour le calcul (cette session)." -f $dd) 'Green'
                Analyze-Monitors
            } else {
                [void][Windows.MessageBox]::Show($Script:Window, 'Entrez une diagonale entre 10 et 100 pouces (ex : 27, 31.5, 42, 48).', 'BJMPC Toolbox', 'OK', 'Information')
            }
        } }
        $bd = New-Btn 'Recalculer' $spec2
        $diag.Children.Add($bd) | Out-Null
        [void]$c.Body.Children.Add($diag)
        [void]$Script:MonPanel.Children.Add($c.Card)
    }
}

function Build-Display {
    $p = New-Page 'display' 'Affichage et OLED' 'Taille de l''affichage calculée à partir des pixels par pouce réels de l''écran (Windows prend 96 PPI comme référence, soit 100 %), et protection des écrans OLED.'
    $c = New-Card 'Densité et échelle' 'Windows se base sur la taille physique lue dans l''EDID, souvent fausse sur les TV et certains OLED. Réglez la distance puis analysez.'
    $dRow = New-Object Windows.Controls.StackPanel
    $dRow.Orientation = 'Horizontal'; $dRow.Margin = '0,14,0,0'
    [void]$dRow.Children.Add((New-Text 'Distance yeux-écran' 14 '#C5C9D0'))
    $Script:DistSlider = New-Object Windows.Controls.Slider
    $Script:DistSlider.Minimum = 40; $Script:DistSlider.Maximum = 120; $Script:DistSlider.Value = 70
    $Script:DistSlider.Width = 240; $Script:DistSlider.Margin = '16,0,12,0'; $Script:DistSlider.IsSnapToTickEnabled = $true; $Script:DistSlider.TickFrequency = 1
    $Script:DistLabel = New-Text '70 cm' 14 '#ECEDEF' 'Medium' -Font 'Consolas'
    $Script:DistSlider.Add_ValueChanged({ param($s, $e) $Script:DistLabel.Text = ("{0} cm" -f [int]$s.Value) })
    [void]$dRow.Children.Add($Script:DistSlider); [void]$dRow.Children.Add($Script:DistLabel)
    [void]$c.Body.Children.Add($dRow)
    $ab = New-Btn 'Analyser les écrans' @{ Fn = { Analyze-Monitors } } -Primary
    $ab.HorizontalAlignment = 'Left'; $ab.Margin = '0,14,0,0'
    [void]$c.Body.Children.Add($ab)
    [void]$p.Children.Add($c.Card)
    $Script:MonPanel = New-Object Windows.Controls.StackPanel
    [void]$p.Children.Add($Script:MonPanel)

    $t = New-Card 'Taille du texte seule' 'Réglage fin de 100 à 225 % sans flouter les applications. Fermez puis rouvrez la session pour une prise en compte complète.'
    $tRow = New-Object Windows.Controls.StackPanel
    $tRow.Orientation = 'Horizontal'; $tRow.Margin = '0,14,0,0'
    $Script:TextSlider = New-Object Windows.Controls.Slider
    $Script:TextSlider.Minimum = 100; $Script:TextSlider.Maximum = 225; $Script:TextSlider.Value = 100
    $Script:TextSlider.Width = 260; $Script:TextSlider.IsSnapToTickEnabled = $true; $Script:TextSlider.TickFrequency = 5; $Script:TextSlider.Margin = '0,0,12,0'
    $Script:TextLabel = New-Text '100 %' 14 '#ECEDEF' 'Medium' -Font 'Consolas'
    $Script:TextSlider.Add_ValueChanged({ param($s, $e) $Script:TextLabel.Text = ("{0} %" -f [int]$s.Value) })
    [void]$tRow.Children.Add($Script:TextSlider); [void]$tRow.Children.Add($Script:TextLabel)
    $tspec = New-Spec 'opt' '' 'Taille du texte'
    $tspec.CodeFn = { "Set-Reg 'HKCU:\Software\Microsoft\Accessibility' 'TextScaleFactor' {0}" -f [int]$Script:TextSlider.Value }
    [void]$tRow.Children.Add((New-Btn 'Appliquer' $tspec))
    [void]$t.Body.Children.Add($tRow)
    [void]$p.Children.Add($t.Card)
    try {
        $cur = (Get-ItemProperty 'HKCU:\Software\Microsoft\Accessibility' -Name TextScaleFactor -ErrorAction Stop).TextScaleFactor
        if ($cur -ge 100 -and $cur -le 225) { $Script:TextSlider.Value = $cur }
    } catch {}

    $o = New-Card 'Protection OLED' 'Seulement pour un écran OLED : mode sombre et extinction de l''écran après 10 minutes. Rappelle aussi les réglages à faire à la main (barre des tâches masquée, rafraîchissement et décalage des pixels dans le menu de l''écran).' 'Écran OLED' 'n'
    Add-Row $o.Body 'Appliquer la protection OLED' '' '' 'n' @((New-Btn 'Appliquer' (New-Spec 'opt' 'Set-OledCare' 'Protection OLED' @{} '' $Script:AfterChange) -Primary))
    [void]$p.Children.Add($o.Card)
}

# ---------------------------------------------------------------- Journal et annulation
$Script:JournalPanel = $null
$Script:JournalChecks = @()
$Script:RestorePanel = $null
$Script:TypeLabels = @{
    reg = 'Registre'; svc = 'Services'; task = 'Tâches planifiées'; adv = 'Carte réseau (propriétés)'; nicpm = 'Carte réseau (énergie)'
    rsc = 'Carte réseau (RSC)'; dns = 'DNS'; power = 'Plan d''alimentation'; fsutil = 'Système de fichiers'; hib = 'Hibernation'
    mma = 'Compression mémoire'; dpi = 'Échelle d''affichage'
    regkey = 'Clés de registre créées'; feature = 'Fonctionnalités Windows'; cap = 'Capacités Windows'
}

function Load-Journal {
    if (-not $Script:JournalPanel) { return }
    $Script:JournalPanel.Children.Clear()
    $Script:JournalChecks = @()
    $recs = @()
    try {
        if (Test-Path $Script:StateFile) {
            $raw = Get-Content $Script:StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $recs = @($raw | Where-Object { $_ -and $_.Key })
        }
    } catch {}
    if ($recs.Count -eq 0) {
        [void]$Script:JournalPanel.Children.Add((New-Text 'Aucune modification enregistrée : il n''y a rien à annuler.' 14 '#B3C2D3' 'Normal' -Wrap))
        return
    }
    foreach ($g in ($recs | Group-Object Type | Sort-Object Name)) {
        $label = if ($Script:TypeLabels.ContainsKey([string]$g.Name)) { $Script:TypeLabels[[string]$g.Name] } else { [string]$g.Name }
        $row = New-Object Windows.Controls.DockPanel
        $row.Margin = '0,8,0,0'
        $cb = New-Object Windows.Controls.CheckBox
        $cb.IsChecked = $true; $cb.Tag = [string]$g.Name; $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,0,12,0'
        [void]$row.Children.Add($cb)
        $cnt = New-Text ("{0} valeur(s)" -f $g.Count) 13 '#B3C2D3' 'Normal' -Font 'Consolas'
        [Windows.Controls.DockPanel]::SetDock($cnt, 'Right')
        [void]$row.Children.Add($cnt)
        [void]$row.Children.Add((New-Text $label 14 '#ECEDEF' 'Medium'))
        [void]$Script:JournalPanel.Children.Add($row)
        $Script:JournalChecks += $cb
    }
}

$Script:RevertCode = @'
Import-Orig
$types = @(__TYPES__)
$recs = @($Script:Orig.Values | Where-Object { $types -contains [string]$_.Type })
if ($recs.Count -eq 0) { Write-Log 'Rien à annuler pour cette sélection.' 'WARN' }
else {
    [array]::Reverse($recs)
    $failed = 0
    foreach ($r in $recs) {
        try { Restore-Record $r } catch { $failed++; continue }
        $Script:Orig.Remove($r.Key)
        Save-Orig
    }
    $Script:RebootNeeded = $true
    Write-Log ("Annulations effectuées : {0}. À réessayer : {1}." -f ($recs.Count - $failed), $failed) $(if ($failed) { 'ERROR' } else { 'OK' })
}
'@

$Script:RestoreListCode = @'
$out = @()
try {
    $out = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object CreationTime -Descending | Select-Object -First 6 | ForEach-Object {
        [pscustomobject]@{ Name = $_.Description; Date = [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime) }
    })
} catch {}
$Sync.Result = $out
'@

function Load-RestorePoints {
    Start-Run -Engine 'none' -Code $Script:RestoreListCode -Title '' -OnDone {
        param($res)
        $Script:RestorePanel.Children.Clear()
        $items = @($res | Where-Object { $_ })
        if ($items.Count -eq 0) {
            [void]$Script:RestorePanel.Children.Add((New-Text 'Aucun point de restauration trouvé (ou la protection du système est désactivée).' 13 '#B3C2D3' 'Normal' -Wrap))
            return
        }
        foreach ($it in $items) {
            $sp = New-Object Windows.Controls.StackPanel
            $sp.Margin = '0,8,0,0'
            [void]$sp.Children.Add((New-Text ([string]$it.Name) 14 '#ECEDEF' 'Medium'))
            [void]$sp.Children.Add((New-Text (([datetime]$it.Date).ToString('dd/MM/yyyy HH:mm')) 12 '#B3C2D3'))
            [void]$Script:RestorePanel.Children.Add($sp)
        }
    }
}

$Script:DefChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:DefHeaders = @{}
$Script:DefCols = @(3.4, 1.7, 1.7)
$Script:DefPanel = $null
$Script:DefSummary = $null

function Update-DefaultsHeaders {
    # Case d'en-tête de catégorie : cochée si tout est coché, vide si rien, indéterminée sinon.
    foreach ($k in @($Script:DefHeaders.Keys)) {
        $mine = @($Script:DefChecks | Where-Object { $_.Cat -eq $k })
        if ($mine.Count -eq 0) { continue }
        $on = @($mine | Where-Object { $_.Check.IsChecked }).Count
        $h = $Script:DefHeaders[$k]
        if ($on -eq 0) { $h.IsChecked = $false } elseif ($on -eq $mine.Count) { $h.IsChecked = $true } else { $h.IsChecked = $null }
    }
}

function Show-DefaultsRows {
    param($Res)
    if (-not $Script:DefPanel) { return }
    $Script:DefPanel.Children.Clear(); $Script:DefChecks.Clear(); $Script:DefHeaders = @{}
    $rows = @($Res | Where-Object { $_ -and $_.Id })
    if ($rows.Count -eq 0) {
        $Script:DefSummary.Text = 'Aucun écart : pour les réglages connus, ce PC est déjà aux valeurs par défaut de Windows 11.'
        return
    }
    $Script:DefSummary.Text = ('{0} réglage(s) diffèrent de Windows 11. Cochez uniquement les écarts à corriger, puis « Rétablir les réglages cochés ».' -f $rows.Count)
    foreach ($g in ($rows | Group-Object Cat)) {
        $first = $g.Group | Select-Object -First 1
        $hc = New-Object Windows.Controls.CheckBox
        $hc.IsThreeState = $true; $hc.Tag = [string]$g.Name; $hc.IsChecked = $false
        $hc.Add_Click({ param($s, $e)
            try {
                $v = [bool]$s.IsChecked
                foreach ($x in @($Script:DefChecks | Where-Object { $_.Cat -eq [string]$s.Tag })) { $x.Check.IsChecked = $v }
                $s.IsChecked = $v
            } catch { Add-Console ('  [!]   ' + $_.Exception.Message) 'Yellow' }
        })
        $Script:DefHeaders[[string]$g.Name] = $hc
        $head = New-TableRow $Script:DefCols @(@{ T = ('{0}  ({1})' -f $first.CatName, $g.Count); C = '#63E6D1'; W = 'SemiBold' }, '', '') $hc
        $head.Margin = '0,10,0,0'
        [void]$Script:DefPanel.Children.Add($head)
        foreach ($r in $g.Group) {
            $cb = New-Check '' $false
            $cb.Tag = [string]$r.Id
            $cb.Add_Click({ try { Update-DefaultsHeaders } catch {} })
            $cells = @(
                @{ T = [string]$r.Label; C = '#ECEDEF'; Tip = ([string]$r.Tip -replace '\|', '\') },
                @{ T = [string]$r.Def; C = '#7CE3A1'; W = 'SemiBold' },
                @{ T = [string]$r.Cur; C = '#F5B94A' }
            )
            [void]$Script:DefPanel.Children.Add((New-TableRow $Script:DefCols $cells $cb))
            [void]$Script:DefChecks.Add([pscustomobject]@{ Check = $cb; Cat = [string]$g.Name })
        }
    }
    Update-DefaultsHeaders
}

function Build-Registry {
    # Sous-partie de « Réparer Windows » (plus d'onglet séparé)
    $p = $Script:Pages['maint'].Content
    $rh = New-Text 'Registre' 22 '#ECEDEF' 'SemiBold'
    $rh.Margin = '0,26,0,0'
    [void]$p.Children.Add($rh)
    $rs = New-Text 'Remettre le registre et les services aux valeurs standard de Windows 11 : utile après un logiciel d''optimisation, un « debloater » ou un réglage oublié. La comparaison ne modifie rien ; le rétablissement s''annule.' 13.5 '#B3C2D3' 'Normal' -Wrap
    $rs.Margin = '0,4,0,16'
    [void]$p.Children.Add($rs)
    # ---- Retour aux valeurs par défaut de Windows 11
    $d = New-Card 'Comparer les réglages Windows 11' 'Référence indicative. Les valeurs dépendent de la version, de l''édition et des stratégies de gestion. Rien n''est présélectionné.' 'Expert' 'w'
    $dc = New-Spec 'tools' 'Get-Win11DefaultsState' 'Comparaison avec Windows 11'
    $dc.OnDone = { param($r) Show-DefaultsRows $r }
    $dr = New-Spec 'tools' '' 'Rétablissement des valeurs par défaut Windows 11'
    $dr.CodeFn = {
        $ids = @($Script:DefChecks | Where-Object { $_.Check.IsChecked } | ForEach-Object { "'" + ([string]$_.Check.Tag -replace '[^A-Za-z0-9_:{}\-\.]', '') + "'" })
        if ($ids.Count -eq 0) { return '' }
        return ('Restore-Win11Defaults -Ids @(' + ($ids -join ',') + ')')
    }
    $dr.ConfirmFn = {
        $n = @($Script:DefChecks | Where-Object { $_.Check.IsChecked }).Count
        "Rétablir {0} réglage(s) aux valeurs par défaut de Windows 11 ? Un point de restauration est créé et les valeurs actuelles sont enregistrées (annulation possible depuis cette carte). Un redémarrage est conseillé ensuite." -f $n
    }
    $dr.OnDone = { param($r) $Script:DefPanel.Children.Clear(); $Script:DefChecks.Clear(); $Script:DefSummary.Text = 'Terminé. Cliquez sur « Comparer avec Windows 11 » pour vérifier ce qui reste (redémarrez d''abord si possible).' }
    $du = New-Spec 'tools' 'Undo-Win11Defaults' 'Annulation du rétablissement Windows 11' @{} 'Remettre les valeurs telles qu''elles étaient avant le dernier rétablissement ?' { param($r) $Script:DefPanel.Children.Clear(); $Script:DefChecks.Clear(); $Script:DefSummary.Text = 'Valeurs d''avant remises. Comparez de nouveau si besoin.' }
    $dbar = New-Object Windows.Controls.WrapPanel
    $dbar.Margin = '0,14,0,0'
    $db1 = New-Btn 'Comparer avec Windows 11' $dc -Primary; $db1.Margin = '0,4,0,4'
    [void]$dbar.Children.Add($db1)
    [void]$dbar.Children.Add((New-Btn 'Rétablir les réglages cochés' $dr -Primary))
    $dNone = New-Object Windows.Controls.Button
    $dNone.Content = 'Tout décocher'; $dNone.Style = $Script:Window.FindResource('Btn'); $dNone.Margin = '8,4,0,4'
    $dNone.Add_Click({ foreach ($x in $Script:DefChecks.ToArray()) { $x.Check.IsChecked = $false }; Update-DefaultsHeaders })
    [void]$dbar.Children.Add($dNone)
    [void]$dbar.Children.Add((New-Btn 'Annuler le dernier rétablissement' $du))
    [void]$d.Body.Children.Add($dbar)
    $Script:DefSummary = New-Text 'Cliquez sur « Comparer avec Windows 11 » : la comparaison ne modifie rien.' 13 '#63E6D1' 'Medium' -Wrap
    $Script:DefSummary.Margin = '0,12,0,8'
    [void]$d.Body.Children.Add($Script:DefSummary)
    $dh = New-TableRow $Script:DefCols @('Réglage', 'Valeur par défaut', 'Valeur actuelle') -Header
    $dh.Margin = '0,0,18,0'
    [void]$d.Body.Children.Add($dh)
    $Script:DefPanel = New-Object Windows.Controls.StackPanel
    [void]$d.Body.Children.Add((New-ScrollList $Script:DefPanel 420))
    $dn = New-Text 'Une différence peut être intentionnelle. Vérifiez les stratégies de domaine et les besoins du client avant de modifier une valeur.' 13 '#F5B94A' 'Normal' -Wrap
    $dn.Margin = '0,8,0,0'
    [void]$d.Body.Children.Add($dn)
    [void]$p.Children.Add($d.Card)
}

function Build-Photos {
    $p = New-Page 'photos' 'Doublons de photos' 'Retrouve les photos en double sur ce PC ou un disque externe, en comparant leur contenu, jamais leur seul nom, leur taille ou leur date. Les doublons choisis sont mis de côté, jamais supprimés, et peuvent être remis en place.'
    # Doublons de photos : contenu identique (octet par octet), ou en option même image (pixels identiques)
    $dc2 = New-Card 'Doublons de photos' 'Deux photos ne sont regroupées que si leur contenu est identique : même empreinte SHA-256 puis comparaison octet par octet. Le nom, la date ou la taille ne suffisent jamais : deux photos de même taille et de même date mais différentes ne sont pas confondues. Rien n''est supprimé : les doublons choisis sont déplacés dans un dossier « BJMPC-Doublons » sur le même disque, et l''opération s''annule.' 'Modifie les fichiers' 'w'
    [void]$dc2.Body.Children.Add((New-Text 'Où chercher (dossiers de la personne connectée)' 13 '#C5C9D0' 'Normal'))
    $dw = New-Object Windows.Controls.WrapPanel
    $dw.Margin = '0,2,0,4'
    $Script:DupKnown = @()
    foreach ($kd in @(@('Pictures', 'Images', $true), @('Desktop', 'Bureau', $false), @('Documents', 'Documents', $false), @('Downloads', 'Téléchargements', $false))) {
        $cb = New-Check ([string]$kd[1]) ([bool]$kd[2])
        $cb.Tag = [string]$kd[0]; $cb.Margin = '0,6,24,0'
        [void]$dw.Children.Add($cb)
        $Script:DupKnown += $cb
    }
    [void]$dc2.Body.Children.Add($dw)
    $Script:DupExtra = New-Object 'System.Collections.Generic.List[string]'
    $Script:DupExtraText = New-Text 'Autres dossiers : aucun' 12.5 '#B3C2D3' 'Normal' -Wrap
    [void]$dc2.Body.Children.Add($Script:DupExtraText)
    $dxr = New-Object Windows.Controls.WrapPanel
    $dxr.Margin = '0,4,0,0'
    [void]$dxr.Children.Add((New-Btn 'Ajouter un dossier…' @{ Fn = {
                try {
                    Add-Type -AssemblyName System.Windows.Forms
                    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
                    $dlg.Description = 'Dossier où chercher des photos en double (disque externe, autre dossier…)'
                    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $dlg.SelectedPath) {
                        if (-not $Script:DupExtra.Contains([string]$dlg.SelectedPath)) { $Script:DupExtra.Add([string]$dlg.SelectedPath) }
                        $Script:DupExtraText.Text = 'Autres dossiers : ' + ($Script:DupExtra -join '  ·  ')
                    }
                } catch { Add-Console ('  [!]   ' + $_.Exception.Message) 'Yellow' }
            } }))
    [void]$dxr.Children.Add((New-Btn 'Vider la liste' @{ Fn = { $Script:DupExtra.Clear(); $Script:DupExtraText.Text = 'Autres dossiers : aucun' } }))
    [void]$dc2.Body.Children.Add($dxr)
    $Script:DupPixels = New-Check 'Chercher aussi la même image avec des métadonnées différentes (date, GPS, logiciel) : pixels comparés un à un, plus lent' $false
    [void]$dc2.Body.Children.Add($Script:DupPixels)
    $dsa = New-Spec 'tools' '' 'Recherche des doublons de photos' @{} '' { param($r) Show-DuplicatePhotos $r }
    $dsa.CodeFn = {
        $k = @($Script:DupKnown | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace '[^A-Za-z]', '') + "'" })
        $f = @($Script:DupExtra | ForEach-Object { ConvertTo-PsLiteral ([string]$_) })
        if (($k.Count + $f.Count) -eq 0) { Add-Console 'Doublons : cochez au moins un dossier ou ajoutez-en un.' 'Yellow'; return '' }
        return ('Find-DuplicatePhotos -Known @(' + ($k -join ',') + ') -Folders @(' + ($f -join ',') + ') -Pixels $' + ([bool]$Script:DupPixels.IsChecked).ToString().ToLower())
    }
    $dsm = New-Spec 'tools' '' 'Mise de côté des doublons de photos'
    $dsm.CodeFn = {
        $pairs = @(); $bad = 0
        foreach ($grp in @($Script:DupChecks | Group-Object { $_.Group })) {
            $keep = @($grp.Group | Where-Object { -not $_.Checked }) | Select-Object -First 1
            $dups = @($grp.Group | Where-Object { $_.Checked })
            if ($dups.Count -eq 0) { continue }
            if (-not $keep) { $bad++; continue }
            foreach ($d in $dups) { $pairs += (ConvertTo-PsLiteral ('{0}|{1}|{2}' -f $d.Kind, $d.Path, $keep.Path)) }
        }
        if ($bad -gt 0) { Add-Console ("Doublons : {0} groupe(s) entièrement coché(s). Laissez au moins une photo non cochée par groupe." -f $bad) 'Yellow'; return '' }
        if ($pairs.Count -eq 0) { Add-Console 'Doublons : aucune photo cochée.' 'Yellow'; return '' }
        return ('Move-DuplicatePhotos -Pairs @(' + ($pairs -join ',') + ')')
    }
    $dsm.ConfirmFn = { "Mettre de côté {0} photo(s) en double ? Elles sont déplacées dans « BJMPC-Doublons » sur leur disque (rien n'est supprimé). Chaque photo est revérifiée juste avant ; l'opération s'annule avec « Remettre les photos en place »." -f @($Script:DupChecks | Where-Object { $_.Checked }).Count }
    $dsm.OnDone = { param($r) $Script:DupPanel.Children.Clear(); $Script:DupChecks.Clear(); $Script:DupGroups = @(); $Script:DupNav.Visibility = 'Collapsed'; $Script:DupNote.Text = 'Terminé. Relancez la recherche pour actualiser.'; try { Refresh-DuplicateSessions } catch {} }
    $dbar2 = New-Object Windows.Controls.WrapPanel
    $dbar2.Margin = '0,14,0,8'
    $d1 = New-Btn 'Chercher les doublons' $dsa -Primary; $d1.Margin = '0,4,0,4'
    [void]$dbar2.Children.Add($d1)
    [void]$dbar2.Children.Add((New-Btn 'Mettre de côté la sélection' $dsm -Primary))
    [void]$dbar2.Children.Add((New-Btn 'Tout décocher' @{ Fn = { foreach ($x in $Script:DupChecks.ToArray()) { $x.Checked = $false }; Show-DupPage $Script:DupPageIndex } }))
    [void]$dc2.Body.Children.Add($dbar2)
    $Script:DupNote = New-Text '' 13 '#C9A227' 'Normal' -Wrap
    $Script:DupNote.Margin = '0,0,0,8'
    [void]$dc2.Body.Children.Add($Script:DupNote)
    [void]$dc2.Body.Children.Add((New-Text 'Cochée = mise de côté. Vert = proposée à garder. « Garder celle-ci » coche les autres photos du groupe. Double-clic sur un aperçu : ouvre la photo.' 12 '#B3C2D3' 'Normal' -Wrap))
    $Script:DupNav = New-Object Windows.Controls.WrapPanel
    $Script:DupNav.Margin = '0,10,0,6'; $Script:DupNav.Visibility = 'Collapsed'
    [void]$Script:DupNav.Children.Add((New-Btn '◀ Groupes précédents' @{ Fn = { Show-DupPage ($Script:DupPageIndex - 1) } }))
    $Script:DupNavText = New-Text '' 13 '#C5C9D0' 'Medium'
    $Script:DupNavText.VerticalAlignment = 'Center'; $Script:DupNavText.Margin = '12,0,12,0'
    [void]$Script:DupNav.Children.Add($Script:DupNavText)
    [void]$Script:DupNav.Children.Add((New-Btn 'Groupes suivants ▶' @{ Fn = { Show-DupPage ($Script:DupPageIndex + 1) } }))
    [void]$dc2.Body.Children.Add($Script:DupNav)
    $Script:DupPanel = New-Object Windows.Controls.StackPanel
    [void]$dc2.Body.Children.Add($Script:DupPanel)
    $Script:DupSessionBox = New-Object Windows.Controls.ComboBox
    $Script:DupSessionBox.MinWidth = 340; $Script:DupSessionBox.Padding = '8,4'; $Script:DupSessionBox.Margin = '0,0,8,0'
    $dsr = New-Spec 'tools' '' 'Remise en place des photos'
    $dsr.CodeFn = {
        $i = $Script:DupSessionBox.SelectedItem
        if (-not $i -or -not $i.Tag) { Add-Console 'Aucune mise de côté sélectionnée.' 'Yellow'; return '' }
        $n = [string]$i.Tag
        if ($n -notmatch '^\d{8}_\d{6}$') { return '' }
        return ("Restore-DuplicatePhotos -Session '" + $n + "'")
    }
    $dsr.ConfirmFn = { 'Remettre à leur place les photos de cette mise de côté ? Une photo revenue entre-temps au même endroit n''est jamais écrasée.' }
    $dsr.OnDone = { param($r) try { Refresh-DuplicateSessions } catch {} }
    $drow2 = New-Object Windows.Controls.StackPanel
    $drow2.Orientation = 'Horizontal'; $drow2.Margin = '0,12,0,0'
    [void]$drow2.Children.Add($Script:DupSessionBox)
    [void]$drow2.Children.Add((New-Btn 'Remettre les photos en place' $dsr))
    [void]$dc2.Body.Children.Add($drow2)
    Refresh-DuplicateSessions
    [void]$p.Children.Add($dc2.Card)
}

function Build-History {
    $p = New-Page 'history' 'Historique' 'Tout ce que la Toolbox a fait sur ce PC et qui peut être annulé, au même endroit : retour aux valeurs de Windows 11, pilotes, imprimantes, doublons de photos et réglages. Le plus récent en premier.'
    $c = New-Card 'Actions annulables' 'Chaque ligne s''annule séparément. Les réglages de la Toolbox (registre, services) s''annulent un par un, ou tous ensemble, dans le Journal.'
    $bar = New-Object Windows.Controls.WrapPanel
    $bar.Margin = '0,10,0,8'
    [void]$bar.Children.Add((New-Btn 'Actualiser' @{ Fn = { Refresh-History } }))
    [void]$bar.Children.Add((New-Btn 'Ouvrir les journaux (C:\BJMPC-Logs)' @{ Fn = { try { if (Test-Path -LiteralPath $Script:LogDir) { Start-Process explorer.exe ('"' + $Script:LogDir + '"') } } catch {} } }))
    [void]$c.Body.Children.Add($bar)
    $Script:HistPanel = New-Object Windows.Controls.StackPanel
    [void]$Script:HistPanel.Children.Add((New-Text 'Lecture de l''historique…' 13 '#B3C2D3'))
    [void]$c.Body.Children.Add($Script:HistPanel)
    [void]$p.Children.Add($c.Card)
}

function Refresh-History {
    if ($Script:EngineError -or $Script:Run -or -not $Script:HistPanel) { return }
    Start-Run -Engine 'tools' -Code 'Get-UndoHistory' -Title '' -OnDone { param($r) Show-History $r }
}

function Show-History {
    param($Res)
    $Script:HistPanel.Children.Clear()
    $rows = @(); if ($Res -and $Res.Rows) { $rows = @($Res.Rows | Where-Object { $_ }) }
    if ($rows.Count -eq 0) { [void]$Script:HistPanel.Children.Add((New-Text 'Aucune action à annuler sur ce PC.' 13 '#7CE3A1' 'Normal' -Wrap)); return }
    foreach ($r in $rows) {
        $when = ''; try { $when = ([datetime]$r.Date).ToString('dd/MM/yyyy HH:mm') } catch {}
        if ([string]$r.Kind -eq 'journal' -or -not [string]$r.Code) { $btn = New-Btn 'Ouvrir le Journal' @{ Fn = { Open-Page 'journal' } } }
        else {
            $spec = New-Spec 'tools' ([string]$r.Code) ('Annulation : ' + [string]$r.Label) @{} ("Annuler « {0} » du {1} ?`n{2}." -f [string]$r.Label, $when, [string]$r.Detail) { param($x) Refresh-History }
            $btn = New-Btn 'Annuler' $spec
        }
        Add-Row $Script:HistPanel ('{0}  ·  {1}' -f $when, [string]$r.Label) ([string]$r.Detail) '' 'n' @($btn)
    }
}

function Build-Journal {
    $p = New-Page 'journal' 'Restauration' 'Revenir en arrière : annuler ce que la Toolbox a modifié, ou utiliser un point de restauration. Le retour aux valeurs standard de Windows 11 est dans Réparer > Réparer Windows > Registre.'
    $c = New-Card 'Journal : annuler les modifications de la Toolbox' 'Chaque modification a gardé sa valeur d''origine. Cochez les catégories à annuler ; les valeurs sont restaurées dans l''ordre inverse des modifications.'
    $Script:JournalPanel = New-Object Windows.Controls.StackPanel
    $Script:JournalPanel.Margin = '0,10,0,0'
    [void]$c.Body.Children.Add($Script:JournalPanel)
    $bar = New-Object Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'; $bar.Margin = '0,16,0,0'
    $selSpec = New-Spec 'opt' '' 'Annulation de la sélection' @{} 'Annuler les modifications des catégories cochées ?' { param($r) Load-Journal; Refresh-Dashboard }
    $selSpec.CodeFn = {
        $types = @($Script:JournalChecks | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace "(['\u2018\u2019\u201A\u201B])", '$1$1') + "'" })
        $Script:RevertCode.Replace('__TYPES__', ($types -join ','))
    }
    $b1 = New-Btn 'Annuler la sélection' $selSpec -Primary; $b1.Margin = '0,0,0,0'
    [void]$bar.Children.Add($b1)
    [void]$bar.Children.Add((New-Btn 'Tout annuler' (New-Spec 'opt' 'Restore-All' 'Retour à l''état d''origine' @{} '' { param($r) Load-Journal; Refresh-Dashboard })))
    [void]$bar.Children.Add((New-Btn 'Actualiser' @{ Fn = { Load-Journal } }))
    [void]$c.Body.Children.Add($bar)
    [void]$p.Children.Add($c.Card)


    $r = New-Card 'Points de restauration' 'Les 6 plus récents.'
    $Script:RestorePanel = New-Object Windows.Controls.StackPanel
    $Script:RestorePanel.Margin = '0,6,0,0'
    [void]$r.Body.Children.Add($Script:RestorePanel)
    $rb = New-Object Windows.Controls.StackPanel
    $rb.Orientation = 'Horizontal'; $rb.Margin = '0,14,0,0'
    $cr = New-Btn 'Créer un point de restauration' (New-Spec 'opt' 'New-RestorePoint' 'Point de restauration' @{} '' { param($x) Load-RestorePoints })
    $cr.Margin = '0,0,0,0'
    [void]$rb.Children.Add($cr)
    [void]$rb.Children.Add((New-Btn 'Actualiser' @{ Fn = { Load-RestorePoints } }))
    [void]$rb.Children.Add((New-Btn 'Ouvrir la restauration du système' @{ Fn = { try { Start-Process rstrui.exe } catch {} } }))
    [void]$r.Body.Children.Add($rb)
    [void]$p.Children.Add($r.Card)
}

#endregion
# ================================================================ RÉPARATION GUIDÉE PAR L'OBSERVATEUR D'ÉVÉNEMENTS
#region Événements

$Script:Evt = @{
    Rows        = (New-Object 'System.Collections.Generic.List[object]')   # cases à cocher des constats réparables
    Analyzed    = $false
    LiveCount   = 0
}
$Script:EvtWatch = $null
# Réponses préparées aux deux questions des réparations lourdes : DISM répare, CHKDSK fait l'analyse en ligne.
$Script:EvtAuto = @{ 'RestoreHealth' = 'yes'; '^\s*Choix' = '1' }

function New-EventRow {
    # Une ligne de constat : case à cocher (si réparable), titre, explication, réparation ou conseil.
    param($F, [switch]$Live)
    $bd = New-Object Windows.Controls.Border
    $bd.BorderBrush = (Br '#1A1D22'); $bd.BorderThickness = '0,0,0,1'; $bd.Padding = '0,10'
    $bd.Background = [Windows.Media.Brushes]::Transparent
    if ($F.Sample) {
        $tip = New-Text ("Message de Windows :`n" + [string]$F.Sample) 12 '#111111' 'Normal' -Wrap
        $tip.MaxWidth = 620
        $bd.ToolTip = $tip
        [Windows.Controls.ToolTipService]::SetShowDuration($bd, 60000)
    }
    $g = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = [Windows.GridLength]::new(30)
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::new(1, 'Star')
    [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add($c1)
    $cb = $null
    $fixable = ([string]$F.Kind -eq 'fix')
    if ($fixable -and -not $Live) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.IsChecked = $false; $cb.Tag = $F; $cb.VerticalAlignment = 'Top'; $cb.Margin = '0,3,0,0'
        [void]$g.Children.Add($cb)
    } else {
        $dot = New-Object Windows.Shapes.Ellipse
        $dot.Width = 8; $dot.Height = 8; $dot.VerticalAlignment = 'Top'; $dot.HorizontalAlignment = 'Left'; $dot.Margin = '4,7,0,0'
        $dot.Fill = (Br $(switch ([string]$F.Kind) { 'fix' { '#63E6D1' } 'advice' { if ([int]$F.Sev -ge 3) { '#FF7B7B' } else { '#F5B94A' } } 'noise' { '#4A505B' } default { '#B3C2D3' } }))
        [void]$g.Children.Add($dot)
    }
    $sp = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $head = New-Object Windows.Controls.WrapPanel
    $title = [string]$F.Title
    if ($Live) { $title = ([datetime]$F.Last).ToString('HH:mm:ss') + '   ' + $title }
    [void]$head.Children.Add((New-Text $title 14 $(if ([string]$F.Kind -eq 'noise') { '#B3C2D3' } else { '#ECEDEF' }) 'Medium' -Wrap))
    if ([int]$F.Count -gt 1) { [void]$head.Children.Add((New-Tag ("{0} fois" -f $F.Count) 'n')) }
    if ([int]$F.Sev -ge 3) { [void]$head.Children.Add((New-Tag 'Important' 'r')) }
    if ($fixable -and -not $F.Safe -and -not $Live) { [void]$head.Children.Add((New-Tag 'Réparation lourde : à cocher vous-même' 'w')) }
    if ([string]$F.Status -eq 'fixed') { [void]$head.Children.Add((New-Tag ("Réparé le {0} : plus d'erreur depuis" -f ([datetime]$F.FixedAt).ToString('dd/MM à HH:mm')) 'g')) }
    elseif ([string]$F.Status -eq 'back') { [void]$head.Children.Add((New-Tag ("Revenu après la réparation du {0}" -f ([datetime]$F.FixedAt).ToString('dd/MM')) 'r')) }
    [void]$sp.Children.Add($head)
    if (-not $Live) {
        [void]$sp.Children.Add((New-Text ("Dernière fois le {0}   ·   {1}, événement {2}" -f ([datetime]$F.Last).ToString('dd/MM à HH:mm'), $F.Provider, $F.EventId) 12 '#7A808B' 'Normal' -Wrap))
    }
    if ($F.Why) { [void]$sp.Children.Add((New-Text ([string]$F.Why) 13 '#B3C2D3' 'Normal' -Wrap)) }
    if ($fixable) {
        $a = New-Text ('Réparation : ' + [string]$F.FixLabel) 13 '#63E6D1' 'Medium' -Wrap
        $a.Margin = '0,3,0,0'
        [void]$sp.Children.Add($a)
        if ([string]$F.Status -eq 'back' -and $F.Advice) { [void]$sp.Children.Add((New-Text ('La réparation n''a pas suffi. ' + [string]$F.Advice) 13 '#F5B94A' 'Normal' -Wrap)) }
        elseif ($F.Advice) { [void]$sp.Children.Add((New-Text ('Ensuite : ' + [string]$F.Advice) 12.5 '#7A808B' 'Normal' -Wrap)) }
    } elseif ($F.Advice) {
        $a = New-Text ('À faire : ' + [string]$F.Advice) 13 '#C5C9D0' 'Normal' -Wrap
        $a.Margin = '0,3,0,0'
        [void]$sp.Children.Add($a)
    }
    [void]$g.Children.Add($sp)
    $bd.Child = $g
    return @{ Row = $bd; Check = $cb; Stack = $sp }
}

function Show-EventFindings {
    param($Res)
    $e = $Script:Evt
    if (-not $e.Panel -or -not $Res) { return }
    $e.Analyzed = $true
    $e.Panel.Children.Clear(); $e.Rows.Clear()
    $list = @($Res.Findings | Where-Object { $_ })
    if ($list.Count -eq 0) {
        $e.Summary.Text = 'Aucune erreur dans le journal de Windows sur cette période : rien à réparer.'
        $e.Summary.Foreground = (Br '#62D98B')
        return
    }
    $sections = @(
        @('fix', 'À réparer', '#63E6D1'),
        @('advice', 'À regarder : matériel ou logiciel, pas de réparation automatique', '#F5B94A'),
        @('unknown', 'Erreurs que la Toolbox ne sait pas interpréter', '#B3C2D3'),
        @('noise', 'Sans gravité : bruit connu de Windows, rien à faire', '#7A808B'))
    foreach ($s in $sections) {
        $sub = @($list | Where-Object { [string]$_.Kind -eq $s[0] })
        if ($sub.Count -eq 0) { continue }
        $h = New-Text ("{0}  ({1})" -f $s[1], $sub.Count) 13 $s[2] 'SemiBold' -Wrap
        $h.Margin = '0,14,0,2'
        [void]$e.Panel.Children.Add($h)
        foreach ($f in $sub) {
            $r = New-EventRow $f
            [void]$e.Panel.Children.Add($r.Row)
            if ($r.Check) { [void]$e.Rows.Add($r.Check) }
        }
    }
    $nFix = @($list | Where-Object { $_.Kind -eq 'fix' -and $_.Status -ne 'fixed' }).Count
    $nAdv = @($list | Where-Object { $_.Kind -eq 'advice' }).Count
    $txt = if ($nFix -gt 0) { "{0} problème(s) avec une réparation prête : vérifiez les cases (aucune sélection par défaut), puis « Réparer ce qui est coché »." -f $nFix }
           elseif ($nAdv -gt 0) { 'Rien à réparer automatiquement.' } else { 'Rien à réparer.' }
    if ($nAdv -gt 0) { $txt += "  {0} point(s) demandent un coup d'œil du technicien (matériel ou logiciel)." -f $nAdv }
    if ($Res.Truncated) { $txt += '  Journal très chargé : seuls les événements les plus récents ont été lus.' }
    $e.Summary.Text = $txt
    $e.Summary.Foreground = (Br $(if ($nFix -gt 0) { '#63E6D1' } elseif ($nAdv -gt 0) { '#F5B94A' } else { '#62D98B' }))
}

function Get-EventAnalysisCode {
    $t = 'd7'; try { $t = [string]$Script:Evt.Period.SelectedItem.Tag } catch {}
    switch ($t) { 'h24' { 'Get-EventFindings -Hours 24' } 'd30' { 'Get-EventFindings -Days 30' } default { 'Get-EventFindings -Days 7' } }
}

function Start-EventAnalysis {
    # Analyse silencieuse (à l'ouverture de l'onglet et après une réparation) : lecture seule, moins d'une seconde.
    if ($Script:Run -or $Script:EngineError) { return }
    Start-Run -Engine 'evt' -Code (Get-EventAnalysisCode) -Title '' -OnDone { param($r) Show-EventFindings $r }
}

function ConvertTo-EventItems {
    # Constats -> littéral PowerShell attendu par Invoke-EventFix.
    param($Findings)
    $items = @($Findings | Where-Object { $_ -and $_.Fix } | ForEach-Object { '@{{K={0};F={1};S={2}}}' -f (ConvertTo-PsLiteral ([string]$_.Key)), (ConvertTo-PsLiteral ([string]$_.Fix)), (ConvertTo-PsLiteral ([string]$_.Sub)) })
    if ($items.Count -eq 0) { return '' }
    return '@(' + ($items -join ',') + ')'
}

# ---- Surveillance en direct
function Update-EventWatchUi {
    $e = $Script:Evt
    if (-not $e.WatchBtn) { return }
    if ($Script:EvtWatch) {
        $e.WatchBtn.Content = 'Arrêter la surveillance'
        $e.WatchBtn.Style = $Script:Window.FindResource('Btn')
        $e.WatchText.Text = ("Surveillance en cours depuis {0}  ·  vérification toutes les 5 secondes  ·  {1} nouvelle(s) erreur(s)" -f ([datetime]$Script:EvtWatch.Since).ToString('HH:mm'), $e.LiveCount)
        $e.WatchText.Foreground = (Br '#62D98B')
    } else {
        $e.WatchBtn.Content = 'Démarrer la surveillance'
        $e.WatchBtn.Style = $Script:Window.FindResource('BtnPrimary')
        $e.WatchText.Text = 'Surveillance arrêtée.'
        $e.WatchText.Foreground = (Br '#B3C2D3')
    }
}

function Start-EventWatch {
    if ($Script:EvtWatch -or $Script:EngineError) { return }
    $Script:Sync.EvtStop = $false
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Script:Sync)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    # Le fil de surveillance n'a besoin que du moteur Événements ; il n'écrit rien à l'écran lui-même.
    [void]$ps.AddScript($Script:EvtCore + "`r`nfunction Write-Host { }`r`n`$Script:LogFile = `$Sync.LogFile`r`nWatch-Events -Every 5")
    $Script:EvtWatch = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Since = (Get-Date) }
    Add-Console 'Surveillance en direct de l''Observateur d''événements démarrée.' 'Cyan'
    Update-EventWatchUi
}

function Stop-EventWatch {
    $w = $Script:EvtWatch
    if (-not $w) { return }
    $Script:Sync.EvtStop = $true
    $Script:EvtWatch = $null
    try {
        if (-not $w.Handle.AsyncWaitHandle.WaitOne(1500)) { [void]$w.PS.BeginStop($null, $null) }
        else { $w.PS.Dispose(); $w.RS.Close(); $w.RS.Dispose() }
    } catch {}
    Update-EventWatchUi
}

function Add-LiveEvent {
    param($F)
    $e = $Script:Evt
    if (-not $e.LivePanel -or -not $F) { return }
    if ([string]$F.Kind -eq 'noise') { return }
    $e.LiveCount++
    $r = New-EventRow $F -Live
    if ($e.LiveEmpty) { $e.LiveEmpty.Visibility = 'Collapsed' }
    $e.LivePanel.Children.Insert(0, $r.Row)
    while ($e.LivePanel.Children.Count -gt 60) { $e.LivePanel.Children.RemoveAt($e.LivePanel.Children.Count - 1) }
    Add-Console (("  [!]   Nouvelle erreur Windows : {0}" -f $F.Title) + $(if ([string]$F.Kind -eq 'fix') { '  ->  ' + [string]$F.FixLabel } else { '' })) 'Yellow'
    Update-EventWatchUi
}

function Build-Events {
    $p = New-Page 'events' 'Erreurs Windows' 'La Toolbox lit ce que Windows a noté dans l''Observateur d''événements, explique chaque erreur en clair, et propose les interventions disponibles.'
    if ($Script:EngineError) {
        [void]$p.Children.Add((New-Text ("Moteur indisponible : " + $Script:EngineError) 13 '#FF7B7B' 'Normal' -Wrap))
        return
    }
    $e = $Script:Evt

    # ---- Analyse à la demande
    $c = New-Card 'Erreurs relevées par Windows' 'Journaux Système, Application, Defender et intégrité du code. La lecture ne modifie rien ; survolez une ligne pour lire le message d''origine.'
    $e.Period = New-Combo @(@('24 dernières heures', 'h24'), @('7 derniers jours', 'd7'), @('30 derniers jours', 'd30')) 190
    $e.Period.SelectedIndex = 1
    $bar = New-Object Windows.Controls.WrapPanel
    $bar.Margin = '0,14,0,0'
    [void]$bar.Children.Add((New-OptionPair 'Période' $e.Period))
    $an = New-Spec 'evt' '' 'Analyse des erreurs de Windows' @{} '' { param($r) Show-EventFindings $r }
    $an.CodeFn = { Get-EventAnalysisCode }
    $ab = New-Btn 'Analyser' $an -Primary; $ab.Margin = '0,4,0,4'
    [void]$bar.Children.Add($ab)
    $fx = New-Spec 'evt' '' 'Réparation des erreurs de Windows' $Script:EvtAuto '' { param($r) Start-EventAnalysis }
    $fx.AutoDefault = 'no'
    $fx.CodeFn = {
        $lit = ConvertTo-EventItems @($Script:Evt.Rows | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
        if (-not $lit) { return '' }
        return ('Invoke-EventFix -Items ' + $lit)
    }
    $fx.ConfirmFn = {
        $labels = @($Script:Evt.Rows | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag.FixLabel } | Sort-Object -Unique)
        "Lancer ces réparations ?`n`n  •  " + ($labels -join "`n  •  ") + "`n`nUn point de restauration est créé avant les réparations lourdes. La réparation des fichiers de Windows et l'analyse du disque peuvent durer plus de 20 minutes."
    }
    [void]$bar.Children.Add((New-Btn 'Réparer ce qui est coché' $fx -Primary))
    [void]$bar.Children.Add((New-Btn 'Tout décocher' @{ Fn = { foreach ($x in $Script:Evt.Rows) { $x.IsChecked = $false } } }))
    [void]$bar.Children.Add((New-Btn 'Ouvrir l''Observateur d''événements' @{ Fn = { try { Start-Process eventvwr.msc } catch {} } }))
    [void]$c.Body.Children.Add($bar)
    $e.Summary = New-Text 'Analyse en cours…' 13 '#B3C2D3' 'Medium' -Wrap
    $e.Summary.Margin = '0,12,0,0'
    [void]$c.Body.Children.Add($e.Summary)
    $e.Panel = New-Object Windows.Controls.StackPanel
    [void]$c.Body.Children.Add((New-ScrollList $e.Panel 560))
    [void]$p.Children.Add($c.Card)

    # ---- Surveillance en direct
    $l = New-Card 'Surveillance en direct' 'Tant que la Toolbox est ouverte, chaque nouvelle erreur de Windows apparaît ici en quelques secondes, avec son explication et sa réparation. Pratique pour reproduire une panne avec le client.' 'Temps réel' 'a'
    $lbar = New-Object Windows.Controls.StackPanel
    $lbar.Orientation = 'Horizontal'; $lbar.Margin = '0,14,0,0'
    $e.WatchBtn = New-Object Windows.Controls.Button
    $e.WatchBtn.Margin = '0,0,14,0'
    $e.WatchBtn.Add_Click({ try { if ($Script:EvtWatch) { Stop-EventWatch } else { Start-EventWatch } } catch { Write-Crash $_.Exception.ToString(); Add-Console ('  [X]   ' + $_.Exception.Message) 'Red' } })
    [void]$lbar.Children.Add($e.WatchBtn)
    $e.WatchText = New-Text '' 13 '#B3C2D3' 'Medium' -Wrap
    $e.WatchText.VerticalAlignment = 'Center'
    [void]$lbar.Children.Add($e.WatchText)
    [void]$l.Body.Children.Add($lbar)
    $hint = New-Text 'Surveillance en lecture seule. Relancez une analyse ci-dessus pour sélectionner et confirmer une intervention.' 13 '#B3C2D3' 'Normal' -Wrap
    $hint.Margin = '0,6,0,0'
    [void]$l.Body.Children.Add($hint)
    $e.LiveEmpty = New-Text 'Aucune nouvelle erreur pour l''instant.' 13 '#7A808B'
    $e.LiveEmpty.Margin = '0,12,0,0'
    [void]$l.Body.Children.Add($e.LiveEmpty)
    $e.LivePanel = New-Object Windows.Controls.StackPanel
    [void]$l.Body.Children.Add((New-ScrollList $e.LivePanel 320))
    [void]$p.Children.Add($l.Card)
    Update-EventWatchUi

    # ---- Ce que la page fait, et ne fait pas
    $k = New-Card 'Ce que cette page répare, et ce qu''elle ne peut pas réparer'
    foreach ($line in @(
            'Réparé par la Toolbox : services arrêtés, DNS, horloge, échecs répétés de Windows Update, fichiers de Windows abîmés (écrans bleus, composants de Windows qui plantent), erreurs de disque (analyse), index de recherche, Microsoft Store, compteurs de performance, plantages du pilote graphique (caches).',
            'Pas réparable par un logiciel : les pannes matérielles (erreurs WHEA, arrêts brutaux, disque qui répond mal, surchauffe) et les logiciels tiers qui plantent. La page dit alors précisément quoi vérifier.',
            'Erreurs non reconnues : affichées telles quelles, jamais « corrigées » au hasard. Les messages connus comme sans conséquence (DCOM 10016, par exemple) sont rangés à part.',
            'Windows ne retire pas les anciennes erreurs de son journal. Après une réparation, la page retient la date et indique à l''analyse suivante si l''erreur est revenue ou non.')) {
        $t = New-Text ('•  ' + $line) 13 '#C5C9D0' 'Normal' -Wrap
        $t.Margin = '0,8,0,0'
        [void]$k.Body.Children.Add($t)
    }
    [void]$p.Children.Add($k.Card)
}

#endregion
# ================================================================ SAUVEGARDE DES FICHIERS DU CLIENT
#region Sauvegarde

$Script:Bak = @{ Filled = $false; Profiles = @(); Folders = @() }   # contrôles et données de la page
$Script:BakStatus = $null     # dernier état rendu par Get-BackupStatus
$Script:BakPending = $false   # actualisation demandée pendant qu'une autre opération tournait
$Script:BakDays = @(@('lundi', 'Monday'), @('mardi', 'Tuesday'), @('mercredi', 'Wednesday'), @('jeudi', 'Thursday'), @('vendredi', 'Friday'), @('samedi', 'Saturday'), @('dimanche', 'Sunday'))

function ConvertTo-PsLiteral {
    # Texte sûr à placer dans le code envoyé au moteur. PowerShell accepte aussi les apostrophes typographiques
    # comme délimiteurs : on les double toutes.
    param([string]$Text)
    return "'" + ($Text -replace "(['\u2018\u2019\u201A\u201B])", '$1$1') + "'"
}

function Get-BakDestination {
    # Un disque choisi dans la liste (« E:\   Nom   ·   … ») ou un chemin tapé à la main.
    $t = ([string]$Script:Bak.Dest.Text).Trim()
    if ($t -match '^([A-Za-z]:\\)\s{3}') { return $Matches[1] }
    return $t.Trim('"')
}

function Select-ComboTag {
    param($Combo, [string]$Tag)
    foreach ($it in $Combo.Items) { if ([string]$it.Tag -eq $Tag) { $Combo.SelectedItem = $it; return $true } }
    return $false
}

function Update-BackupFolderHints {
    # Affiche, pour l'utilisateur choisi, l'emplacement réel de chaque dossier (info-bulle) et grise ceux qui n'existent pas.
    $it = $Script:Bak.Profile.SelectedItem
    if (-not $it) { return }
    $prof = $Script:Bak.Profiles[[int]$it.Tag]
    foreach ($cb in $Script:Bak.Folders) {
        $f = @($prof.Folders | Where-Object { [string]$_.Id -eq [string]$cb.Tag }) | Select-Object -First 1
        if (-not $f) { continue }
        $cb.ToolTip = [string]$f.Path
        $cb.Opacity = $(if ($f.Exists) { 1.0 } else { 0.5 })
    }
}

function Update-BackupForm {
    param($Res)
    $b = $Script:Bak
    $cfg = $Res.Config
    $first = (-not $b.Filled)

    # Utilisateurs
    $keep = ''
    if ($b.Profile.SelectedItem) { $keep = [string]$b.Profiles[[int]$b.Profile.SelectedItem.Tag].Path }
    if ($first -and $cfg) { $keep = [string]$cfg.Profile }
    $b.Profiles = @($Res.Profiles)
    $b.Profile.Items.Clear()
    $i = 0; $sel = 0
    foreach ($pr in $b.Profiles) {
        $ci = New-Object Windows.Controls.ComboBoxItem
        $ci.Content = [string]$pr.Name + $(if ($pr.Current) { '   (session ouverte)' } else { '' })
        $ci.Tag = $i
        [void]$b.Profile.Items.Add($ci)
        if ($keep -and ([string]$pr.Path -ieq $keep)) { $sel = $i }
        $i++
    }
    if ($b.Profile.Items.Count -gt 0) { $b.Profile.SelectedIndex = $sel }

    # Disques de destination
    $typed = [string]$b.Dest.Text
    if ($first -and $cfg) { $typed = [string]$cfg.DestRoot }
    $b.Dest.Items.Clear()
    $match = ''
    foreach ($d in @($Res.Drives)) {
        $line = ('{0}   {1}   ·   {2}   ·   {3:N0} Go libres' -f $d.Root, $(if ($d.Label) { $d.Label } else { 'sans nom' }), $d.Kind, ($d.Free / 1GB))
        [void]$b.Dest.Items.Add($line)
        if ($typed -and ($typed.TrimEnd('\') -ieq ([string]$d.Root).TrimEnd('\'))) { $match = $line }
    }
    $b.Dest.Text = $(if ($match) { $match } else { $typed })

    # Première ouverture : on reprend la configuration enregistrée
    if ($first -and $cfg) {
        $ids = @(@($cfg.Sources) | ForEach-Object { [string]$_.Id })
        foreach ($cb in $b.Folders) { $cb.IsChecked = ($ids -contains [string]$cb.Tag) }
        $b.Browsers.IsChecked = [bool]$cfg.Browsers
        if ([string]$cfg.Mode -eq 'mirror') { $b.ModeMirror.IsChecked = $true } else { $b.ModeFolders.IsChecked = $true }
        [void](Select-ComboTag $b.Freq ([string]$cfg.Frequency))
        [void](Select-ComboTag $b.Day ([string]$cfg.Day))
        if (-not (Select-ComboTag $b.Time ([string]$cfg.Time))) {
            $ci = New-Object Windows.Controls.ComboBoxItem
            $ci.Content = [string]$cfg.Time; $ci.Tag = [string]$cfg.Time
            [void]$b.Time.Items.Add($ci); $b.Time.SelectedItem = $ci
        }
        $b.Auto.IsChecked = [bool]$Res.Auto
    }
    $b.Filled = $true
    Update-BackupFolderHints
}

function Show-BackupStatus {
    param($Res)
    if (-not $Res -or -not $Script:Bak.StatusPanel) { return }
    $Script:BakStatus = $Res
    $pn = $Script:Bak.StatusPanel
    $pn.Children.Clear()
    function Line { param([string]$Label, [string]$Value, [string]$Color = '#ECEDEF')
        $g = New-Object Windows.Controls.Grid
        $g.Margin = '0,6,0,0'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::new(190)
        $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = [Windows.GridLength]::new(1, 'Star')
        [void]$g.ColumnDefinitions.Add($c1); [void]$g.ColumnDefinitions.Add($c2)
        $l = New-Text $Label 13 '#B3C2D3'
        $v = New-Text $Value 14 $Color 'Medium' -Wrap
        [Windows.Controls.Grid]::SetColumn($v, 1)
        [void]$g.Children.Add($l); [void]$g.Children.Add($v)
        [void]$pn.Children.Add($g)
    }
    $cfg = $Res.Config; $st = $Res.State
    # Tant que rien n'est configuré, un seul bouton d'action sur la page : celui de la carte « Configurer ».
    if ($Script:Bak.StatusBar) { $Script:Bak.StatusBar.Visibility = $(if ($Res.Configured) { 'Visible' } else { 'Collapsed' }) }
    if (-not $Res.Configured) {
        [void]$pn.Children.Add((New-Text 'Aucune sauvegarde n''est configurée sur ce PC. Faites les trois choix ci-dessous, puis cliquez sur « Enregistrer et sauvegarder maintenant ».' 14 '#F5B94A' 'Normal' -Wrap))
    } else {
        $last = ''; $days = $null
        if ($st -and $st.LastSuccess) { try { $d = [datetime]$st.LastSuccess; $last = $d.ToString('dd/MM/yyyy à HH:mm'); $days = [int][math]::Floor(((Get-Date) - $d).TotalDays) } catch {} }
        if ($last) {
            $age = if ($days -le 0) { 'aujourd''hui' } elseif ($days -eq 1) { 'hier' } else { "il y a $days jours" }
            Line 'Dernière copie complète' ("{0}  ·  {1}" -f $last, $age) $(if ($days -le 7) { '#62D98B' } else { '#F5B94A' })
        } else { Line 'Dernière copie complète' 'Aucune pour l''instant' '#F5B94A' }
        if ($st -and [string]$st.Result -notin 'ok', '' -and $st.Message) { Line 'Dernier essai' ([string]$st.Message) $(if ([string]$st.Result -eq 'partiel') { '#F5B94A' } else { '#FF7B7B' }) }
        if ($st -and [string]$st.Result -eq 'suspect') {
            $cs = New-Spec 'bak' '[void](Invoke-FileBackup -AcceptDeletions)' 'Sauvegarde des fichiers' @{} 'Mettre le miroir à jour malgré le grand nombre de fichiers qui ne sont plus sur le PC ? Ils ne sont pas effacés tout de suite : ils sont conservés dans « Miroir-Corbeille » sur le disque de sauvegarde.' { param($r) Refresh-BackupStatus }
            $cb = New-Btn 'Confirmer et mettre le miroir à jour' $cs
            $cb.HorizontalAlignment = 'Left'; $cb.Margin = '0,10,0,0'
            [void]$pn.Children.Add($cb)
        }
        $what = @(@($cfg.Sources) | ForEach-Object { [string]$_.Label })
        if ($cfg.Browsers) { $what += 'favoris des navigateurs' }
        Line 'Contenu' ("{0}  ·  {1}" -f [string]$cfg.User, ($what -join ', '))
        if ($Res.DestPresent) { Line 'Destination' ([string]$Res.Folder) }
        else { Line 'Destination' ("{0}  ·  disque absent : branchez-le" -f [string]$cfg.DestRoot) '#F5B94A' }
        if ($Res.Auto) {
            $dayFr = [string](@($Script:BakDays | Where-Object { $_[1] -eq [string]$cfg.Day }) | ForEach-Object { $_[0] } | Select-Object -First 1)
            $when = if ([string]$cfg.Frequency -eq 'weekly') { "chaque $dayFr à $($cfg.Time)" } else { "chaque jour à $($cfg.Time)" }
            $next = ''
            if ($Res.NextRun) { try { $next = '  ·  prochaine : ' + ([datetime]$Res.NextRun).ToString('dd/MM à HH:mm') } catch {} }
            Line 'Sauvegarde automatique' ("Activée  ·  {0}{1}" -f $when, $next) '#62D98B'
        } else { Line 'Sauvegarde automatique' 'Désactivée' '#F5B94A' }
    }
    try { Update-BackupForm $Res } catch { Write-Crash ("Sauvegarde (formulaire) : " + $_.Exception.ToString()) }
}

function Refresh-BackupStatus {
    if ($Script:EngineError) { return }
    if ($Script:Run) { $Script:BakPending = $true; return }
    $Script:BakPending = $false
    Start-Run -Engine 'bak' -Code 'Get-BackupStatus' -Title '' -OnDone { param($res) Show-BackupStatus $res }
}

function Get-BakConfigCode {
    # Code « Set-BackupConfig … » correspondant aux choix de la page, ou '' s'il manque quelque chose.
    $b = $Script:Bak
    $pi = $b.Profile.SelectedItem
    if (-not $pi) { Add-Console 'Sauvegarde : choisissez un utilisateur (cliquez sur Actualiser si la liste est vide).' 'Yellow'; return '' }
    $prof = $b.Profiles[[int]$pi.Tag]
    $ids = @($b.Folders | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace '[^A-Za-z]', '') + "'" })
    $br = [bool]$b.Browsers.IsChecked
    $mode = $(if ($b.ModeMirror -and $b.ModeMirror.IsChecked) { 'mirror' } else { 'folders' })
    if ($mode -eq 'mirror') { $ids = @() }
    elseif ($ids.Count -eq 0 -and -not $br) { Add-Console 'Sauvegarde : cochez au moins un dossier.' 'Yellow'; return '' }
    $dest = Get-BakDestination
    if (-not $dest) { Add-Console 'Sauvegarde : choisissez le disque ou le dossier de destination.' 'Yellow'; return '' }
    $freq = [string]$b.Freq.SelectedItem.Tag -replace '[^a-z]', ''
    $day = [string]$b.Day.SelectedItem.Tag -replace '[^A-Za-z]', ''
    $time = [string]$b.Time.SelectedItem.Tag -replace '[^0-9:]', ''
    return ('Set-BackupConfig -ProfilePath {0} -Sid {1} -Folders @({2}) -Browsers ${3} -Destination {4} -Frequency {5} -Time {6} -Day {7} -Mode {8}' -f
        (ConvertTo-PsLiteral ([string]$prof.Path)), (ConvertTo-PsLiteral ([string]$prof.Sid)), ($ids -join ','), $br.ToString().ToLower(),
        (ConvertTo-PsLiteral $dest), $freq, (ConvertTo-PsLiteral $time), $day, $mode)
}

function Build-Backup {
    $p = New-Page 'files' 'Sauvegarde des fichiers' 'Une copie des fichiers personnels sur un autre disque, refaite automatiquement : dossiers choisis (rien n''est jamais effacé dans la sauvegarde) ou miroir complet du dossier utilisateur. Seuls les fichiers nouveaux ou modifiés sont copiés.'
    if ($Script:EngineError) {
        [void]$p.Children.Add((New-Text ("Moteur de sauvegarde indisponible : " + $Script:EngineError) 13 '#FF7B7B' 'Normal' -Wrap))
        return
    }
    $b = $Script:Bak
    $done = { param($r) Refresh-BackupStatus }

    # ---- État
    $s = New-Card 'Où en est la sauvegarde' '' '' 'n'
    $b.StatusPanel = New-Object Windows.Controls.StackPanel
    $b.StatusPanel.Margin = '0,8,0,0'
    [void]$b.StatusPanel.Children.Add((New-Text 'Lecture de l''état…' 13 '#B3C2D3'))
    [void]$s.Body.Children.Add($b.StatusPanel)
    $sbar = New-Object Windows.Controls.WrapPanel
    $sbar.Margin = '0,16,0,0'; $sbar.Visibility = 'Collapsed'
    $b.StatusBar = $sbar
    $now = New-Btn 'Sauvegarder maintenant' (New-Spec 'bak' 'Invoke-FileBackup' 'Sauvegarde des fichiers' @{} '' $done) -Primary
    $now.Margin = '0,4,0,4'
    [void]$sbar.Children.Add($now)
    [void]$sbar.Children.Add((New-Btn 'Ouvrir la sauvegarde' @{ Fn = {
                $f = ''; if ($Script:BakStatus) { $f = [string]$Script:BakStatus.Folder }
                if ($f -and (Test-Path -LiteralPath $f)) { try { Start-Process explorer.exe ('"' + $f + '"') } catch {} }
                else { Add-Console 'Aucune sauvegarde à ouvrir (pas encore faite, ou disque absent).' 'Yellow' }
            } }))
    [void]$sbar.Children.Add((New-Btn 'Récupérer les fichiers manquants' (New-Spec 'bak' 'Restore-FileBackup' 'Restauration des fichiers' @{} 'Recopier vers le PC les fichiers présents dans la sauvegarde mais absents du PC ? Aucun fichier existant ne sera remplacé.' $done)))
    [void]$sbar.Children.Add((New-Btn 'Arrêter la sauvegarde automatique' (New-Spec 'bak' 'Unregister-BackupTask' 'Sauvegarde automatique (arrêt)' @{} 'Arrêter la sauvegarde automatique ? Les fichiers déjà sauvegardés sont conservés.' $done)))
    [void]$sbar.Children.Add((New-Btn 'Actualiser' @{ Fn = { Refresh-BackupStatus } }))
    [void]$s.Body.Children.Add($sbar)
    [void]$p.Children.Add($s.Card)

    # ---- Configuration : trois choix, un bouton
    $c = New-Card 'Configurer la sauvegarde' 'Trois choix, puis un seul bouton. À refaire seulement pour changer quelque chose.'
    function Step { param([string]$Text) $t = New-Text $Text 14 '#63E6D1' 'SemiBold'; $t.Margin = '0,18,0,4'; return $t }
    function Hint { param([string]$Text) $t = New-Text $Text 12.5 '#B3C2D3' 'Normal' -Wrap; $t.Margin = '0,6,0,0'; return $t }

    [void]$c.Body.Children.Add((Step '1 · Quoi sauvegarder'))
    $b.Profile = New-Object Windows.Controls.ComboBox
    $b.Profile.MinWidth = 300; $b.Profile.Padding = '8,4'; $b.Profile.VerticalAlignment = 'Center'
    $b.Profile.Add_SelectionChanged({ try { Update-BackupFolderHints } catch {} })
    [void]$c.Body.Children.Add((New-OptionPair 'Fichiers de' $b.Profile))
    $b.ModeFolders = New-Radio 'Dossiers choisis : rien n''est jamais effacé dans la sauvegarde' 'bakmode' $true
    $b.ModeMirror = New-Radio 'Miroir complet du dossier utilisateur : copie exacte, hors AppData, OneDrive et dossiers système' 'bakmode' $false
    [void]$c.Body.Children.Add($b.ModeFolders)
    [void]$c.Body.Children.Add($b.ModeMirror)
    $fw = New-Object Windows.Controls.WrapPanel
    $fw.Margin = '4,4,0,0'
    $b.FolderPanel = $fw
    $modeChanged = { try { $Script:Bak.FolderPanel.IsEnabled = -not [bool]$Script:Bak.ModeMirror.IsChecked; $Script:Bak.MirrorHint.Visibility = $(if ($Script:Bak.ModeMirror.IsChecked) { 'Visible' } else { 'Collapsed' }) } catch {} }
    $b.ModeFolders.Add_Checked($modeChanged)
    $b.ModeMirror.Add_Checked($modeChanged)
    $defs = @()
    try { $defs = Import-Catalog 'BJMPC-Sauvegarde-Win11.ps1' 'BakFolders' } catch { Write-Crash ("Sauvegarde (dossiers) : " + $_.Exception.Message) }
    $b.Folders = @()
    foreach ($d in $defs) {
        $cb = New-Check ([string]$d.Label) ([bool]$d.Default)
        $cb.Tag = [string]$d.Id; $cb.Margin = '0,6,24,0'; $cb.FontSize = 14
        [void]$fw.Children.Add($cb)
        $b.Folders += $cb
    }
    [void]$c.Body.Children.Add($fw)
    $b.Browsers = New-Check 'Favoris des navigateurs (Chrome, Edge, Brave, Firefox…)' $true
    $b.Browsers.FontSize = 14
    [void]$c.Body.Children.Add($b.Browsers)
    [void]$c.Body.Children.Add((Hint 'Survolez un dossier pour voir son emplacement réel (il peut être dans OneDrive). Les mots de passe des navigateurs ne sont pas copiés : Windows les chiffre et ils ne serviraient à rien ailleurs.'))
    $b.MirrorHint = Hint 'Miroir : tout le dossier utilisateur est recopié à l''identique (sauf AppData, OneDrive, iCloud et les dossiers système). Un fichier supprimé du PC quitte le miroir mais est conservé dans « Miroir-Corbeille ». Si un passage devait retirer une grande partie du miroir (dossier déplacé, disque différent, logiciel malveillant), il est suspendu et la Toolbox demande confirmation.'
    $b.MirrorHint.Visibility = 'Collapsed'
    [void]$c.Body.Children.Add($b.MirrorHint)

    [void]$c.Body.Children.Add((Step '2 · Où'))
    $b.Dest = New-Object Windows.Controls.ComboBox
    $b.Dest.IsEditable = $true; $b.Dest.MinWidth = 520; $b.Dest.Padding = '8,4'; $b.Dest.Margin = '0,0,8,0'; $b.Dest.VerticalAlignment = 'Center'
    $drow = New-Object Windows.Controls.StackPanel
    $drow.Orientation = 'Horizontal'; $drow.Margin = '0,6,0,0'
    [void]$drow.Children.Add($b.Dest)
    $browse = New-Btn 'Parcourir…' @{ Fn = {
            try {
                Add-Type -AssemblyName System.Windows.Forms
                $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
                $dlg.Description = 'Dossier ou disque où ranger la sauvegarde'
                if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $Script:Bak.Dest.Text = [string]$dlg.SelectedPath }
            } catch { Add-Console ('  [!]   ' + $_.Exception.Message) 'Yellow' }
        } }
    $browse.Margin = '0,0,0,0'
    [void]$drow.Children.Add($browse)
    [void]$drow.Children.Add((New-Btn 'Actualiser la liste' @{ Fn = { Refresh-BackupStatus } }))
    [void]$c.Body.Children.Add($drow)
    [void]$c.Body.Children.Add((Hint 'Choisissez un disque externe ou un second disque dans la liste, ou tapez un dossier ou un partage réseau (\\serveur\partage). La sauvegarde est rangée dans un dossier « BJMPC-Sauvegarde » ; le disque est reconnu même si sa lettre change.'))

    [void]$c.Body.Children.Add((Step '3 · Quand'))
    $b.Auto = New-Check 'Refaire cette sauvegarde automatiquement' $true
    $b.Auto.FontSize = 14
    [void]$c.Body.Children.Add($b.Auto)
    $b.Freq = New-Combo @(@('chaque jour', 'daily'), @('chaque semaine', 'weekly')) 170
    $b.Day = New-Combo $Script:BakDays 130
    $b.Day.IsEnabled = $false
    $b.Time = New-Combo @(@('08:00', '08:00'), @('10:00', '10:00'), @('12:30', '12:30'), @('14:00', '14:00'), @('16:00', '16:00'), @('18:00', '18:00'), @('20:00', '20:00'), @('22:00', '22:00')) 100
    $b.Time.SelectedIndex = 2
    $b.Freq.Add_SelectionChanged({ try { $Script:Bak.Day.IsEnabled = ([string]$Script:Bak.Freq.SelectedItem.Tag -eq 'weekly') } catch {} })
    $qrow = New-Object Windows.Controls.StackPanel
    $qrow.Orientation = 'Horizontal'; $qrow.Margin = '0,8,0,0'
    [void]$qrow.Children.Add($b.Freq)
    [void]$qrow.Children.Add($b.Day)
    $at = New-Text 'à' 13 '#C5C9D0'; $at.VerticalAlignment = 'Center'; $at.Margin = '0,0,12,0'
    [void]$qrow.Children.Add($at)
    [void]$qrow.Children.Add($b.Time)
    [void]$c.Body.Children.Add($qrow)
    [void]$c.Body.Children.Add((Hint 'Choisissez une heure où le PC est allumé. S''il est éteint à ce moment-là, la sauvegarde se lance au démarrage suivant. Si le disque n''est pas branché, elle est reportée et la page d''accueil le signale.'))

    $run = New-Spec 'bak' '' 'Sauvegarde des fichiers' @{} '' $done
    $run.CodeFn = {
        $cfg = Get-BakConfigCode
        if (-not $cfg) { return '' }
        $auto = $(if ($Script:Bak.Auto.IsChecked) { 'Register-BackupTask' } else { 'Unregister-BackupTask' })
        return ('if (' + $cfg + ') { ' + $auto + '; [void](Invoke-FileBackup) }')
    }
    $run.ConfirmFn = {
        $who = ''; try { $who = [string]$Script:Bak.Profiles[[int]$Script:Bak.Profile.SelectedItem.Tag].Name } catch {}
        $auto = $(if ($Script:Bak.Auto.IsChecked) { "`nElle sera ensuite refaite automatiquement." } else { "`nLa sauvegarde automatique ne sera pas activée." })
        "Sauvegarder les fichiers de {0} vers {1} ?`nLa première copie peut être longue : elle continue en arrière-plan, vous pouvez utiliser les autres pages.{2}" -f $who, (Get-BakDestination), $auto
    }
    $rb = New-Btn 'Enregistrer et sauvegarder maintenant' $run -Primary
    $rb.HorizontalAlignment = 'Left'; $rb.Margin = '0,20,0,0'
    [void]$c.Body.Children.Add($rb)
    [void]$p.Children.Add($c.Card)

    # ---- À savoir
    $k = New-Card 'Bon à savoir'
    foreach ($line in @(
            'Ce sont les fichiers personnels qui sont sauvegardés, pas Windows ni les logiciels : en cas de panne du disque, on réinstalle Windows puis on récupère les fichiers.',
            'Un fichier ouvert au moment de la sauvegarde (une boîte Outlook, par exemple) peut être sauté ; il est repris à la sauvegarde suivante.',
            'Mode « Dossiers choisis » : un fichier supprimé du PC reste dans la sauvegarde. Mode « Miroir » : il quitte le miroir mais est conservé dans « Miroir-Corbeille ». Pour récupérer un seul fichier : « Ouvrir la sauvegarde » et copiez-le.',
            'La sauvegarde automatique ne dépend pas de la Toolbox : elle est installée dans C:\Program Files\BJMPC\Sauvegarde. Journaux : C:\BJMPC-Logs\Sauvegarde.')) {
        $t = New-Text ('•  ' + $line) 13 '#C5C9D0' 'Normal' -Wrap
        $t.Margin = '0,8,0,0'
        [void]$k.Body.Children.Add($t)
    }
    [void]$p.Children.Add($k.Card)
}

#endregion
# ================================================================ RÉGLAGES WINDOWS ET LOGICIELS (pages issues des catalogues)
#region Catalogues

# Lit un catalogue (données pures) directement dans le fichier du moteur, sans l'exécuter.
function Import-Catalog {
    param([string]$File, [string]$Name)
    $path = Join-Path $Script:Root $File
    $tokens = $null; $errs = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errs)
    $want = '$Script:' + $Name
    foreach ($s in $ast.EndBlock.Statements) {
        if ($s -is [Management.Automation.Language.AssignmentStatementAst] -and $s.Left.Extent.Text -eq $want) {
            return , @(& ([scriptblock]::Create($s.Right.Extent.Text)))
        }
    }
    throw "Catalogue $Name introuvable dans $File"
}

$Script:TweakCatalog = @()
$Script:AppCatalog = @()
$Script:CatalogError = $null
try {
    $Script:TweakCatalog = Import-Catalog 'BJMPC-Reglages-Win11.ps1' 'TweakCatalog'
    $Script:AppCatalog = Import-Catalog 'BJMPC-Outils-Win11.ps1' 'AppCatalog'
} catch {
    $Script:CatalogError = $_.Exception.Message
    Write-Crash ("Catalogues : " + $_.Exception.ToString())
}

$Script:TweakChecks = @{}   # groupe -> liste de cases à cocher

function New-TweakCheck {
    # Une case à cocher riche : libellé, étiquettes (prudence, redémarrage) et description.
    param($T)
    $cb = New-Object Windows.Controls.CheckBox
    $cb.IsChecked = $false
    [Windows.Automation.AutomationProperties]::SetName($cb,[string]$T.Label)
    $cb.Margin = '0,10,0,0'
    $cb.Tag = [string]$T.Id
    $sp = New-Object Windows.Controls.StackPanel
    $line = New-Object Windows.Controls.WrapPanel
    [void]$line.Children.Add((New-Text ([string]$T.Label) 14 '#ECEDEF' 'Medium' -Wrap))
    if ($T.Risk -eq 'warn') { [void]$line.Children.Add((New-Tag 'À savoir' 'w')) }
    if ($T.Reboot) { [void]$line.Children.Add((New-Tag 'Redémarrage' 'n')) }
    [void]$sp.Children.Add($line)
    if ($T.Desc) { [void]$sp.Children.Add((New-Text ([string]$T.Desc) 13 '#B3C2D3' 'Normal' -Wrap)) }
    $cb.Content = $sp
    return $cb
}

function New-TweakCard {
    # Une carte par groupe du catalogue. Le bouton applique uniquement les cases cochées.
    param($Body, [string]$Group, [string]$Sub, [string]$ConfirmExtra = '')
    $items = @($Script:TweakCatalog | Where-Object { $_.Group -eq $Group })
    if ($items.Count -eq 0) { return $null }
    $card = New-Card $Group $Sub
    $checks = New-Object 'System.Collections.Generic.List[object]'
    foreach ($t in $items) {
        $cb = New-TweakCheck $t
        [void]$card.Body.Children.Add($cb)
        [void]$checks.Add($cb)
    }
    $spec = New-Spec 'opt' '' ("Réglages : " + $Group) @{} '' $Script:AfterChange
    $spec.AutoDefault = 'no'
    $spec.CodeFn = {
        $ids = @($checks | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace "[^A-Za-z0-9_]", '') + "'" })
        if ($ids.Count -eq 0) { return '' }
        return ('Set-Tweaks -Ids @(' + ($ids -join ',') + ')')
    }.GetNewClosure()
    $spec.ConfirmFn = {
        $n = @($checks | Where-Object { $_.IsChecked }).Count
        return ("Appliquer {0} réglage(s) ? Vérifiez les effets indiqués. Le journal ne remplace pas une sauvegarde." -f $n)
    }.GetNewClosure()
    $bar = New-Object Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'; $bar.Margin = '0,16,0,0'
    $b = New-Btn 'Appliquer les réglages cochés' $spec -Primary; $b.Margin = '0,0,0,0'
    [void]$bar.Children.Add($b)
    $none = New-Btn 'Tout décocher' @{ Fn = { foreach ($c in $checks) { $c.IsChecked = $false } }.GetNewClosure() }
    [void]$bar.Children.Add($none)
    [void]$card.Body.Children.Add($bar)
    [void]$Body.Children.Add($card.Card)
    return $card
}

function Build-TweakPage {
    param([string]$Key, [string]$Title, [string]$Sub, $Groups)
    $p = New-Page $Key $Title $Sub
    if ($Script:CatalogError) {
        [void]$p.Children.Add((New-Text ("Catalogue illisible : " + $Script:CatalogError) 13 '#FF7B7B' 'Normal' -Wrap))
        return
    }
    foreach ($g in $Groups) { [void](New-TweakCard $p $g.Name $g.Sub) }
    return $p
}

function Build-Privacy {
    $p = Build-TweakPage 'priv' 'Confidentialité' 'Réduit la collecte de données de Windows et des logiciels tiers. Choisissez chaque réglage selon les besoins du poste.' @(
        @{ Name = 'Télémétrie et diagnostics'; Sub = 'Données envoyées à Microsoft. Certains réglages limitent les diagnostics et le support.' },
        @{ Name = 'Publicités, recherche et suggestions'; Sub = 'Suggestions du menu Démarrage, publicités dans Windows, recherche web.' },
        @{ Name = 'IA et Copilot'; Sub = 'Copilot, Recall et les fonctions d''IA de Windows.' },
        @{ Name = 'Navigateurs et logiciels tiers'; Sub = 'Collecte de données d''Edge, Brave, Office, NVIDIA, Visual Studio… Les réglages d''un logiciel absent sont ignorés.' },
        @{ Name = 'Autorisations des applications'; Sub = 'Retire l''accès par défaut des applications à la caméra, au micro, aux contacts, etc.' })
    if (-not $p -or $Script:CatalogError) { return }
    $p = New-Page 'privfw' 'Pare-feu' 'Couper l''accès à Internet des programmes de collecte de Windows, des jeux et des logiciels, et des programmes inconnus que vous choisissez. Tout se retire en un clic.'
    $f = New-Card 'Pare-feu : couper Internet aux programmes de télémétrie' 'Règle sortante de blocage pour chaque programme de collecte présent sur ce PC : service DiagTrack (lui seul, pas tout svchost), inventaire de compatibilité, recensement de l''appareil, programme d''amélioration, rapports d''erreurs, agents de télémétrie Office et NVIDIA, et les rapporteurs de plantage copiés dans chaque jeu ou logiciel (Unreal Engine, Unity, BugSplat, CrashRpt, Crashpad), trouvés dans les bibliothèques Steam, Epic, GOG, EA, Ubisoft, Xbox, Riot, Battle.net et Program Files. Windows Update, Defender, le Store, l''activation, les anti-triche et les lanceurs de jeux ne sont jamais touchés. Toutes les règles sont dans le groupe « BJMPC Confidentialité » et se retirent en un clic.' 'Pare-feu' 'a'
    $fb = New-Object Windows.Controls.WrapPanel
    $fb.Margin = '-8,10,0,6'
    [void]$fb.Children.Add((New-Btn 'Analyser' (New-Spec 'opt' 'Get-TelemetryFirewallReport' 'Pare-feu : analyse' @{} '' { param($r) Show-FirewallReport $r }) -Primary))
    [void]$fb.Children.Add((New-Btn 'Bloquer la télémétrie' (New-Spec 'opt' 'Block-TelemetryFirewall' 'Pare-feu : télémétrie bloquée' @{} '' $Script:AfterChange)))
    [void]$fb.Children.Add((New-Btn 'Retirer les blocages' (New-Spec 'opt' 'Unblock-TelemetryFirewall' 'Pare-feu : blocages retirés' @{} '' $Script:AfterChange)))
    [void]$f.Body.Children.Add($fb)
    $Script:FwPanel = New-Object Windows.Controls.StackPanel
    [void]$f.Body.Children.Add((New-ScrollList $Script:FwPanel 260))
    $ot = New-Text 'Programmes inconnus : observez qui se connecte à Internet (hors composants de Windows), puis cochez ceux à couper. Couper un jeu ou un logiciel lui retire aussi ses fonctions en ligne (multijoueur, mises à jour, licence) : à réserver à ce que vous connaissez.' 13 '#C5C9D0' 'Normal' -Wrap
    $ot.Margin = '0,14,0,0'
    [void]$f.Body.Children.Add($ot)
    $Script:FwAppChecks = New-Object System.Collections.ArrayList
    $ob = New-Object Windows.Controls.WrapPanel
    $ob.Margin = '-8,6,0,6'
    [void]$ob.Children.Add((New-Btn 'Observer 30 secondes' (New-Spec 'opt' 'Get-OutboundAppsReport -Seconds 30' 'Pare-feu : programmes connectés' @{} '' { param($r) Show-OutboundApps $r })))
    $obs = New-Spec 'opt' '' 'Pare-feu : programmes coupés' @{} '' $Script:AfterChange
    $obs.CodeFn = {
        $q = { param($v) "'" + (([string]$v) -replace "(['\u2018\u2019\u201A\u201B])", '$1$1' -replace '[\x00-\x1F]', '') + "'" }
        $sel = @($Script:FwAppChecks | Where-Object { $_.IsChecked -and $_.Tag } | ForEach-Object { & $q $_.Tag })
        if ($sel.Count -eq 0) { return '' }
        return ('Block-ProgramsOutbound -Paths @(' + ($sel -join ',') + ')')
    }
    $obs.ConfirmFn = { "Couper Internet à {0} programme(s) ? Ils perdront leurs fonctions en ligne. Retrait en un clic avec « Retirer les blocages »." -f @($Script:FwAppChecks | Where-Object { $_.IsChecked }).Count }
    [void]$ob.Children.Add((New-Btn 'Couper Internet aux programmes cochés' $obs))
    [void]$f.Body.Children.Add($ob)
    $Script:FwAppPanel = New-Object Windows.Controls.StackPanel
    [void]$f.Body.Children.Add((New-ScrollList $Script:FwAppPanel 240))
    $ft = New-Text 'Volontairement absent : blocage de listes d''adresses IP ou de domaines Microsoft (fichier hosts, listes « anti-espionnage ») : ces adresses changent sans cesse et servent aussi à Windows Update, Defender et l''activation ; les bloquer casse les mises à jour de sécurité.' 12.5 '#B3C2D3' 'Normal' -Wrap
    $ft.Margin = '0,8,0,0'
    [void]$f.Body.Children.Add($ft)
    [void]$p.Children.Add($f.Card)
}

function Show-PrinterDriversStale {
    try { $Script:PrnDrvPanel.Children.Clear(); [void]$Script:PrnDrvPanel.Children.Add((New-Text 'Terminé. Relancez l''analyse pour actualiser.' 13 '#B3C2D3')) } catch {}
}

function Show-PrinterDrivers {
    param($Res)
    $Script:PrnDrvPanel.Children.Clear()
    if (-not $Res) { [void]$Script:PrnDrvPanel.Children.Add((New-Text 'Analyse impossible.' 13 '#FF8A80' 'Normal' -Wrap)); return }
    $q = { param($v) "'" + (([string]$v) -replace "(['\u2018\u2019\u201A\u201B])", '$1$1' -replace '[\x00-\x1F]', '') + "'" }
    $w = $Res.Wpp
    $wt = $(if ($w -and $w.On) { '⚠  Mode d''impression protégé ACTIF' + $(if ($w.Managed) { ' (imposé par une stratégie)' } else { '' }) + ' : les pilotes de fabricant sont refusés. Désactivez-le avant une bascule.' } else { '✔  Mode d''impression protégé inactif : pilotes de fabricant autorisés.' })
    [void]$Script:PrnDrvPanel.Children.Add((New-Text $wt 13 $(if ($w -and $w.On) { '#F5B94A' } else { '#7CE3A1' }) 'Normal' -Wrap))
    $rows = @($Res.Rows)
    if ($rows.Count -eq 0) { [void]$Script:PrnDrvPanel.Children.Add((New-Text 'Aucune imprimante physique trouvée.' 13 '#B3C2D3')); return }
    foreach ($r in $rows) {
        $sub = '{0} · {1}{2}' -f $r.Kind, $r.Driver, $(if ($r.Host) { ' · ' + $r.Host } else { '' })
        $btns = @()
        if ($r.Swapped) {
            $btns += New-Btn 'Revenir au pilote d''avant' (New-Spec 'tools' ('Restore-PrinterDriver -Name ' + (& $q $r.Name)) ('Pilote d''origine : ' + $r.Name) @{} '' { param($x) Show-PrinterDriversStale })
        }
        if ($r.Class -and $r.Vendor) {
            $sub += ' · pilote du fabricant disponible : ' + $r.Vendor
            $btns += New-Btn 'Passer au pilote du fabricant' (New-Spec 'tools' ('Switch-PrinterToVendor -Name ' + (& $q $r.Name) + ' -Driver ' + (& $q $r.Vendor)) ('Pilote du fabricant : ' + $r.Name) @{} ("Donner à « {0} » le pilote « {1} »{2} ? Une sauvegarde des imprimantes est faite d'abord ; retour en un clic." -f $r.Name, $r.Vendor, $(if ($r.Kind -in 'WSD', 'IPP') { ' sur un port TCP/IP classique' } else { '' })) { param($x) Show-PrinterDriversStale })
        } elseif ($r.Class) { $sub += ' · aucun pilote du fabricant sur ce PC' }
        $tag = $(if ($r.Class) { 'Pilote Microsoft' } else { 'Pilote fabricant' })
        foreach ($b in $btns) { [void]$Script:ActionButtons.Remove($b) }   # recréés à chaque analyse
        Add-Row $Script:PrnDrvPanel $r.Name $sub $tag $(if ($r.Class) { 'w' } else { 'g' }) $btns
    }
}

function Show-OutboundApps {
    param($Res)
    $Script:FwAppPanel.Children.Clear(); $Script:FwAppChecks.Clear()
    $items = @(); if ($Res) { $items = @($Res.Items) }
    if ($items.Count -eq 0) { [void]$Script:FwAppPanel.Children.Add((New-Text 'Aucun programme hors Windows ne s''est connecté à Internet pendant l''observation.' 13 '#B3C2D3' 'Normal' -Wrap)); return }
    foreach ($i in $items) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Tag = [string]$i.Path; $cb.Margin = '0,4,0,4'; $cb.Foreground = '#E6E8EC'
        $lbl = '{0} · {1} · {2} adresse(s){3}' -f $i.Name, $(if ($i.Publisher) { $i.Publisher } else { 'éditeur inconnu' }), $i.Hosts, $(if ($i.Blocked) { ' · déjà coupé' } elseif ($i.Protected) { ' · anti-triche ou lanceur : jamais coupé' } elseif (-not $i.Signed) { ' · non signé' } else { '' })
        $cb.Content = (New-Text $lbl 13 $(if (-not $i.Signed -and -not $i.Blocked) { '#F5B94A' } else { '#C5C9D0' }) 'Normal' -Wrap)
        $cb.ToolTip = [string]$i.Path
        if ($i.Blocked -or $i.Protected) { $cb.IsEnabled = $false }
        [void]$Script:FwAppChecks.Add($cb)
        [void]$Script:FwAppPanel.Children.Add($cb)
    }
}

function Show-IntelWuState {
    param($St)
    if (-not $St) { $Script:IntelWuNote.Text = 'Analyse impossible.'; return }
    $l = @()
    if ($St.Error) { $l += ('Windows Update ne répond pas : ' + [string]$St.Error) }
    elseif (-not @($St.Older).Count) { $l += 'Ce PC n''est pas concerné : aucun pilote Intel plus ancien n''est proposé.' }
    else {
        $l += ('{0} pilote(s) Intel plus ancien(s) proposé(s) : « Masquer les pilotes Intel plus anciens » conseillé.' -f @($St.Older).Count)
        foreach ($o in @($St.Older)) { $l += ('  • {0} : proposé {1}, en place {2}' -f $o.Device, $o.Proposed, $o.Current) }
    }
    if (@($St.Hidden).Count) {
        $l += ('Déjà masqué(s) par la Toolbox : {0}' -f @($St.Hidden).Count)
        foreach ($h in @($St.Hidden)) { $l += ('  • {0} ({1})' -f $h.Device, $h.Proposed) }
    }
    $Script:IntelWuNote.Text = ($l -join [Environment]::NewLine)
}

function Show-NvidiaStale { try { $Script:NvNote.Text = 'Terminé. « Analyser » pour voir le nouvel état.' } catch {} }

function Show-NvidiaState {
    param($St)
    if (-not $St) { $Script:NvNote.Text = 'Analyse impossible.'; return }
    if (-not @($St.Services).Count) { $Script:NvNote.Text = 'Aucun service NVIDIA sur ce PC.'; return }
    $l = @()
    $l += ('Pilote {0} · NVDisplay.Container.exe écrit environ {1} Mo par heure{2} · correctif du journal : {3}' -f $(if ($St.Driver) { $St.Driver } else { '?' }), $St.WritesMBh, $(if ($St.WritesMBh -gt 500) { ' (ANORMAL)' } else { '' }), $(if ($St.LogFix) { 'posé' } else { 'non posé' }))
    if ($null -ne $St.LogMB) { $l += ('Journal nvlog.nvlgstg : {0} Mo, modifié il y a {1} s' -f $St.LogMB, $St.LogAgeSec) }
    foreach ($s in @($St.Services)) { $l += ('{0} : {1}, démarrage {2}' -f $s.Label, $(if ($s.Status -eq 'Running') { 'en marche' } else { 'arrêté' }), $(switch ($s.Mode) { 'demand' { 'manuel' } 'auto' { 'automatique' } 'delayed-auto' { 'automatique (différé)' } 'disabled' { 'désactivé' } default { $s.Mode } })) }
    if (-not $St.App) { $l += 'NVIDIA App non installée.' }
    if (-not $St.DisplayOff -and @($St.Services | Where-Object { $_.Name -eq 'NVDisplay.ContainerLocalSystem' }).Count) { $l += 'Proposition : « Désactiver Display Container LS » ; NVIDIA App et les jeux fonctionnent sans, seul l''ancien Panneau de configuration en a besoin.' }
    $Script:NvNote.Text = ($l -join [Environment]::NewLine)
}

function Show-FirewallReport {
    param($Res)
    $Script:FwPanel.Children.Clear()
    if (-not $Res) { [void]$Script:FwPanel.Children.Add((New-Text 'Analyse impossible.' 13 '#FF8A80' 'Normal' -Wrap)); return }
    $present = @($Res.Items | Where-Object { $_.Present })
    foreach ($i in $present) {
        $txt = '{0}  {1} : {2}' -f $(if ($i.Blocked) { '✔' } else { '•' }), $i.Name, $(if ($i.Blocked) { 'bloqué' } else { 'autorisé' })
        if (@($i.Live).Count) { $txt += ' · connecté maintenant à ' + (@($i.Live) -join ', ') }
        [void]$Script:FwPanel.Children.Add((New-Text $txt 13 $(if ($i.Blocked) { '#7CE3A1' } elseif (@($i.Live).Count) { '#F5B94A' } else { '#C5C9D0' }) 'Normal' -Wrap))
    }
    $absent = @($Res.Items | Where-Object { -not $_.Present } | ForEach-Object { $_.Name })
    if ($absent.Count) { $t = New-Text ('Absents de ce PC (ignorés) : ' + ($absent -join ' · ')) 12 '#B3C2D3' 'Normal' -Wrap; $t.Margin = '0,4,0,0'; [void]$Script:FwPanel.Children.Add($t) }
    foreach ($w in @(@($Res.Firewall.ProfilesOff) | ForEach-Object { "Pare-feu Windows désactivé (profil $_) : les blocages n'y ont aucun effet." }) + @(@($Res.Firewall.ThirdParty) | ForEach-Object { "Pare-feu tiers actif ($_) : il peut remplacer celui de Windows ; refaites les blocages dans ce logiciel." })) {
        $t = New-Text ('⚠  ' + $w) 13 '#F5B94A' 'Normal' -Wrap; $t.Margin = '0,6,0,0'; [void]$Script:FwPanel.Children.Add($t)
    }
}

function Build-Interface {
    [void](Build-TweakPage 'ui' 'Interface et Explorateur' 'Confort d''utilisation de Windows 11. Tous ces réglages sont réversibles depuis le Journal.' @(
        @{ Name = 'Interface et Explorateur'; Sub = 'Menu contextuel, barre des tâches, fichiers cachés, démarrage, notifications…' }))
}

function Build-WinSettings {
    [void](Build-TweakPage 'winset' 'Mises à jour et sécurité' 'Windows Update, sécurité et fonctionnalités facultatives.' @(
        @{ Name = 'Mises à jour Windows'; Sub = 'Une suspension peut retarder les correctifs de sécurité.' },
        @{ Name = 'Sécurité'; Sub = 'Réglages à lire avant de cocher : certains retirent une protection ou en ajoutent une.' },
        @{ Name = 'Fonctionnalités Windows facultatives'; Sub = 'Composants anciens rarement utiles. Désactivation réversible depuis le Journal.' }))
}

#endregion

# ================================================================ LOGICIELS
#region Logiciels

$Script:AppChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:AppGroups = New-Object 'System.Collections.Generic.List[object]'
$Script:AppCountText = $null
$Script:BloatPanel = $null
$Script:BloatChecks = New-Object 'System.Collections.Generic.List[object]'

function Update-AppCount {
    if (-not $Script:AppCountText) { return }
    $n = @($Script:AppChecks | Where-Object { $_.IsChecked }).Count
    $Script:AppCountText.Text = $(if ($n -eq 0) { 'Aucune application sélectionnée' } elseif ($n -eq 1) { '1 application sélectionnée' } else { "$n applications sélectionnées" })
}

function Update-AppFilter {
    param([string]$Text)
    $q = $Text.Trim()
    foreach ($g in $Script:AppGroups) {
        $any = $false
        foreach ($cb in $g.Checks) {
            $show = ($q -eq '') -or ($cb.Tag.Name.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or ($cb.Tag.Id.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) -or ($g.Category.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0)
            $cb.Visibility = $(if ($show) { 'Visible' } else { 'Collapsed' })
            if ($show) { $any = $true }
        }
        $g.Panel.Visibility = $(if ($any) { 'Visible' } else { 'Collapsed' })
        if ($q -ne '' -and $any) { $g.Wrap.Visibility = 'Visible'; $g.Arrow.Text = '▾' }
        elseif ($q -eq '') { $g.Wrap.Visibility = 'Collapsed'; $g.Arrow.Text = '▸' }
    }
}

function Show-BloatList {
    param($Res)
    $Script:BloatPanel.Children.Clear()
    $Script:BloatChecks.Clear()
    $list = @($Res)
    if ($list.Count -eq 0) {
        [void]$Script:BloatPanel.Children.Add((New-Text 'Aucune application du catalogue n''est installée.' 13 '#B3C2D3'))
        return
    }
    $cats = [ordered]@{
        'inutile' = 'Rarement utiles (publicités, essais, services Microsoft peu utilisés)'
        'utile'   = 'Souvent utiles : décochées par défaut, à retirer seulement si vous êtes sûr'
        'tiers'   = 'Applications de partenaires installées par le constructeur ou Microsoft'
    }
    foreach ($k in $cats.Keys) {
        $sub = @($list | Where-Object { $_.Cat -eq $k })
        if ($sub.Count -eq 0) { continue }
        $h = New-Text $cats[$k] 13 '#C5C9D0' 'SemiBold' -Wrap
        $h.Margin = '0,14,0,0'
        [void]$Script:BloatPanel.Children.Add($h)
        foreach ($a in ($sub | Sort-Object Label)) {
            $cb = New-Check ("{0}   ({1})" -f $a.Label, $a.Name) $false
            $cb.Tag = [string]$a.Name
            [void]$Script:BloatPanel.Children.Add($cb)
            [void]$Script:BloatChecks.Add($cb)
        }
    }
}

function Build-Apps {
    $p = New-Page 'apps' 'Logiciels et applications' 'Installez vos logiciels courants avec winget, retirez les applications préinstallées inutiles.'
    if ($Script:CatalogError) {
        [void]$p.Children.Add((New-Text ("Catalogue illisible : " + $Script:CatalogError) 13 '#FF7B7B' 'Normal' -Wrap))
        return
    }

    # --- Installation
    $c = New-Card 'Installer des logiciels (winget)' 'Cochez ce que vous voulez, puis installez. Les logiciels déjà présents sont ignorés. Si un identifiant ne répond plus, utilisez « Vérifier le catalogue ».' 'Nécessite winget' 'a'
    $search = New-Object Windows.Controls.TextBox
    $search.Margin = '0,14,0,0'; $search.Padding = '8,6'; $search.FontSize = 13
    $search.Background = (Br '#15171C'); $search.Foreground = (Br '#ECEDEF'); $search.BorderBrush = (Br '#40566C'); $search.CaretBrush = (Br '#ECEDEF')
    $search.ToolTip = 'Filtrer le catalogue par nom, identifiant ou catégorie'
    [void]$c.Body.Children.Add((New-Text 'Filtrer le catalogue' 12 '#B3C2D3'))
    [void]$c.Body.Children.Add($search)
    $Script:AppCountText = New-Text 'Aucune application sélectionnée' 13 '#63E6D1' 'Medium'
    $Script:AppCountText.Margin = '0,12,0,0'
    [void]$c.Body.Children.Add($Script:AppCountText)

    $cats = @($Script:AppCatalog | ForEach-Object { [string]$_[0] } | Select-Object -Unique)
    foreach ($cat in $cats) {
        $rows = @($Script:AppCatalog | Where-Object { [string]$_[0] -eq $cat })
        $head = New-Object Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'; $head.Margin = '0,14,0,0'; $head.Cursor = [Windows.Input.Cursors]::Hand
        $arrow = New-Text '▸' 14 '#B3C2D3'
        $arrow.Width = 16
        [void]$head.Children.Add($arrow)
        [void]$head.Children.Add((New-Text ("{0}  ({1})" -f $cat, $rows.Count) 14 '#ECEDEF' 'SemiBold'))
        $wrap = New-Object Windows.Controls.WrapPanel
        $wrap.Margin = '16,4,0,0'; $wrap.Visibility = 'Collapsed'
        $g = [pscustomobject]@{ Category = $cat; Panel = $null; Wrap = $wrap; Arrow = $arrow; Checks = (New-Object 'System.Collections.Generic.List[object]') }
        foreach ($r in $rows) {
            $id = [string]$r[2]
            if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9._+\-]*$') { continue }
            $cb = New-Check ([string]$r[1]) $false
            $cb.Width = 300
            $cb.ToolTip = $id
            $cb.Tag = [pscustomobject]@{ Name = [string]$r[1]; Id = $id }
            $cb.Add_Click({ Update-AppCount })
            [void]$wrap.Children.Add($cb)
            [void]$g.Checks.Add($cb)
            [void]$Script:AppChecks.Add($cb)
        }
        $holder = New-Object Windows.Controls.StackPanel
        [void]$holder.Children.Add($head)
        [void]$holder.Children.Add($wrap)
        $g.Panel = $holder
        $head.Tag = $g
        $head.Add_MouseLeftButtonUp({
            param($s, $e)
            $gg = $s.Tag
            if ($gg.Wrap.Visibility -eq 'Visible') { $gg.Wrap.Visibility = 'Collapsed'; $gg.Arrow.Text = '▸' } else { $gg.Wrap.Visibility = 'Visible'; $gg.Arrow.Text = '▾' }
        })
        [void]$Script:AppGroups.Add($g)
        [void]$c.Body.Children.Add($holder)
    }
    $search.Add_TextChanged({ param($s, $e) try { Update-AppFilter $s.Text } catch { Write-Crash $_.Exception.ToString() } })

    $inst = New-Spec 'tools' '' 'Installation des applications' @{} '' $null
    $inst.CodeFn = {
        $ids = @($Script:AppChecks | Where-Object { $_.IsChecked } | ForEach-Object { "'" + $_.Tag.Id + "'" })
        if ($ids.Count -eq 0) { return '' }
        return ('Install-WingetApps -Ids @(' + ($ids -join ',') + ')')
    }
    $inst.ConfirmFn = { "Installer {0} application(s) avec winget ? L'opération peut durer plusieurs minutes." -f @($Script:AppChecks | Where-Object { $_.IsChecked }).Count }
    $bar = New-Object Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'; $bar.Margin = '0,18,0,0'
    $bi = New-Btn 'Installer la sélection' $inst -Primary; $bi.Margin = '0,0,0,0'
    [void]$bar.Children.Add($bi)
    [void]$bar.Children.Add((New-Btn 'Tout décocher' @{ Fn = { foreach ($x in $Script:AppChecks) { $x.IsChecked = $false }; Update-AppCount } }))
    [void]$bar.Children.Add((New-Btn 'Vérifier le catalogue' (New-Spec 'tools' 'Test-WingetCatalog' 'Vérification des identifiants' @{} 'Vérifier chaque identifiant du catalogue avec winget ? Cela prend plusieurs minutes et ne modifie rien.')))
    [void]$c.Body.Children.Add($bar)
    [void]$p.Children.Add($c.Card)

    # --- Recherche libre
    $f = New-Card 'Un autre logiciel' 'Recherchez dans winget, puis installez par identifiant exact (par exemple Mozilla.Firefox).'
    $q = New-Object Windows.Controls.TextBox
    $q.Margin = '0,14,0,0'; $q.Padding = '8,6'; $q.FontSize = 13; $q.MaxLength = 60
    $q.Background = (Br '#15171C'); $q.Foreground = (Br '#ECEDEF'); $q.BorderBrush = (Br '#40566C'); $q.CaretBrush = (Br '#ECEDEF')
    [void]$f.Body.Children.Add($q)
    $ss = New-Spec 'tools' '' 'Recherche winget'
    $ss.CodeFn = {
        $t = $q.Text.Trim()
        if ($t -notmatch '^[\w .+\-]{2,60}$') { Add-Console 'Saisissez 2 à 60 caractères : lettres, chiffres, espaces, points, plus ou tirets.' 'Yellow'; return '' }
        return ("Search-WingetApp -Query '" + ($t -replace "(['\u2018\u2019\u201A\u201B])", '$1$1') + "'")
    }.GetNewClosure()
    $is = New-Spec 'tools' '' 'Installation par identifiant'
    $is.CodeFn = {
        $t = $q.Text.Trim()
        if ($t -notmatch '^[A-Za-z0-9][A-Za-z0-9._+\-]*$') { Add-Console 'Identifiant invalide : il ne contient ni espace ni caractère spécial (exemple : Mozilla.Firefox).' 'Yellow'; return '' }
        return ("Install-WingetApps -Ids @('" + $t + "')")
    }.GetNewClosure()
    $is.ConfirmFn = { "Installer « {0} » avec winget ?" -f $q.Text.Trim() }.GetNewClosure()
    $fb = New-Object Windows.Controls.StackPanel
    $fb.Orientation = 'Horizontal'; $fb.Margin = '0,12,0,0'
    $b1 = New-Btn 'Rechercher' $ss -Primary; $b1.Margin = '0,0,0,0'
    [void]$fb.Children.Add($b1)
    [void]$fb.Children.Add((New-Btn 'Installer cet identifiant' $is))
    [void]$f.Body.Children.Add($fb)
    [void]$p.Children.Add($f.Card)

    # --- Mises à jour et inventaire
    $wu = New-Card 'Mises à jour et inventaire' 'Applications installées : mises à jour disponibles (winget) et inventaire pour un dossier client.'
    Add-Row $wu.Body 'Applications à mettre à jour (winget)' 'Liste seulement. Nécessite winget (Programme d''installation d''application).' '' 'n' @(
        (New-Btn 'Rechercher' (New-Spec 'tools' 'Get-WingetUpdates' 'Applications à mettre à jour')),
        (New-Btn 'Tout mettre à jour' (New-Spec 'tools' 'Update-WingetApps' 'Mise à jour des applications' @{} 'Mettre à jour toutes les applications installées avec winget ? Certaines seront fermées et relancées.')))
    Add-Row $wu.Body 'Inventaire des logiciels installés' 'Fichier CSV (nom, version, éditeur) enregistré dans C:\BJMPC-Logs\Rapports.' '' 'n' @((New-Btn 'Exporter' (New-Spec 'tools' 'Export-InstalledSoftware' 'Inventaire des logiciels')))
    [void]$p.Children.Add($wu.Card)

    # --- Applications préinstallées
    $b = New-Card 'Applications préinstallées' 'Analyse les applications du Store présentes sur ce PC. Les composants dont Windows dépend (Store, Photos, Calculatrice, Terminal, Defender, codecs…) sont protégés et jamais proposés.' 'Non annulable par le Journal' 'w'
    $Script:BloatPanel = New-Object Windows.Controls.StackPanel
    [void]$b.Body.Children.Add($Script:BloatPanel)
    $an = New-Spec 'tools' 'Get-BloatApps' 'Analyse des applications préinstallées' @{} '' { param($r) Show-BloatList $r }
    $rm = New-Spec 'tools' '' 'Désinstallation des applications'
    $rm.CodeFn = {
        $n = @($Script:BloatChecks | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace "[^A-Za-z0-9._\-]", '') + "'" })
        if ($n.Count -eq 0) { return '' }
        return ('Remove-AppxApps -Names @(' + ($n -join ',') + ')')
    }
    $rm.ConfirmFn = { "Désinstaller {0} application(s) pour tous les comptes ? Le Journal ne peut pas les restaurer, mais vous pourrez les réinstaller depuis le Microsoft Store." -f @($Script:BloatChecks | Where-Object { $_.IsChecked }).Count }
    $rm.OnDone = { param($r) $Script:BloatPanel.Children.Clear(); $Script:BloatChecks.Clear(); [void]$Script:BloatPanel.Children.Add((New-Text 'Terminé. Relancez l''analyse pour actualiser la liste.' 13 '#B3C2D3')) }
    $bb = New-Object Windows.Controls.StackPanel
    $bb.Orientation = 'Horizontal'; $bb.Margin = '0,16,0,0'
    $ba = New-Btn 'Analyser' $an -Primary; $ba.Margin = '0,0,0,0'
    [void]$bb.Children.Add($ba)
    [void]$bb.Children.Add((New-Btn 'Désinstaller la sélection' $rm))
    [void]$b.Body.Children.Add($bb)
    Add-Row $b.Body 'OneDrive' 'Désinstalle le client sans toucher à vos fichiers. Refusé automatiquement si Bureau, Documents ou Images sont enregistrés dans OneDrive.' '' 'n' @((New-Btn 'Désinstaller' (New-Spec 'tools' 'Uninstall-OneDrive' 'Désinstallation de OneDrive' @{} 'Désinstaller le client OneDrive ? Vos fichiers ne sont pas supprimés.')))
    [void]$p.Children.Add($b.Card)
}

# ================================================================ PILOTES
# Page en cinq onglets : Mises à jour (Catalog Microsoft) · Pilotes installés (magasin, comme DriverStore Explorer) ·
# Ajouter un pilote · Appareils absents · Sauvegardes. Tous les tableaux sont des lignes à colonnes proportionnelles.
$Script:UpChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:DrvChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:DrvRows = New-Object 'System.Collections.Generic.List[object]'
$Script:DrvInfo = @{}
$Script:GhostChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:DrvTabs = @{}
$Script:UpCols = @(2.6, 0.9, 2.0, 2.0, 2.8)
$Script:DrvVendors = @{
    nvidia  = @{ Name = 'NVIDIA App'; Winget = ''; Url = 'https://www.nvidia.com/fr-fr/software/nvidia-app/' }
    amd     = @{ Name = 'AMD Software : Adrenalin Edition'; Winget = ''; Url = 'https://www.amd.com/fr/support/download/drivers.html' }
    intel   = @{ Name = 'Intel Driver & Support Assistant'; Winget = 'Intel.IntelDriverAndSupportAssistant'; Url = 'https://www.intel.fr/content/www/fr/fr/support/detect.html' }
    amdchip = @{ Name = 'AMD Chipset Software'; Winget = ''; Url = 'https://www.amd.com/fr/support/download/drivers.html' }
    dell    = @{ Name = 'Dell Command | Update'; Winget = 'Dell.CommandUpdate.Universal'; Url = 'https://www.dell.com/support/home/fr-fr' }
    lenovo  = @{ Name = 'Lenovo System Update'; Winget = 'Lenovo.SystemUpdate'; Url = 'https://pcsupport.lenovo.com/fr/fr' }
    hp      = @{ Name = 'HP Support Assistant'; Winget = ''; Url = 'https://support.hp.com/fr-fr/drivers' }
}
$Script:StoreCols = @(1.2, 1.8, 1.1, 2.4, 1.5, 1.0, 0.8, 1.5)
$Script:GhostCols = @(3.2, 1.2, 1.6, 1.2)
$Script:PrnChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:PrnCols = @(3.0, 1.1, 2.6, 1.8)
$Script:DupChecks = New-Object 'System.Collections.Generic.List[object]'
$Script:DupGroups = @()
$Script:DupPageIndex = 0
$Script:DupPerPage = 8
$Script:DupMaxShown = 400
$Script:MeasCols = @(3.2, 1.2, 1.2)

function New-Combo {
    # Liste déroulante à choix fixes (aucune saisie) : $Items = @(@('libellé', 'valeur'), …)
    param($Items, [double]$MinWidth = 260)
    $cb = New-Object Windows.Controls.ComboBox
    $cb.MinWidth = $MinWidth; $cb.Padding = '8,4'; $cb.Margin = '0,0,16,0'; $cb.VerticalAlignment = 'Center'
    foreach ($it in $Items) {
        $ci = New-Object Windows.Controls.ComboBoxItem
        $ci.Content = [string]$it[0]; $ci.Tag = [string]$it[1]
        [void]$cb.Items.Add($ci)
    }
    $cb.SelectedIndex = 0
    return $cb
}

function New-OptionPair {
    param([string]$Label, $Control)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'; $sp.Margin = '0,6,0,0'
    $t = New-Text $Label 13 '#C5C9D0' 'Normal'
    $t.VerticalAlignment = 'Center'; $t.Margin = '0,0,8,0'
    [void]$sp.Children.Add($t)
    [void]$sp.Children.Add($Control)
    return $sp
}

function Add-DeviceMenu {
    param($Element, [string]$DeviceId)
    if ($DeviceId -notmatch '^[A-Za-z0-9_\\&\.\-\{\}#]+$') { return }
    $cm = New-Object Windows.Controls.ContextMenu
    $mi = New-Object Windows.Controls.MenuItem
    $mi.Header = 'Propriétés de l''appareil (Windows)'; $mi.Tag = $DeviceId
    $mi.Add_Click({ param($s, $e) try { Start-Process 'rundll32.exe' ('devmgr.dll,DeviceProperties_RunDLL /DeviceID "' + [string]$s.Tag + '"') } catch {} })
    [void]$cm.Items.Add($mi)
    $Element.ContextMenu = $cm
}

function New-TableRow {
    # Une ligne de tableau : 1re colonne = case à cocher (facultative), puis des colonnes proportionnelles.
    # Chaque cellule est un texte, ou @{ T = texte; C = couleur; W = graisse; Tip = info-bulle }.
    param([double[]]$Widths, $Cells, $Check = $null, [switch]$Header)
    $bd = New-Object Windows.Controls.Border
    $bd.Background = [Windows.Media.Brushes]::Transparent
    $bd.BorderBrush = (Br $(if ($Header) { '#40566C' } else { '#1A1D22' }))
    $bd.BorderThickness = '0,0,0,1'; $bd.Padding = '0,6'
    $g = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition
    $c0.Width = [Windows.GridLength]::new(30)
    [void]$g.ColumnDefinitions.Add($c0)
    foreach ($w in $Widths) {
        $cd = New-Object Windows.Controls.ColumnDefinition
        $cd.Width = [Windows.GridLength]::new($w, 'Star')
        [void]$g.ColumnDefinitions.Add($cd)
    }
    if ($Check) {
        $Check.VerticalAlignment = 'Center'; $Check.Margin = '6,0,0,0'
        [Windows.Controls.Grid]::SetColumn($Check, 0)
        [void]$g.Children.Add($Check)
    }
    $col = 1
    foreach ($cell in @($Cells)) {
        $txt = ''; $clr = '#C5C9D0'; $wt = 'Normal'; $tip = ''
        if ($cell -is [hashtable]) {
            $txt = [string]$cell.T
            if ($cell.C) { $clr = [string]$cell.C }
            if ($cell.W) { $wt = [string]$cell.W }
            if ($cell.Tip) { $tip = [string]$cell.Tip }
        } else { $txt = [string]$cell }
        $sz = 13; if ($Header) { $clr = '#B3C2D3'; $wt = 'SemiBold'; $sz = 12 }
        $t = New-Text $txt $sz $clr $wt
        $t.TextTrimming = 'CharacterEllipsis'; $t.Margin = '0,0,10,0'; $t.VerticalAlignment = 'Center'
        if ($tip) { $t.ToolTip = $tip } elseif ($txt.Length -gt 16) { $t.ToolTip = $txt }
        [Windows.Controls.Grid]::SetColumn($t, $col)
        [void]$g.Children.Add($t)
        $col++
    }
    $bd.Child = $g
    return $bd
}

function New-ScrollList {
    # Liste défilante de hauteur limitée : les boutons restent visibles sans faire défiler toute la page.
    param($Panel, [double]$MaxHeight = 340)
    $sv = New-Object Windows.Controls.ScrollViewer
    $sv.MaxHeight = $MaxHeight; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.HorizontalScrollBarVisibility = 'Disabled'
    $sv.Margin = '0,0,0,0'; $sv.Content = $Panel
    $sv.Add_PreviewMouseWheel({
        param($s, $e)
        try {
            $atTop = ($s.VerticalOffset -le 0); $atBottom = ($s.VerticalOffset -ge $s.ScrollableHeight)
            if (($e.Delta -gt 0 -and $atTop) -or ($e.Delta -lt 0 -and $atBottom)) {
                $e.Handled = $true
                $ev = New-Object Windows.Input.MouseWheelEventArgs($e.MouseDevice, $e.Timestamp, $e.Delta)
                $ev.RoutedEvent = [Windows.UIElement]::MouseWheelEvent; $ev.Source = $s
                ([Windows.UIElement]$s.Parent).RaiseEvent($ev)
            }
        } catch {}
    })
    return $sv
}

function Show-DriverTab {
    param([string]$Key)
    foreach ($k in @($Script:DrvTabs.Keys)) {
        $t = $Script:DrvTabs[$k]
        $t.Panel.Visibility = $(if ($k -eq $Key) { 'Visible' } else { 'Collapsed' })
        $t.Button.Style = $Script:Window.FindResource($(if ($k -eq $Key) { 'BtnPrimary' } else { 'Btn' }))
    }
}

# ---------------------------------------------------------------- Onglet « Mises à jour »
function Set-UpChecks {
    param([bool]$Value)
    foreach ($cb in $Script:UpChecks) { if ($cb.IsEnabled) { $cb.IsChecked = $Value } }
}

function Show-DriverAnalysis {
    param($Res)
    $Script:UpPanel.Children.Clear(); $Script:UpChecks.Clear(); $Script:DrvVendorPanel.Children.Clear()
    if (-not $Res -or $Res.Error) { $Script:UpSummary.Text = 'Analyse impossible : ' + $(if ($Res) { [string]$Res.Error } else { 'aucun résultat' }); return }
    $rows = @($Res.Rows | Where-Object { $_ })
    $nInst = @($rows | Where-Object { $_.Install }).Count
    $s = ('{0} appareil(s) analysé(s) · {1} à jour · {2} mise(s) à jour proposée(s) · {3} autre(s) point(s)' -f [int]$Res.Total, [int]$Res.UpToDate, $nInst, ($rows.Count - $nInst))
    if ($Res.WuError) { $s += ' · Windows Update injoignable : ' + [string]$Res.WuError }
    $Script:UpSummary.Text = $s
    foreach ($r in $rows) {
        $cb = $null
        if ($r.Install) { $cb = New-Check '' $false; $cb.Tag = [string]$r.UpdateId }
        $clr = switch ([string]$r.Code) { 'install' { '#7CE3A1' } 'chipset' { '#F5B94A' } 'missing' { '#F5B94A' } 'gpu' { '#63E6D1' } default { '#B3C2D3' } }
        $cells = @(
            @{ T = [string]$r.Name; C = $(if ($r.Install) { '#ECEDEF' } else { '#C5C9D0' }); W = 'Medium'; Tip = [string]$r.Device },
            [string]$r.Class,
            [string]$r.Current,
            @{ T = [string]$r.Proposed; C = $(if ($r.Install) { '#7CE3A1' } else { '#B3C2D3' }); Tip = $(if ($r.SizeMB) { '{0} Mo' -f $r.SizeMB } else { '' }) },
            @{ T = [string]$r.Decision; C = $clr; Tip = [string]$r.Decision }
        )
        $row = New-TableRow $Script:UpCols $cells $cb
        Add-DeviceMenu $row ([string]$r.Device)
        [void]$Script:UpPanel.Children.Add($row)
        if ($cb) { [void]$Script:UpChecks.Add($cb) }
    }
    # Outils officiels : carte graphique (dernier pilote), fabricant du PC, chipset (« null driver » signé)
    $shown = @{}
    $addVendor = {
        param([string]$Key, [string]$Title, [string]$Desc)
        if ($shown.ContainsKey($Key) -or -not $Script:DrvVendors.ContainsKey($Key)) { return }
        $shown[$Key] = $true
        $v = $Script:DrvVendors[$Key]
        $btns = @()
        if ($v.Winget) { $btns += (New-Btn ('Installer ' + $v.Name) (New-Spec 'tools' ("Install-WingetApps -Ids @('" + $v.Winget + "')") 'Installation de l''outil du fabricant' @{} ('Installer ' + $v.Name + ' (outil officiel, via winget) ?'))) }
        $btns += (New-Btn 'Site officiel' @{ Fn = [scriptblock]::Create("try { Start-Process '" + $v.Url + "' } catch {}") })
        Add-Row $Script:DrvVendorPanel $Title $Desc '' 'n' $btns
    }
    foreach ($g in @($Res.Gpus)) {
        $vn = [string]$g.Vendor
        $cur = $(if ($g.Inbox) { 'pilote générique de Windows' } else { ('pilote {0} du {1}' -f $g.Version, $g.Date) })
        & $addVendor $vn ('Carte graphique : ' + [string]$g.Name) ('Actuellement : ' + $cur + '. Le dernier pilote s''installe avec l''outil officiel ' + $Script:DrvVendors[$vn].Name + ' (une étape se fait dans cette application).')
    }
    if ($Res.Maker) { & $addVendor ([string]$Res.Maker) ('Outil du fabricant de ce PC : ' + $Script:DrvVendors[[string]$Res.Maker].Name) 'Pilotes, BIOS et micrologiciels propres à ce modèle, quand Windows Update ne les propose pas.' }
    if (@($rows | Where-Object { $_.Code -eq 'chipset' }).Count -gt 0) {
        if ([string]$Res.Cpu -eq 'amd') { & $addVendor 'amdchip' 'Appareils sans pilote : AMD Chipset Software' 'Paquet signé d''AMD qui donne un pilote (ou un « null driver ») aux appareils du chipset.' }
        else { & $addVendor 'intel' 'Appareils sans pilote : paquet chipset Intel' 'Intel Driver & Support Assistant installe le paquet chipset signé (INF seul, sert de « null driver ») pour SMBus, Serial IO…' }
    }
    if ($Script:DrvVendorPanel.Children.Count -eq 0) { [void]$Script:DrvVendorPanel.Children.Add((New-Text 'Aucun outil de fabricant nécessaire pour ce PC.' 13 '#B3C2D3' 'Normal' -Wrap)) }
}

# ---------------------------------------------------------------- Onglet « Pilotes installés » (magasin)
function Get-ShownDrivers {
    return @($Script:DrvRows | Where-Object { $_.Row.Visibility -eq 'Visible' })
}

function Update-DriverCount {
    $sel = @($Script:DrvRows | Where-Object { $_.Check.IsChecked -and $_.Row.Visibility -eq 'Visible' })
    $mb = 0.0; foreach ($x in $sel) { $mb += [double]$x.Info.SizeMB }
    $Script:DrvCountText.Text = $(if ($sel.Count -eq 0) { 'Aucun pilote sélectionné' } else { ("{0} pilote(s) sélectionné(s) · {1:N1} Mo à libérer" -f $sel.Count, $mb) })
}

function Set-DriverChecks {
    param([string]$Mode)
    foreach ($x in (Get-ShownDrivers)) {
        if (-not $x.Check.IsEnabled) { continue }
        switch ($Mode) {
            'old'  { $x.Check.IsChecked = [bool]$x.Info.Old }
            'none' { $x.Check.IsChecked = $false }
        }
    }
    Update-DriverCount
}

function Set-DriverFilter {
    $q = ''; $mode = 'all'
    try { $q = $Script:DrvFilter.Text.Trim().ToLower() } catch {}
    try { $mode = [string]$Script:DrvView.SelectedItem.Tag } catch {}
    foreach ($x in $Script:DrvRows) {
        $ok = (-not $q) -or $x.Hay.Contains($q)
        if ($ok -and $mode -eq 'old') { $ok = [bool]$x.Info.Old }
        if ($ok -and $mode -eq 'unused') { $ok = (-not $x.Info.InUse) }
        $x.Row.Visibility = $(if ($ok) { 'Visible' } else { 'Collapsed' })
    }
    Update-DriverCount
}

function Show-DriverList {
    param($Res)
    $Script:DrvPanel.Children.Clear(); $Script:DrvChecks.Clear(); $Script:DrvRows.Clear()
    $Script:DrvInfo = @{}
    $list = @($Res)
    if ($list.Count -eq 0) {
        [void]$Script:DrvPanel.Children.Add((New-Text 'Aucun pilote tiers dans le magasin (ou analyse refusée : droits administrateur requis).' 13 '#B3C2D3' 'Normal' -Wrap))
        Update-DriverCount
        return
    }
    foreach ($d in $list) {
        $state = 'En service'; $clr = '#7CE3A1'
        if ($d.Boot) { $state = 'Protégé (démarrage)'; $clr = '#B3C2D3' }
        elseif ($d.Old) { $state = 'Ancienne version'; $clr = '#C9A227' }
        elseif (-not $d.InUse) { $state = 'Aucun appareil branché'; $clr = '#B3C2D3' }
        $cb = New-Check '' $false
        if ($d.Boot) { $cb.IsEnabled = $false; $cb.ToolTip = 'Nécessaire au démarrage de Windows : protégé' }
        elseif ($d.InUse) { $cb.ToolTip = 'Utilisé par un appareil actuellement branché : Windows refusera la suppression' }
        $cb.Tag = [string]$d.Inf
        $cb.Add_Click({ try { Update-DriverCount } catch {} })
        $cells = @([string]$d.Inf, [string]$d.Provider, [string]$d.Class, [string]$d.Device, ('v' + [string]$d.Version), [string]$d.Date, ('{0} Mo' -f $d.SizeMB), @{ T = $state; C = $clr })
        $row = New-TableRow $Script:StoreCols $cells $cb
        [void]$Script:DrvPanel.Children.Add($row)
        [void]$Script:DrvChecks.Add($cb)
        $hay = (([string]$d.Inf + ' ' + [string]$d.Provider + ' ' + [string]$d.Class + ' ' + [string]$d.Device)).ToLower()
        [void]$Script:DrvRows.Add(@{ Row = $row; Check = $cb; Info = $d; Hay = $hay })
        $Script:DrvInfo[[string]$d.Inf] = $d
    }
    Set-DriverFilter
}

function Export-DriverCsv {
    if ($Script:DrvInfo.Count -eq 0) { Add-Console 'Lancez d''abord « Analyser ».' 'Yellow'; return }
    $dest = Join-Path ([Environment]::GetFolderPath('Desktop')) ("Pilotes_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmm'))
    try {
        @($Script:DrvInfo.Values | Sort-Object Class, Provider, Inf) | Select-Object Inf, Provider, Class, Version, Date, SizeMB, Device, InUse, Old, Boot | Export-Csv -LiteralPath $dest -NoTypeInformation -Delimiter ';' -Encoding UTF8
        Add-Console ("Liste exportée sur le Bureau : " + $dest) 'LightGreen'
    } catch { Add-Console ("Export impossible : " + $_.Exception.Message) 'Red' }
}

# ---------------------------------------------------------------- Onglet « Ajouter un pilote »
function Show-DownloadedDrivers {
    param($Res)
    $Script:DlBox.Items.Clear()
    foreach ($r in @($Res)) {
        $it = New-Object Windows.Controls.ComboBoxItem
        $it.Content = ("{0}  ({1}, {2} INF, {3} Mo, {4})" -f $r.Name, $r.Kind, $r.InfCount, $r.SizeMB, $r.Date)
        $it.Tag = [string]$r.Path
        [void]$Script:DlBox.Items.Add($it)
    }
    if ($Script:DlBox.Items.Count -gt 0) { $Script:DlBox.SelectedIndex = 0 }
    else { Add-Console 'Aucun pilote (dossier ou .zip avec un .inf) trouvé dans Téléchargements.' 'Yellow' }
}

function Get-SelectedDownload {
    param([switch]$Name)
    $i = $Script:DlBox.SelectedItem
    if (-not $i -or -not $i.Tag) { if (-not $Name) { Add-Console 'Cliquez d''abord sur « Chercher dans Téléchargements », puis choisissez un pilote.' 'Yellow' }; return '' }
    if ($Name) { return [string]$i.Content }
    return [string]$i.Tag
}

function Test-OpenLevel {
    try { return ([string]$Script:CmbOpen.SelectedItem.Tag -eq 'open') } catch { return $false }
}

# ---------------------------------------------------------------- Onglet « Appareils absents »
function Show-GhostList {
    param($Res)
    $Script:GhostPanel.Children.Clear(); $Script:GhostChecks.Clear()
    $list = @($Res)
    if ($list.Count -eq 0) { [void]$Script:GhostPanel.Children.Add((New-Text 'Aucun appareil absent à nettoyer.' 13 '#7CE3A1' 'Normal' -Wrap)); return }
    foreach ($g in $list) {
        $cb = New-Check '' $false   # jamais coché d'office : supprimer un appareil absent se décide ligne par ligne
        $cb.Tag = [string]$g.Id; $cb.ToolTip = [string]$g.Id
        if (-not $g.Eligible) { $cb.IsEnabled = $false }
        $seen = $(if ($g.LastSeen) { [string]$g.LastSeen } else { 'date inconnue' })
        $ago = $(if ($g.LastSeen) { ('il y a {0} j' -f $g.Days) } else { 'conservé' })
        $clr = $(if ($g.Eligible) { '#C5C9D0' } else { '#B3C2D3' })
        $row = New-TableRow $Script:GhostCols @(@{ T = [string]$g.Name; C = $clr }, [string]$g.Class, $seen, @{ T = $ago; C = $clr }) $cb
        [void]$Script:GhostPanel.Children.Add($row)
        [void]$Script:GhostChecks.Add($cb)
    }
}

function Refresh-DriverBackups {
    $cb = $Script:DrvBackupBox
    if (-not $cb) { return }
    $cb.Items.Clear()
    try {
        $root = Join-Path $Script:LogDir 'Pilotes'
        if (Test-Path -LiteralPath $root) {
            foreach ($d in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
                $n = @(Get-ChildItem -LiteralPath $d.FullName -Filter *.inf -Recurse -ErrorAction SilentlyContinue).Count
                $it = New-Object Windows.Controls.ComboBoxItem
                $it.Content = ("{0}  ({1} pilote(s))" -f $d.Name, $n)
                $it.Tag = [string]$d.Name
                [void]$cb.Items.Add($it)
            }
        }
    } catch {}
    if ($cb.Items.Count -gt 0) { $cb.SelectedIndex = 0 }
}

function Show-PrinterList {
    param($Res)
    $Script:PrnPanel.Children.Clear(); $Script:PrnChecks.Clear()
    $rows = @(); $note = ''
    if ($Res -and $Res.Rows) { $rows = @($Res.Rows) }
    if ($Res -and $Res.DefaultDead) { $note = 'L''imprimante par défaut « ' + [string]$Res.DefaultName + ' » ne répond pas : c''est la cause la plus probable du blocage de Word et d''Excel.' }
    elseif ($Res -and [string]$Res.Spooler -and [string]$Res.Spooler -ne 'Running') { $note = 'Le spouleur d''impression n''est pas démarré.' }
    $Script:PrnNote.Text = $note
    if ($rows.Count -eq 0) { [void]$Script:PrnPanel.Children.Add((New-Text 'Aucune imprimante installée.' 13 '#7CE3A1' 'Normal' -Wrap)); return }
    foreach ($g in $rows) {
        $cb = New-Check '' $false   # jamais coché d'office : retirer une imprimante se décide ligne par ligne
        $cb.Tag = $g; $cb.ToolTip = [string]$g.Why
        if (-not $g.Dead) { $cb.IsEnabled = $false }
        $clr = $(if ($g.Dead) { '#FF8A80' } elseif ($g.State -eq 'Répond') { '#7CE3A1' } else { '#B3C2D3' })
        $nm = [string]$g.Name; if ($g.Default) { $nm += ' (par défaut)' }
        $row = New-TableRow $Script:PrnCols @($nm, [string]$g.Kind, [string]$g.Target, @{ T = [string]$g.State; C = $clr }) $cb
        [void]$Script:PrnPanel.Children.Add($row)
        [void]$Script:PrnChecks.Add($cb)
    }
}

function Show-DiscAutoplay {
    param($Res)
    $Script:DiscPanel.Children.Clear(); $Script:DiscNote.Text = ''
    $Script:DiscCdBox.Items.Clear(); $Script:DiscDvdBox.Items.Clear()
    if (-not $Res) { [void]$Script:DiscPanel.Children.Add((New-Text 'Analyse impossible.' 13 '#FF8A80' 'Normal' -Wrap)); return }
    foreach ($c in @($Res.Checks)) {
        $mark = $(if ($c.Ok) { '✔' } else { '✖' })
        $clr = $(if ($c.Ok) { '#7CE3A1' } else { '#FF8A80' })
        [void]$Script:DiscPanel.Children.Add((New-Text ("{0}  {1} : {2}" -f $mark, $c.Label, $c.Detail) 13 $clr 'Normal' -Wrap))
    }
    $wm = $(if ($Res.Wmp) { 'installé' } else { 'absent (Fonctionnalités facultatives de Windows)' })
    $nm = $(if ($Res.NewMediaPlayer) { 'installé' } else { 'absent' })
    $t = New-Text ("Windows Media Player (hérité) : {0}. Lecteur multimédia (nouveau) : {1}." -f $wm, $nm) 12 '#B3C2D3' 'Normal' -Wrap
    $t.Margin = '0,6,0,8'
    [void]$Script:DiscPanel.Children.Add($t)
    foreach ($e in @($Res.Events)) {
        $box = $(if ([string]$e.Event -eq 'PlayCDAudioOnArrival') { $Script:DiscCdBox } else { $Script:DiscDvdBox })
        $keep = New-Object Windows.Controls.ComboBoxItem
        $keep.Content = $(if ($e.Current) { 'Ne pas changer le choix actuel (' + [string]$e.Current + ')' } else { 'Ne pas changer le choix actuel' })
        $keep.Tag = ''
        [void]$box.Items.Add($keep)
        $sel = 0; $i = 0
        foreach ($h in @($e.Handlers)) {
            $i++
            $it = New-Object Windows.Controls.ComboBoxItem
            $it.Content = [string]$h.Label + $(if ($h.Media) { '  ← lecteur multimédia Windows' } else { '' })
            $it.Tag = [string]$h.Name
            [void]$box.Items.Add($it)
            if ($h.Name -eq $e.Suggested -and $sel -eq 0) { $sel = $i }
        }
        $box.SelectedIndex = $sel
    }
}

function Show-DuplicatePhotos {
    param($Res)
    $Script:DupPanel.Children.Clear(); $Script:DupChecks.Clear(); $Script:DupGroups = @(); $Script:DupNav.Visibility = 'Collapsed'
    if (-not $Res) { $Script:DupNote.Text = 'Recherche impossible.'; return }
    $groups = @($Res.Groups | Where-Object { $_ })
    $nbin = @($groups | Where-Object { $_.Kind -eq 'bin' }).Count
    $sz = [double]$Res.Wasted
    $szt = $(if ($sz -ge 1GB) { '{0:N1} Go' -f ($sz / 1GB) } elseif ($sz -ge 1MB) { '{0:N0} Mo' -f ($sz / 1MB) } else { '{0:N0} Ko' -f ($sz / 1KB) })
    $note = ('{0} photo(s) analysée(s) : {1} groupe(s) de doublons exacts ({2} récupérables)' -f [int]$Res.Scanned, $nbin, $szt)
    if (($groups.Count - $nbin) -gt 0) { $note += (', {0} groupe(s) « même image, métadonnées différentes » (non cochés : à vous de choisir)' -f ($groups.Count - $nbin)) }
    if ([int]$Res.Online -gt 0) { $note += ('. {0} photo(s) seulement dans le nuage, non comparées' -f [int]$Res.Online) }
    $Script:DupNote.Text = $note + '.'
    if ($groups.Count -eq 0) { [void]$Script:DupPanel.Children.Add((New-Text 'Aucun doublon trouvé.' 13 '#7CE3A1' 'Normal' -Wrap)); return }
    # L'état des cases est gardé ici, indépendamment de la page affichée
    $gi = 0
    foreach ($g in $groups) {
        $gi++
        foreach ($f in @($g.Files)) {
            [void]$Script:DupChecks.Add([pscustomobject]@{ Group = $gi; Path = [string]$f.Path; Kind = [string]$g.Kind; Keep = [bool]$f.Keep; Size = [double]$f.Size; Date = $f.Date
                    Checked = [bool](-not $f.Keep -and $g.Kind -eq 'bin') })
        }
    }
    $Script:DupGroups = @(1..$gi | ForEach-Object { $n = $_; [pscustomobject]@{ Id = $n; Kind = [string]$groups[$n - 1].Kind } })
    Show-DupPage 0
}

function Get-PhotoThumb {
    # Aperçu réduit (lecture complète puis fichier relâché : la photo n'est jamais verrouillée). Rotation EXIF appliquée.
    param([string]$Path, [int]$Width = 300)
    $fs = $null
    try {
        $lp = $(if ($Path.StartsWith('\\')) { '\\?\UNC\' + $Path.Substring(2) } else { '\\?\' + $Path })
        $fs = New-Object IO.FileStream($lp, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        $rot = 0
        try {
            $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($fs, [Windows.Media.Imaging.BitmapCreateOptions]::DelayCreation, [Windows.Media.Imaging.BitmapCacheOption]::None)
            $md = $dec.Frames[0].Metadata
            $o = $null; try { $o = $md.GetQuery('/app1/ifd/{ushort=274}') } catch {}
            switch ([int]$o) { 3 { $rot = 180 } 6 { $rot = 90 } 8 { $rot = 270 } }
        } catch {}
        $fs.Position = 0
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.CreateOptions = [Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile
        $bi.DecodePixelWidth = $Width
        $bi.StreamSource = $fs
        $bi.Rotation = switch ($rot) { 90 { 'Rotate90' } 180 { 'Rotate180' } 270 { 'Rotate270' } default { 'Rotate0' } }
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    } catch { return $null } finally { if ($fs) { $fs.Dispose() } }
}

function Show-DupPage {
    param([int]$Index)
    $total = @($Script:DupGroups).Count
    if ($total -eq 0) { return }
    $pages = [math]::Ceiling($total / $Script:DupPerPage)
    if ($Index -lt 0) { $Index = 0 }
    if ($Index -ge $pages) { $Index = $pages - 1 }
    $Script:DupPageIndex = $Index
    $Script:DupPanel.Children.Clear()
    $first = $Index * $Script:DupPerPage
    $last = [math]::Min($total, $first + $Script:DupPerPage)
    $Script:DupNavText.Text = ('Groupes {0} à {1} sur {2}' -f ($first + 1), $last, $total)
    $Script:DupNav.Visibility = $(if ($pages -gt 1) { 'Visible' } else { 'Collapsed' })
    for ($k = $first; $k -lt $last; $k++) {
        $grp = $Script:DupGroups[$k]
        $items = @($Script:DupChecks | Where-Object { $_.Group -eq $grp.Id })
        $lbl = $(if ($grp.Kind -eq 'pix') { 'même image, métadonnées différentes' } else { 'identiques octet par octet' })
        $h = New-Text ('Groupe {0} · {1} · {2} photos' -f $grp.Id, $lbl, $items.Count) 14 '#63E6D1' 'SemiBold'
        $h.Margin = '0,14,0,6'
        [void]$Script:DupPanel.Children.Add($h)
        $wrap = New-Object Windows.Controls.WrapPanel
        foreach ($it in $items) { [void]$wrap.Children.Add((New-DupTile $it)) }
        [void]$Script:DupPanel.Children.Add($wrap)
    }
    if ($pages -gt 1) {
        $bottom = New-Object Windows.Controls.WrapPanel
        $bottom.Margin = '0,12,0,0'
        foreach ($bt in @((New-Btn '◀ Groupes précédents' @{ Fn = { Show-DupPage ($Script:DupPageIndex - 1) } }), (New-Btn 'Groupes suivants ▶' @{ Fn = { Show-DupPage ($Script:DupPageIndex + 1) } }))) {
            [void]$Script:ActionButtons.Remove($bt)   # recréés à chaque page : ne pas les accumuler
            [void]$bottom.Children.Add($bt)
        }
        [void]$Script:DupPanel.Children.Add($bottom)
    }
}

function Update-DupTileLook {
    param($Tile, $Item)
    $Tile.BorderBrush = (Br $(if ($Item.Checked) { '#FF8A80' } elseif ($Item.Keep) { '#7CE3A1' } else { '#40566C' }))
}

function New-DupTile {
    param($Item)
    $bd = New-Object Windows.Controls.Border
    $bd.Width = 236; $bd.Margin = '0,0,12,12'; $bd.Padding = '8'; $bd.CornerRadius = 8; $bd.BorderThickness = 2
    $bd.Background = (Br '#1B1E24')
    $sp = New-Object Windows.Controls.StackPanel
    $imgBox = New-Object Windows.Controls.Border
    $imgBox.Height = 170; $imgBox.Background = (Br '#111317'); $imgBox.CornerRadius = 6
    $thumb = Get-PhotoThumb $Item.Path 320
    if ($thumb) {
        $img = New-Object Windows.Controls.Image
        $img.Source = $thumb; $img.Stretch = 'Uniform'
        $imgBox.Child = $img
    } else {
        $t = New-Text 'Aperçu indisponible (format RAW ou HEIC sans extension Windows)' 12 '#B3C2D3' 'Normal' -Wrap
        $t.TextAlignment = 'Center'; $t.VerticalAlignment = 'Center'; $t.Margin = '10'
        $imgBox.Child = $t
    }
    $imgBox.Tag = $Item.Path
    $imgBox.Cursor = 'Hand'
    $imgBox.ToolTip = $Item.Path
    $imgBox.Add_MouseLeftButtonDown({ param($s, $e) try { if ($e.ClickCount -eq 2 -and (Test-Path -LiteralPath ([string]$s.Tag))) { Start-Process -FilePath ([string]$s.Tag) } } catch {} })
    [void]$sp.Children.Add($imgBox)
    $name = New-Text ([IO.Path]::GetFileName($Item.Path)) 13 '#ECEDEF' 'SemiBold'
    $name.TextTrimming = 'CharacterEllipsis'; $name.Margin = '0,8,0,0'; $name.ToolTip = $Item.Path
    [void]$sp.Children.Add($name)
    $dir = New-Text ([IO.Path]::GetDirectoryName($Item.Path)) 11.5 '#B3C2D3' 'Normal'
    $dir.TextTrimming = 'CharacterEllipsis'; $dir.ToolTip = $Item.Path
    [void]$sp.Children.Add($dir)
    $len = [double]$Item.Size
    $st = $(if ($len -ge 1MB) { '{0:N1} Mo' -f ($len / 1MB) } else { '{0:N0} Ko' -f ($len / 1KB) })
    $dt = ''; try { $dt = ([datetime]$Item.Date).ToString('dd/MM/yyyy HH:mm') } catch {}
    [void]$sp.Children.Add((New-Text ($dt + '  ·  ' + $st) 11.5 '#B3C2D3' 'Normal'))
    if ($Item.Keep) { $kp = New-Text 'Proposée à garder' 12 '#7CE3A1' 'Medium'; $kp.Margin = '0,4,0,0'; [void]$sp.Children.Add($kp) }
    $cb = New-Check 'Mettre de côté' ([bool]$Item.Checked)
    $cb.Margin = '0,6,0,0'
    $cb.Tag = @{ Item = $Item; Tile = $bd }
    $cb.Add_Click({ param($s, $e) try { $s.Tag.Item.Checked = [bool]$s.IsChecked; Update-DupTileLook $s.Tag.Tile $s.Tag.Item } catch {} })
    [void]$sp.Children.Add($cb)
    $kb = New-Text 'Garder celle-ci' 12.5 '#63E6D1' 'Medium'
    $kb.Margin = '0,6,0,0'; $kb.Cursor = 'Hand'; $kb.TextDecorations = [Windows.TextDecorations]::Underline
    $kb.Tag = $Item
    $kb.Add_MouseLeftButtonUp({
            param($s, $e)
            try {
                $me = $s.Tag
                foreach ($x in @($Script:DupChecks | Where-Object { $_.Group -eq $me.Group })) { $x.Checked = ($x.Path -ne $me.Path) }
                Show-DupPage $Script:DupPageIndex
            } catch {}
        })
    [void]$sp.Children.Add($kb)
    $bd.Child = $sp
    Update-DupTileLook $bd $Item
    return $bd
}

function Refresh-DuplicateSessions {
    $cb = $Script:DupSessionBox
    if (-not $cb) { return }
    $cb.Items.Clear()
    try {
        $root = Join-Path $Script:LogDir 'Doublons'
        if (Test-Path -LiteralPath $root) {
            foreach ($f in @(Get-ChildItem -LiteralPath $root -Filter 'Doublons_*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
                $sess = $f.BaseName -replace '^Doublons_', ''
                if ($sess -notmatch '^\d{8}_\d{6}$') { continue }
                $n = 0; try { $n = @((Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json).Items).Count } catch {}
                $it = New-Object Windows.Controls.ComboBoxItem
                $it.Content = ('Mise de côté du {0:dd/MM/yyyy HH:mm}  ·  {1} photo(s)' -f [datetime]::ParseExact($sess, 'yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture), $n)
                $it.Tag = $sess
                [void]$cb.Items.Add($it)
            }
        }
    } catch {}
    if ($cb.Items.Count -gt 0) { $cb.SelectedIndex = 0 }
}

function Refresh-PrinterBackups {
    $cb = $Script:PrnBackupBox
    if (-not $cb) { return }
    $cb.Items.Clear()
    try {
        $root = Join-Path $Script:LogDir 'Imprimantes'
        if (Test-Path -LiteralPath $root) {
            foreach ($f in @(Get-ChildItem -LiteralPath $root -Filter *.printerExport -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
                $it = New-Object Windows.Controls.ComboBoxItem
                $it.Content = ("{0}  ({1:dd/MM/yyyy HH:mm})" -f $f.BaseName, $f.LastWriteTime)
                $it.Tag = [string]$f.BaseName
                [void]$cb.Items.Add($it)
            }
        }
    } catch {}
    if ($cb.Items.Count -gt 0) { $cb.SelectedIndex = 0 }
}

function New-ToggleButton {
    # Bouton « Tout cocher / Tout décocher » : agit directement sur la liste demandée.
    param([string]$Text, [string]$Which, [bool]$Value)
    $b = New-Object Windows.Controls.Button
    $b.Content = $Text; $b.Style = $Script:Window.FindResource('Btn'); $b.Margin = '8,4,0,4'
    $b.Tag = @($Which, $Value)
    $b.Add_Click({ param($s, $e)
        try {
            $w = [string]$s.Tag[0]; $v = [bool]$s.Tag[1]
            $lst = @(); if ($w -eq 'up') { $lst = $Script:UpChecks.ToArray() } elseif ($w -eq 'ghost') { $lst = $Script:GhostChecks.ToArray() } elseif ($w -eq 'prn') { $lst = $Script:PrnChecks.ToArray() }
            foreach ($c in $lst) { if ($c.IsEnabled) { $c.IsChecked = $v } }
        } catch { Add-Console ('  [!]   ' + $_.Exception.Message) 'Yellow' }
    })
    return $b
}

function Build-Drivers {
    $p = New-Page 'drivers' 'Pilotes' 'Analyse de tous les pilotes, mise à jour par Windows Update avec des règles strictes (jamais plus ancien, pilote de Windows gardé s''il est plus récent), outils officiels pour la carte graphique et le fabricant, ménage des anciennes versions : tout est sauvegardé avant.'

    # --- Barre d'onglets
    $tabs = @(@('upd', 'Mises à jour'), @('store', 'Pilotes installés'), @('add', 'Ajouter un pilote'), @('ghost', 'Appareils absents'), @('bak', 'Sauvegardes'))
    $tb = New-Object Windows.Controls.WrapPanel
    $tb.Margin = '0,0,0,16'
    foreach ($t in $tabs) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $t[1]; $b.Style = $Script:Window.FindResource('Btn'); $b.Margin = '0,0,8,4'; $b.Tag = [string]$t[0]
        $b.Add_Click({ param($s, $e) try { Show-DriverTab ([string]$s.Tag) } catch {} })
        [void]$tb.Children.Add($b)
        $pn = New-Object Windows.Controls.StackPanel
        $pn.Visibility = 'Collapsed'
        $Script:DrvTabs[[string]$t[0]] = @{ Button = $b; Panel = $pn }
    }
    [void]$p.Children.Add($tb)

    # =============== Mises à jour
    $u = New-Card 'Analyse et mise à jour des pilotes' 'Vérifie tous les appareils du PC et compare chaque pilote à ce que Windows Update propose pour ce matériel exact (pilotes signés, classés par Windows). Règles : jamais un pilote plus ancien que celui en place, jamais à la place d''un pilote de Windows plus récent ; carte graphique : dernier pilote par l''outil officiel du fabricant. Avant installation : point de restauration et sauvegarde du pilote en place ; après : vérification de l''appareil, puis retrait de l''ancienne version si elle ne sert plus.'
    $cs = New-Spec 'tools' 'Get-DriverAnalysis' 'Analyse des pilotes' @{} '' { param($r) Show-DriverAnalysis $r }
    $ci = New-Spec 'tools' '' 'Installation des pilotes'
    $ci.CodeFn = {
        $it = @($Script:UpChecks | Where-Object { $_.IsChecked -and ([string]$_.Tag) -match '^[0-9a-fA-F-]{36}$' } | ForEach-Object { "'" + [string]$_.Tag + "'" } | Sort-Object -Unique)
        if ($it.Count -eq 0) { Add-Console 'Pilotes : aucune mise à jour cochée.' 'Yellow'; return '' }
        return ('Install-DriverSelection -Ids @(' + ($it -join ',') + ')')
    }
    $ci.ConfirmFn = { "Installer {0} pilote(s) depuis Windows Update ? Un point de restauration et une copie des pilotes en place sont faits avant ; chaque pilote est revérifié juste avant l'installation. L'écran peut clignoter et un redémarrage peut être demandé." -f @($Script:UpChecks | Where-Object { $_.IsChecked }).Count }
    $ci.OnDone = { param($r) $Script:UpPanel.Children.Clear(); $Script:UpChecks.Clear(); $Script:UpSummary.Text = 'Terminé. Relancez l''analyse pour vérifier ce qui reste (après redémarrage si Windows le demande).'; try { Refresh-DriverBackups } catch {} }
    $ub = New-Object Windows.Controls.WrapPanel
    $ub.Margin = '0,14,0,0'
    $b1 = New-Btn 'Analyser les pilotes' $cs -Primary; $b1.Margin = '0,4,0,4'
    [void]$ub.Children.Add($b1)
    [void]$ub.Children.Add((New-Btn 'Installer les mises à jour cochées' $ci -Primary))
    [void]$ub.Children.Add((New-ToggleButton 'Tout cocher' 'up' $true))
    [void]$ub.Children.Add((New-ToggleButton 'Tout décocher' 'up' $false))
    [void]$ub.Children.Add((New-Btn 'Gestionnaire de périphériques' @{ Fn = { try { Start-Process 'devmgmt.msc' } catch {} } }))
    [void]$u.Body.Children.Add($ub)
    $Script:UpSummary = New-Text 'Cliquez sur « Analyser les pilotes » : l''analyse ne modifie rien (1 à 3 minutes, Windows Update est interrogé).' 13 '#63E6D1' 'Medium' -Wrap
    $Script:UpSummary.Margin = '0,12,0,8'
    [void]$u.Body.Children.Add($Script:UpSummary)
    $uh = New-TableRow $Script:UpCols @('Appareil', 'Classe', 'Pilote en place', 'Proposé (Windows Update)', 'Décision') -Header
    $uh.Margin = '0,0,18,0'
    [void]$u.Body.Children.Add($uh)
    $Script:UpPanel = New-Object Windows.Controls.StackPanel
    [void]$u.Body.Children.Add((New-ScrollList $Script:UpPanel 380))
    [void]$u.Body.Children.Add((New-Text 'Seuls les appareils à traiter sont listés ; les autres sont à jour. Clic droit sur un appareil : ses propriétés Windows.' 12 '#B3C2D3' 'Normal' -Wrap))
    $u.Body.Children[$u.Body.Children.Count - 1].Margin = '0,8,0,0'
    [void]$Script:DrvTabs['upd'].Panel.Children.Add($u.Card)

    $vc = New-Card 'Outils officiels des fabricants' 'Carte graphique : c''est le dernier pilote du fabricant qui compte, pas celui de Windows Update. Fabricant du PC : pilotes et BIOS propres au modèle. Appareils sans pilote (SMBus, Serial IO…) : paquet chipset signé, qui sert de « null driver » ; la Toolbox n''installe jamais de pilote non signé. La liste se remplit après l''analyse.'
    $Script:DrvVendorPanel = New-Object Windows.Controls.StackPanel
    [void]$Script:DrvVendorPanel.Children.Add((New-Text 'Lancez l''analyse pour voir les outils utiles à ce PC.' 13 '#B3C2D3' 'Normal' -Wrap))
    [void]$vc.Body.Children.Add($Script:DrvVendorPanel)
    [void]$Script:DrvTabs['upd'].Panel.Children.Add($vc.Card)

    # Windows Update qui propose (et réinstalle) un pilote Intel plus ancien que celui en place
    $ic = New-Card 'Windows Update : pilotes Intel plus anciens' 'Sur certains PC, Windows Update propose et réinstalle sans cesse un pilote Intel plus ancien que celui en place (graphique, Wi-Fi, Bluetooth, audio, chipset). L''analyse dit si ce PC est concerné ; « Masquer » cache uniquement ces propositions-là dans Windows Update (comme l''outil wushowhide de Microsoft). Les pilotes Intel plus récents et toutes les autres mises à jour restent proposés. Réversible.' 'Annulable' 'g'
    $Script:IntelWuNote = New-Text 'Cliquez sur « Analyser » (1 à 3 minutes, lecture seule).' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:IntelWuNote.Margin = '0,8,0,4'
    [void]$ic.Body.Children.Add($Script:IntelWuNote)
    $iw = New-Object Windows.Controls.WrapPanel
    $iw.Margin = '-8,6,0,0'
    [void]$iw.Children.Add((New-Btn 'Analyser' (New-Spec 'tools' 'Get-IntelWuDowngrades' 'Pilotes Intel plus anciens : analyse' @{} '' { param($r) Show-IntelWuState $r }) -Primary))
    [void]$iw.Children.Add((New-Btn 'Masquer les pilotes Intel plus anciens' (New-Spec 'tools' 'Hide-IntelWuDowngrades' 'Pilotes Intel plus anciens masqués' @{} 'Masquer dans Windows Update les pilotes Intel plus anciens que ceux en place ? Ils ne seront plus proposés ni installés automatiquement. Annulable avec « Ne plus masquer ».' { param($r) try { $Script:IntelWuNote.Text = 'Terminé. « Analyser » pour voir le nouvel état.' } catch {} })))
    [void]$iw.Children.Add((New-Btn 'Ne plus masquer' (New-Spec 'tools' 'Show-IntelWuDowngrades' 'Pilotes Intel de nouveau proposés' @{} '' { param($r) try { $Script:IntelWuNote.Text = 'Terminé. « Analyser » pour voir le nouvel état.' } catch {} })))
    [void]$ic.Body.Children.Add($iw)
    [void]$Script:DrvTabs['upd'].Panel.Children.Add($ic.Card)

    # =============== Pilotes installés (magasin)
    $c = New-Card 'Pilotes installés (magasin de pilotes)' 'Les pilotes tiers conservés par Windows, comme dans DriverStore Explorer. Les anciennes versions (une plus récente existe) peuvent être supprimées pour gagner de la place. Une copie de chaque pilote supprimé est d''abord enregistrée dans C:\BJMPC-Logs\Pilotes ; un pilote utilisé par un appareil est refusé par Windows, ceux nécessaires au démarrage sont protégés.' 'Sauvegarde automatique' 'g'
    $an = New-Spec 'tools' 'Get-DriverStoreList' 'Analyse du magasin de pilotes' @{} '' { param($r) Show-DriverList $r; Set-DriverChecks 'none' }
    $rm = New-Spec 'tools' '' 'Suppression de pilotes'
    $rm.CodeFn = {
        $n = @(Get-ShownDrivers | Where-Object { $_.Check.IsChecked } | ForEach-Object { "'" + ([string]$_.Check.Tag -replace '[^A-Za-z0-9.]', '') + "'" })
        if ($n.Count -eq 0) { return '' }
        return ('Remove-DriverPackages -Infs @(' + ($n -join ',') + ')')
    }
    $rm.ConfirmFn = {
        $sel = @(Get-ShownDrivers | Where-Object { $_.Check.IsChecked })
        $un = @($sel | Where-Object { -not $_.Info.InUse }).Count
        $t = "Supprimer {0} pilote(s) du magasin ? Une copie est d'abord enregistrée dans C:\BJMPC-Logs\Pilotes (restauration possible depuis l'onglet Sauvegardes). Un pilote encore utilisé sera refusé par Windows." -f $sel.Count
        if ($un -gt 0) { $t += " Attention : $un de ces pilotes n'ont aucun appareil branché en ce moment ; ils resserviront si l'appareil est rebranché (pensez aux imprimantes, clés USB, périphériques de bureau)." }
        return $t
    }
    $rm.OnDone = { param($r) $Script:DrvPanel.Children.Clear(); $Script:DrvChecks.Clear(); $Script:DrvRows.Clear(); $Script:DrvInfo = @{}; $Script:DrvCountText.Text = 'Terminé. Relancez l''analyse pour actualiser la liste.'; Refresh-DriverBackups }
    $Script:DrvView = New-Combo @(@('Tous les pilotes', 'all'), @('Anciennes versions', 'old'), @('Sans appareil branché', 'unused')) 200
    $Script:DrvView.Add_SelectionChanged({ try { Set-DriverFilter } catch {} })
    $Script:DrvFilter = New-Object Windows.Controls.TextBox
    $Script:DrvFilter.MinWidth = 220; $Script:DrvFilter.Padding = '6,4'; $Script:DrvFilter.ToolTip = 'Filtrer la liste (nom, éditeur, classe, appareil)'
    $Script:DrvFilter.Add_TextChanged({ try { Set-DriverFilter } catch {} })
    $bar = New-Object Windows.Controls.WrapPanel
    $bar.Margin = '0,14,0,0'
    $ba = New-Btn 'Analyser' $an -Primary; $ba.Margin = '0,4,0,4'
    [void]$bar.Children.Add($ba)
    $bo = New-Object Windows.Controls.Button
    $bo.Content = 'Cocher les anciennes versions'; $bo.Style = $Script:Window.FindResource('Btn'); $bo.Margin = '8,4,0,4'
    $bo.Add_Click({ try { Set-DriverChecks 'old' } catch {} })
    [void]$bar.Children.Add($bo)
    $bn = New-Object Windows.Controls.Button
    $bn.Content = 'Tout décocher'; $bn.Style = $Script:Window.FindResource('Btn'); $bn.Margin = '8,4,0,4'
    $bn.Add_Click({ try { Set-DriverChecks 'none' } catch {} })
    [void]$bar.Children.Add($bn)
    [void]$bar.Children.Add((New-Btn 'Supprimer la sélection' $rm -Primary))
    [void]$bar.Children.Add((New-Btn 'Exporter en CSV' @{ Fn = { try { Export-DriverCsv } catch { Add-Console $_.Exception.Message 'Red' } } }))
    [void]$c.Body.Children.Add($bar)
    $bar2 = New-Object Windows.Controls.WrapPanel
    $bar2.Margin = '0,6,0,0'
    [void]$bar2.Children.Add((New-OptionPair 'Afficher :' $Script:DrvView))
    $fp = New-OptionPair 'Filtrer :' $Script:DrvFilter
    [void]$bar2.Children.Add($fp)
    [void]$c.Body.Children.Add($bar2)
    $Script:DrvCountText = New-Text 'Aucun pilote sélectionné' 13 '#63E6D1' 'Medium'
    $Script:DrvCountText.Margin = '0,10,0,8'
    [void]$c.Body.Children.Add($Script:DrvCountText)
    $sh = New-TableRow $Script:StoreCols @('Pilote', 'Éditeur', 'Classe', 'Appareil', 'Version', 'Date', 'Taille', 'État') -Header
    $sh.Margin = '0,0,18,0'
    [void]$c.Body.Children.Add($sh)
    $Script:DrvPanel = New-Object Windows.Controls.StackPanel
    [void]$c.Body.Children.Add((New-ScrollList $Script:DrvPanel 400))
    [void]$c.Body.Children.Add((New-Text '« Aucun appareil branché » ne veut pas dire « inutile » : imprimantes, périphériques USB, antivirus ou services réseau peuvent y figurer. Décochez ce dont vous n''êtes pas sûr.' 12 '#C9A227' 'Normal' -Wrap))
    $c.Body.Children[$c.Body.Children.Count - 1].Margin = '0,8,0,0'
    [void]$Script:DrvTabs['store'].Panel.Children.Add($c.Card)

    # =============== Ajouter un pilote téléchargé
    $k = New-Card 'Ajouter un pilote téléchargé' 'Pour un appareil que le catalogue ne propose pas : téléchargez le pilote sur le site du constructeur (dossier ou .zip) dans Téléchargements. Il est contrôlé avant tout ajout ; sans accord de votre part rien n''est installé.' 'Contrôlé' 'g'
    $fd = New-Spec 'tools' 'Find-DownloadedDrivers' 'Recherche des pilotes téléchargés' @{} '' { param($r) Show-DownloadedDrivers $r }
    $Script:DlBox = New-Object Windows.Controls.ComboBox
    $Script:DlBox.MinWidth = 520; $Script:DlBox.Padding = '8,4'; $Script:DlBox.Margin = '0,0,8,0'
    $Script:CmbOpen = New-Combo @(@('Strict : signature WHQL Microsoft obligatoire (recommandé)', 'strict'), @('Ouvert : signature valide d''un autre éditeur acceptée', 'open')) 430
    $fa = New-Spec 'tools' '' 'Ajout de pilote (dossier)'
    $fa.CodeFn = { $f = Get-SelectedDownload; if (-not $f) { return '' }; return ("Add-DriverFromFolder -Path '" + ($f -replace "(['\u2018\u2019\u201A\u201B])", '$1$1') + "' -Install" + $(if (Test-OpenLevel) { ' -Level 3' } else { '' })) }
    $fa.ConfirmFn = { if (Test-OpenLevel) { "NIVEAU OUVERT : contrôler le pilote « {0} » puis l'installer, même si sa signature n'est pas celle de Microsoft ? La signature doit rester valide (un pilote non signé ou altéré est refusé). Ce pilote n'est pas certifié WHQL : à réserver aux appareils introuvables en mode strict. Un point de restauration est créé avant." -f (Get-SelectedDownload -Name) } else { "Contrôler le pilote « {0} » puis l'installer ? Seul un pilote signé WHQL par Microsoft est accepté ; sinon rien n'est modifié. Un point de restauration est créé avant." -f (Get-SelectedDownload -Name) } }
    $fs = New-Spec 'tools' '' 'Ajout de pilote (dossier)'
    $fs.CodeFn = { $f = Get-SelectedDownload; if (-not $f) { return '' }; return ("Add-DriverFromFolder -Path '" + ($f -replace "(['\u2018\u2019\u201A\u201B])", '$1$1') + "'" + $(if (Test-OpenLevel) { ' -Level 3' } else { '' })) }
    $fs.ConfirmFn = { "Contrôler le pilote « {0} » puis l'ajouter au magasin de pilotes (sans l'installer sur un appareil) ?" -f (Get-SelectedDownload -Name) }
    $kb = New-Object Windows.Controls.WrapPanel
    $kb.Margin = '0,14,0,0'
    $kf = New-Btn '1. Chercher dans Téléchargements' $fd -Primary; $kf.Margin = '0,4,0,4'
    [void]$kb.Children.Add($kf)
    [void]$k.Body.Children.Add($kb)
    $kr = New-Object Windows.Controls.WrapPanel
    $kr.Margin = '0,8,0,0'
    [void]$kr.Children.Add($Script:DlBox)
    [void]$k.Body.Children.Add($kr)
    [void]$k.Body.Children.Add((New-OptionPair 'Contrôle :' $Script:CmbOpen))
    $kc = New-Object Windows.Controls.WrapPanel
    $kc.Margin = '0,10,0,0'
    $ki = New-Btn '2. Installer le pilote choisi' $fa -Primary; $ki.Margin = '0,4,0,4'
    [void]$kc.Children.Add($ki)
    [void]$kc.Children.Add((New-Btn 'Ajouter au magasin seulement' $fs))
    [void]$k.Body.Children.Add($kc)
    [void]$Script:DrvTabs['add'].Panel.Children.Add($k.Card)

    # =============== Appareils absents
    $gc = New-Card 'Appareils absents (fantômes)' 'Windows garde la trace des appareils qui ne sont plus branchés (anciennes clés USB, disques externes, écrans, claviers, souris, webcams…). Seuls ceux absents depuis 15 jours ou plus sont proposés ; un appareil dont la date est inconnue ne l''est jamais. Rebranché, l''appareil est réinstallé tout seul par Windows. Les cartes réseau, appareils Bluetooth, ports série et imprimantes ne sont jamais proposés : les supprimer ferait perdre une adresse IP fixe, un appairage, un numéro de port ou des réglages d''impression. Rien n''est coché d''office ; la liste est enregistrée avant suppression.' 'Réversible' 'g'
    $gs = New-Spec 'tools' 'Get-GhostDevices' 'Recherche des appareils absents' @{} '' { param($r) Show-GhostList $r }
    $gr = New-Spec 'tools' '' 'Suppression des appareils absents'
    $gr.CodeFn = {
        $ids = @($Script:GhostChecks | Where-Object { $_.IsChecked } | ForEach-Object { "'" + ([string]$_.Tag -replace '[^A-Za-z0-9_\\&\.\-\{\}#]', '') + "'" })
        if ($ids.Count -eq 0) { return '' }
        return ('Remove-GhostDevices -Instances @(' + ($ids -join ',') + ')')
    }
    $gr.ConfirmFn = { "Supprimer {0} entrée(s) d'appareils absents depuis 15 jours ou plus ? Le pilote n'est pas retiré du magasin : si l'appareil est rebranché, Windows le reconnaît et le réinstalle." -f @($Script:GhostChecks | Where-Object { $_.IsChecked }).Count }
    $gr.OnDone = { param($r) $Script:GhostPanel.Children.Clear(); $Script:GhostChecks.Clear(); [void]$Script:GhostPanel.Children.Add((New-Text 'Terminé. Relancez la recherche pour actualiser.' 13 '#B3C2D3')) }
    $gb = New-Object Windows.Controls.WrapPanel
    $gb.Margin = '0,14,0,8'
    $g1 = New-Btn 'Rechercher' $gs -Primary; $g1.Margin = '0,4,0,4'
    [void]$gb.Children.Add($g1)
    [void]$gb.Children.Add((New-Btn 'Supprimer la sélection' $gr -Primary))
    [void]$gb.Children.Add((New-ToggleButton 'Tout cocher' 'ghost' $true))
    [void]$gb.Children.Add((New-ToggleButton 'Tout décocher' 'ghost' $false))
    [void]$gc.Body.Children.Add($gb)
    $gh = New-TableRow $Script:GhostCols @('Appareil', 'Classe', 'Dernière présence', 'Absent') -Header
    $gh.Margin = '0,0,18,0'
    [void]$gc.Body.Children.Add($gh)
    $Script:GhostPanel = New-Object Windows.Controls.StackPanel
    [void]$gc.Body.Children.Add((New-ScrollList $Script:GhostPanel 340))
    [void]$Script:DrvTabs['ghost'].Panel.Children.Add($gc.Card)

    # =============== Sauvegardes
    $r = New-Card 'Sauvegarde et restauration' 'Exportez tous les pilotes tiers, ou réinstallez ceux d''une sauvegarde (créée ici, lors d''une mise à jour ou lors d''une suppression).' '' 'n'
    Add-Row $r.Body 'Sauvegarder tous les pilotes tiers' 'Copie tous les pilotes installés dans C:\BJMPC-Logs\Pilotes.' '' 'n' @((New-Btn 'Sauvegarder' (New-Spec 'tools' 'Export-DriversBackup' 'Sauvegarde des pilotes')))
    $Script:DrvBackupBox = New-Object Windows.Controls.ComboBox
    $Script:DrvBackupBox.MinWidth = 340; $Script:DrvBackupBox.Padding = '8,4'; $Script:DrvBackupBox.Margin = '0,0,8,0'
    $rs = New-Spec 'tools' '' 'Restauration de pilotes'
    $rs.CodeFn = {
        $i = $Script:DrvBackupBox.SelectedItem
        if (-not $i -or -not $i.Tag) { Add-Console 'Aucune sauvegarde sélectionnée.' 'Yellow'; return '' }
        $n = [string]$i.Tag
        if ($n -notmatch '^[A-Za-z0-9][A-Za-z0-9_.\-]*$') { return '' }
        return ("Restore-DriverBackup -Name '" + $n + "'")
    }
    $rs.ConfirmFn = { "Réinstaller les pilotes de la sauvegarde « {0} » ?" -f $(try { [string]$Script:DrvBackupBox.SelectedItem.Tag } catch { '' }) }
    $rrow = New-Object Windows.Controls.StackPanel
    $rrow.Orientation = 'Horizontal'; $rrow.Margin = '0,14,0,0'
    [void]$rrow.Children.Add($Script:DrvBackupBox)
    $rb = New-Btn 'Restaurer' $rs; $rb.Margin = '0,0,0,0'
    [void]$rrow.Children.Add($rb)
    $act = New-Object Windows.Controls.Button
    $act.Content = 'Actualiser la liste'; $act.Style = $Script:Window.FindResource('Btn'); $act.Margin = '8,0,0,0'
    $act.Add_Click({ try { Refresh-DriverBackups } catch {} })
    [void]$rrow.Children.Add($act)
    [void]$r.Body.Children.Add($rrow)
    [void]$Script:DrvTabs['bak'].Panel.Children.Add($r.Card)
    Refresh-DriverBackups

    foreach ($t in $tabs) { [void]$p.Children.Add($Script:DrvTabs[[string]$t[0]].Panel) }
    Show-DriverTab 'upd'
}


#endregion
# ================================================================ RÉSUMÉ POUR LE CLIENT (journal de session, textes simples, avatar animé et voix)
#region Résumé client

$Script:SessionLog = New-Object System.Collections.ArrayList
$Script:RunFlags = @{ Fail = 0; Warn = 0 }
$Script:SessionFile = Join-Path $Script:LogDir ("Session_{0}_{1}.json" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd'))

# Catégories dans l'ordre où elles sont racontées.
$Script:SumCats = [ordered]@{
    verif   = 'Les vérifications'
    repar   = 'Les réparations'
    vitesse = 'Pour que ça aille plus vite'
    prive   = 'Votre vie privée'
    net     = 'Votre connexion Internet'
    menage  = 'Le ménage'
    logi    = 'Vos logiciels'
    secu    = 'Votre protection'
    filet   = 'Votre filet de sécurité'
}

function Join-French {
    param([string[]]$Items)
    $a = @($Items | Where-Object { $_ })
    if ($a.Count -eq 0) { return '' }
    if ($a.Count -eq 1) { return $a[0] }
    return (($a[0..($a.Count - 2)] -join ', ') + ' et ' + $a[-1])
}

function Get-AppDisplayName {
    param([string]$Id)
    $row = @($Script:AppCatalog | Where-Object { [string]$_[2] -eq $Id } | Select-Object -First 1)
    if ($row.Count -gt 0 -and $row[0]) { return [string]$row[0][1] }
    return ''
}

function Get-PackageDisplayName {
    param([string]$Name)
    try {
        if (-not $Script:BloatRows) { $Script:BloatRows = Import-Catalog 'BJMPC-Outils-Win11.ps1' 'BloatCatalog' }
        foreach ($r in $Script:BloatRows) { if ($Name -like [string]$r[0]) { return [string]$r[1] } }
    } catch {}
    return ''
}

# Chaque entrée : K = motif cherché dans "code|titre", C = catégorie, T = phrase (ou bloc qui rend des phrases).
$Script:PlainMap = @(
    @{ K = '^Test-WingetCatalog|^Get-BloatApps|¦Recherche winget|^Show-State|¦État des optimisations|¦Annulation de la sélection|¦Retour à l.état d.origine'; C = 'skip'; T = '' }
    @{ K = '^Get-DriverStoreList|¦Analyse du magasin de pilotes'; C = 'skip'; T = '' }
    @{ K = '^Show-HardwareProfile|¦Profil matériel'; C = 'verif'; T = 'Nous avons relevé les caractéristiques de votre ordinateur pour bien adapter nos réglages.' }
    @{ K = '^Get-SystemSummary|^Export-SystemInfo|¦Informations système'; C = 'verif'; T = 'Nous avons noté les caractéristiques de votre ordinateur.' }
    @{ K = '^Get-StorageHealth|¦Santé des disques'; C = 'verif'; T = 'Nous avons contrôlé l''état de santé de vos disques, là où vos fichiers sont rangés.' }
    @{ K = '^Get-HardwareErrors|¦Erreurs matérielles'; C = 'verif'; T = 'Nous avons cherché des signes de panne dans votre ordinateur.' }
    @{ K = '^New-EnergyReport|¦Rapport énergétique'; C = 'verif'; T = 'Nous avons fait un bilan de la consommation d''énergie de votre ordinateur.' }
    @{ K = '^New-BatteryReport|¦Rapport de batterie'; C = 'verif'; T = 'Nous avons contrôlé l''état de votre batterie.' }
    @{ K = '^Test-NetworkQuality|¦Qualité de la connexion|^Get-WifiInfo|^New-WlanReport|¦Rapport Wi-Fi'; C = 'verif'; T = 'Nous avons testé la qualité de votre connexion Internet.' }
    @{ K = '^Get-SecurityAudit|¦Audit de sécurité'; C = 'verif'; T = 'Nous avons contrôlé le niveau de protection de votre ordinateur.' }
    @{ K = '^Get-PendingUpdates|¦Mises à jour Windows$'; C = 'verif'; T = 'Nous avons vérifié s''il manquait des mises à jour de Windows.' }
    @{ K = '^Get-WingetUpdates|¦Applications à mettre à jour'; C = 'verif'; T = 'Nous avons cherché quels logiciels avaient besoin d''une mise à jour.' }
    @{ K = '^Get-StartupItems|¦Programmes au démarrage'; C = 'verif'; T = 'Nous avons regardé quels programmes se lancent tout seuls au démarrage.' }
    @{ K = '^Get-LicenseInfo|¦Licence Windows'; C = 'verif'; T = 'Nous avons vérifié que votre Windows est bien activé.' }
    @{ K = '^Start-MemoryDiagnostic|¦Diagnostic de la mémoire'; C = 'verif'; T = 'Nous avons préparé un test de la mémoire de votre ordinateur. Il se fera au prochain démarrage.' }
    @{ K = '^Invoke-GuidedService '; C = 'repar'; T = 'Nous avons démarré le service et vérifié son état. Il reste à tester la fonction concernée.' }
    @{ K = '^Invoke-FullSequence|¦Séquence complète'; C = 'repar'; T = 'Nous avons lancé les contrôles de Windows et du disque. Le résultat détaillé figure dans le journal.' }
    @{ K = '^Invoke-SFC|¦SFC'; C = 'repar'; T = 'Nous avons lancé la vérification des fichiers système de Windows.' }
    @{ K = '^Get-SearchSysMainState'; C = 'skip'; T = '' }
    @{ K = '^Repair-SearchService'; C = 'repar'; T = 'Nous avons remis en place la recherche de Windows, qui avait été désactivée ou supprimée.' }
    @{ K = '^Repair-SysMainService'; C = 'repar'; T = 'Nous avons remis en place le service qui accélère l''ouverture des applications, qui avait été désactivé ou supprimé.' }
    @{ K = '^Invoke-DISM|¦DISM'; C = 'repar'; T = 'Nous avons contrôlé le cœur de Windows pour nous assurer qu''il est en bon état.' }
    @{ K = '¦CHKDSK \(planification\)'; C = 'repar'; T = 'Nous avons programmé une vérification approfondie de votre disque. Elle se fera au prochain démarrage et peut prendre un peu de temps.' }
    @{ K = '^Invoke-Chkdsk|¦CHKDSK'; C = 'repar'; T = 'Nous avons demandé une vérification du disque.' }
    @{ K = '^Repair-WMI|¦WMI'; C = 'repar'; T = 'Nous avons vérifié que Windows sait bien s''informer sur votre ordinateur.' }
    @{ K = '^Reset-Services|¦Services Windows'; C = 'repar'; T = 'Nous avons remis en ordre les petits programmes de fond dont Windows a besoin.' }
    @{ K = '^Reset-Network'; C = 'repar'; T = 'Nous avons remis à zéro la connexion à Internet de votre ordinateur, pour corriger d''éventuelles coupures ou lenteurs.' }
    @{ K = '^Reset-WindowsUpdate'; C = 'repar'; T = 'Nous avons réinitialisé les caches de Windows Update. Une recherche de mises à jour permettra de confirmer le résultat.' }
    @{ K = '^Reset-Graphics|¦Options graphiques'; C = 'repar'; T = 'Nous avons remis à zéro les réglages de l''affichage de votre écran.' }
    @{ K = '^Clear-ShellCaches|¦Caches$'; C = 'repar'; T = 'Nous avons rafraîchi l''affichage des icônes et des aperçus de vos images.' }
    @{ K = '^Reset-Store|¦Microsoft Store'; C = 'repar'; T = 'Nous avons lancé la réinitialisation du Microsoft Store.' }
    @{ K = '^Register-AllApps|¦Applications Windows'; C = 'repar'; T = 'Nous avons réparé les applications fournies avec Windows.' }
    @{ K = '^Reset-Search|¦Windows Search'; C = 'repar'; T = 'Nous avons remis en état la recherche de fichiers de Windows. Elle se reconstruit en arrière-plan.' }
    @{ K = '^Reset-PowerPlan|¦Modes d.alimentation'; C = 'repar'; T = 'Nous avons remis les modes d''économie d''énergie à leurs réglages normaux.' }
    @{ K = '^Restart-ExplorerShell'; C = 'repar'; T = 'Nous avons relancé l''affichage de Windows, c''est-à-dire la barre du bas et le bureau.' }
    @{ K = '^Restart-AudioServices|¦Services audio'; C = 'repar'; T = 'Nous avons relancé le son de votre ordinateur.' }
    @{ K = '^Get-PrinterDiagnostic'; C = 'skip'; T = '' }
    @{ K = '^Get-StorageReport|^Show-NvmeState'; C = 'skip'; T = '' }
    @{ K = '^Get-TelemetryFirewallReport|^Get-OutboundAppsReport'; C = 'skip'; T = '' }
    @{ K = '^Get-AiState|^Install-Ai|^Remove-AiFiles'; C = 'skip'; T = '' }
    @{ K = '^Get-NvidiaState|^Start-NvidiaApp|^Stop-NvidiaServices|^Get-IntelWuDowngrades'; C = 'skip'; T = '' }
    @{ K = '^Hide-IntelWuDowngrades'; C = 'repar'; T = 'Nous avons empêché Windows Update de remplacer certains pilotes Intel par des versions plus anciennes.' }
    @{ K = '^Show-IntelWuDowngrades'; C = 'skip'; T = '' }
    @{ K = '^Set-NvidiaLogFix|^Set-NvidiaOnDemand|^Set-NvidiaDisplayContainer'; C = 'vitesse'; T = 'Nous avons empêché les logiciels NVIDIA d''user le disque et de tourner pour rien en arrière-plan.' }
    @{ K = '^Block-ProgramsOutbound'; C = 'prive'; T = 'Nous avons coupé l''accès à Internet de programmes que vous avez choisis.' }
    @{ K = '^Get-PrinterDriverReport'; C = 'skip'; T = '' }
    @{ K = '^Switch-PrinterToVendor|^Restore-PrinterDriver|^Set-ProtectedPrintMode'; C = 'repar'; T = 'Nous avons réglé le pilote de votre imprimante pour retrouver toutes ses fonctions.' }
    @{ K = '^Unblock-TelemetryFirewall'; C = 'prive'; T = 'Nous avons retiré les blocages de télémétrie du pare-feu.' }
    @{ K = '^Block-TelemetryFirewall'; C = 'prive'; T = 'Le pare-feu empêche désormais les programmes de collecte de données de Windows et de certains logiciels d''envoyer des informations.' }
    @{ K = '^Restore-StorageSettings|^Disable-NativeNvme'; C = 'vitesse'; T = 'Nous avons remis les réglages d''origine du stockage de votre ordinateur.' }
    @{ K = '^Enable-NativeNvme'; C = 'vitesse'; T = 'Nous avons activé le pilote Windows le plus récent pour votre disque NVMe, après avoir créé un point de restauration.' }
    @{ K = '^Invoke-StorageMaintenance|^Set-StoragePower'; C = 'vitesse'; T = 'Nous avons entretenu vos disques (SSD, disque dur, USB) pour qu''ils restent rapides et stables.' }
    @{ K = '^Get-DiscAutoplayState'; C = 'skip'; T = '' }
    @{ K = '^Get-UndoHistory'; C = 'skip'; T = '' }
    @{ K = '^Get-ToolboxUpdate|^Install-ToolboxUpdate|¦Mise à jour de la Toolbox'; C = 'skip'; T = '' }
    @{ K = '^Get-PcMeasures|^Get-LatestMeasures'; C = 'skip'; T = '' }
    @{ K = '^Convert-HtmlToPdf|¦Rapport d.intervention'; C = 'skip'; T = '' }
    @{ K = '^Find-DuplicatePhotos|¦Recherche des doublons de photos'; C = 'skip'; T = '' }
    @{ K = '^Move-DuplicatePhotos|¦Mise de côté des doublons de photos'; C = 'repar'; T = 'Nous avons mis de côté les photos en double (copies strictement identiques), sans rien supprimer : elles sont rangées dans un dossier « BJMPC-Doublons » et peuvent être remises en place.' }
    @{ K = '^Restore-DuplicatePhotos|¦Remise en place des photos'; C = 'repar'; T = 'Nous avons remis vos photos à leur place.' }
    @{ K = '^Restore-DiscAutoplay|¦Lecture automatique des CD'; C = 'repar'; T = 'Nous avons rétabli l''ouverture automatique des CD audio et des DVD quand vous insérez un disque.' }
    @{ K = '^Remove-DeadPrinters|¦Nettoyage des imprimantes'; C = 'repar'; T = 'Nous avons retiré les imprimantes qui n''existaient plus, ce qui évite que Word, Excel ou l''impression restent bloqués à attendre une imprimante absente.' }
    @{ K = '^Restore-PrintersBackup|¦Restauration des imprimantes'; C = 'repar'; T = 'Nous avons remis vos imprimantes comme avant le nettoyage.' }
    @{ K = '^Clear-PrintQueue|¦File d.impression'; C = 'repar'; T = 'Nous avons débloqué la file d''impression.' }
    @{ K = '^Sync-Clock|¦Horloge'; C = 'repar'; T = 'Nous avons remis votre ordinateur à l''heure.' }
    @{ K = '^Clear-DnsCache|¦Cache DNS'; C = 'repar'; T = 'Nous avons vidé la mémoire temporaire de la connexion Internet, ce qui règle certains sites qui ne s''ouvraient pas.' }
    @{ K = '^Get-BackupStatus'; C = 'skip'; T = '' }
    @{ K = '^Get-EventFindings|¦Analyse des erreurs de Windows'; C = 'verif'; T = 'Nous avons relu le journal dans lequel Windows note ses erreurs, pour repérer ce qui n''allait pas.' }
    @{ K = '^Invoke-EventFix|¦Réparation des erreurs de Windows'; C = 'repar'; T = {
            param($e)
            $n = @($e.Ok).Count
            if ($n -eq 0) { return @() }
            $s = if ($n -eq 1) { 'Nous avons corrigé un problème que Windows avait signalé dans son journal d''erreurs.' } else { "Nous avons corrigé $n problèmes que Windows avait signalés dans son journal d'erreurs." }
            return @($s, 'Nous vérifierons à la prochaine visite qu''ils ne sont pas revenus.')
        } }
    @{ K = 'Invoke-FileBackup|Register-BackupTask|¦Sauvegarde des fichiers'; C = 'filet'; T = {
            # Le moteur rend dans Ok les dossiers copiés, et 'auto' si la sauvegarde automatique a été programmée.
            param($e)
            $what = @(@($e.Ok) | Where-Object { $_ -and $_ -ne 'auto' })
            $r = @()
            if ($what.Count -gt 0) {
                $r += 'Nous avons fait une copie de sécurité de vos fichiers sur un autre disque : ' + (Join-French $what) + '.'
                $r += 'Si un fichier est effacé par erreur, il pourra être récupéré.'
            }
            if (@($e.Ok) -contains 'auto') {
                $r += 'Cette sauvegarde se refera désormais toute seule, à heure fixe. Pensez seulement à laisser le disque de sauvegarde branché.'
            }
            return $r
        } }
    @{ K = '^Unregister-BackupTask|¦Sauvegarde automatique'; C = 'skip'; T = '' }
    @{ K = '^Restore-FileBackup|¦Restauration des fichiers'; C = 'repar'; T = 'Nous avons remis à leur place des fichiers qui manquaient, à partir de votre copie de sécurité.' }
    @{ K = '^Invoke-FullProfile|¦Réglages recommandés|¦Profil complet recommandé'; C = 'vitesse'; T = 'Nous avons appliqué les réglages recommandés pour que votre ordinateur soit plus agréable à utiliser, sans rien changer à vos habitudes.' }
    @{ K = '^Optimize-Gaming|¦Profil Gaming'; C = 'vitesse'; T = 'Nous avons réglé votre ordinateur pour qu''il soit plus fluide dans les jeux.' }
    @{ K = '¦Démarrage rapide et hibernation'; C = 'vitesse'; T = 'Nous avons réglé la façon dont votre ordinateur s''éteint et redémarre, pour qu''il reparte proprement à chaque démarrage.' }
    @{ K = '^Optimize-Storage|¦SSD'; C = 'vitesse'; T = 'Nous avons vérifié que Windows utilise bien votre disque rapide.' }
    @{ K = '^Optimize-Explorer'; C = 'vitesse'; T = 'Nous avons rendu l''explorateur de fichiers plus pratique à utiliser.' }
    @{ K = '^Optimize-Power|¦Plan d.alimentation'; C = 'vitesse'; T = 'Nous avons choisi un mode d''alimentation qui privilégie la rapidité de votre ordinateur.' }
    @{ K = '^Set-Hags -Mode on'; C = 'vitesse'; T = 'Nous avons activé un réglage de votre carte graphique qui aide les jeux à être plus fluides. Il prendra effet au prochain redémarrage.' }
    @{ K = '^Set-Hags'; C = 'vitesse'; T = 'Nous avons remis un réglage de votre carte graphique à sa valeur d''origine.' }
    @{ K = '^Set-BuiltinPowerPlan -Mode balanced'; C = 'vitesse'; T = 'Nous avons choisi un mode d''alimentation équilibré entre rapidité et économie d''énergie.' }
    @{ K = '^Set-BuiltinPowerPlan'; C = 'vitesse'; T = 'Nous avons choisi un mode d''alimentation qui privilégie la rapidité de votre ordinateur.' }
    @{ K = '^Set-OledCare|¦Protection OLED'; C = 'vitesse'; T = 'Nous avons ajouté des protections pour que votre écran dure plus longtemps.' }
    @{ K = '¦Échelle|¦Taille du texte'; C = 'vitesse'; T = 'Nous avons ajusté la taille de l''affichage pour que votre écran soit net et confortable à lire.' }
    @{ K = '^Optimize-Privacy|¦Confidentialité$'; C = 'prive'; T = 'Nous avons réduit le suivi publicitaire dont vous étiez l''objet.' }
    @{ K = '¦Réglages : Télémétrie'; C = 'prive'; T = 'Nous avons limité les informations que votre ordinateur envoie à Microsoft sur la façon dont vous l''utilisez.' }
    @{ K = '¦Réglages : Publicités'; C = 'prive'; T = 'Nous avons réduit les publicités et les suggestions qui s''affichaient dans Windows.' }
    @{ K = '¦Réglages : IA'; C = 'prive'; T = 'Nous avons désactivé les assistants et fonctions d''intelligence artificielle de Windows qui observent ce que vous faites.' }
    @{ K = '¦Réglages : Navigateurs'; C = 'prive'; T = 'Nous avons réduit la collecte d''informations par certains logiciels installés sur votre ordinateur.' }
    @{ K = '¦Réglages : Autorisations'; C = 'prive'; T = 'Nous avons retiré aux applications l''accès automatique à votre micro, à votre caméra ou à vos contacts. Vous pourrez toujours leur donner la permission quand vous le souhaitez.' }
    @{ K = '¦Réglages : Interface'; C = 'vitesse'; T = 'Nous avons ajusté l''affichage de Windows pour qu''il soit plus pratique et plus réactif.' }
    @{ K = '¦Réglages : Mises à jour'; C = 'secu'; T = 'Nous avons réglé la façon dont Windows se met à jour, pour éviter les mauvaises surprises.' }
    @{ K = '¦Réglages : Sécurité'; C = 'secu'; T = 'Nous avons ajusté quelques réglages de sécurité et de connexion.' }
    @{ K = '¦Réglages : Fonctionnalités'; C = 'vitesse'; T = 'Nous avons retiré de vieux éléments de Windows qui ne servent presque plus.' }
    @{ K = '¦Réglages : Barre de jeu'; C = 'vitesse'; T = 'Nous avons désactivé la barre de jeu et l''enregistrement en arrière-plan, qui ralentissent parfois les jeux.' }
    @{ K = '¦Réglages : Pile réseau'; C = 'net'; T = 'Nous avons ajusté la façon dont votre ordinateur choisit sa connexion Internet.' }
    @{ K = '¦Réglages : Démarrage'; C = 'vitesse'; T = 'Nous avons ajusté quelques réglages de démarrage de Windows.' }
    @{ K = '¦Réglages : '; C = 'vitesse'; T = 'Nous avons ajusté quelques réglages de Windows.' }
    @{ K = '¦DNS AdGuard|DNS4EU anti-pub'; C = 'net'; T = 'Nous avons rendu votre navigation sur Internet plus privée : les adresses des sites que vous visitez sont maintenant protégées. Cela bloque aussi une partie des publicités et des sites dangereux.' }
    @{ K = '¦DNS d.origine'; C = 'net'; T = 'Nous avons remis le réglage d''origine de votre connexion Internet.' }
    @{ K = '^Set-DnsPreset|¦DNS '; C = 'net'; T = 'Nous avons rendu votre navigation sur Internet plus privée : les adresses des sites que vous visitez sont maintenant protégées.' }
    @{ K = '^Optimize-Network|¦Réseau$'; C = 'net'; T = 'Nous avons réglé votre carte Wi-Fi et réseau pour que la connexion soit plus stable.' }
    @{ K = '^Invoke-DiskCleanup -WindowsOld'; C = 'menage'; T = 'Nous avons nettoyé les fichiers inutiles qui prenaient de la place, y compris l''ancienne version de Windows.' }
    @{ K = '^Invoke-DiskCleanup|^Invoke-Cleanup|¦Nettoyage'; C = 'menage'; T = 'Nous avons nettoyé les fichiers inutiles qui prenaient de la place.' }
    @{ K = '^Clear-BrowserCaches|¦Caches des navigateurs'; C = 'menage'; T = 'Nous avons vidé la mémoire temporaire de vos navigateurs web pour libérer de la place. Vos favoris et vos mots de passe sont conservés.' }
    @{ K = '^Clear-ShaderCache|¦Caches de shaders'; C = 'menage'; T = 'Nous avons vidé la mémoire temporaire de vos jeux. Elle se reconstruit toute seule.' }
    @{ K = '^Remove-DefaultUser0|¦defaultuser0'; C = 'menage'; T = 'Nous avons supprimé un compte utilisateur inutile, laissé par l''installation de Windows.' }
    @{ K = '^Uninstall-OneDrive|¦OneDrive'; C = 'menage'; T = 'Nous avons désinstallé OneDrive, le service de stockage en ligne de Microsoft. Aucun de vos fichiers n''a été supprimé.' }
    @{ K = '^Remove-AppxApps|¦Désinstallation des applications'; C = 'menage'; T = {
            param($e)
            $names = @(@($e.Ok) | ForEach-Object { Get-PackageDisplayName ([string]$_) } | Where-Object { $_ })
            $n = @($e.Ok).Count
            if ($n -eq 0) { return @() }
            $s = if ($n -eq 1) { 'Nous avons retiré une application fournie avec Windows dont vous n''aviez pas besoin.' } else { "Nous avons retiré $n applications fournies avec Windows dont vous n'aviez pas besoin." }
            if ($names.Count -gt 0) { $s += ' Par exemple : ' + (Join-French @($names | Select-Object -First 4)) + '.' }
            return @($s, 'Vous pouvez les récupérer à tout moment depuis la boutique de Windows.')
        } }
    @{ K = '¦Installation de l.outil du fabricant'; C = 'logi'; T = 'Nous avons installé l''outil officiel du fabricant qui tient à jour les pilotes de votre matériel.' }
    @{ K = '^Install-WingetApps|¦Installation des applications|¦Installation par identifiant'; C = 'logi'; T = {
            param($e)
            $names = @(@($e.Ok) | ForEach-Object { $x = Get-AppDisplayName ([string]$_); if ($x) { $x } else { [string]$_ } })
            if ($names.Count -eq 0) { return @() }
            return @('Nous avons installé : ' + (Join-French $names) + '.')
        } }
    @{ K = '^Update-WingetApps|¦Mise à jour des applications'; C = 'logi'; T = 'Nous avons mis à jour vos logiciels pour qu''ils soient plus sûrs et plus récents.' }
    @{ K = '^Export-InstalledSoftware|¦Inventaire des logiciels'; C = 'logi'; T = 'Nous avons dressé la liste de tous les logiciels installés sur votre ordinateur.' }
    @{ K = '^Get-DriverAnalysis|¦Analyse des pilotes'; C = 'verif'; T = 'Nous avons vérifié les petits programmes (pilotes) qui font fonctionner chaque composant de votre ordinateur, et cherché auprès de Windows Update des versions plus récentes et certifiées.' }
    @{ K = '^Install-DriverSelection|¦Installation des pilotes'; C = 'logi'; T = {
            param($e)
            $n = @($e.Ok).Count
            if ($n -eq 0) { return @() }
            $s = if ($n -eq 1) { 'Nous avons mis à jour un des petits programmes (pilotes) qui font fonctionner les composants de votre ordinateur, avec une version officielle et certifiée.' } else { "Nous avons mis à jour $n des petits programmes (pilotes) qui font fonctionner les composants de votre ordinateur, avec des versions officielles et certifiées." }
            return @($s, 'L''ancienne version a été sauvegardée avant : on peut revenir en arrière.')
        } }
    @{ K = '^Add-DriverFromFolder|¦Ajout de pilote'; C = 'logi'; T = {
            param($e)
            if (@($e.Ok).Count -eq 0) { return @() }
            return @('Nous avons installé un pilote fourni à la main, après avoir vérifié qu''il est bien certifié par Microsoft.')
        } }
    @{ K = '^Get-GhostDevices|¦Recherche des appareils absents'; C = 'skip'; T = '' }
    @{ K = '^Find-DownloadedDrivers|¦Recherche des pilotes téléchargés'; C = 'skip'; T = '' }
    @{ K = '^Remove-GhostDevices|¦Suppression des appareils absents'; C = 'menage'; T = {
            param($e)
            $n = @($e.Ok).Count
            if ($n -eq 0) { return @() }
            $s = if ($n -eq 1) { 'Nous avons effacé la trace d''un appareil qui n''est plus branché depuis longtemps.' } else { "Nous avons effacé la trace de $n appareils qui ne sont plus branchés depuis longtemps." }
            return @($s, 'S''ils sont rebranchés un jour, Windows les reconnaîtra tout seul.')
        } }
    @{ K = '^Remove-DriverPackages|¦Suppression de pilotes'; C = 'menage'; T = {
            param($e)
            $n = @($e.Ok).Count
            if ($n -eq 0) { return @() }
            $s = if ($n -eq 1) { 'Nous avons supprimé un ancien petit programme de composant devenu inutile, qui prenait de la place.' } else { "Nous avons supprimé $n anciens petits programmes de composants devenus inutiles, qui prenaient de la place." }
            return @($s, 'Nous en avons gardé une copie de sécurité, au cas où.')
        } }
    @{ K = '^Restore-DriverBackup|¦Restauration de pilotes'; C = 'repar'; T = 'Nous avons remis en place des petits programmes de composants à partir d''une copie de sécurité.' }
    @{ K = '^Export-DriversBackup|¦Sauvegarde des pilotes'; C = 'filet'; T = 'Nous avons mis de côté une copie des petits programmes qui font fonctionner les composants de votre ordinateur, pour pouvoir les réinstaller facilement.' }
    @{ K = '^Get-Win11DefaultsState|¦Comparaison avec Windows 11'; C = 'skip'; T = '' }
    @{ K = '^Restore-Win11Defaults|¦Rétablissement des valeurs par défaut Windows 11'; C = 'repar'; T = {
            param($e)
            $n = @($e.Ok).Count
            if ($n -le 0) { return @() }
            return @('Nous avons remis ' + $(if ($n -eq 1) { 'un réglage' } else { "$n réglages" }) + ' de Windows à leur état d''origine, avec une sauvegarde pour pouvoir revenir en arrière.')
        } }
    @{ K = '^Undo-Win11Defaults|¦Annulation du rétablissement Windows 11'; C = 'filet'; T = 'Nous avons annulé le dernier retour aux réglages d''origine de Windows et remis les réglages comme avant.' }
    @{ K = '^New-RestorePoint|¦Point de restauration'; C = 'filet'; T = 'Nous avons créé un point de sauvegarde de Windows : en cas de souci, on peut revenir à l''état d''avant notre intervention.' }
    @{ K = '^Invoke-DefenderScan|¦Analyse Defender'; C = 'secu'; T = 'Nous avons fait analyser votre ordinateur par l''antivirus de Windows.' }
)

function Get-PlainEntry {
    # Rend @{ Cat; Lines } pour une entrée du journal de session, ou $null si rien à raconter.
    param($E)
    $key = ([string]$E.Code).Trim() + '¦' + ([string]$E.Title)
    foreach ($m in $Script:PlainMap) {
        if ($key -match $m.K) {
            if ($m.C -eq 'skip') { return $null }
            $lines = @()
            if ($m.T -is [scriptblock]) { $lines = @(& $m.T $E) } else { $lines = @([string]$m.T) }
            return @{ Cat = [string]$m.C; Lines = $lines }
        }
    }
    return @{ Cat = 'unknown'; Lines = @() }
}

function New-SummaryScenes {
    # Transforme le journal de session en scènes : @{ Title; Mood; Lines }.
    param($Entries, [string]$Client = '', [string]$Company = 'BJMPC Informatique', [string]$Assistant = 'Mia', [bool]$Reboot = $false)
    $scenes = New-Object 'System.Collections.Generic.List[object]'
    $hello = if ($Client.Trim()) { 'Bonjour ' + $Client.Trim() + ' !' } else { 'Bonjour !' }
    [void]$scenes.Add(@{ Title = 'Bienvenue'; Mood = 'happy'; Lines = @(
        $hello,
        ("Je m'appelle $Assistant, je suis l'assistante virtuelle de $Company."),
        'Je vais vous expliquer, avec des mots simples, ce que nous avons fait sur votre ordinateur.') })

    $byCat = @{}; foreach ($k in $Script:SumCats.Keys) { $byCat[$k] = New-Object 'System.Collections.Generic.List[string]' }
    $failed = New-Object 'System.Collections.Generic.List[string]'
    $anyChange = $false
    $anyReversible = $false
    foreach ($e in @($Entries | Where-Object { $_.Include })) {
        $p = Get-PlainEntry $e
        if (-not $p) { continue }
        if ($p.Cat -eq 'unknown') { continue }
        if ([int]$e.Fail -gt 0 -or [int]$e.Warn -gt 0) {
            if (-not $failed.Contains([string]$Script:SumCats[$p.Cat])) { [void]$failed.Add([string]$Script:SumCats[$p.Cat]) }
            continue
        }
        foreach ($l in $p.Lines) { if ($l -and -not $byCat[$p.Cat].Contains([string]$l)) { [void]$byCat[$p.Cat].Add([string]$l) } }
        if ($p.Cat -ne 'verif') { $anyChange = $true }
        if ($e.Engine -eq 'opt' -and ([string]$e.Code + [string]$e.Title) -notmatch 'Show-|Restore-|New-RestorePoint') { $anyReversible = $true }
        # éléments qui n'ont pas pu être faits dans une exécution réussie dans l'ensemble
        $bad = @($e.Bad | Where-Object { $_ })
        if ($bad.Count -gt 0) {
            $nm = @($bad | ForEach-Object { $x = Get-AppDisplayName ([string]$_); if (-not $x) { $x = Get-PackageDisplayName ([string]$_) }; $x } | Where-Object { $_ })
            if ($nm.Count -gt 0) { [void]$failed.Add('certains éléments (' + (Join-French $nm) + ')') } else { [void]$failed.Add('un des éléments demandés') }
        }
    }
    foreach ($k in $Script:SumCats.Keys) {
        if ($byCat[$k].Count -gt 0) { [void]$scenes.Add(@{ Title = [string]$Script:SumCats[$k]; Mood = 'happy'; Lines = @($byCat[$k]) }) }
    }
    if ($scenes.Count -eq 1 -and $failed.Count -eq 0) {
        [void]$scenes.Add(@{ Title = 'Aujourd''hui'; Mood = 'happy'; Lines = @('Pour le moment, aucune intervention n''a été enregistrée sur cet ordinateur.') })
    }
    if ($failed.Count -gt 0) {
        $l = @()
        foreach ($f in $failed) { $l += ('Une étape n''a pas pu être menée jusqu''au bout : ' + $f.Substring(0, 1).ToLower() + $f.Substring(1) + '.') }
        $l += 'Votre technicien va regarder cela avec vous.'
        [void]$scenes.Add(@{ Title = 'À revoir ensemble'; Mood = 'serious'; Lines = $l })
    }
    $end = @()
    if ($anyReversible) { $end += 'Chaque réglage a été noté. Si quelque chose ne vous convient pas, nous pouvons tout remettre comme avant, très simplement.' }
    if ($anyChange) { $end += 'Nous n''avons supprimé aucun de vos documents, de vos photos ou de vos fichiers personnels.' }
    if ($Reboot) { $end += 'Pour que tout soit bien pris en compte, l''ordinateur devra redémarrer. Pensez à enregistrer votre travail avant.' }
    if ($end.Count -gt 0) { [void]$scenes.Add(@{ Title = 'Bon à savoir'; Mood = 'happy'; Lines = $end }) }
    [void]$scenes.Add(@{ Title = 'Au revoir'; Mood = 'happy'; Lines = @(
        'Voilà, c''est terminé !',
        ("Si vous remarquez quoi que ce soit d'inhabituel, ou si vous avez une question, n'hésitez pas à contacter $Company."),
        'Merci de votre confiance, et à bientôt !') })
    return , $scenes
}

function Get-SummaryText {
    param($Scenes)
    $sb = New-Object Text.StringBuilder
    foreach ($s in $Scenes) {
        [void]$sb.AppendLine(('# ' + $s.Title))
        foreach ($l in $s.Lines) { [void]$sb.AppendLine($l) }
        [void]$sb.AppendLine('')
    }
    return $sb.ToString().TrimEnd()
}

# ---------------------------------------------------------------- Journal de session
function Save-SessionLog {
    try {
        $rows = @($Script:SessionLog | ForEach-Object { [pscustomobject]@{ Time = $_.Time; Engine = $_.Engine; Title = $_.Title; Code = $_.Code; Fail = $_.Fail; Warn = $_.Warn; Ok = @($_.Ok); Bad = @($_.Bad); Reboot = [bool]$_.Reboot } })
        $json = ConvertTo-Json -InputObject $rows -Depth 4
        [IO.File]::WriteAllText($Script:SessionFile, $json, (New-Object Text.UTF8Encoding($true)))
    } catch { Write-Crash ("Session : " + $_.Exception.Message) }
}

function Import-SessionLog {
    try {
        if (-not (Test-Path -LiteralPath $Script:SessionFile)) { return }
        $raw = Get-Content -LiteralPath $Script:SessionFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($r in @($raw)) {
            if (-not $r -or -not $r.Title) { continue }
            [void]$Script:SessionLog.Add([pscustomobject]@{ Time = [string]$r.Time; Engine = [string]$r.Engine; Title = [string]$r.Title; Code = [string]$r.Code; Fail = [int]$r.Fail; Warn = [int]$r.Warn; Ok = @($r.Ok | Where-Object { $_ }); Bad = @($r.Bad | Where-Object { $_ }); Reboot = [bool]$r.Reboot; Include = $true })
        }
    } catch { Write-Crash ("Lecture session : " + $_.Exception.Message) }
}

function Add-SessionEntry {
    param($Run, $Res)
    if (-not $Run -or -not $Run.Title) { return }
    if ($Script:Sync.Cancel) { return }
    # Ne pas présenter un simple diagnostic ou un changement d'état concurrent comme une intervention.
    if ($Run.Code -like 'Invoke-GuidedService*' -and -not $Res.Started) { return }
    $ok = @(); $bad = @(); $reb = $false
    if ($Res -is [hashtable]) { $ok = @($Res.Ok); $bad = @($Res.Bad); $reb = [bool]$Res.Reboot }
    [void]$Script:SessionLog.Add([pscustomobject]@{ Time = (Get-Date -Format 'HH:mm'); Engine = [string]$Run.Engine; Title = [string]$Run.Title; Code = [string]$Run.Code; Fail = [int]$Script:RunFlags.Fail; Warn = [int]$Script:RunFlags.Warn; Ok = $ok; Bad = $bad; Reboot = $reb; Include = $true })
    Save-SessionLog
    try { Refresh-SummaryList } catch {}
}

# ---------------------------------------------------------------- Avatar
function New-AvShape {
    param([string]$Kind, [double]$W, [double]$H, [double]$X, [double]$Y, [string]$Fill, [double]$Radius = 0, [string]$Stroke = '', [double]$StrokeW = 0)
    $s = if ($Kind -eq 'ellipse') { New-Object Windows.Shapes.Ellipse } else { New-Object Windows.Shapes.Rectangle }
    $s.Width = $W; $s.Height = $H
    if ($Radius -gt 0 -and $Kind -ne 'ellipse') { $s.RadiusX = $Radius; $s.RadiusY = $Radius }
    $s.Fill = (Br $Fill)
    if ($Stroke) { $s.Stroke = (Br $Stroke); $s.StrokeThickness = $StrokeW }
    [Windows.Controls.Canvas]::SetLeft($s, $X)
    [Windows.Controls.Canvas]::SetTop($s, $Y)
    return $s
}

function New-Avatar {
    $cv = New-Object Windows.Controls.Canvas
    $cv.Width = 300; $cv.Height = 330
    $root = New-Object Windows.Controls.Canvas
    $root.Width = 300; $root.Height = 330
    $tr = New-Object Windows.Media.TranslateTransform
    $root.RenderTransform = $tr
    [void]$cv.Children.Add((New-AvShape 'ellipse' 150 16 75 308 '#26000000'))
    [void]$cv.Children.Add($root)
    $blue = '#3F7BF0'; $dark = '#2A55C4'; $face = '#F5F9FF'
    $armL = New-AvShape 'rect' 28 84 58 214 $dark 14
    $armR = New-AvShape 'rect' 28 84 214 214 $dark 14
    $rotL = New-Object Windows.Media.RotateTransform -ArgumentList 0, 14, 8
    $rotR = New-Object Windows.Media.RotateTransform -ArgumentList 0, 14, 8
    $armL.RenderTransform = $rotL; $armR.RenderTransform = $rotR
    [void]$root.Children.Add($armL); [void]$root.Children.Add($armR)
    [void]$root.Children.Add((New-AvShape 'rect' 136 92 82 206 $blue 34))
    [void]$root.Children.Add((New-AvShape 'ellipse' 34 34 133 232 '#FFFFFF'))
    [void]$root.Children.Add((New-AvShape 'ellipse' 18 18 141 240 '#FFB84D'))
    [void]$root.Children.Add((New-AvShape 'ellipse' 26 48 32 100 $dark))
    [void]$root.Children.Add((New-AvShape 'ellipse' 26 48 242 100 $dark))
    $line = New-Object Windows.Shapes.Rectangle
    $line.Width = 6; $line.Height = 30; $line.Fill = (Br $dark)
    [Windows.Controls.Canvas]::SetLeft($line, 147); [Windows.Controls.Canvas]::SetTop($line, 20)
    [void]$root.Children.Add($line)
    $ball = New-AvShape 'ellipse' 20 20 140 6 '#FFB84D'
    [void]$root.Children.Add($ball)
    $head = New-AvShape 'rect' 210 176 45 44 $blue 78
    try {
        $g = New-Object Windows.Media.RadialGradientBrush
        $g.GradientOrigin = New-Object Windows.Point -ArgumentList 0.35, 0.25
        [void]$g.GradientStops.Add((New-Object Windows.Media.GradientStop -ArgumentList ([Windows.Media.Color]::FromRgb(0x8F, 0xBE, 0xFF)), 0.0))
        [void]$g.GradientStops.Add((New-Object Windows.Media.GradientStop -ArgumentList ([Windows.Media.Color]::FromRgb(0x3F, 0x7B, 0xF0)), 1.0))
        $head.Fill = $g
    } catch {}
    [void]$root.Children.Add($head)
    [void]$root.Children.Add((New-AvShape 'rect' 170 118 65 72 $face 52))
    [void]$root.Children.Add((New-AvShape 'ellipse' 42 46 86 98 '#FFFFFF' 0 '#D5E2F7' 2))
    [void]$root.Children.Add((New-AvShape 'ellipse' 42 46 172 98 '#FFFFFF' 0 '#D5E2F7' 2))
    $pL = New-AvShape 'ellipse' 24 24 95 109 '#1E2A44'
    $pR = New-AvShape 'ellipse' 24 24 181 109 '#1E2A44'
    [void]$root.Children.Add($pL); [void]$root.Children.Add($pR)
    [void]$root.Children.Add((New-AvShape 'ellipse' 7 7 108 114 '#FFFFFF'))
    [void]$root.Children.Add((New-AvShape 'ellipse' 7 7 194 114 '#FFFFFF'))
    $lidL = New-AvShape 'rect' 46 0 84 96 $face
    $lidR = New-AvShape 'rect' 46 0 170 96 $face
    [void]$root.Children.Add($lidL); [void]$root.Children.Add($lidR)
    $browL = New-AvShape 'rect' 36 7 89 86 $dark 3
    $browR = New-AvShape 'rect' 36 7 175 86 $dark 3
    $bl = New-Object Windows.Media.RotateTransform -ArgumentList 0, 18, 3
    $br = New-Object Windows.Media.RotateTransform -ArgumentList 0, 18, 3
    $browL.RenderTransform = $bl; $browR.RenderTransform = $br
    [void]$root.Children.Add($browL); [void]$root.Children.Add($browR)
    [void]$root.Children.Add((New-AvShape 'ellipse' 30 18 70 150 '#66FF8FA3'))
    [void]$root.Children.Add((New-AvShape 'ellipse' 30 18 200 150 '#66FF8FA3'))
    $mouth = New-AvShape 'rect' 48 8 126 160 '#7A1F2B' 18
    $mouth.Visibility = 'Collapsed'
    [void]$root.Children.Add($mouth)
    $smile = New-Object Windows.Shapes.Path
    $smile.Data = [Windows.Media.Geometry]::Parse('M 122,164 Q 150,192 178,164')
    $smile.Stroke = (Br '#7A1F2B'); $smile.StrokeThickness = 6
    $smile.StrokeStartLineCap = 'Round'; $smile.StrokeEndLineCap = 'Round'
    [void]$root.Children.Add($smile)
    return @{ Canvas = $cv; Move = $tr; ArmL = $rotL; ArmR = $rotR; PupilL = $pL; PupilR = $pR; LidL = $lidL; LidR = $lidR; BrowL = $bl; BrowR = $br; BrowLEl = $browL; BrowREl = $browR; Mouth = $mouth; Smile = $smile; Ball = $ball }
}

function Update-Avatar {
    # t : secondes écoulées ; speaking : la voix parle ; mood : happy ou serious ; blink : 0 à 1 (clignement)
    param($Av, [double]$T, [bool]$Speaking, [string]$Mood, [double]$Blink)
    $Av.Move.Y = [Math]::Sin($T * 2.2) * 3
    $amp = 0.0
    if ($Speaking) { $amp = (0.35 + 0.65 * [Math]::Abs([Math]::Sin($T * 11.3))) * (0.6 + 0.4 * [Math]::Abs([Math]::Sin($T * 4.1))) }
    if ($Speaking) {
        $Av.Mouth.Height = 5 + 26 * $amp
        $Av.Mouth.Visibility = 'Visible'; $Av.Smile.Visibility = 'Collapsed'
    } else {
        $Av.Mouth.Visibility = 'Collapsed'; $Av.Smile.Visibility = 'Visible'
    }
    $swing = $(if ($Speaking) { 14 } else { 3 })
    $Av.ArmL.Angle = [Math]::Sin($T * 2.6) * $swing
    $Av.ArmR.Angle = -[Math]::Sin($T * 2.6 + 1.2) * $swing
    $dx = [Math]::Sin($T * 0.7) * 3; $dy = [Math]::Cos($T * 0.5) * 2
    [Windows.Controls.Canvas]::SetLeft($Av.PupilL, 95 + $dx); [Windows.Controls.Canvas]::SetTop($Av.PupilL, 109 + $dy)
    [Windows.Controls.Canvas]::SetLeft($Av.PupilR, 181 + $dx); [Windows.Controls.Canvas]::SetTop($Av.PupilR, 109 + $dy)
    $lid = 48 * $Blink
    $Av.LidL.Height = $lid; $Av.LidR.Height = $lid
    if ($Mood -eq 'serious') { $Av.BrowL.Angle = -10; $Av.BrowR.Angle = 10; $Av.Smile.Data = [Windows.Media.Geometry]::Parse('M 128,176 Q 150,168 172,176') }
    else { $Av.BrowL.Angle = 3 + [Math]::Sin($T * 1.3) * 3; $Av.BrowR.Angle = -3 - [Math]::Sin($T * 1.3) * 3; $Av.Smile.Data = [Windows.Media.Geometry]::Parse('M 122,164 Q 150,192 178,164') }
}

# ---------------------------------------------------------------- Voix
function Get-FrenchVoiceName {
    try {
        Add-Type -AssemblyName System.Speech -ErrorAction Stop
        $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
        try {
            $v = @($s.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'fr*' })
            if ($v.Count -eq 0) { return '' }
            $f = @($v | Where-Object { [string]$_.VoiceInfo.Gender -eq 'Female' } | Select-Object -First 1)
            if ($f.Count -gt 0 -and $f[0]) { return [string]$f[0].VoiceInfo.Name }
            return [string]$v[0].VoiceInfo.Name
        } finally { $s.Dispose() }
    } catch { return '' }
}

function New-Narrator {
    param([string]$VoiceName)
    if (-not $VoiceName) { return $null }
    try {
        Add-Type -AssemblyName System.Speech -ErrorAction Stop
        $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
        $s.SelectVoice($VoiceName)
        $s.Rate = -1
        $s.Volume = 100
        return $s
    } catch { Write-Crash ("Voix : " + $_.Exception.Message); return $null }
}

# ---------------------------------------------------------------- Voix naturelle (en ligne)
$Script:NeuralCode = @'
# Synthèse vocale neuronale Azure (service officiel Microsoft Speech, avec la clé du technicien). Retourne le chemin du MP3.
param([string]$Text, [string]$Voice, [string]$OutFile, [string]$Key, [string]$Region)
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
$esc = [Security.SecurityElement]::Escape($Text)
$ssml = "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='fr-FR'><voice name='$Voice'><prosody rate='-4%'>$esc</prosody></voice></speak>"
$body = [Text.Encoding]::UTF8.GetBytes($ssml)
$req = [Net.HttpWebRequest]::Create("https://$Region.tts.speech.microsoft.com/cognitiveservices/v1")
$req.Method = 'POST'
$req.ContentType = 'application/ssml+xml'
$req.UserAgent = 'BJMPC-Toolbox'
$req.Timeout = 20000
$req.ReadWriteTimeout = 20000
$req.Headers.Add('Ocp-Apim-Subscription-Key', $Key)
$req.Headers.Add('X-Microsoft-OutputFormat', 'audio-24khz-48kbitrate-mono-mp3')
$req.ContentLength = $body.Length
try {
    $st = $req.GetRequestStream(); $st.Write($body, 0, $body.Length); $st.Close()
    $resp = $req.GetResponse()
} catch [Net.WebException] {
    $code = 0; if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
    switch ($code) {
        401 { throw 'Clé Azure refusée (401) : vérifiez la clé et la région.' }
        403 { throw 'Accès refusé (403) : clé ou région incorrecte, ou quota dépassé.' }
        429 { throw 'Trop de demandes (429) ou quota mensuel atteint.' }
        default { throw ('Service injoignable : ' + $_.Exception.Message) }
    }
}
try {
    $ms = New-Object IO.MemoryStream
    $rs = $resp.GetResponseStream(); $rs.CopyTo($ms); $rs.Close()
} finally { $resp.Close() }
if ($ms.Length -lt 800) { throw 'Aucun son reçu du service.' }
$tmp = $OutFile + '.part'
[IO.File]::WriteAllBytes($tmp, $ms.ToArray())
Move-Item -LiteralPath $tmp -Destination $OutFile -Force
return $OutFile
'@

$Script:NeuralVoices = [ordered]@{ 'fr-FR-DeniseNeural' = 'Denise (douce)'; 'fr-FR-VivienneMultilingualNeural' = 'Vivienne (très naturelle)'; 'fr-FR-HenriNeural' = 'Henri (voix d''homme)' }
$Script:AzureFile = Join-Path $env:APPDATA 'BJMPC\voix_azure.xml'
$Script:NeuralDir = Join-Path ([IO.Path]::GetTempPath()) 'bjmpc_voix'

function Get-AzureConfig {
    # Clé protégée par Windows (lisible uniquement par ce compte sur ce PC).
    $r = @{ Key = ''; Region = 'francecentral' }
    try {
        if (Test-Path -LiteralPath $Script:AzureFile) {
            $x = Import-Clixml -LiteralPath $Script:AzureFile
            if ($x.Region) { $r.Region = [string]$x.Region }
            if ($x.Key) {
                $sec = ConvertTo-SecureString ([string]$x.Key)
                $r.Key = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
            }
        }
    } catch {}
    return $r
}

function Save-AzureConfig {
    param([string]$Key, [string]$Region)
    $dir = Split-Path $Script:AzureFile
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $enc = ''
    if ($Key) { $enc = ConvertFrom-SecureString (ConvertTo-SecureString $Key -AsPlainText -Force) }
    [pscustomobject]@{ Region = $Region; Key = $enc } | Export-Clixml -LiteralPath $Script:AzureFile
}

function Get-NeuralFile {
    param([string]$Text, [string]$Voice)
    $sha = [Security.Cryptography.SHA1]::Create()
    $h = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Voice + '|' + $Text)) | ForEach-Object { $_.ToString('x2') })
    return (Join-Path $Script:NeuralDir ($h + '.mp3'))
}

function Start-NeuralJob {
    # Lance la synthèse d'une phrase en arrière-plan (jamais sur le fil de l'interface).
    param($N, [int]$Idx)
    if ($Idx -ge $N.Flat.Count -or $N.Jobs.ContainsKey($Idx)) { return }
    $text = [string]$N.Flat[$Idx].Text
    $file = Get-NeuralFile $text $N.NeuralVoice
    $job = @{ File = $file; PS = $null; Async = $null; State = 'pending'; Error = '' }
    if (Test-Path -LiteralPath $file) { $job.State = 'ready' }
    else {
        try {
            New-Item -ItemType Directory -Path $Script:NeuralDir -Force | Out-Null
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript($Script:NeuralCode).AddArgument($text).AddArgument([string]$N.NeuralVoice).AddArgument($file).AddArgument([string]$N.AzureKey).AddArgument([string]$N.AzureRegion)
            $job.PS = $ps
            $job.Async = $ps.BeginInvoke()
        } catch { $job.State = 'failed'; $job.Error = $_.Exception.Message }
    }
    $N.Jobs[$Idx] = $job
}

function Get-NeuralState {
    param($N, [int]$Idx)
    $job = $N.Jobs[$Idx]
    if (-not $job) { return 'failed' }
    if ($job.State -eq 'pending' -and $job.Async -and $job.Async.IsCompleted) {
        try {
            [void]$job.PS.EndInvoke($job.Async)
            if (Test-Path -LiteralPath $job.File) { $job.State = 'ready' } else { $job.State = 'failed'; $job.Error = 'fichier absent' }
        } catch {
            $job.State = 'failed'
            $job.Error = $_.Exception.Message
            if ($_.Exception.InnerException) { $job.Error = $_.Exception.InnerException.Message }
        }
        try { $job.PS.Dispose() } catch {}
        $job.PS = $null
    }
    return [string]$job.State
}

function Get-SelectedNeuralVoice {
    try { $i = $Script:SumUi.NeuralVoice.SelectedItem; if ($i -and $i.Tag) { return [string]$i.Tag } } catch {}
    return 'fr-FR-DeniseNeural'
}

function Stop-NarrAudio {
    param($N)
    if ($N.Player) { try { $N.Player.Stop() } catch {} }
}

# ---------------------------------------------------------------- Fenêtre animée
$Script:SummaryXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Résumé de l'intervention" Width="1120" Height="700" MinWidth="820" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#FFF6EA" FontFamily="Segoe UI">
  <Grid Margin="30">
    <Grid.ColumnDefinitions><ColumnDefinition Width="360"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Viewbox Grid.Column="0" Grid.Row="0" VerticalAlignment="Center" Stretch="Uniform"><ContentControl x:Name="AvatarHost" Width="300" Height="330"/></Viewbox>
    <StackPanel Grid.Column="1" Grid.Row="0" VerticalAlignment="Center" Margin="14,0,0,0">
      <TextBlock x:Name="SceneTitle" FontSize="22" FontWeight="SemiBold" Foreground="#2A55C4" Margin="10,0,0,14"/>
      <Border Background="White" CornerRadius="28" Padding="34,28" BorderBrush="#F0E3D2" BorderThickness="2" MinHeight="200">
        <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="4" Opacity="0.15"/></Border.Effect>
        <TextBlock x:Name="Bubble" FontSize="30" LineHeight="42" TextWrapping="Wrap" Foreground="#2B2F3A"/>
      </Border>
      <TextBlock x:Name="Note" FontSize="13" Foreground="#8A7F72" Margin="10,14,0,0" TextWrapping="Wrap"/>
    </StackPanel>
    <Grid Grid.Row="1" Grid.ColumnSpan="2" Margin="0,24,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <ProgressBar x:Name="Prog" Grid.Column="0" Height="8" VerticalAlignment="Center" Margin="0,0,24,0" Foreground="#3F7BF0" Background="#EADFCF" BorderThickness="0"/>
      <StackPanel Grid.Column="1" Orientation="Horizontal">
        <Button x:Name="BtnPause" Content="Pause" Padding="22,10" Margin="0,0,10,0" FontSize="15"/>
        <Button x:Name="BtnNext" Content="Suivant" Padding="22,10" Margin="0,0,10,0" FontSize="15"/>
        <Button x:Name="BtnReplay" Content="Rejouer" Padding="22,10" Margin="0,0,10,0" FontSize="15"/>
        <Button x:Name="BtnFull" Content="Plein écran" Padding="22,10" Margin="0,0,10,0" FontSize="15"/>
        <Button x:Name="BtnClose" Content="Fermer" Padding="22,10" FontSize="15"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

$Script:Narr = $null

function Start-NarrFallback {
    # Voix de l'ordinateur (hors ligne), ou simple sous-titre chronométré.
    param($N, $It)
    $N.Mode = 'text'
    $N.Prompt = $null
    if ($N.Synth) {
        try { $N.Prompt = $N.Synth.SpeakAsync([string]$It.Text); $N.Mode = 'sapi' }
        catch { Write-Crash ("Voix : " + $_.Exception.Message); try { $N.Synth.Dispose() } catch {}; $N.Synth = $null }
    }
    if (-not $N.Prompt) { $N.Until = (Get-Date).AddSeconds([Math]::Max(2.5, ([string]$It.Text).Length / 13.0)) }
}

function Start-NarrSentence {
    $n = $Script:Narr
    $it = $n.Flat[$n.Idx]
    $n.Ui.Bubble.Text = [string]$it.Text
    $n.Ui.SceneTitle.Text = [string]$it.Title
    $n.Mood = [string]$it.Mood
    $n.Ui.Prog.Value = $n.Idx
    $n.Prompt = $null
    $n.Mode = 'text'
    if ($n.Neural) {
        # Synthèse de cette phrase et des deux suivantes, pour éviter les silences.
        foreach ($k in 0, 1, 2) { Start-NeuralJob $n ($n.Idx + $k) }
        $n.Mode = 'wait'
        $n.WaitUntil = (Get-Date).AddSeconds($(if ($n.NeuralOk) { 8 } else { 14 }))
    } else { Start-NarrFallback $n $it }
    $n.Speaking = $true
}

function Step-Narr {
    $n = $Script:Narr
    if (-not $n) { return }
    $now = Get-Date
    $t = ($now - $n.T0).TotalSeconds
    if (-not $n.Paused) {
        if ($n.Speaking) {
            $done = $false
            if ($n.Mode -eq 'wait') {
                $st = Get-NeuralState $n $n.Idx
                if ($st -eq 'ready') {
                    try {
                        $n.Ended = $false; $n.PlayFailed = $false
                        $n.Player.Open([Uri]$n.Jobs[$n.Idx].File)
                        $n.Player.Play()
                        $n.Mode = 'play'; $n.PlayStart = $now
                    } catch { $st = 'failed'; $n.Jobs[$n.Idx].Error = $_.Exception.Message }
                }
                if ($st -eq 'failed' -or ($st -eq 'pending' -and $now -ge $n.WaitUntil)) {
                    $why = if ($st -eq 'failed') { [string]$n.Jobs[$n.Idx].Error } else { 'délai dépassé' }
                    $n.NeuralFallbacks++
                    if (-not $n.NeuralOk -or $n.NeuralFallbacks -ge 3) {
                        # Pas de connexion : on abandonne la voix en ligne pour tout le résumé.
                        $n.Neural = $false
                        $n.Ui.Note.Text = 'Voix naturelle indisponible (Internet, clé ou quota) : voix de l''ordinateur utilisée.'
                    }
                    Write-Crash ("Voix naturelle : " + $why)
                    Start-NarrFallback $n $n.Flat[$n.Idx]
                }
            } elseif ($n.Mode -eq 'play') {
                $dur = $null
                try { if ($n.Player.NaturalDuration.HasTimeSpan) { $dur = $n.Player.NaturalDuration.TimeSpan } } catch {}
                if ($n.PlayFailed) {
                    $n.NeuralFallbacks++; $n.Neural = $false
                    $n.Ui.Note.Text = 'Lecture de la voix naturelle impossible : voix de l''ordinateur utilisée.'
                    Start-NarrFallback $n $n.Flat[$n.Idx]
                } elseif ($n.Ended -or ($dur -and $n.Player.Position -ge ($dur - [TimeSpan]::FromMilliseconds(60))) -or (($now - $n.PlayStart).TotalSeconds -gt 90)) {
                    $done = $true
                    if (-not $n.NeuralOk) { $n.NeuralOk = $true; $n.Ui.Note.Text = 'Voix naturelle (Azure).' }
                    $n.NeuralPlayed++
                }
            } elseif ($n.Prompt) { $done = [bool]$n.Prompt.IsCompleted } else { $done = ($now -ge $n.Until) }
            if ($done) { $n.Speaking = $false; $n.GapUntil = $now.AddMilliseconds(500) }
        } elseif (-not $n.Finished -and $now -ge $n.GapUntil) {
            $n.Idx++
            if ($n.Idx -ge $n.Flat.Count) {
                $n.Finished = $true
                $n.Ui.Bubble.Text = 'Fin du résumé. Merci !'
                $n.Ui.Prog.Value = $n.Flat.Count
                $n.Ui.BtnPause.IsEnabled = $false
            } else { Start-NarrSentence }
        }
    }
    # clignement des yeux, toutes les 2 à 5 secondes
    if ($now -ge $n.NextBlink) { $n.BlinkStart = $now; $n.NextBlink = $now.AddSeconds(2 + $n.Rng.NextDouble() * 3) }
    $p = ($now - $n.BlinkStart).TotalSeconds / 0.18
    $blink = 0.0
    if ($p -ge 0 -and $p -le 1) { $blink = 1 - [Math]::Abs(2 * $p - 1) }
    Update-Avatar $n.Av $t ([bool]($n.Speaking -and -not $n.Paused -and -not $n.Finished)) $n.Mood $blink
}

function Stop-Narr {
    $n = $Script:Narr
    if (-not $n) { return }
    try { $n.Timer.Stop() } catch {}
    if ($n.Synth) { try { $n.Synth.SpeakAsyncCancelAll() } catch {}; try { $n.Synth.Dispose() } catch {} }
    foreach ($j in @($n.Jobs.Values)) { if ($j.PS) { try { [void]$j.PS.BeginStop($null, $null) } catch {} } }
    if ($n.Player) { try { $n.Player.Stop(); $n.Player.Close() } catch {} }
    $Script:NarrStats = @{ Played = [int]$n.NeuralPlayed; Fallbacks = [int]$n.NeuralFallbacks }
    # Les fichiers audio contiennent le texte du résumé : on les efface.
    try { if (Test-Path -LiteralPath $Script:NeuralDir) { Get-ChildItem -LiteralPath $Script:NeuralDir -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue } } catch {}
    $Script:Narr = $null
}

function Show-SummaryWindow {
    param($Scenes, [bool]$UseVoice = $true, [int]$AutoCloseSeconds = 0, [bool]$UseNeural = $false, [string]$NeuralVoice = 'fr-FR-DeniseNeural')
    $flat = New-Object 'System.Collections.Generic.List[object]'
    foreach ($sc in $Scenes) { foreach ($l in $sc.Lines) { [void]$flat.Add([pscustomobject]@{ Title = [string]$sc.Title; Mood = [string]$sc.Mood; Text = [string]$l }) } }
    if ($flat.Count -eq 0) { return }
    if ($Script:Narr) { Stop-Narr }
    $w = [Windows.Markup.XamlReader]::Parse($Script:SummaryXaml)
    $ui = @{}
    foreach ($nm in 'AvatarHost', 'SceneTitle', 'Bubble', 'Note', 'Prog', 'BtnPause', 'BtnNext', 'BtnReplay', 'BtnFull', 'BtnClose') { $ui[$nm] = $w.FindName($nm) }
    $av = New-Avatar
    $ui.AvatarHost.Content = $av.Canvas
    $ui.Prog.Maximum = $flat.Count
    $voice = ''
    $synth = $null
    if ($UseVoice) {
        $voice = Get-FrenchVoiceName
        if ($voice) { $synth = New-Narrator $voice }
        if (-not $synth -and -not $UseNeural) { $ui.Note.Text = 'Aucune voix française n''est installée sur cet ordinateur : le résumé s''affiche en sous-titres.' }
    }
    $az = Get-AzureConfig
    $neuralOn = [bool]($UseVoice -and $UseNeural -and $az.Key)
    $player = $null
    if ($neuralOn) {
        try { $player = New-Object Windows.Media.MediaPlayer; $player.Volume = 1.0 } catch { $neuralOn = $false; $player = $null }
    }
    if ($neuralOn) { $ui.Note.Text = 'Préparation de la voix naturelle…' }
    $Script:Narr = @{
        Flat = $flat; Idx = 0; Ui = $ui; Av = $av; Synth = $synth; Prompt = $null; Until = $null; Speaking = $false; Paused = $false; Finished = $false
        Neural = $neuralOn; NeuralVoice = $NeuralVoice; AzureKey = $az.Key; AzureRegion = $az.Region; NeuralOk = $false; NeuralPlayed = 0; NeuralFallbacks = 0; Player = $player; Jobs = @{}; Mode = 'text'; WaitUntil = $null; PlayStart = $null; Ended = $false; PlayFailed = $false
        Mood = 'happy'; T0 = (Get-Date); GapUntil = (Get-Date); NextBlink = (Get-Date).AddSeconds(1.5); BlinkStart = (Get-Date).AddDays(-1)
        Rng = (New-Object Random); PausedAt = $null; Timer = $null
    }
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(40)
    $Script:Narr.Timer = $timer
    $timer.Add_Tick({ try { Step-Narr } catch { Write-Crash ("Résumé : " + $_.Exception.ToString()); try { $Script:Narr.Timer.Stop() } catch {} } })
    $Script:Narr.Win = $w
    if ($player) {
        $player.Add_MediaEnded({ if ($Script:Narr) { $Script:Narr.Ended = $true } })
        $player.Add_MediaFailed({ if ($Script:Narr) { $Script:Narr.PlayFailed = $true } })
    }
    $ui.BtnPause.Add_Click({
        $n = $Script:Narr; if (-not $n -or $n.Finished) { return }
        if ($n.Paused) {
            $n.Paused = $false; $n.Ui.BtnPause.Content = 'Pause'
            $d = (Get-Date) - $n.PausedAt
            if ($n.Until) { $n.Until = $n.Until + $d }
            $n.GapUntil = $n.GapUntil + $d
            if ($n.WaitUntil) { $n.WaitUntil = $n.WaitUntil + $d }
            if ($n.Synth) { try { $n.Synth.Resume() } catch {} }
            if ($n.Player -and $n.Mode -eq 'play') { try { $n.Player.Play() } catch {} }
        } else {
            $n.Paused = $true; $n.PausedAt = Get-Date; $n.Ui.BtnPause.Content = 'Reprendre'
            if ($n.Synth) { try { $n.Synth.Pause() } catch {} }
            if ($n.Player -and $n.Mode -eq 'play') { try { $n.Player.Pause() } catch {} }
        }
    })
    $ui.BtnNext.Add_Click({
        $n = $Script:Narr; if (-not $n -or $n.Finished) { return }
        if ($n.Paused) { $n.Paused = $false; $n.Ui.BtnPause.Content = 'Pause'; if ($n.Synth) { try { $n.Synth.Resume() } catch {} } }
        if ($n.Synth) { try { $n.Synth.SpeakAsyncCancelAll() } catch {} }
        Stop-NarrAudio $n
        $n.Speaking = $false; $n.GapUntil = Get-Date
    })
    $ui.BtnReplay.Add_Click({
        $n = $Script:Narr; if (-not $n) { return }
        if ($n.Synth) { try { $n.Synth.SpeakAsyncCancelAll() } catch {}; try { $n.Synth.Resume() } catch {} }
        Stop-NarrAudio $n
        $n.Paused = $false; $n.Finished = $false; $n.Speaking = $false; $n.Idx = 0
        $n.Ui.BtnPause.IsEnabled = $true; $n.Ui.BtnPause.Content = 'Pause'
        Start-NarrSentence
    })
    $ui.BtnFull.Add_Click({
        $n = $Script:Narr; if (-not $n) { return }
        if ($n.Win.WindowState -eq 'Maximized') { $n.Win.WindowState = 'Normal'; $n.Ui.BtnFull.Content = 'Plein écran' } else { $n.Win.WindowState = 'Maximized'; $n.Ui.BtnFull.Content = 'Fenêtre' }
    })
    $ui.BtnClose.Add_Click({ if ($Script:Narr) { $Script:Narr.Win.Close() } })
    $w.Add_KeyDown({
        param($s, $e)
        $n = $Script:Narr; if (-not $n) { return }
        if ($e.Key -eq 'Escape') { $n.Win.Close() }
        elseif ($e.Key -eq 'Space' -and -not $n.Finished) {
            if ($n.Paused) {
                $n.Paused = $false; $n.Ui.BtnPause.Content = 'Pause'
                $d = (Get-Date) - $n.PausedAt
                if ($n.Until) { $n.Until = $n.Until + $d }
                $n.GapUntil = $n.GapUntil + $d
                if ($n.WaitUntil) { $n.WaitUntil = $n.WaitUntil + $d }
                if ($n.Synth) { try { $n.Synth.Resume() } catch {} }
                if ($n.Player -and $n.Mode -eq 'play') { try { $n.Player.Play() } catch {} }
            } else {
                $n.Paused = $true; $n.PausedAt = Get-Date; $n.Ui.BtnPause.Content = 'Reprendre'
                if ($n.Synth) { try { $n.Synth.Pause() } catch {} }
                if ($n.Player -and $n.Mode -eq 'play') { try { $n.Player.Pause() } catch {} }
            }
            $e.Handled = $true
        }
    })
    $w.Add_Closed({ Stop-Narr })
    if ($Script:Window -and $Script:Window.IsLoaded -and $AutoCloseSeconds -le 0) { try { $w.Owner = $Script:Window } catch {} }
    $timer.Start()
    Start-NarrSentence
    if ($AutoCloseSeconds -gt 0) {
        $closer = New-Object Windows.Threading.DispatcherTimer
        $closer.Interval = [TimeSpan]::FromSeconds($AutoCloseSeconds)
        $closer.Add_Tick({ $closer.Stop(); $w.Close() }.GetNewClosure())
        $closer.Start()
    }
    [void]$w.ShowDialog()
}

# ---------------------------------------------------------------- Page « Résumé client »
$Script:SumUi = @{}

function Get-DemoEntries {
    $e = @(
        @{ Engine = 'maint'; Title = 'SFC'; Code = 'Invoke-SFC' },
        @{ Engine = 'opt'; Title = 'Réglages : Télémétrie et diagnostics'; Code = '' },
        @{ Engine = 'opt'; Title = 'Réglages : Publicités, recherche et suggestions'; Code = '' },
        @{ Engine = 'opt'; Title = 'DNS DNS4ALL'; Code = 'Set-DnsPreset -Provider dns4all' },
        @{ Engine = 'tools'; Title = 'Nettoyage de disque Windows'; Code = 'Invoke-DiskCleanup' },
        @{ Engine = 'tools'; Title = 'Caches des navigateurs'; Code = 'Clear-BrowserCaches' }
    )
    return @($e | ForEach-Object { [pscustomobject]@{ Time = ''; Engine = $_.Engine; Title = $_.Title; Code = $_.Code; Fail = 0; Warn = 0; Ok = @(); Bad = @(); Include = $true } })
}

function Get-SummaryScenesFromUi {
    param([bool]$Demo = $false)
    $entries = if ($Demo) { Get-DemoEntries } else { @($Script:SessionLog) }
    $reboot = [bool]$Script:Sync.Reboot
    return (New-SummaryScenes $entries $Script:SumUi.Client.Text $Script:SumUi.Company.Text $Script:SumUi.Assistant.Text $reboot)
}

function Refresh-SummaryList {
    if (-not $Script:SumUi.List) { return }
    $Script:SumUi.List.Children.Clear()
    if ($Script:SessionLog.Count -eq 0) {
        [void]$Script:SumUi.List.Children.Add((New-Text 'Aucune opération pour le moment. Faites vos interventions, puis revenez ici.' 13 '#B3C2D3' 'Normal' -Wrap))
        return
    }
    $i = 0
    foreach ($e in $Script:SessionLog) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Margin = '0,8,0,0'
        $cb.IsChecked = [bool]$e.Include
        $cb.Tag = $e
        $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
        [void]$sp.Children.Add((New-Text ("{0}  {1}" -f $e.Time, $e.Title) 14 '#ECEDEF'))
        $p = Get-PlainEntry $e
        if ([int]$e.Fail -gt 0) { [void]$sp.Children.Add((New-Tag 'Échec : sera signalé à revoir' 'r')) }
        elseif ([int]$e.Warn -gt 0) { [void]$sp.Children.Add((New-Tag 'Avertissements : sera signalé à revoir (décochez si sans importance)' 'w')) }
        if (-not $p) { [void]$sp.Children.Add((New-Tag 'Non raconté (technique)' 'n')) }
        elseif ($p.Cat -eq 'unknown') { [void]$sp.Children.Add((New-Tag 'Sans phrase prévue' 'n')) }
        $cb.Content = $sp
        $cb.Add_Click({ param($s, $ev) $s.Tag.Include = [bool]$s.IsChecked; try { Update-SummaryPreview } catch {} })
        [void]$Script:SumUi.List.Children.Add($cb)
        $i++
    }
    Update-SummaryPreview
}

function Update-SummaryPreview {
    if (-not $Script:SumUi.Preview) { return }
    $Script:SumUi.Preview.Text = Get-SummaryText (Get-SummaryScenesFromUi)
}

function Build-Summary {
    $p = New-Page 'summary' 'Résumé pour le client' 'Un personnage animé explique au client, avec une voix et des mots simples, ce qui a été fait sur son ordinateur. À lancer en fin d''intervention.'
    $c = New-Card 'Préparer le résumé' 'Ces trois champs personnalisent le message. Tout est facultatif.'
    function New-SumBox { param([string]$Label, [string]$Value) 
        [void]$c.Body.Children.Add((New-Text $Label 12 '#B3C2D3'))
        $t = New-Object Windows.Controls.TextBox
        $t.Text = $Value; $t.Margin = '0,4,0,10'; $t.Padding = '8,6'; $t.FontSize = 13; $t.MaxLength = 60
        $t.Background = (Br '#15171C'); $t.Foreground = (Br '#ECEDEF'); $t.BorderBrush = (Br '#40566C'); $t.CaretBrush = (Br '#ECEDEF')
        $t.Add_TextChanged({ try { Update-SummaryPreview } catch {} })
        [void]$c.Body.Children.Add($t)
        return $t
    }
    $Script:SumUi.Client = New-SumBox 'Prénom du client' ''
    $Script:SumUi.Company = New-SumBox 'Votre entreprise' 'BJMPC Informatique'
    $Script:SumUi.Assistant = New-SumBox 'Prénom du personnage' 'Mia'
    $Script:SumUi.Voice = New-Check 'Activer la voix' $true
    [void]$c.Body.Children.Add($Script:SumUi.Voice)
    $azc = Get-AzureConfig
    $Script:SumUi.Neural = New-Check 'Envoyer le texte et le prénom à Azure pour cette lecture (Internet)' $false
    [void]$c.Body.Children.Add($Script:SumUi.Neural)
    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '26,2,0,6'
    $lbl = New-Text 'Voix :' 13 '#C5C9D0' 'Normal'; $lbl.VerticalAlignment = 'Center'; $lbl.Margin = '0,0,10,0'
    [void]$row.Children.Add($lbl)
    $cb = New-Object Windows.Controls.ComboBox; $cb.MinWidth = 240; $cb.Padding = '8,4'
    foreach ($k in $Script:NeuralVoices.Keys) { $it = New-Object Windows.Controls.ComboBoxItem; $it.Content = $Script:NeuralVoices[$k]; $it.Tag = $k; [void]$cb.Items.Add($it) }
    $cb.SelectedIndex = 0
    $Script:SumUi.NeuralVoice = $cb
    [void]$row.Children.Add($cb)
    [void]$c.Body.Children.Add($row)
    $krow = New-Object Windows.Controls.StackPanel; $krow.Orientation = 'Horizontal'; $krow.Margin = '26,0,0,6'
    $l2 = New-Text 'Clé :' 13 '#C5C9D0' 'Normal'; $l2.VerticalAlignment = 'Center'; $l2.Margin = '0,0,10,0'
    [void]$krow.Children.Add($l2)
    $pw = New-Object Windows.Controls.PasswordBox; $pw.MinWidth = 260; $pw.Padding = '8,4'; $pw.Margin = '0,0,10,0'
    if ($azc.Key) { $pw.Password = $azc.Key }
    $Script:SumUi.AzureKey = $pw
    [void]$krow.Children.Add($pw)
    $l3 = New-Text 'Région :' 13 '#C5C9D0' 'Normal'; $l3.VerticalAlignment = 'Center'; $l3.Margin = '0,0,10,0'
    [void]$krow.Children.Add($l3)
    $rg = New-Object Windows.Controls.TextBox; $rg.MinWidth = 130; $rg.Padding = '8,4'; $rg.Text = $azc.Region
    $Script:SumUi.AzureRegion = $rg
    [void]$krow.Children.Add($rg)
    [void]$c.Body.Children.Add($krow)
    $vn = Get-FrenchVoiceName
    $vt = if ($vn) { "Voix de secours (sans Internet ou sans clé) : $vn" } else { 'Aucune voix française installée sur l''ordinateur : sans Internet, le résumé sera affiché en sous-titres (Paramètres Windows, Heure et langue, Voix).' }
    [void]$c.Body.Children.Add((New-Text $vt 12 '#B3C2D3' 'Normal' -Wrap))
    [void]$c.Body.Children.Add((New-Text 'Voix naturelle : créez une ressource gratuite « Speech » sur portal.azure.com (offre F0, environ 500 000 caractères par mois), copiez la clé et la région ci-dessus. La clé est enregistrée chiffrée par Windows, pour ce compte seulement. Le texte du résumé (prénom du client compris) est envoyé à Microsoft Azure pour être transformé en voix, et n''est pas conservé sur le PC.' 12 '#B3C2D3' 'Normal' -Wrap))
    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.Margin = '0,14,0,0'
    $go = New-Btn 'Lancer le résumé animé' @{ Fn = {
            $sc = Get-SummaryScenesFromUi
            try {
                $k = ([string]$Script:SumUi.AzureKey.Password).Trim(); $r = ([string]$Script:SumUi.AzureRegion.Text).Trim().ToLower(); if (-not $r) { $r = 'francecentral' }
                $cur = Get-AzureConfig
                if ($k -ne $cur.Key -or $r -ne $cur.Region) { Save-AzureConfig $k $r }
            } catch {}
            $useCloud = [bool]$Script:SumUi.Voice.IsChecked -and [bool]$Script:SumUi.Neural.IsChecked
            $Script:SumUi.Neural.IsChecked = $false
            Show-SummaryWindow $sc ([bool]$Script:SumUi.Voice.IsChecked) 0 $useCloud (Get-SelectedNeuralVoice)
        } } -Primary
    $go.Margin = '0,0,0,0'
    [void]$bar.Children.Add($go)
    [void]$bar.Children.Add((New-Btn 'Enregistrer la clé' @{ Fn = {
                try {
                    $reg = ([string]$Script:SumUi.AzureRegion.Text).Trim().ToLower(); if (-not $reg) { $reg = 'francecentral' }
                    Save-AzureConfig ([string]$Script:SumUi.AzureKey.Password).Trim() $reg
                    $Script:SumUi.Neural.IsChecked = $false
                    Add-Console 'Clé de la voix naturelle enregistrée (chiffrée pour ce compte Windows).' 'Green'
                } catch { Add-Console ("  [X]   Enregistrement de la clé impossible : " + $_.Exception.Message) 'Red' }
            } }))
    [void]$bar.Children.Add((New-Btn 'Tester la voix' @{ Fn = {
                $key = ([string]$Script:SumUi.AzureKey.Password).Trim(); $reg = ([string]$Script:SumUi.AzureRegion.Text).Trim().ToLower()
                if (-not $key) { Add-Console '  [X]   Entrez d''abord la clé Azure.' 'Red'; return }
                $f = Join-Path ([IO.Path]::GetTempPath()) 'bjmpc_test_voix.mp3'
                Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
                try {
                    $ps = [PowerShell]::Create()
                    [void]$ps.AddScript($Script:NeuralCode).AddArgument('Bonjour, je suis votre assistante. Voici un test de ma voix.').AddArgument((Get-SelectedNeuralVoice)).AddArgument($f).AddArgument($key).AddArgument($reg)
                    $as = $ps.BeginInvoke()
                    $end = (Get-Date).AddSeconds(25)
                    while (-not $as.IsCompleted -and (Get-Date) -lt $end) { Start-Sleep -Milliseconds 100 }
                    if (-not $as.IsCompleted) { Add-Console '  [X]   Le service ne répond pas (délai dépassé).' 'Red'; return }
                    [void]$ps.EndInvoke($as)
                    $pl = New-Object Windows.Media.MediaPlayer
                    $pl.Open([Uri]$f); $pl.Play()
                    Add-Console 'Voix naturelle : test en cours de lecture.' 'Green'
                    $Script:TestPlayer = $pl
                } catch {
                    $m = $_.Exception.Message; if ($_.Exception.InnerException) { $m = $_.Exception.InnerException.Message }
                    Add-Console ("  [X]   Test de la voix impossible : " + $m) 'Red'
                }
            } }))
    [void]$bar.Children.Add((New-Btn 'Voir un exemple' @{ Fn = { Show-SummaryWindow (Get-SummaryScenesFromUi $true) ([bool]$Script:SumUi.Voice.IsChecked) 0 ([bool]$Script:SumUi.Neural.IsChecked) (Get-SelectedNeuralVoice) } }))
    [void]$bar.Children.Add((New-Btn 'Copier le texte' @{ Fn = { try { [Windows.Clipboard]::SetText((Get-SummaryText (Get-SummaryScenesFromUi))); $Script:StatusText.Text = 'Texte copié' } catch { Add-Console ("  [X]   Copie impossible : " + $_.Exception.Message) 'Red' } } }))
    [void]$bar.Children.Add((New-Btn 'Enregistrer le texte' @{ Fn = {
                try {
                    $dir = Join-Path $Script:LogDir 'Rapports'; New-Item -ItemType Directory -Path $dir -Force | Out-Null
                    $f = Join-Path $dir ("Resume_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
                    [IO.File]::WriteAllText($f, (Get-SummaryText (Get-SummaryScenesFromUi)), (New-Object Text.UTF8Encoding($true)))
                    Add-Console ("Résumé enregistré : " + $f) 'Green'
                    Start-Process explorer.exe "/select,`"$f`""
                } catch { Add-Console ("  [X]   Enregistrement impossible : " + $_.Exception.Message) 'Red' }
            } }))
    [void]$c.Body.Children.Add($bar)
    [void]$p.Children.Add($c.Card)

    $l = New-Card 'Ce qui sera raconté' 'Décochez ce que vous ne voulez pas évoquer devant le client. Les opérations purement techniques ne sont pas racontées.'
    $Script:SumUi.List = New-Object Windows.Controls.StackPanel
    $Script:SumUi.List.Margin = '0,8,0,0'
    [void]$l.Body.Children.Add($Script:SumUi.List)
    [void]$l.Body.Children.Add((New-Btn 'Actualiser' @{ Fn = { Refresh-SummaryList } }))
    [void]$p.Children.Add($l.Card)

    $v = New-Card 'Texte du résumé' 'Aperçu de ce que dira le personnage.'
    $Script:SumUi.Preview = New-Text '' 13 '#C5C9D0' 'Normal' -Wrap
    $Script:SumUi.Preview.Margin = '0,10,0,0'
    [void]$v.Body.Children.Add($Script:SumUi.Preview)
    [void]$p.Children.Add($v.Card)

    # ---- Rapport d'intervention (PDF) avec mesures avant / après
    $r = New-Card 'Rapport d''intervention' 'Un document à remettre au client : ce qui a été fait (le même contenu que le résumé, cases ci-dessus comprises), l''état du PC en début et en fin d''intervention, et vos remarques. Prenez la mesure « début » en arrivant, la mesure « fin » avant de partir.'
    $mb = New-Object Windows.Controls.WrapPanel
    $mb.Margin = '0,10,0,6'
    $m1 = New-Btn 'Mesurer : début d''intervention' (New-Spec 'tools' 'Get-PcMeasures -Label avant' '' @{} '' { param($x) Show-Measures $x }) -Primary
    $m1.Margin = '0,4,0,4'
    [void]$mb.Children.Add($m1)
    [void]$mb.Children.Add((New-Btn 'Mesurer : fin d''intervention' (New-Spec 'tools' 'Get-PcMeasures -Label apres' '' @{} '' { param($x) Show-Measures $x })))
    [void]$r.Body.Children.Add($mb)
    $mh = New-TableRow $Script:MeasCols @('Mesure', 'Début', 'Fin') -Header
    [void]$r.Body.Children.Add($mh)
    $Script:MeasPanel = New-Object Windows.Controls.StackPanel
    [void]$Script:MeasPanel.Children.Add((New-Text 'Aucune mesure pour l''instant.' 13 '#B3C2D3'))
    [void]$r.Body.Children.Add($Script:MeasPanel)
    [void]$r.Body.Children.Add((New-Text 'Remarques pour le client (facultatif) : conseils, pièce à changer, prochaine visite…' 12 '#B3C2D3' 'Normal' -Wrap))
    $Script:RepNotes = New-Object Windows.Controls.TextBox
    $Script:RepNotes.AcceptsReturn = $true; $Script:RepNotes.TextWrapping = 'Wrap'; $Script:RepNotes.MinHeight = 70; $Script:RepNotes.MaxLength = 2000
    $Script:RepNotes.Margin = '0,4,0,10'; $Script:RepNotes.Padding = '8,6'; $Script:RepNotes.FontSize = 13
    $Script:RepNotes.Background = (Br '#15171C'); $Script:RepNotes.Foreground = (Br '#ECEDEF'); $Script:RepNotes.BorderBrush = (Br '#40566C'); $Script:RepNotes.CaretBrush = (Br '#ECEDEF')
    [void]$r.Body.Children.Add($Script:RepNotes)
    $rs = New-Spec 'tools' '' 'Rapport d''intervention'
    $rs.CodeFn = {
        try { $f = Save-ReportHtml } catch { Add-Console ("  [X]   Rapport impossible : " + $_.Exception.Message) 'Red'; return '' }
        if (-not $f) { return '' }
        return ('Convert-HtmlToPdf -Html ' + (ConvertTo-PsLiteral $f))
    }
    $rb2 = New-Btn 'Créer le rapport PDF' $rs -Primary
    $rb2.HorizontalAlignment = 'Left'
    [void]$r.Body.Children.Add($rb2)
    [void]$p.Children.Add($r.Card)
    Import-SessionLog
    Refresh-SummaryList
}

function Refresh-Measures {
    if ($Script:EngineError -or $Script:Run -or -not $Script:MeasPanel) { return }
    Start-Run -Engine 'tools' -Code 'Get-LatestMeasures' -Title '' -OnDone { param($x) Show-Measures $x }
}

function Get-MeasureLines {
    # Lignes du tableau avant / après : @(libellé, début, fin).
    param($A, $B)
    $f = { param($o, [string]$k, [string]$fmt) if ($o -and $null -ne $o.$k -and [string]$o.$k -ne '') { $fmt -f $o.$k } else { '—' } }
    $lines = @(
        @('Place libre sur le disque de Windows', (& $f $A 'FreeGB' '{0} Go'), (& $f $B 'FreeGB' '{0} Go')),
        @('Durée du dernier démarrage (mesure Windows)', (& $f $A 'BootSec' '{0} s'), (& $f $B 'BootSec' '{0} s')),
        @('Programmes lancés au démarrage', (& $f $A 'Startup' '{0}'), (& $f $B 'Startup' '{0}')),
        @('Erreurs graves des 7 derniers jours', (& $f $A 'Errors7d' '{0}'), (& $f $B 'Errors7d' '{0}'))
    )
    if (($A -and $A.BatteryPct) -or ($B -and $B.BatteryPct)) { $lines += , @('Batterie : capacité restante', (& $f $A 'BatteryPct' '{0} %'), (& $f $B 'BatteryPct' '{0} %')) }
    return $lines
}

function Show-Measures {
    param($Res)
    if (-not $Script:MeasPanel) { return }
    $Script:MeasData = $Res
    $Script:MeasPanel.Children.Clear()
    if (-not $Res -or -not $Res.Avant) { [void]$Script:MeasPanel.Children.Add((New-Text 'Aucune mesure de début d''intervention : cliquez sur « Mesurer : début d''intervention ».' 13 '#B3C2D3' 'Normal' -Wrap)); return }
    foreach ($l in (Get-MeasureLines $Res.Avant $Res.Apres)) { [void]$Script:MeasPanel.Children.Add((New-TableRow $Script:MeasCols @($l[0], $l[1], @{ T = $l[2]; C = '#7CE3A1' }))) }
    $when = ''; try { $when = 'Début mesuré le ' + ([datetime]$Res.Avant.Date).ToString('dd/MM/yyyy à HH:mm') } catch {}
    if ($Res.Apres) { try { $when += ' · fin le ' + ([datetime]$Res.Apres.Date).ToString('dd/MM/yyyy à HH:mm') } catch {} }
    $t = New-Text $when 12 '#B3C2D3'; $t.Margin = '0,6,0,8'
    [void]$Script:MeasPanel.Children.Add($t)
}

function Save-ReportHtml {
    # Écrit le rapport d'intervention en HTML (C:\BJMPC-Logs\Rapports) et rend son chemin.
    $enc = { param([string]$t) [System.Net.WebUtility]::HtmlEncode($t) }
    $company = ([string]$Script:SumUi.Company.Text).Trim(); if (-not $company) { $company = 'BJMPC Informatique' }
    $client = ([string]$Script:SumUi.Client.Text).Trim()
    $A = $null; $B = $null; if ($Script:MeasData) { $A = $Script:MeasData.Avant; $B = $Script:MeasData.Apres }
    $info = $(if ($B) { $B } else { $A })
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Rapport d''intervention</title><style>')
    [void]$sb.Append('body{font-family:"Segoe UI",Arial,sans-serif;color:#1d2330;margin:32px 40px;font-size:12.5pt;line-height:1.45}')
    [void]$sb.Append('h1{font-size:22pt;margin:0 0 4px;color:#1f4fa8}h2{font-size:14pt;margin:26px 0 8px;color:#1f4fa8;border-bottom:2px solid #dbe4f5;padding-bottom:4px}')
    [void]$sb.Append('h3{font-size:12pt;margin:14px 0 4px}.sub{color:#5a6475}table{border-collapse:collapse;width:100%;margin-top:6px}th,td{border:1px solid #d5dbe6;padding:6px 10px;text-align:left}')
    [void]$sb.Append('th{background:#eef3fb}td.v{text-align:center;width:22%}.foot{margin-top:30px;color:#5a6475;font-size:10.5pt;border-top:1px solid #dbe4f5;padding-top:10px}ul{margin:4px 0 4px 18px;padding:0}')
    [void]$sb.Append('</style></head><body>')
    [void]$sb.Append('<h1>' + (& $enc $company) + '</h1><div class="sub">Rapport d''intervention du ' + (Get-Date).ToString('dd/MM/yyyy') + '</div>')
    $who = @()
    if ($client) { $who += ('Client : ' + $client) }
    $who += ('Ordinateur : ' + $env:COMPUTERNAME + $(if ($info -and $info.Model) { ' (' + [string]$info.Model + ')' } else { '' }))
    if ($info -and $info.Os) { $who += ('Système : ' + [string]$info.Os) }
    [void]$sb.Append('<p>' + (($who | ForEach-Object { & $enc $_ }) -join '<br>') + '</p>')
    [void]$sb.Append('<h2>Ce qui a été fait</h2>')
    $sc = @(Get-SummaryScenesFromUi | Where-Object { [string]$_.Title -notin 'Bienvenue', 'Au revoir' })
    foreach ($x in $sc) {
        [void]$sb.Append('<h3>' + (& $enc ([string]$x.Title)) + '</h3><ul>')
        foreach ($l in @($x.Lines)) { [void]$sb.Append('<li>' + (& $enc ([string]$l)) + '</li>') }
        [void]$sb.Append('</ul>')
    }
    if ($A) {
        [void]$sb.Append('<h2>État de l''ordinateur</h2><table><tr><th>Mesure</th><th>Début</th><th>Fin</th></tr>')
        foreach ($l in (Get-MeasureLines $A $B)) { [void]$sb.Append('<tr><td>' + (& $enc $l[0]) + '</td><td class="v">' + (& $enc $l[1]) + '</td><td class="v">' + (& $enc $l[2]) + '</td></tr>') }
        [void]$sb.Append('</table>')
        $disks = @(); if ($info -and $info.Disks) { $disks = @($info.Disks) }
        if ($disks.Count -gt 0) { [void]$sb.Append('<p><b>Santé des disques :</b> ' + (($disks | ForEach-Object { & $enc ([string]$_) }) -join ' · ') + '</p>') }
    }
    $notes = ([string]$Script:RepNotes.Text).Trim()
    if ($notes) { [void]$sb.Append('<h2>Remarques</h2><p>' + ((& $enc $notes) -replace "`r?`n", '<br>') + '</p>') }
    [void]$sb.Append('<div class="foot">Aucun document, photo ou fichier personnel n''a été supprimé. Chaque modification a été enregistrée et peut être annulée. ' + (& $enc $company) + '</div>')
    [void]$sb.Append('</body></html>')
    # Auto-test (Verif.bat, lancé sans droits administrateur) : C:\BJMPC-Logs est réservé en écriture aux
    # administrateurs, le rapport d'essai part donc dans le dossier temporaire.
    $dir = $(if ($env:BJMPC_SELFTEST -and $env:BJMPC_SELFTEST -ne 'PREVIEW') { Join-Path ([IO.Path]::GetTempPath()) 'bjmpc_selftest_rapports' } else { Join-Path $Script:LogDir 'Rapports' })
    New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
    $file = Join-Path $dir ("Rapport_{0}_{1}.html" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
    [IO.File]::WriteAllText($file, $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
    Add-Console ("Rapport : " + $file) 'Green'
    return $file
}

function Test-SummarySelf {
    # Utilisé par l'auto-test : voix, textes, avatar et fenêtre (affichée quelques secondes).
    $o = @()
    $vn = Get-FrenchVoiceName
    $o += ("INFO   Voix française : " + $(if ($vn) { $vn } else { 'aucune' }))
    try {
        $sc = New-SummaryScenes (Get-DemoEntries) 'Marie' 'BJMPC Informatique' 'Mia' $true
        $n = 0; foreach ($s in $sc) { $n += @($s.Lines).Count }
        $o += ("OK     Textes du résumé  {0} scènes, {1} phrases" -f $sc.Count, $n)
    } catch { $o += ("ECHEC  Textes du résumé  " + $_.Exception.Message) }
    try {
        $av = New-Avatar
        foreach ($t in 0.0, 0.5, 1.7) { Update-Avatar $av $t $true 'happy' 0.5 }
        Update-Avatar $av 2.0 $false 'serious' 0
        $o += 'OK     Avatar construit et animé'
    } catch { $o += ("ECHEC  Avatar  " + $_.Exception.ToString()) }
    try {
        if ($vn) {
            $s = New-Narrator $vn
            $s.Volume = 40
            $pr = $s.SpeakAsync('Test de la voix.')
            $end = (Get-Date).AddSeconds(8)
            while (-not $pr.IsCompleted -and (Get-Date) -lt $end) { Start-Sleep -Milliseconds 100 }
            $o += ("{0} Voix  parole terminée: {1}" -f $(if ($pr.IsCompleted) { 'OK    ' } else { 'ECHEC ' }), $pr.IsCompleted)
            $s.Dispose()
        }
    } catch { $o += ("ECHEC  Voix  " + $_.Exception.Message) }
    try {
        Show-SummaryWindow (New-SummaryScenes (Get-DemoEntries) 'Marie' 'BJMPC Informatique' 'Mia' $true) $false 4
        $o += 'OK     Fenêtre du résumé ouverte et fermée'
    } catch { $o += ("ECHEC  Fenêtre du résumé  " + $_.Exception.ToString()) }
    $o += 'INFO   Azure ignoré dans cet autotest. Utiliser le test vocal dédié.'
    return $o
}

#endregion

# ================================================================ ASSISTANT IA (local)
#region Assistant IA
# L'assistant ne lance jamais de commande libre : il ne peut appeler QUE les actions de la Toolbox listées ici, par le
# même chemin qu'un clic (journal, résumé client, annulation). Diagnostics : lancés seuls. Réparations : accord demandé
# pour chaque action, même si une ancienne préférence automatique est enregistrée.
$Script:AiTools = @(
    @{ N = 'bilan_pc'; L = 'Bilan du PC'; E = 'maint'; C = 'Get-SystemSummary'; K = 'read'; D = 'Résumé du PC : version de Windows, processeur, mémoire, disques et place libre.' }
    @{ N = 'erreurs_windows'; L = 'Erreurs relevées par Windows (7 jours)'; E = 'evt'; C = 'Get-EventFindings -Days 7'; K = 'read'; D = 'Lit les journaux de Windows des 7 derniers jours (Système, Application, Defender) et donne pour chaque erreur la cause probable et la correction connue. Premier réflexe pour plantages, écrans bleus, lenteurs, périphériques qui décrochent.' }
    @{ N = 'sante_disques'; L = 'Santé des disques'; E = 'tools'; C = 'Get-StorageHealth'; K = 'read'; D = 'État SMART des disques : santé, température, usure du SSD, erreurs de lecture et d''écriture.' }
    @{ N = 'erreurs_materielles'; L = 'Erreurs matérielles (30 jours)'; E = 'tools'; C = 'Get-HardwareErrors -Days 30'; K = 'read'; D = 'Erreurs matérielles (WHEA, disque, mémoire, arrêts brutaux) des 30 derniers jours.' }
    @{ N = 'stockage'; L = 'Disques et stockage'; E = 'opt'; C = 'Get-StorageReport'; K = 'read'; D = 'Type de disques, pilote utilisé, TRIM, place libre, réglages d''économie d''énergie du stockage.' }
    @{ N = 'test_connexion'; L = 'Qualité de la connexion'; E = 'tools'; C = 'Test-NetworkQuality'; K = 'read'; D = 'Teste le routeur, Internet et le DNS (pertes, latence). Pour « pas d''Internet », « connexion lente », « sites qui ne s''ouvrent pas ».' }
    @{ N = 'wifi'; L = 'Wi-Fi'; E = 'tools'; C = 'Get-WifiInfo'; K = 'read'; D = 'Réseau Wi-Fi actuel, signal, canal et débit.' }
    @{ N = 'audit_securite'; L = 'Audit de sécurité'; E = 'tools'; C = 'Get-SecurityAudit'; K = 'read'; D = 'Antivirus, pare-feu, TPM, Secure Boot, BitLocker, UAC, redémarrage en attente, place libre.' }
    @{ N = 'mises_a_jour_windows'; L = 'Mises à jour Windows en attente'; E = 'tools'; C = 'Get-PendingUpdates'; K = 'read'; D = 'Liste les mises à jour Windows disponibles (environ une minute).' }
    @{ N = 'programmes_demarrage'; L = 'Programmes au démarrage'; E = 'tools'; C = 'Get-StartupItems'; K = 'read'; D = 'Programmes lancés au démarrage de Windows (cause fréquente de lenteur au démarrage).' }
    @{ N = 'analyse_pilotes'; L = 'Analyse des pilotes'; E = 'tools'; C = 'Get-DriverAnalysis'; K = 'read'; D = 'Pilotes en erreur, manquants ou anciens, et ce que propose Windows Update (quelques minutes).' }
    @{ N = 'imprimantes'; L = 'Imprimantes'; E = 'tools'; C = 'Get-PrinterDiagnostic'; K = 'read'; D = 'État des imprimantes, file d''attente, connexion, spouleur.' }
    @{ N = 'recherche_et_sysmain'; L = 'Windows Search et SysMain'; E = 'maint'; C = 'Get-SearchSysMainState'; K = 'read'; D = 'Dit si la recherche Windows et SysMain sont désactivés ou supprimés.' }
    @{ N = 'nvidia'; L = 'Carte NVIDIA'; E = 'opt'; C = 'Get-NvidiaState -Seconds 10'; K = 'read'; D = 'Pilote NVIDIA, services et écritures sur le SSD (seulement si le PC a une carte NVIDIA).' }
    @{ N = 'applications_a_jour'; L = 'Applications à mettre à jour'; E = 'tools'; C = 'Get-WingetUpdates'; K = 'read'; D = 'Applications installées qui ont une mise à jour disponible.' }
    @{ N = 'reparer_image_windows'; Requires = @('erreurs_windows'); L = 'Vérifier et réparer l''image de Windows (DISM)'; E = 'maint'; C = 'Invoke-DISM'; A = @{ 'RestoreHealth' = 'yes' }; K = 'act'; D = 'Vérifie l''image de Windows et la répare si elle est abîmée (Internet nécessaire). À faire avant les fichiers système.' }
    @{ N = 'reparer_fichiers_systeme'; Requires = @('erreurs_windows'); L = 'Réparer les fichiers système (SFC)'; E = 'maint'; C = 'Invoke-SFC'; K = 'act'; D = 'Contrôle et répare les fichiers système de Windows (10 à 30 minutes).' }
    @{ N = 'vider_cache_dns'; Requires = @('test_connexion'); L = 'Vider le cache DNS'; E = 'tools'; C = 'Clear-DnsCache'; K = 'act'; D = 'Vide le cache DNS : sites qui ne s''ouvrent plus alors qu''Internet fonctionne.' }
    @{ N = 'reparer_windows_update'; Requires = @('mises_a_jour_windows','erreurs_windows'); L = 'Réparer Windows Update'; E = 'maint'; C = 'Reset-WindowsUpdate'; K = 'act'; D = 'Remet à zéro les composants de Windows Update (mises à jour bloquées ou en échec).' }
    @{ N = 'reparer_wmi'; Requires = @('erreurs_windows'); L = 'Réparer WMI'; E = 'maint'; C = 'Repair-WMI'; K = 'act'; D = 'Vérifie et répare le dépôt WMI (outils d''information système en échec).' }
    @{ N = 'reparer_recherche'; Requires = @('recherche_et_sysmain'); L = 'Réparer Windows Search'; E = 'maint'; C = 'Repair-SearchService'; K = 'act'; D = 'Réinstalle ou réactive la recherche Windows si elle a été désactivée ou supprimée.' }
    @{ N = 'reconstruire_index'; Requires = @('recherche_et_sysmain'); L = 'Reconstruire l''index de recherche'; E = 'maint'; C = 'Reset-Search'; K = 'act'; D = 'Efface et reconstruit l''index : la recherche ne trouve pas des fichiers qui existent.' }
    @{ N = 'reparer_sysmain'; Requires = @('recherche_et_sysmain'); L = 'Réparer SysMain'; E = 'maint'; C = 'Repair-SysMainService'; K = 'act'; D = 'Réinstalle ou réactive SysMain (préchargement des applications).' }
    @{ N = 'reparer_store'; Requires = @('erreurs_windows'); L = 'Réparer le Microsoft Store'; E = 'maint'; C = 'Reset-Store'; K = 'act'; D = 'Vide le cache du Microsoft Store et le réenregistre.' }
    @{ N = 'redemarrer_audio'; L = 'Redémarrer les services audio'; E = 'tools'; C = 'Restart-AudioServices'; K = 'act'; D = 'Relance les services du son : plus de son, périphérique audio introuvable.' }
    @{ N = 'redemarrer_explorateur'; L = 'Redémarrer l''Explorateur'; E = 'tools'; C = 'Restart-ExplorerShell'; K = 'act'; D = 'Relance la barre des tâches et l''Explorateur figés.' }
    @{ N = 'synchroniser_horloge'; L = 'Synchroniser l''horloge'; E = 'tools'; C = 'Sync-Clock'; K = 'act'; D = 'Remet l''heure à l''heure (erreurs de certificat, sites sécurisés refusés).' }
    @{ N = 'analyse_antivirus'; Requires = @('audit_securite'); L = 'Analyse antivirus rapide'; E = 'maint'; C = 'Invoke-DefenderScan'; K = 'act'; D = 'Met à jour Microsoft Defender et lance une analyse rapide.' }
    @{ N = 'point_de_restauration'; L = 'Créer un point de restauration'; E = 'opt'; C = 'New-RestorePoint'; K = 'act'; D = 'Crée un point de restauration système.' }
)
$Script:AiToolMap = @{}
foreach ($t in $Script:AiTools) { $Script:AiToolMap[$t.N] = $t }
$Script:AiToolDefs = @($Script:AiTools | ForEach-Object {
    @{ type = 'function'; function = @{ name = $_.N; description = ([string]$_.D + $(if ($_.K -eq 'act') { ' [RÉPARATION : modifie le système, l''utilisateur doit l''autoriser]' } else { ' [DIAGNOSTIC : lecture seule]' })); parameters = @{ type = 'object'; properties = @{} } } }
})
$Script:AiSystem = @'
Tu es l'assistant de dépannage de BJMPC Toolbox, sur un PC Windows 11. Tu travailles comme un technicien informatique prudent et méthodique :
1. Comprends le problème décrit. S'il est trop vague, pose UNE question courte.
2. Fais d'abord les diagnostics utiles (outils marqués DIAGNOSTIC), un ou deux à la fois, en commençant par le plus probable.
3. N'appelle une RÉPARATION que si un diagnostic la justifie, la plus simple d'abord, une seule à la fois. L'utilisateur peut la refuser.
4. Après une réparation, vérifie le résultat avec un diagnostic quand c'est possible.
5. Termine par un compte rendu court : ce que tu as trouvé, ce que tu as fait, ce qu'il reste à faire (redémarrer, rappeler le technicien…).
Règles : tu ne peux agir que par les outils fournis. N'invente jamais un résultat ni une valeur : appuie-toi uniquement sur ce que les outils ont renvoyé. Si un outil échoue ou est refusé, dis-le et propose autre chose. Si le problème sort de ce que tes outils couvrent (panne matérielle, mot de passe oublié, logiciel d'un autre éditeur, virus avéré), dis-le honnêtement et conseille de contacter le technicien BJMPC Informatique. Réponds toujours en français simple, sans jargon, en quelques phrases.
'@

$Script:Ai = @{
    Hist = (New-Object System.Collections.ArrayList); Pending = (New-Object System.Collections.ArrayList)
    Call = $null; Shared = $null; Pid = 0; Port = 8765; Steps = 0; WaitRun = $false; RpDone = $false; Stopped = $false
    Proposal = $null; Busy = $false; State = $null; CurCall = $null; CurTool = $null; CurStep = $null; Thinking = $null
}

function New-AiButton {
    # Bouton hors de la liste des actions : reste utilisable pendant qu'une opération tourne.
    param([string]$Text, [scriptblock]$OnClick, [switch]$Primary)
    $b = New-Object Windows.Controls.Button
    $b.Content = $Text
    [Windows.Automation.AutomationProperties]::SetName($b,$Text)
    $b.Style = $Script:Window.FindResource($(if ($Primary) { 'BtnPrimary' } else { 'Btn' }))
    $b.Margin = '8,4,0,4'
    $b.Add_Click($OnClick)
    return $b
}

function Add-AiBlock {
    param($Element)
    [void]$Script:AiChat.Children.Add($Element)
    try { $Script:AiScroll.ScrollToEnd() } catch {}
}

function Add-AiBubble {
    param([string]$Who, [string]$Text)
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = 12; $b.Padding = '14,10'; $b.Margin = '0,6,0,6'; $b.MaxWidth = 780
    $user = ($Who -eq 'user')
    $b.Background = (Br $(if ($user) { '#12303D' } else { '#20374B' }))
    $b.HorizontalAlignment = $(if ($user) { 'Right' } else { 'Left' })
    $tb = New-Object Windows.Controls.TextBox
    $tb.Text = $Text.Trim(); $tb.IsReadOnly = $true; $tb.TextWrapping = 'Wrap'; $tb.BorderThickness = 0
    $tb.Background = (Br 'Transparent'); $tb.Foreground = (Br '#ECEDEF'); $tb.FontSize = 14
    $b.Child = $tb
    Add-AiBlock $b
}

function Add-AiNote {
    param([string]$Text, [string]$Color = '#B3C2D3')
    $t = New-Text $Text 12.5 $Color 'Normal' -Wrap
    $t.Margin = '4,3,0,3'
    Add-AiBlock $t
    return $t
}

function Set-AiStatus {
    param([string]$Text)
    try { $Script:AiStatus.Text = $Text } catch {}
}

function Get-AiProvider {
    # Moteur de la Toolbox en priorité ; sinon Ollama s'il tourne déjà sur ce PC.
    $st = $Script:Ai.State
    if (-not $st) { return $null }
    if ($st.Exe -and @($st.Models).Count) {
        $pref = ''; try { $pref = [string](Get-ItemProperty -Path $Script:UiZoomKey -Name AiModel -ErrorAction Stop).AiModel } catch {}
        $m = @($st.Models | Where-Object { $_.Name -eq $pref }) | Select-Object -First 1
        if (-not $m) {
            $m = @($st.Models | Sort-Object GB -Descending | Where-Object { $_.GB -lt ([math]::Max(4, $st.RamGB) * 0.6) }) | Select-Object -First 1
            if (-not $m) { $m = @($st.Models | Sort-Object GB) | Select-Object -First 1 }
        }
        $ctx = if ($st.RamGB -ge 12) { 16384 } else { 8192 }
        $base = '-m "{0}" --host 127.0.0.1 --port {1} --jinja -c {2} -ngl 99 --log-file "{3}"' -f $m.Path, $Script:Ai.Port, $ctx, $st.Log
        return @{ Mode = 'llama'; Exe = $st.Exe; ModelName = $m.Name; Label = ($m.Name -replace '\.gguf$', ''); Endpoint = ('http://127.0.0.1:{0}/v1/chat/completions' -f $Script:Ai.Port)
            ArgsBase = $base; ArgsFull = ($base + ' --reasoning-budget 0 --no-webui'); Log = $st.Log }
    }
    $om = @($st.Ollama | Where-Object { $_ -match 'qwen|gemma|llama|mistral|phi|granite' }) | Select-Object -First 1
    if ($om) { return @{ Mode = 'ollama'; ModelName = $om; Label = "$om (Ollama)"; Endpoint = 'http://127.0.0.1:11434/v1/chat/completions' } }
    return $null
}

$Script:AiCallScript = @'
param($P)
Add-Type -AssemblyName System.Net.Http
$cl = New-Object System.Net.Http.HttpClient
$cl.Timeout = [TimeSpan]::FromMinutes(15)
function Test-Up([string]$u) { try { $r = $cl.GetAsync($u).GetAwaiter().GetResult(); $ok = $r.IsSuccessStatusCode; $r.Dispose(); return $ok } catch { return $false } }
try {
    if ($P.Mode -eq 'llama') {
        $base = $P.Endpoint -replace '/v1/chat/completions$', ''
        if (-not (Test-Up "$base/health")) {
            $P.Shared.Status = 'Démarrage du modèle (10 à 60 secondes la première fois)…'
            $up = $false
            foreach ($a in @($P.ArgsFull, $P.ArgsBase)) {
                $si = New-Object Diagnostics.ProcessStartInfo($P.Exe, $a)
                $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.WorkingDirectory = (Split-Path $P.Exe)
                $pr = [Diagnostics.Process]::Start($si)
                $P.Shared.Pid = $pr.Id
                $end = (Get-Date).AddSeconds(300)
                while ((Get-Date) -lt $end -and -not $P.Shared.Stop) {
                    if ($pr.HasExited) { break }
                    if (Test-Up "$base/health") { $up = $true; break }
                    Start-Sleep -Milliseconds 700
                }
                if ($up -or $P.Shared.Stop) { break }
                if (-not $pr.HasExited) { try { $pr.Kill() } catch {}; throw ("Le modèle n'a pas démarré en 5 minutes (journal : {0})." -f $P.Log) }
            }
            if (-not $up) { if ($P.Shared.Stop) { throw 'Arrêté.' } else { throw ("Le moteur s'est arrêté au démarrage (journal : {0}). Mémoire insuffisante ou fichier abîmé : réinstallez le modèle." -f $P.Log) } }
        }
    }
    $P.Shared.Status = 'L''assistant réfléchit…'
    $content = New-Object System.Net.Http.ByteArrayContent(, [Text.Encoding]::UTF8.GetBytes($P.Body))
    $content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse('application/json; charset=utf-8')
    $r = $cl.PostAsync($P.Endpoint, $content).GetAwaiter().GetResult()
    $txt = [Text.Encoding]::UTF8.GetString($r.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult())
    if (-not $r.IsSuccessStatusCode) { throw ("Réponse {0} du moteur : {1}" -f [int]$r.StatusCode, $txt.Substring(0, [Math]::Min(400, $txt.Length))) }
    $P.Shared.Reply = $txt
} catch { $P.Shared.Error = $_.Exception.Message } finally { $cl.Dispose() }
'@

function Compress-AiHistory {
    # Garde la conversation dans la mémoire du modèle : les anciens résultats d'outils sont raccourcis en premier.
    $len = 0; foreach ($m in $Script:Ai.Hist) { $len += ([string]$m.content).Length }
    foreach ($m in $Script:Ai.Hist) {
        if ($len -le 40000) { break }
        if ($m.role -eq 'tool' -and ([string]$m.content).Length -gt 300) { $len -= ([string]$m.content).Length - 60; $m.content = '(ancien résultat retiré pour garder de la place)' }
    }
}

function Invoke-AiTurn {
    if ($Script:Ai.Stopped) { return }
    $prov = Get-AiProvider
    if (-not $prov) { Add-AiNote 'Aucun modèle disponible : installez l''assistant (carte « Installation » ci-dessus).' '#F5B94A'; Set-AiIdle; return }
    Compress-AiHistory
    $sys = $Script:AiSystem
    if ($Script:DashInfo) {
        $id = @(); foreach ($k in 'Device', 'Os', 'Cpu', 'Ram', 'Disk') { if ($Script:DashInfo.Contains($k)) { $id += ('{0} : {1}' -f $Script:IdLabels[$k], [string]$Script:DashInfo[$k][0]) } }
        $sys += "`nCe PC : " + ($id -join ' ; ')
    }
    $msgs = @(@{ role = 'system'; content = $sys }) + @($Script:Ai.Hist)
    $body = @{ model = $prov.ModelName; messages = $msgs; tools = $Script:AiToolDefs; tool_choice = 'auto'; temperature = 0.2; max_tokens = 900; chat_template_kwargs = @{ enable_thinking = $false } }
    $json = ConvertTo-Json -InputObject $body -Depth 12 -Compress
    $sh = [hashtable]::Synchronized(@{ Status = ''; Reply = $null; Error = $null; Pid = $Script:Ai.Pid; Stop = $false })
    $P = @{ Mode = $prov.Mode; Exe = $prov.Exe; Endpoint = $prov.Endpoint; ArgsBase = $prov.ArgsBase; ArgsFull = $prov.ArgsFull; Log = $prov.Log; Body = $json; Shared = $sh }
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'MTA'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($Script:AiCallScript).AddArgument($P)
    $Script:Ai.Shared = $sh
    $Script:Ai.Call = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Label = $prov.Label }
    $Script:Ai.Thinking = Add-AiNote '…'
    Set-AiStatus ('Assistant : ' + $prov.Label)
    $Script:AiSendBtn.IsEnabled = $false
}

function ConvertFrom-AiTextCalls {
    # Certains petits modèles écrivent l'appel d'outil dans le texte au lieu du champ prévu : on le récupère.
    param([string]$Text)
    $calls = @()
    foreach ($mm in [regex]::Matches($Text, '(?s)<tool_call>\s*(\{.*?\})\s*</tool_call>')) {
        try {
            $o = $mm.Groups[1].Value | ConvertFrom-Json
            $calls += [pscustomobject]@{ id = ('call_' + [guid]::NewGuid().ToString('N').Substring(0, 12)); type = 'function'; function = [pscustomobject]@{ name = [string]$o.name; arguments = '{}' } }
        } catch {}
    }
    return $calls
}

function Complete-AiCall {
    $c = $Script:Ai.Call; $sh = $Script:Ai.Shared
    try { [void]$c.PS.EndInvoke($c.Handle) } catch {}
    try { $c.PS.Dispose(); $c.RS.Close(); $c.RS.Dispose() } catch {}
    $Script:Ai.Call = $null
    if ($sh.Pid) { $Script:Ai.Pid = [int]$sh.Pid }
    if ($Script:Ai.Thinking) { try { [void]$Script:AiChat.Children.Remove($Script:Ai.Thinking) } catch {}; $Script:Ai.Thinking = $null }
    if ($Script:Ai.Stopped) { Set-AiIdle; return }
    if ($sh.Error) { Add-AiNote ('Erreur : ' + [string]$sh.Error) '#FF6B6B'; Set-AiIdle; return }
    try { $j = [string]$sh.Reply | ConvertFrom-Json } catch { Add-AiNote 'Réponse illisible du modèle.' '#FF6B6B'; Set-AiIdle; return }
    $m = $j.choices[0].message
    $text = ([string]$m.content) -replace '(?s)<think>.*?</think>', ''
    $calls = @($m.tool_calls | Where-Object { $_ -and $_.function })
    if (-not $calls.Count -and $text -match '<tool_call>') { $calls = @(ConvertFrom-AiTextCalls $text); $text = $text -replace '(?s)<tool_call>.*?</tool_call>', '' }
    $entry = @{ role = 'assistant'; content = $text.Trim() }
    if ($calls.Count) { $entry.tool_calls = @($calls) }
    [void]$Script:Ai.Hist.Add($entry)
    if ($text.Trim()) { Add-AiBubble 'assistant' $text }
    if ($calls.Count) { foreach ($x in $calls) { [void]$Script:Ai.Pending.Add($x) }; Step-AiPending }
    else { Set-AiIdle }
}

function Add-AiToolResult {
    param($Call, [string]$Text)
    [void]$Script:Ai.Hist.Add(@{ role = 'tool'; tool_call_id = [string]$Call.id; content = $Text })
}

function Step-AiPending {
    if ($Script:Ai.Stopped) { Set-AiIdle; return }
    if ($Script:Ai.Pending.Count -eq 0) { Invoke-AiTurn; return }
    if ($Script:Run) { $Script:Ai.WaitRun = $true; Set-AiStatus 'En attente de la fin de l''opération en cours…'; return }
    $c = $Script:Ai.Pending[0]; $Script:Ai.Pending.RemoveAt(0)
    $name = [string]$c.function.name
    $t = $Script:AiToolMap[$name]
    if (-not $t) { Add-AiToolResult $c ("Outil inconnu : {0}. Utilise seulement les outils fournis." -f $name); Step-AiPending; return }
    $Script:Ai.Steps++
    if ($Script:Ai.Steps -gt 14) {
        Add-AiToolResult $c 'Limite d''étapes atteinte pour cette demande : fais maintenant ton compte rendu sans appeler d''autre outil.'
        foreach ($x in @($Script:Ai.Pending)) { Add-AiToolResult $x 'Non exécuté (limite d''étapes).' }
        $Script:Ai.Pending.Clear(); Invoke-AiTurn; return
    }
    if ($t.K -ne 'read' -and (-not $Script:Ai.Diagnosed -or ($t.Requires -and $Script:Ai.Diagnosed -notin $t.Requires))) {
        Add-AiToolResult $c ('Diagnostic requis avant cette réparation. Contrôles possibles · ' + $(if ($t.Requires) { $t.Requires -join ', ' } else { 'un diagnostic pertinent' }))
        Step-AiPending
        return
    }
    if ($t.K -ne 'read') { Show-AiProposal $c $t; return }
    Invoke-AiTool $c $t
}

function Show-AiProposal {
    param($Call, $Tool)
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = 12; $b.Padding = '14,12'; $b.Margin = '0,6,0,6'; $b.MaxWidth = 780; $b.HorizontalAlignment = 'Left'
    $b.Background = (Br '#1E1A10'); $b.BorderBrush = (Br '#F5B94A'); $b.BorderThickness = 1
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text ('Réparation proposée : ' + $Tool.L) 14 '#F5B94A' 'SemiBold' -Wrap))
    $d = New-Text ([string]$Tool.D) 13 '#C5C9D0' 'Normal' -Wrap; $d.Margin = '0,4,0,6'
    [void]$sp.Children.Add($d)
    $row = New-Object Windows.Controls.WrapPanel; $row.Margin = '-8,0,0,0'
    $ok = New-AiButton 'Autoriser' { param($s, $e) Resolve-AiProposal $s.Tag $true } -Primary
    $no = New-AiButton 'Refuser' { param($s, $e) Resolve-AiProposal $s.Tag $false }
    $tag = @{ Call = $Call; Tool = $Tool; Row = $row; Panel = $sp }
    $Script:Ai.Proposal = $tag
    $ok.Tag = $tag; $no.Tag = $tag
    [void]$row.Children.Add($ok); [void]$row.Children.Add($no)
    [void]$sp.Children.Add($row)
    $b.Child = $sp
    Add-AiBlock $b
    Set-AiStatus 'Votre accord est demandé.'
}

function Resolve-AiProposal {
    param($Tag, [bool]$Yes)
    if ($Script:Run) { Add-Console 'Une opération est en cours : attendez sa fin avant de répondre à l''assistant.' 'Yellow'; return }
    if ($Tag.Done -or $Script:Ai.Stopped -or -not [object]::ReferenceEquals($Tag, $Script:Ai.Proposal)) { return }
    $Script:Ai.Proposal = $null
    $Tag.Done = $true
    $Tag.Panel.Children.Remove($Tag.Row)
    [void]$Tag.Panel.Children.Add((New-Text $(if ($Yes) { 'Autorisé.' } else { 'Refusé.' }) 12.5 '#B3C2D3'))
    if ($Script:Ai.Stopped) { return }
    if ($Yes) { Invoke-AiTool $Tag.Call $Tag.Tool }
    else { Add-AiToolResult $Tag.Call 'L''utilisateur a refusé cette réparation : ne la relance pas, propose autre chose ou conclus.'; Step-AiPending }
}

function Invoke-AiTool {
    param($Call, $Tool)
    $code = [string]$Tool.C
    if ($Tool.K -eq 'act' -and $Tool.E -in @('maint','opt','evt') -and $Tool.N -notin @('point_de_restauration','reparer_recherche','reparer_sysmain')) {
        $code = 'New-RestorePoint; if (-not $Script:RestorePointOk) { throw "Opération annulée avant modification." }' + "`r`n" + $code
    }
    $Script:Ai.Diagnosed = $false
    $Script:Ai.CurCall = $Call; $Script:Ai.CurTool = $Tool
    $Script:Ai.CurStep = Add-AiNote ('{0} : {1}…' -f $(if ($Tool.K -eq 'act') { 'Réparation' } else { 'Diagnostic' }), $Tool.L) '#63E6D1'
    Set-AiStatus ('En cours : ' + $Tool.L)
    $Script:Sync.Capture = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
    $Script:RecentLines.Clear()
    Add-Console ''
    Add-Console ('▶ Assistant : ' + $Tool.L) 'Cyan'
    $auto = @{}; if ($Tool.A) { $auto = $Tool.A }
    Start-Run -Engine $Tool.E -Code $code -Title ('Assistant : ' + $Tool.L) -Auto $auto -AutoDefault 'no' -OnDone { param($r) Complete-AiTool $r }
    if (-not $Script:Run) { $Script:Sync.Capture = $null; Add-AiToolResult $Call 'Impossible de lancer l''outil maintenant.'; Step-AiPending }
}

function Complete-AiTool {
    param($Res)
    $lines = @(); if ($Script:Sync.Capture) { $lines = @($Script:Sync.Capture) }
    $Script:Sync.Capture = $null
    if ($Script:Ai.Stopped) { return }
    $t = $Script:Ai.CurTool
    $txt = (@($lines | ForEach-Object { ([string]$_).TrimEnd() } | Where-Object { $_.Trim() -and $_ -notmatch '^\s*[=\-─]{6,}\s*$' }) -join "`n")
    if ($txt.Length -gt 3500) { $txt = '…' + $txt.Substring($txt.Length - 3500) }
    if ($null -ne $Res) {
        try { $js = ConvertTo-Json -InputObject $Res -Depth 3 -Compress; if ($js.Length -gt 1800) { $js = $js.Substring(0, 1800) + '…' }; $txt += "`nDonnées : " + $js } catch {}
    }
    if ($Script:RunFlags.Fail -gt 0) { $txt = "Des erreurs sont apparues pendant l'outil.`n" + $txt }
    $Script:Ai.Diagnosed = if ($t.K -eq 'read' -and -not $Script:Sync.Cancel -and -not $Script:RunFlags.Fail -and -not $Script:RunFlags.Warn -and $txt.Trim().Length -gt 0) { $t.N } else { $null }
    if (-not $txt.Trim()) { $txt = 'Terminé, sans message.' }
    if ($Script:Ai.CurStep) { $Script:Ai.CurStep.Text = $Script:Ai.CurStep.Text.TrimEnd('…') + $(if ($Script:RunFlags.Fail -gt 0) { ' : erreurs (voir la console).' } else { ' : fait.' }) }
    Add-AiToolResult $Script:Ai.CurCall $txt
    Step-AiPending
}

function Set-AiIdle {
    $Script:Ai.WaitRun = $false; $Script:Ai.Busy = $false
    try { $Script:AiSendBtn.IsEnabled = $true } catch {}
    $prov = Get-AiProvider
    Set-AiStatus $(if ($prov) { 'Prêt · ' + $prov.Label + ' · fonctionne sur ce PC, hors ligne' } else { 'Assistant non installé.' })
}

function Send-AiMessage {
    param([string]$Text)
    $Text = $Text.Trim()
    if (-not $Text) { return }
    if ($Script:Ai.Busy -or $Script:Ai.Call -or $Script:Run) { Add-Console 'L''assistant travaille encore : attendez sa réponse ou cliquez sur « Arrêter ».' 'Yellow'; return }
    if (-not (Get-AiProvider)) { Add-AiNote 'L''assistant n''est pas encore installé : cliquez sur « Vérifier », puis « Installer » dans la carte ci-dessus.' '#F5B94A'; return }
    $Script:Ai.Diagnosed = $false
    $Script:Ai.Stopped = $false; $Script:Ai.Steps = 0; $Script:Ai.CurStep = $null; $Script:Ai.Busy = $true
    Add-AiBubble 'user' $Text
    [void]$Script:Ai.Hist.Add(@{ role = 'user'; content = $Text })
    $Script:AiInput.Text = ''
    Invoke-AiTurn
}

function Stop-AiAgent {
    $Script:Ai.Stopped = $true
    if ($Script:Ai.Proposal) {
        $Script:Ai.Proposal.Done = $true
        $Script:Ai.Proposal.Row.IsEnabled = $false
        $Script:Ai.Proposal = $null
    }
    $Script:Ai.Pending.Clear()
    if ($Script:Ai.Shared) { $Script:Ai.Shared.Stop = $true }
    if ($Script:Ai.Call) { try { [void]$Script:Ai.Call.PS.BeginStop($null, $null) } catch {} }
    Add-AiNote 'Arrêté. L''opération éventuellement en cours dans la console se termine normalement (bouton « Annuler » en bas pour l''interrompre).' '#F5B94A'
    Set-AiIdle
}

function Reset-AiChat {
    Stop-AiAgent
    $Script:Ai.Hist.Clear(); $Script:Ai.RpDone = $false
    $Script:AiChat.Children.Clear()
    Add-AiNote 'Nouvelle conversation. Décrivez le problème, ou choisissez un exemple ci-dessus.'
}

function Stop-AiServer {
    # Fermeture de la Toolbox : le moteur s'arrête avec elle (rien ne reste en arrière-plan).
    if ($Script:Ai.Shared) { $Script:Ai.Shared.Stop = $true }
    if ($Script:Ai.Pid) { try { Stop-Process -Id $Script:Ai.Pid -Force -ErrorAction Stop } catch {} ; $Script:Ai.Pid = 0 }
    try { Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue | Where-Object { [string]$_.Path -like "$env:ProgramData\BJMPC Toolbox\IA*" } | Stop-Process -Force -ErrorAction SilentlyContinue } catch {}
}

function Update-AiUi {
    # Appelé par la minuterie de l'interface.
    if ($Script:Ai.Call) {
        if ($Script:Ai.Shared.Status -and $Script:Ai.Thinking) { $Script:Ai.Thinking.Text = [string]$Script:Ai.Shared.Status }
        if ($Script:Ai.Call.Handle.IsCompleted) { Complete-AiCall }
    }
    if ($Script:Ai.WaitRun -and -not $Script:Run) { $Script:Ai.WaitRun = $false; Step-AiPending }
}

function Show-AiState {
    param($St)
    if (-not $St) { return }
    $Script:Ai.State = $St
    $l = @()
    $l += ('Ce PC : {0} Go de mémoire · {1} · {2} Go libres.' -f $St.RamGB, $(if ($St.Vulkan) { 'carte graphique utilisable (Vulkan)' } else { 'processeur seul' }), $St.FreeGB)
    $l += $(if ($St.Exe) { 'Moteur : ' + $St.Version } else { 'Moteur : non installé.' })
    if (@($St.Models).Count) { $l += ('Modèle(s) : ' + ((@($St.Models) | ForEach-Object { '{0} ({1} Go)' -f $_.Name, $_.GB }) -join ', ')) } else { $l += 'Modèle : aucun.' }
    if (@($St.Ollama).Count) { $l += ('Ollama présent : ' + (@($St.Ollama) -join ', ')) }
    $l += ('Conseillé pour ce PC : ' + $(switch ([string]$St.Recommended) { 'solide' { '« plus fiable » (Qwen3.5 9B, ~5,7 Go).' } 'tres_leger' { '« très léger » (LFM3 1,7B, ~1,1 Go).' } default { '« léger » (Qwen3.5 4B, ~2,8 Go).' } }))
    $Script:AiSetupNote.Text = ($l -join [Environment]::NewLine)
    Set-AiIdle
}

function Build-Assistant {
    $p = New-Page 'ai' 'Assistant IA' 'Décrivez le problème comme à un technicien : l''assistant lance les diagnostics de la Toolbox, explique ce qu''il trouve et propose les réparations. Il ne peut utiliser que les outils de la Toolbox et demande votre accord avant toute modification. Le modèle tourne sur ce PC. Certains outils, comme Windows Update, utilisent Internet.'

    $ic = New-Card 'Installation de l''IA locale' 'Moteur llama.cpp (libre, MIT) et un modèle au choix : LFM3 1,7B (Liquid AI, licence LFM Open) ou Qwen3.5 4B / 9B (Apache 2.0), téléchargés une seule fois depuis GitHub et Hugging Face, empreintes SHA-256 vérifiées. Ensuite, tout fonctionne hors ligne. Le moteur ne tourne que pendant que la Toolbox est ouverte.' 'Optionnel' 'n'
    $Script:AiSetupNote = New-Text 'Cliquez sur « Vérifier ».' 13 '#B3C2D3' 'Normal' -Wrap
    $Script:AiSetupNote.Margin = '0,8,0,4'
    [void]$ic.Body.Children.Add($Script:AiSetupNote)
    $w = New-Object Windows.Controls.WrapPanel
    $w.Margin = '-8,6,0,0'
    [void]$w.Children.Add((New-Btn 'Vérifier' (New-Spec 'tools' 'Get-AiState' 'Assistant IA : état' @{} '' { param($r) Show-AiState $r })))
    [void]$w.Children.Add((New-Btn 'Installer : très léger (~1,1 Go)' (New-Spec 'tools' 'Install-AiAll -Key tres_leger' 'Assistant IA : installation (très léger)' @{} 'Télécharger le moteur llama.cpp (environ 50 Mo) et le modèle LFM3 1,7B de Liquid AI (environ 1,1 Go) ? Le plus rapide, conseillé pour les PC à 4-8 Go de mémoire ou sans carte graphique. Très bon pour choisir les bons diagnostics, moins à l''aise sur les pannes compliquées.' { param($r) Start-Run -Engine 'tools' -Code 'Get-AiState' -Title '' -OnDone { param($x) Show-AiState $x } })))
    [void]$w.Children.Add((New-Btn 'Installer : léger (~2,8 Go)' (New-Spec 'tools' 'Install-AiAll -Key leger' 'Assistant IA : installation (léger)' @{} 'Télécharger le moteur llama.cpp (environ 50 Mo) et le modèle Qwen3.5 4B (environ 2,8 Go) ? Conseillé pour 8 à 16 Go de mémoire. Le téléchargement reprend là où il s''est arrêté en cas de coupure.' { param($r) Start-Run -Engine 'tools' -Code 'Get-AiState' -Title '' -OnDone { param($x) Show-AiState $x } }) -Primary))
    [void]$w.Children.Add((New-Btn 'Installer : plus fiable (~5,7 Go)' (New-Spec 'tools' 'Install-AiAll -Key solide' 'Assistant IA : installation (plus fiable)' @{} 'Télécharger le moteur llama.cpp (environ 50 Mo) et le modèle Qwen3.5 9B (environ 5,7 Go) ? Conseillé à partir de 16 Go de mémoire : raisonne mieux, mais plus lent sans carte graphique.' { param($r) Start-Run -Engine 'tools' -Code 'Get-AiState' -Title '' -OnDone { param($x) Show-AiState $x } })))
    [void]$w.Children.Add((New-Btn 'Supprimer l''IA' (New-Spec 'tools' 'Remove-AiFiles' 'Assistant IA : suppression' @{} 'Arrêter l''assistant et supprimer le moteur et les modèles (plusieurs Go libérés) ? Rien d''autre n''est modifié.' { param($r) $Script:Ai.Pid = 0; Start-Run -Engine 'tools' -Code 'Get-AiState' -Title '' -OnDone { param($x) Show-AiState $x } })))
    [void]$ic.Body.Children.Add($w)
    [void]$ic.Body.Children.Add((New-Text 'Chaque réparation exige votre accord. Arrêter invalide toute proposition en attente.' 13 '#C5C9D0' 'Normal' -Wrap))
    [void]$p.Children.Add($ic.Card)

    $cc = New-Card 'Conversation' 'Exemples :'
    $chips = New-Object Windows.Controls.WrapPanel
    $chips.Margin = '-8,4,0,6'
    foreach ($q in @('Mon PC est devenu très lent.', 'Je n''ai plus Internet.', 'L''imprimante n''imprime plus.', 'J''ai des écrans bleus ou des plantages.', 'La recherche Windows ne trouve plus rien.', 'Fais un bilan complet de ce PC.')) {
        $cb = New-AiButton $q { param($s, $e) Send-AiMessage ([string]$s.Tag) }
        $cb.Tag = $q; $cb.MinHeight = 32; $cb.FontSize = 12.5
        [void]$chips.Children.Add($cb)
    }
    [void]$cc.Body.Children.Add($chips)
    $Script:AiStatus = New-Text 'Cliquez sur « Vérifier » dans la carte ci-dessus.' 12.5 '#62D98B' 'Normal' -Wrap
    $Script:AiStatus.Margin = '0,4,0,6'
    [void]$cc.Body.Children.Add($Script:AiStatus)
    $frame = New-Object Windows.Controls.Border
    $frame.Background = (Br '#0A0C0F'); $frame.BorderBrush = (Br '#293F54'); $frame.BorderThickness = 1; $frame.CornerRadius = 10; $frame.Padding = '12,8'
    $Script:AiScroll = New-Object Windows.Controls.ScrollViewer
    $Script:AiScroll.Height = 430; $Script:AiScroll.VerticalScrollBarVisibility = 'Auto'
    $Script:AiChat = New-Object Windows.Controls.StackPanel
    $Script:AiScroll.Content = $Script:AiChat
    $frame.Child = $Script:AiScroll
    [void]$cc.Body.Children.Add($frame)
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,10,0,0'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::new(1, 'Star')
    $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = [Windows.GridLength]::Auto
    [void]$g.ColumnDefinitions.Add($c1); [void]$g.ColumnDefinitions.Add($c2)
    $Script:AiInput = New-Object Windows.Controls.TextBox
    $Script:AiInput.Background = (Br '#20374B'); $Script:AiInput.Foreground = (Br '#ECEDEF'); $Script:AiInput.CaretBrush = (Br '#ECEDEF')
    $Script:AiInput.BorderBrush = (Br '#40566C'); $Script:AiInput.Padding = '10,8'; $Script:AiInput.FontSize = 14; $Script:AiInput.TextWrapping = 'Wrap'; $Script:AiInput.MaxHeight = 120
    $Script:AiInput.VerticalContentAlignment = 'Center'
    $Script:AiInput.ToolTip = 'Décrivez le problème puis appuyez sur Entrée (Maj+Entrée : nouvelle ligne).'
    $Script:AiInput.Add_PreviewKeyDown({
        param($s, $e)
        if ($e.Key -eq 'Return' -and -not ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift)) { $e.Handled = $true; Send-AiMessage $Script:AiInput.Text }
    })
    [Windows.Controls.Grid]::SetColumn($Script:AiInput, 0)
    [void]$g.Children.Add($Script:AiInput)
    $bp = New-Object Windows.Controls.StackPanel
    $bp.Orientation = 'Horizontal'
    $Script:AiSendBtn = New-AiButton 'Envoyer' { Send-AiMessage $Script:AiInput.Text } -Primary
    [void]$bp.Children.Add($Script:AiSendBtn)
    [void]$bp.Children.Add((New-AiButton 'Arrêter' { Stop-AiAgent }))
    [void]$bp.Children.Add((New-AiButton 'Nouvelle conversation' { Reset-AiChat }))
    [Windows.Controls.Grid]::SetColumn($bp, 1)
    [void]$g.Children.Add($bp)
    [void]$cc.Body.Children.Add($g)
    $warn = New-Text 'Un petit modèle local peut se tromper : il ne fait rien sans passer par les outils de la Toolbox, et chaque action reste visible dans la console et le journal.' 12 '#6B7280' 'Normal' -Wrap
    $warn.Margin = '0,10,0,0'
    [void]$cc.Body.Children.Add($warn)
    [void]$p.Children.Add($cc.Card)
    Add-AiNote 'Bonjour ! Décrivez le problème du PC, ou choisissez un exemple ci-dessus.'
}

#endregion

# ================================================================ DÉMARRAGE
#region Démarrage

try {
    # Sections ; chaque onglet est une page (clé de page, libellé).
    Add-Section 'home' 'Accueil' ([string][char]0xE80F) @(@('dash', 'Vue d''ensemble'), @('summary', 'Résumé pour le client'))
    Add-Section 'ai' 'Assistant IA' ([string][char]0xE8F2) @(, @('ai', 'Assistant de dépannage'))
    Add-Section 'repair' 'Réparer' ([string][char]0xE90F) @(@('events', 'Erreurs Windows'), @('maint', 'Réparer Windows'), @('care', 'Dépannage et diagnostic'))
    Add-Section 'optim' 'Performances et vie privée' ([string][char]0xE945) @(@('gaming', 'Jeux et alimentation'), @('net', 'Réseau et DNS'), @('sys', 'Stockage'), @('priv', 'Confidentialité'), @('privfw', 'Pare-feu'))
    Add-Section 'perso' 'Personnalisation' ([string][char]0xE771) @(@('boot', 'Démarrage'), @('photos', 'Doublons de photos'), @('display', 'Affichage et OLED'), @('ui', 'Interface et Explorateur'), @('winset', 'Mises à jour et sécurité'))
    Add-Section 'print' 'Imprimantes' ([string][char]0xE749) @(@('printers', 'Blocages et nettoyage'), @('prndrv', 'Pilotes'))
    Add-Section 'soft' 'Logiciels et pilotes' ([string][char]0xE71D) @(@('apps', 'Applications'), @('drivers', 'Pilotes'))
    Add-Section 'backup' 'Fichiers et restauration' ([string][char]0xE81C) @(@('files', 'Sauvegarde des fichiers'), @('history', 'Historique'), @('journal', 'Journal et points de restauration'))

    Build-Dashboard
    Build-Assistant
    Build-Summary
    Build-Events
    Build-Maintenance
    Build-Gaming
    Build-Network
    Build-System
    Build-Boot
    Build-Display
    Build-Privacy
    Build-Interface
    Build-WinSettings
    Build-Apps
    Build-Drivers
    Build-Backup
    Build-Photos
    Build-Registry
    Build-History
    Build-Journal
} catch {
    Show-Fatal "Construction de l'interface impossible : $($_.Exception.Message)`n$($_.ScriptStackTrace)"
    exit 1
}

$Script:Window.FindName('BtnCancel').Add_Click({
    $r = [Windows.MessageBox]::Show($Script:Window, "Interrompre l'opération en cours ?`nUne commande système (DISM, SFC, CHKDSK) déjà lancée peut continuer en arrière-plan jusqu'à sa fin.", 'BJMPC Toolbox', 'YesNo', 'Warning')
    if ($r -eq 'Yes') { Stop-Run }
})
$Script:Window.FindName('BtnReboot').Add_Click({
    $r = [Windows.MessageBox]::Show($Script:Window, "Redémarrer le PC maintenant ?`nEnregistrez d'abord vos documents ouverts.", 'BJMPC Toolbox', 'YesNo', 'Question')
    if ($r -eq 'Yes') { Add-Console 'Redémarrage demandé.' 'Yellow'; Restart-Computer -Force }
})
$Script:Window.FindName('BtnClear').Add_Click({ $Script:Console.Document.Blocks.Clear() })
function Get-ConsoleText {
    $doc = $Script:Console.Document
    return (New-Object Windows.Documents.TextRange($doc.ContentStart, $doc.ContentEnd)).Text
}
$Script:Window.FindName('BtnCopy').Add_Click({
    try { [Windows.Clipboard]::SetText((Get-ConsoleText)); $Script:StatusText.Text = 'Sortie copiée dans le presse-papiers' } catch { Add-Console ("  [X]   Copie impossible : " + $_.Exception.Message) 'Red' }
})
$Script:Window.FindName('BtnSave').Add_Click({
    try {
        $dir = Join-Path $Script:LogDir 'Rapports'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $f = Join-Path $dir ("Console_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd_HHmmss'))
        Set-Content -Path $f -Value (Get-ConsoleText) -Encoding UTF8
        Add-Console ("Sortie enregistrée : " + $f) 'Green'
        Start-Process explorer.exe "/select,`"$f`""
    } catch { Add-Console ("  [X]   Enregistrement impossible : " + $_.Exception.Message) 'Red' }
})
$Script:Window.FindName('BtnLogs').Add_Click({ try { Start-Process explorer.exe $Script:LogDir } catch {} })

$Script:Window.Add_Closing({
    param($s, $e)
    if ($Script:Run) {
        $r = [Windows.MessageBox]::Show($Script:Window, "Une opération est en cours. La fermer maintenant peut laisser une réparation inachevée.`nFermer quand même ?", 'BJMPC Toolbox', 'YesNo', 'Warning')
        if ($r -ne 'Yes') { $e.Cancel = $true } else { $Script:Sync.Cancel = $true; [void]$Script:Sync.PromptEvent.Set() }
    }
    if (-not $e.Cancel) { try { Stop-EventWatch } catch {}; try { Stop-AiServer } catch {} }
})

$Script:Window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    Write-Crash ($e.Exception.ToString())
    try { Add-Console ("  [X]   Erreur interne : " + $e.Exception.Message) 'Red' } catch {}
    $e.Handled = $true
})

$Script:Timer = New-Object Windows.Threading.DispatcherTimer
$Script:Timer.Interval = [TimeSpan]::FromMilliseconds(100)
$Script:Timer.Add_Tick({ try { Update-Ui } catch { Write-Crash $_.Exception.ToString() } })
$Script:Timer.Start()

Add-Console ("BJMPC Toolbox {0} · {1} · journal : {2}" -f $Script:AppVersion, $env:COMPUTERNAME, $Script:LogFile) 'Cyan'
if ($Script:EngineError) {
    Add-Console ("  [X]   " + $Script:EngineError) 'Red'
    Add-Console "  Placez tous les fichiers BJMPC-*-Win11.ps1 (Maintenance, Optimisation, Réglages, Outils, Sauvegarde) dans le même dossier que BJMPC-Toolbox.ps1." 'Yellow'
}

$startKey = 'dash'
# Taille et position adaptées à l'écran (avant l'autotest, qui le vérifie)
Set-WindowToScreen $Script:Window
if ($env:BJMPC_SELFTEST -eq 'PREVIEW' -and $env:BJMPC_PAGE -and $Script:NavItems.ContainsKey($env:BJMPC_PAGE)) { $startKey = $env:BJMPC_PAGE }
Open-Page $startKey
if ($env:BJMPC_SELFTEST -eq 'PREVIEW' -and $env:BJMPC_DEMO) {
    $Script:DemoTimer = New-Object Windows.Threading.DispatcherTimer
    $Script:DemoTimer.Interval = [TimeSpan]::FromSeconds(2)
    $Script:DemoTimer.Add_Tick({ $Script:DemoTimer.Stop(); try { Show-SummaryWindow (Get-SummaryScenesFromUi $true) $true } catch { Write-Crash $_.Exception.ToString() } })
    $Script:Window.Add_ContentRendered({ $Script:DemoTimer.Start() })
}
$Script:Window.Add_ContentRendered({ if (-not $Script:Started) { $Script:Started = $true; if (-not $Script:EngineError) { Refresh-Dashboard } } })


# ---------------------------------------------------------------- Auto-test (BJMPC_SELFTEST) : lecture seule, aucune modification du système
if ($env:BJMPC_SELFTEST -and $env:BJMPC_SELFTEST -ne 'PREVIEW') {
    $Script:SessionFile = Join-Path ([IO.Path]::GetTempPath()) 'bjmpc_selftest_session.json'
    $out = New-Object 'System.Collections.Generic.List[string]'
    function T { param([string]$Name, [bool]$Ok, [string]$Detail = '') $out.Add(("{0,-6} {1}  {2}" -f $(if ($Ok) { 'OK' } else { 'ECHEC' }), $Name, $Detail)) }
    function Wait-Run { param([int]$Sec = 90)
        $end = (Get-Date).AddSeconds($Sec)
        while ($Script:Run -and (Get-Date) -lt $end) {
            $Script:Window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $it = $null
            while ($Script:Sync.Queue.TryDequeue([ref]$it)) { if ($it.K -eq 'prompt') { $Script:Sync.PromptAnswer = 'no'; [void]$Script:Sync.PromptEvent.Set() } }
            if ($Script:Run -and $Script:Run.Handle.IsCompleted) { Complete-Run }
            Start-Sleep -Milliseconds 60
        }
        return (-not $Script:Run)
    }
    if ($env:BJMPC_SHOTS) {
        # Captures de chaque page dans le dossier BJMPC_SHOTS, sans afficher la fenêtre : pour relire l'interface
        # après une modification. Lecture seule, puis on quitte sans lancer le reste de l'auto-test.
        try {
            New-Item -ItemType Directory -Path $env:BJMPC_SHOTS -Force | Out-Null
            $w = 1320; $h = 1500
            $root = $Script:Window.Content
            foreach ($k in @($Script:NavItems.Keys | Sort-Object)) {
                Open-Page $k
                if ($k -eq 'dash') { Refresh-Dashboard }
                [void](Wait-Run 120)
                $root.Measure([Windows.Size]::new($w, $h)); $root.Arrange([Windows.Rect]::new(0, 0, $w, $h)); $root.UpdateLayout()
                $Script:Window.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::ContextIdle)
                $dv = New-Object Windows.Media.DrawingVisual
                $dc = $dv.RenderOpen(); $dc.DrawRectangle((Br '#08111C'), $null, [Windows.Rect]::new(0, 0, $w, $h)); $dc.Close()
                $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
                $bmp.Render($dv); $bmp.Render($root)
                $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
                [void]$enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
                $fs = [IO.File]::Create((Join-Path $env:BJMPC_SHOTS ("{0}_{1}.png" -f [string]$Script:PageSection[$k], $k)))
                try { $enc.Save($fs) } finally { $fs.Dispose() }
            }
        } catch { Write-Crash ("Captures : " + $_.Exception.ToString()); [IO.File]::WriteAllText($env:BJMPC_SELFTEST, ("ECHEC  Captures  " + $_.Exception.ToString())) ; exit 1 }
        [IO.File]::WriteAllText($env:BJMPC_SELFTEST, 'OK     Captures')
        exit 0
    }
    try {
        T 'Prérequis IA' (@($Script:AiTools | ForEach-Object { $_.Requires } | Where-Object { $_ -and $Script:AiToolMap[$_].K -ne 'read' }).Count -eq 0)
        $Script:Guide.Input.Text = 'son et imprimante'
        Search-Guide
        T 'Guide ambigu sans action' (-not $Script:Guide.Request -and $Script:Guide.Apply.Visibility -eq 'Collapsed')
        $Script:Guide.Input.Text = 'sauvegarde'
        Search-Guide
        T 'Guide orientation' ($Script:Guide.Request.Route.Page -eq 'files' -and $Script:Guide.Open.Visibility -eq 'Visible')
        $Script:Guide.Input.Text = ''
        T 'Guide local' ($Script:Guide.Input.MaxLength -eq 180 -and $Script:Guide.Apply.Visibility -eq 'Collapsed' -and @($Script:Routes | Where-Object { -not $Script:Pages.ContainsKey($_.Page) }).Count -eq 0)
        T 'PowerShell' $true ($PSVersionTable.PSVersion.ToString())
        T 'Moteurs chargés' (-not $Script:EngineError) ([string]$Script:EngineError)
        T 'Catalogues' (-not $Script:CatalogError -and $Script:TweakCatalog.Count -gt 50 -and $Script:AppCatalog.Count -gt 300) ("réglages={0} apps={1} {2}" -f $Script:TweakCatalog.Count, $Script:AppCatalog.Count, $Script:CatalogError)
        T 'Pages' ($Script:Pages.Count -ge 15 -and $Script:Sections.Count -eq 8 -and -not $Script:Pages.ContainsKey('registry') -and -not $Script:Pages.ContainsKey('tools') -and $Script:Pages.ContainsKey('privfw') -and $Script:Pages.ContainsKey('prndrv')) ("pages={0} onglets={1} sections={2}" -f $Script:Pages.Count, $Script:NavItems.Count, $Script:Sections.Count)
        foreach ($k in @($Script:Pages.Keys | Sort-Object)) { if (-not $Script:NavItems.ContainsKey($k)) { T "Navigation $k" $false 'page sans onglet' } }
        $miss = @($Script:AiTools | Where-Object { $Script:EngineCode[$_.E] -notmatch ('(?m)^function ' + [regex]::Escape((([string]$_.C) -split ' ')[0]) + '\b') } | ForEach-Object { $_.N })
        T 'Assistant IA : outils reliés aux moteurs' ($miss.Count -eq 0 -and $Script:AiTools.Count -eq 29 -and @($Script:AiToolDefs).Count -eq $Script:AiTools.Count) $(if ($miss) { 'absents : ' + ($miss -join ', ') } else { "{0} outils" -f $Script:AiTools.Count })
        $j = ConvertTo-Json -InputObject @{ tools = $Script:AiToolDefs } -Depth 8 -Compress
        T 'Assistant IA : définitions JSON' ($j -match '"name":"reparer_fichiers_systeme"' -and $j -match '"properties":\{\}') ("{0} caractères" -f $j.Length)
        foreach ($k in @($Script:NavItems.Keys | Sort-Object)) { if (-not $Script:Pages.ContainsKey($k)) { T "Navigation $k" $false 'onglet sans page' } }
        # Chaque onglet s'ouvre et affiche bien sa page
        $navBad = @()
        foreach ($k in @($Script:NavItems.Keys | Sort-Object)) {
            Open-Page $k
            if ($Script:CurrentPage -ne $k -or [string]$Script:Pages[$k].Visibility -ne 'Visible' -or $Script:CurrentSection -ne [string]$Script:PageSection[$k]) { $navBad += $k }
            [void](Wait-Run 60)
        }
        Open-Page 'dash'; [void](Wait-Run 60)
        T 'Ouverture de chaque onglet' ($navBad.Count -eq 0) ($navBad -join ', ')
        # Chaque bouton : spécification valide, code analysable, fonctions existantes dans le moteur
        $bad = 0; $n = 0
        foreach ($b in $Script:ActionButtons) {
            $sp = $b.Tag; $n++
            if (-not $sp) { $bad++; $out.Add("   bouton sans action : $($b.Content)"); continue }
            if ($sp.Fn) { continue }
            $code = [string]$sp.Code
            try { if ($sp.CodeFn) { $code = [string](& $sp.CodeFn) } } catch { $bad++; $out.Add("   CodeFn en erreur ($($b.Content)) : $($_.Exception.Message)"); continue }
            if (-not $code.Trim()) { continue }
            $eng = [string]$sp.Engine
            $e = $null; $ast = [Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$e)
            if ($e -and $e.Count) { $bad++; $out.Add("   code invalide ($($b.Content)) : $($e[0].Message)"); continue }
            foreach ($c in $ast.FindAll({ param($x) $x -is [Management.Automation.Language.CommandAst] }, $true)) {
                $cn = $c.GetCommandName()
                if ($cn -and $Script:EngineCode[$eng] -notmatch ("(?m)^function " + [regex]::Escape($cn) + "\b") -and -not (Get-Command $cn -ErrorAction SilentlyContinue)) { $bad++; $out.Add("   fonction introuvable ($($b.Content)) : $cn dans '$eng'") }
            }
        }
        T 'Boutons' ($bad -eq 0) ("{0} boutons, {1} problème(s)" -f $n, $bad)
        # Exécutions réelles en lecture seule dans le runspace de l'application
        foreach ($case in @(@('tools', 'Get-LicenseInfo'), @('tools', 'Get-StartupItems'), @('tools', 'Get-StorageHealth'), @('tools', 'Get-SecurityAudit'), @('opt', 'Show-State'), @('opt', 'Show-HardwareProfile'))) {
            $Script:RecentLines.Clear(); $Script:Sync.Result = $null
            Start-Run -Engine $case[0] -Code $case[1] -Title ''
            $done = Wait-Run 120
            T ("Exécution " + $case[1]) $done ''
        }
        Start-Run -Engine 'tools' -Code 'Get-BloatApps' -Title '' -OnDone { param($r) Show-BloatList $r }
        T 'Analyse des applications (Get-BloatApps + liste)' (Wait-Run 120) ("cases={0}" -f $Script:BloatChecks.Count)
        $Script:Sync.Result = $null
        Start-Run -Engine 'tools' -Code 'Get-DriverStoreList' -Title '' -OnDone { param($r) Show-DriverList $r }
        T 'Magasin de pilotes (analyse + liste)' (Wait-Run 180) ("pilotes={0}" -f $Script:DrvChecks.Count)
        $Script:SelfDrv = $null
        Start-Run -Engine 'tools' -Code 'Get-DriverAnalysis' -Title '' -OnDone { param($r) $Script:SelfDrv = $r; Show-DriverAnalysis $r }
        $dOk = Wait-Run 300
        T 'Pilotes : analyse complète (appareils + Windows Update + règles)' ($dOk -and $Script:SelfDrv -and -not $Script:SelfDrv.Error -and [int]$Script:SelfDrv.Total -gt 0) ("appareils={0}, à jour={1}, lignes={2}, cases={3}, outils={4} {5}" -f [int]$Script:SelfDrv.Total, [int]$Script:SelfDrv.UpToDate, @($Script:UpPanel.Children).Count, $Script:UpChecks.Count, @($Script:DrvVendorPanel.Children).Count, [string]$Script:SelfDrv.WuError)
        Start-Run -Engine 'tools' -Code 'Get-Win11DefaultsState' -Title '' -OnDone { param($r) Show-DefaultsRows $r }
        T 'Comparaison avec Windows 11 (analyse + liste)' (Wait-Run 120) ("écarts={0}, lignes={1}" -f $Script:DefChecks.Count, @($Script:DefPanel.Children).Count)
        $Script:Sync.Result = $null
        Start-Run -Engine 'opt' -Code 'Get-DiscAutoplayState' -Title '' -OnDone { param($r) Show-DiscAutoplay $r }
        T 'Lecture automatique CD/DVD (analyse + listes)' (Wait-Run 120) ("lecteurs CD={0}, DVD={1}" -f $Script:DiscCdBox.Items.Count, $Script:DiscDvdBox.Items.Count)
        $Script:Sync.Result = $null
        Start-Run -Engine 'tools' -Code 'Get-PrinterDiagnostic' -Title '' -OnDone { param($r) Show-PrinterList $r }
        T 'Imprimantes (analyse + liste)' (Wait-Run 120) ("lignes={0}" -f $Script:PrnChecks.Count)
        # Rapport d'intervention : HTML construit avec des mesures fictives (aucune mesure réelle enregistrée, pas d'Edge lancé)
        $repOk = $false; $repInfo = ''
        try {
            $Script:MeasData = @{ Avant = [pscustomobject]@{ FreeGB = 40.5; BootSec = 31.2; Startup = 12; Errors7d = 8; Model = 'Essai'; Os = 'Windows 11'; Date = (Get-Date).ToString('s') }; Apres = [pscustomobject]@{ FreeGB = 52.1; BootSec = 22.4; Startup = 7; Errors7d = 1; Date = (Get-Date).ToString('s') } }
            Show-Measures $Script:MeasData
            $rf = Save-ReportHtml
            $txt = [IO.File]::ReadAllText($rf)
            $repOk = ($txt -match 'Ce qui a été fait' -and $txt -match '52,1 Go|52.1 Go' -and $txt -match '</html>')
            $repInfo = $rf
            Remove-Item -LiteralPath $rf -Force -ErrorAction SilentlyContinue
        } catch { $repInfo = $_.Exception.Message }
        $Script:MeasData = $null
        T 'Rapport d''intervention : HTML (ce qui a été fait, mesures, notes)' $repOk $repInfo
        Start-Run -Engine 'tools' -Code 'Get-UndoHistory' -Title '' -OnDone { param($r) Show-History $r }
        T 'Historique des actions annulables (lecture + liste)' (Wait-Run 60) ("lignes={0}" -f @($Script:HistPanel.Children).Count)
        # Doublons de photos : vraies images créées dans le dossier temporaire puis effacées (aucun fichier du client touché)
        $photoTest = @'
$t = Join-Path $env:TEMP ('BJMPC-Test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$res = @{ Err = '' }
try {
    New-Item -ItemType Directory -Path $t -Force | Out-Null
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap 40, 30
    for ($x = 0; $x -lt 40; $x++) { for ($y = 0; $y -lt 30; $y++) { $bmp.SetPixel($x, $y, [Drawing.Color]::FromArgb(255, ($x * 6) % 256, ($y * 8) % 256, 90)) } }
    $bmp.Save((Join-Path $t 'a.png'), [Drawing.Imaging.ImageFormat]::Png)
    Copy-Item (Join-Path $t 'a.png') (Join-Path $t 'b.png')
    $bmp.Save((Join-Path $t 'c.bmp'), [Drawing.Imaging.ImageFormat]::Bmp)
    $bmp.SetPixel(5, 5, [Drawing.Color]::Black); $bmp.Save((Join-Path $t 'd.bmp'), [Drawing.Imaging.ImageFormat]::Bmp)
    $bmp.SetPixel(6, 6, [Drawing.Color]::Black); $bmp.Save((Join-Path $t 'e.bmp'), [Drawing.Imaging.ImageFormat]::Bmp)
    $bmp.Dispose()
    $when = (Get-Item (Join-Path $t 'd.bmp')).LastWriteTime
    (Get-Item (Join-Path $t 'e.bmp')).LastWriteTime = $when
    Find-DuplicatePhotos -Known @() -Folders @($t) -Pixels $false
    $r1 = $Sync.Result
    Find-DuplicatePhotos -Known @() -Folders @($t) -Pixels $true
    $r2 = $Sync.Result
    $res.Bin = @($r1.Groups | ForEach-Object { '{0}:{1}' -f $_.Kind, @($_.Files).Count }) -join ','
    $res.Pix = @($r2.Groups | ForEach-Object { '{0}:{1}' -f $_.Kind, @($_.Files).Count }) -join ','
    $res.Fast = [bool]('BJ.FileCompare' -as [type]); $res.Pixels = [bool]('BJ.PixelTools' -as [type])
} catch { $res.Err = $_.Exception.Message } finally { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
Set-SyncResult $res
'@
        $Script:SelfPhoto = $null
        Start-Run -Engine 'tools' -Code $photoTest -Title '' -OnDone { param($r) $Script:SelfPhoto = $r }
        $pOk = Wait-Run 120
        $sp = $Script:SelfPhoto
        T 'Doublons de photos : identiques octet par octet (2 PNG), piège même taille/date écarté' ($pOk -and $sp -and -not $sp.Err -and $sp.Bin -eq 'bin:2') ("{0} rapide={1} {2}" -f $sp.Bin, $sp.Fast, $sp.Err)
        T 'Doublons de photos : même image PNG/BMP (pixels)' ($pOk -and $sp -and $sp.Pixels -and $sp.Pix -eq 'pix:3') ("{0} pixels={1}" -f $sp.Pix, $sp.Pixels)
        # Doublons de photos : vignettes côte à côte, pagination, « Garder celle-ci »
        $vt = Join-Path $env:TEMP ('BJMPC_vign_' + [guid]::NewGuid().ToString('N'))
        try {
            [void](New-Item -ItemType Directory -Path $vt -Force)
            $wb = New-Object Windows.Media.Imaging.WriteableBitmap(64, 48, 96, 96, [Windows.Media.PixelFormats]::Bgra32, $null)
            $px = New-Object byte[] (64 * 48 * 4); for ($q = 0; $q -lt $px.Length; $q++) { $px[$q] = [byte](($q * 7) % 256) }
            $wb.WritePixels((New-Object Windows.Int32Rect(0, 0, 64, 48)), $px, 256, 0)
            $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($wb))
            $png = Join-Path $vt 'a.png'; $fs2 = [IO.File]::Create($png); try { $enc.Save($fs2) } finally { $fs2.Dispose() }
            $fake = @(1..11 | ForEach-Object { [pscustomobject]@{ Kind = 'bin'; Files = @([pscustomobject]@{ Path = $png; Keep = $true; Size = 100; Date = (Get-Date) }, [pscustomobject]@{ Path = (Join-Path $vt 'absente.jpg'); Keep = $false; Size = 100; Date = (Get-Date) }) } })
            Show-DuplicatePhotos ([pscustomobject]@{ Groups = $fake; Scanned = 22; Wasted = 1100; Online = 0 })
            $tiles = @($Script:DupPanel.Children | Where-Object { $_ -is [Windows.Controls.WrapPanel] } | ForEach-Object { @($_.Children | Where-Object { $_ -is [Windows.Controls.Border] }) })
            $thumbOk = [bool](Get-PhotoThumb $png 120)
            $p1 = ($tiles.Count -eq 2 * $Script:DupPerPage -and [string]$Script:DupNav.Visibility -eq 'Visible')
            Show-DupPage 1
            $p2 = ($Script:DupPageIndex -eq 1 -and @($Script:DupPanel.Children | Where-Object { $_ -is [Windows.Controls.WrapPanel] }).Count -ge 3)
            $g1 = @($Script:DupChecks | Where-Object { $_.Group -eq 1 })
            $pre = (-not $g1[0].Checked -and $g1[1].Checked)
            foreach ($x in $g1) { $x.Checked = ($x.Path -ne $g1[1].Path) }
            $post = ($g1[0].Checked -and -not $g1[1].Checked)
            T 'Doublons de photos : vignettes côte à côte et pages de groupes' ($thumbOk -and $p1 -and $p2 -and $pre -and $post) ("aperçu={0} page1={1} page2={2} cases={3}/{4}" -f $thumbOk, $p1, $p2, $pre, $post)
        } catch { T 'Doublons de photos : vignettes côte à côte et pages de groupes' $false $_.Exception.Message }
        finally {
            try { $Script:DupPanel.Children.Clear(); $Script:DupChecks.Clear(); $Script:DupGroups = @(); $Script:DupNav.Visibility = 'Collapsed' } catch {}
            Remove-Item -LiteralPath $vt -Recurse -Force -ErrorAction SilentlyContinue
        }
        # Fenêtre adaptée à l'écran : jamais plus grande que la zone utile
        $wa = [Windows.SystemParameters]::WorkArea
        T 'Fenêtre contenue dans l''écran' ($Script:Window.Width -le $wa.Width -and $Script:Window.Height -le $wa.Height -and $Script:Window.MinWidth -le $wa.Width -and $Script:Window.Top -ge $wa.Top - 1) ("{0:N0}x{1:N0} dans {2:N0}x{3:N0}" -f $Script:Window.Width, $Script:Window.Height, $wa.Width, $wa.Height)
        # Sauvegarde miroir : vraie commande robocopy sur des dossiers d'essai (exclusions, corbeille), puis effacés
        $mirTest = @'
$t = Join-Path (Join-Path $env:LOCALAPPDATA 'Temp') ('BJMPC-Test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$res = @{ Err = '' }
try {
    $s = Join-Path $t 'src'; $d = Join-Path $t 'dst\Miroir'; $tr = Join-Path $t 'dst\Miroir-Corbeille'
    New-Item -ItemType Directory -Force -Path (Join-Path $s 'Docs'), (Join-Path $s 'AppData\Local'), (Join-Path $s 'OneDrive - Test'), $d | Out-Null
    Set-Content -LiteralPath (Join-Path $s 'Docs\a.txt') -Value 'a'
    Set-Content -LiteralPath (Join-Path $s 'AppData\Local\x.txt') -Value 'x'
    Set-Content -LiteralPath (Join-Path $s 'OneDrive - Test\o.txt') -Value 'o'
    Set-Content -LiteralPath (Join-Path $s 'NTUSER.DAT') -Value 'n'
    Set-Content -LiteralPath (Join-Path $d 'ancien.txt') -Value 'old'
    $r = Invoke-MirrorCopy $s $d $tr (Join-Path $t 'robo.log')
    $res.Code = [int]$r.Code
    $res.Copied = Test-Path -LiteralPath (Join-Path $d 'Docs\a.txt')
    $res.Excluded = -not (Test-Path -LiteralPath (Join-Path $d 'AppData')) -and -not (Test-Path -LiteralPath (Join-Path $d 'OneDrive - Test')) -and -not (Test-Path -LiteralPath (Join-Path $d 'NTUSER.DAT'))
    $res.Trashed = [bool](Get-ChildItem -LiteralPath $tr -Recurse -Filter 'ancien.txt' -ErrorAction SilentlyContinue) -and -not (Test-Path -LiteralPath (Join-Path $d 'ancien.txt'))
} catch { $res.Err = $_.Exception.Message } finally { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
Set-BackupResult $res
'@
        $Script:SelfMirror = $null
        Start-Run -Engine 'bak' -Code $mirTest -Title '' -OnDone { param($r) $Script:SelfMirror = $r }
        $mOk = Wait-Run 120
        $sm = $Script:SelfMirror
        T 'Sauvegarde miroir : copie, exclusions (AppData, OneDrive, NTUSER), corbeille' ($mOk -and $sm -and -not $sm.Err -and $sm.Code -lt 8 -and $sm.Copied -and $sm.Excluded -and $sm.Trashed) ("code={0} copié={1} exclusions={2} corbeille={3} {4}" -f $sm.Code, $sm.Copied, $sm.Excluded, $sm.Trashed, $sm.Err)
        $Script:Sync.Result = $null
        Start-Run -Engine 'tools' -Code 'Get-GhostDevices' -Title '' -OnDone { param($r) Show-GhostList $r }
        T 'Appareils fantômes (analyse + liste)' (Wait-Run 120) ("fantômes={0}" -f $Script:GhostChecks.Count)
        Start-Run -Engine 'tools' -Code 'Find-DownloadedDrivers' -Title '' -OnDone { param($r) Show-DownloadedDrivers $r }
        T 'Pilotes téléchargés (recherche + liste)' (Wait-Run 120) (("trouvés={0}" -f $Script:DlBox.Items.Count))
        $Script:DashChecks = 0; $Script:DashIdN = 0
        Start-Run -Engine 'none' -Code $Script:DashCode -Title '' -OnDone { param($r) $Script:DashIdN = @($Script:IdLabels.Keys | Where-Object { $r.Info.Contains($_) -and [string]$r.Info[$_][0] }).Count }
        T 'Accueil : fiche d''identité' ((Wait-Run 120) -and $Script:DashIdN -eq $Script:IdLabels.Count) ("rubriques remplies={0}/{1}" -f $Script:DashIdN, $Script:IdLabels.Count)
        Start-Run -Engine 'none' -Code $Script:HealthCode -Title '' -OnDone { param($r) $Script:DashChecks = @($r.Checks).Count }
        T 'Bilan rapide (Dépannage et diagnostic)' ((Wait-Run 120) -and $Script:DashChecks -ge 8) ("points vérifiés={0}" -f $Script:DashChecks)
        # Observateur d'événements : analyse réelle (lecture seule), liste affichée, code de réparation analysable
        $Script:Evt.Analyzed = $false
        Start-Run -Engine 'evt' -Code 'Get-EventFindings -Days 7' -Title '' -OnDone { param($r) $Script:EvtRes = $r; Show-EventFindings $r }
        $evOk = Wait-Run 120
        $evN = 0; if ($Script:EvtRes) { $evN = @($Script:EvtRes.Findings).Count }
        T 'Observateur d''événements : analyse et liste' ($evOk -and $Script:Evt.Analyzed -and $null -ne $Script:EvtRes) ("constats={0}, réparables cochés={1}, lignes={2}" -f $evN, $Script:Evt.Rows.Count, @($Script:Evt.Panel.Children).Count)
        $evLit = ConvertTo-EventItems @([pscustomobject]@{ Key = "r:svc|Service d’essai 'x'"; Fix = 'svc_start'; Sub = "Service d’essai 'x'" })
        $ee = $null; [void][Management.Automation.Language.Parser]::ParseInput(('Invoke-EventFix -Items ' + $evLit), [ref]$null, [ref]$ee)
        T 'Observateur d''événements : code de réparation' ($evLit -and -not ($ee -and $ee.Count)) $evLit
        # Les réparations lourdes doivent trouver leurs fonctions dans le moteur réuni (Maintenance + Outils + Événements)
        $missing = @('Clear-DnsCache', 'Sync-Clock', 'Restart-AudioServices', 'Clear-ShaderCache', 'Clear-PrintQueue', 'Reset-Search', 'Reset-Store', 'Reset-WindowsUpdate', 'Invoke-Chkdsk', 'Invoke-DISM', 'Invoke-SFC', 'New-RestorePoint', 'Invoke-EventFix', 'Watch-Events' |
            Where-Object { $Script:EngineCode['evt'] -notmatch ("(?m)^function " + [regex]::Escape($_) + "\b") })
        T 'Observateur d''événements : fonctions de réparation présentes' ($missing.Count -eq 0) ($missing -join ', ')
        # Surveillance en direct : le fil démarre, bat, puis s'arrête proprement
        Start-EventWatch
        $beat = $false; $end = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $end -and -not $beat) { Start-Sleep -Milliseconds 300; $beat = [bool]$Script:Sync.EvtBeat }
        $alive = [bool]($Script:EvtWatch -and -not $Script:EvtWatch.Handle.IsCompleted)
        Stop-EventWatch
        T 'Observateur d''événements : surveillance en direct' ($beat -and $alive -and -not $Script:EvtWatch) ("battement={0}, fil vivant={1}" -f $beat, $alive)
        $Script:BakStatus = $null
        Start-Run -Engine 'bak' -Code 'Get-BackupStatus' -Title '' -OnDone { param($r) Show-BackupStatus $r }
        $bakOk = Wait-Run 120
        T 'Sauvegarde : état, utilisateurs et disques' ($bakOk -and $Script:BakStatus -and $Script:Bak.Profile.Items.Count -ge 1) ("utilisateurs={0}, disques={1}, configurée={2}" -f $Script:Bak.Profile.Items.Count, $Script:Bak.Dest.Items.Count, $(if ($Script:BakStatus) { [bool]$Script:BakStatus.Configured } else { '?' }))
        $bakCode = ''
        if ($Script:Bak.Dest.Items.Count -gt 0) { $Script:Bak.Dest.Text = [string]$Script:Bak.Dest.Items[0] } else { $Script:Bak.Dest.Text = 'X:\Essai' }
        try { $bakCode = Get-BakConfigCode } catch { $bakCode = 'ERREUR ' + $_.Exception.Message }
        $be = $null; [void][Management.Automation.Language.Parser]::ParseInput($bakCode, [ref]$null, [ref]$be)
        T 'Sauvegarde : code de configuration' ($bakCode -match '^Set-BackupConfig -ProfilePath ''' -and -not ($be -and $be.Count)) $bakCode
        $Script:Bak.Dest.Text = ''
        # Journal de session : une exécution titrée doit apparaître, puis on nettoie
        $before = $Script:SessionLog.Count
        Start-Run -Engine 'tools' -Code 'Get-LicenseInfo' -Title 'Licence Windows'
        [void](Wait-Run 60)
        $added = $Script:SessionLog.Count - $before
        $txt = ''
        if ($added -ge 1) { $txt = Get-SummaryText (New-SummaryScenes @($Script:SessionLog[$Script:SessionLog.Count - 1]) '' 'BJMPC Informatique' 'Mia' $false) }
        T 'Journal de session' ($added -eq 1 -and $txt -match 'vérifié que votre Windows est bien activé') ("entrées ajoutées={0}, fichier={1}" -f $added, (Test-Path -LiteralPath $Script:SessionFile))
        $Script:SessionLog.Clear(); try { Remove-Item -LiteralPath $Script:SessionFile -Force -ErrorAction Stop } catch {}
        # Assistant IA : boucle complète contre un serveur simulé (format OpenAI, comme Ollama / llama-server)
        # 1re réponse : appel de l'outil bilan_pc ; 2e : compte rendu. Vérifie l'appel réel de l'outil et le retour au modèle.
        $fk = [hashtable]::Synchronized(@{ Bodies = (New-Object System.Collections.ArrayList); Err = '' })
        $fps = [powershell]::Create()
        [void]$fps.AddScript({
            param($F)
            try {
                $l = New-Object Net.HttpListener; $l.Prefixes.Add('http://127.0.0.1:11434/'); $l.Start()
                for ($n = 1; $n -le 2; $n++) {
                    $ctx = $l.GetContext()
                    $rd = New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8); [void]$F.Bodies.Add($rd.ReadToEnd())
                    $resp = if ($n -eq 1) { '{"choices":[{"message":{"role":"assistant","content":"Je regarde.","tool_calls":[{"id":"c1","type":"function","function":{"name":"bilan_pc","arguments":"{}"}}]}}]}' } else { '{"choices":[{"message":{"role":"assistant","content":"Bilan terminé : rien d''anormal."}}]}' }
                    $b = [Text.Encoding]::UTF8.GetBytes($resp); $ctx.Response.ContentType = 'application/json; charset=utf-8'; $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close()
                }
                $l.Stop()
            } catch { $F.Err = $_.Exception.Message }
        }).AddArgument($fk)
        $fh = $fps.BeginInvoke()
        Start-Sleep -Milliseconds 500
        $Script:Ai.State = @{ Exe = ''; Models = @(); Ollama = @('qwen3.5:4b'); RamGB = 16 }
        Send-AiMessage 'Fais un bilan du PC.'
        $end = (Get-Date).AddSeconds(150)
        while ((Get-Date) -lt $end -and $Script:Ai.Busy) { $Script:Window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background); Update-Ui; Start-Sleep -Milliseconds 80 }
        $tm = @($Script:Ai.Hist | Where-Object { $_.role -eq 'tool' })
        $fin = @($Script:Ai.Hist | Where-Object { $_.role -eq 'assistant' -and [string]$_.content -match 'Bilan terminé' })
        $b1 = if ($fk.Bodies.Count) { [string]$fk.Bodies[0] } else { '' }
        $b2 = if ($fk.Bodies.Count -ge 2) { [string]$fk.Bodies[1] } else { '' }
        T 'Assistant IA : boucle complète (serveur simulé)' (-not $Script:Ai.Busy -and $tm.Count -eq 1 -and ([string]$tm[0].content).Length -gt 20 -and $fin.Count -eq 1 -and $b1 -match '"tools"' -and $b2 -match '"tool_call_id":"c1"') ("requêtes={0} outil={1} car. fin={2} {3}" -f $fk.Bodies.Count, $(if ($tm) { ([string]$tm[0].content).Length } else { 0 }), $fin.Count, $fk.Err)
        try { $fps.Stop(); $fps.Dispose() } catch {}
        $Script:Ai.State = $null; $Script:Ai.Hist.Clear()
        # Voix et résumé (si présents)
        if (Get-Command Test-SummarySelf -ErrorAction SilentlyContinue) { foreach ($l in (Test-SummarySelf)) { $out.Add($l) } }
    } catch { T 'Auto-test' $false $_.Exception.ToString() }
    # Vérifier chaque contrôle attendu une fois. Les voix optionnelles ne remplacent aucun contrôle.
    $required = @(
        'PowerShell'
        'Moteurs chargés'
        'Catalogues'
        'Pages'
        'Assistant IA : outils reliés aux moteurs'
        'Assistant IA : définitions JSON'
        'Ouverture de chaque onglet'
        'Boutons'
        'Analyse des applications (Get-BloatApps + liste)'
        'Magasin de pilotes (analyse + liste)'
        'Pilotes : analyse complète (appareils + Windows Update + règles)'
        'Comparaison avec Windows 11 (analyse + liste)'
        'Lecture automatique CD/DVD (analyse + listes)'
        'Imprimantes (analyse + liste)'
        'Rapport d''intervention : HTML (ce qui a été fait, mesures, notes)'
        'Historique des actions annulables (lecture + liste)'
        'Doublons de photos : identiques octet par octet (2 PNG), piège même taille/date écarté'
        'Doublons de photos : même image PNG/BMP (pixels)'
        'Doublons de photos : vignettes côte à côte et pages de groupes'
        'Fenêtre contenue dans l''écran'
        'Sauvegarde miroir : copie, exclusions (AppData, OneDrive, NTUSER), corbeille'
        'Appareils fantômes (analyse + liste)'
        'Pilotes téléchargés (recherche + liste)'
        'Accueil : fiche d''identité'
        'Bilan rapide (Dépannage et diagnostic)'
        'Observateur d''événements : analyse et liste'
        'Observateur d''événements : code de réparation'
        'Observateur d''événements : fonctions de réparation présentes'
        'Observateur d''événements : surveillance en direct'
        'Sauvegarde : état, utilisateurs et disques'
        'Sauvegarde : code de configuration'
        'Journal de session'
        'Assistant IA : boucle complète (serveur simulé)'
        'Exécution Get-LicenseInfo'
        'Exécution Get-StartupItems'
        'Exécution Get-StorageHealth'
        'Exécution Get-SecurityAudit'
        'Exécution Show-State'
        'Exécution Show-HardwareProfile'
        'Textes du résumé'
        'Avatar construit et animé'
        'Fenêtre du résumé ouverte et fermée'
    )
    foreach ($label in $required) {
        $pattern = '^OK\s+' + [regex]::Escape($label) + '(?:\s|$)'
        if (@($out | Where-Object { $_ -match $pattern }).Count -ne 1) { $out.Add('ECHEC  Manquant ou dupliqué : ' + $label) }
    }
    $failed = @($out | Where-Object { $_ -match '^ECHEC\s' }).Count -gt 0
    if (-not $failed) { $out.Add('BJMPC_SELFTEST_OK') }
    $out.Add(''); $out.Add('--- Console de l''application ---')
    try { $out.Add((Get-ConsoleText)) } catch {}
    $dest = $env:BJMPC_SELFTEST
    [IO.File]::WriteAllLines($dest, $out, (New-Object Text.UTF8Encoding($true)))
    if ($failed) { exit 1 }
    exit 0
}

try {
    [void]$Script:Window.ShowDialog()
} catch {
    Show-Fatal "Erreur : $($_.Exception.Message)"
}

#endregion
