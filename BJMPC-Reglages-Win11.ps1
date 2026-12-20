#Requires -Version 5.1
<#
.SYNOPSIS
    BJMPC Informatique - Catalogue de réglages Windows (confidentialité, interface, mises à jour, sécurité)
.DESCRIPTION
    Bibliothèque utilisée par BJMPC Toolbox. Elle s'appuie sur les primitives réversibles de
    BJMPC-Optimisation-Win11.ps1 (Set-Reg, Set-SvcMode, Disable-TaskSafe, Add-Orig) : chaque valeur est
    enregistrée AVANT modification et peut être annulée depuis l'onglet "Restauration" (Journal).
    Aucune fonction ne pose de question : l'interface choisit les réglages à appliquer.

    Le catalogue ci-dessous est une liste de données (aucun code) : l'interface en tire ses cases à cocher.
    Chaque réglage : Id, Group, Label, Desc, Risk (safe | warn), Default (coché par défaut), Reboot,
    Needs (chemins : le réglage n'est appliqué que si l'un existe), Reg, Svc, Task, Feat, Fn.
#>

$ErrorActionPreference = 'Continue'
$Script:ReglagesVersion = '1.2'

$Script:TweakCatalog = @(
    @{
        Id = 'tel_win'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Télémétrie Windows au niveau minimal'
        Desc = 'Stratégies DataCollection, journaux et vidages limités, inventaire des applications (AppCompat), enregistreur DiagTrack, programme d''amélioration (CEIP), services et tâches de collecte (Appraiser, inventaire de l''appareil, OneSettings, CEIP, disque, retours). Windows Famille et Pro ramènent la stratégie « aucune » au niveau « Requis » : c''est le service DiagTrack, désactivé ici, qui envoie ces données. Seules les éditions Entreprise et Éducation respectent « aucune ».'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowTelemetry', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowDesktopAnalyticsProcessing', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowDeviceNameInTelemetry', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'MicrosoftEdgeDataOptIn', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowWUfBCloudProcessing', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowUpdateComplianceProcessing', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowCommercialDataPipeline', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'DisableOneSettingsDownloads', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'DoNotShowFeedbackNotifications', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'LimitDiagnosticLogCollection', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'LimitDumpCollection', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows', 'CEIPEnable', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'AITEnable', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'DisableInventory', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'DisableUAR', 1, 'DWord'),
            @('HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\AutoLogger-Diagtrack-Listener', 'Start', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection', 'AllowTelemetry', 0, 'DWord')
        )
        Svc = @(
            @('DiagTrack', 'disabled'),
            @('dmwappushservice', 'disabled')
        )
        Task = @(
            @('\Microsoft\Windows\Customer Experience Improvement Program\', 'Consolidator'),
            @('\Microsoft\Windows\Customer Experience Improvement Program\', 'KernelCeipTask'),
            @('\Microsoft\Windows\Customer Experience Improvement Program\', 'UsbCeip'),
            @('\Microsoft\Windows\Application Experience\', 'Microsoft Compatibility Appraiser'),
            @('\Microsoft\Windows\Application Experience\', 'Microsoft Compatibility Appraiser Exp'),
            @('\Microsoft\Windows\Application Experience\', 'ProgramDataUpdater'),
            @('\Microsoft\Windows\Application Experience\', 'StartupAppTask'),
            @('\Microsoft\Windows\Application Experience\', 'PcaPatchDbTask'),
            @('\Microsoft\Windows\Application Experience\', 'MareBackup'),
            @('\Microsoft\Windows\Autochk\', 'Proxy'),
            @('\Microsoft\Windows\DiskDiagnostic\', 'Microsoft-Windows-DiskDiagnosticDataCollector'),
            @('\Microsoft\Windows\Device Information\', 'Device'),
            @('\Microsoft\Windows\Device Information\', 'Device User'),
            @('\Microsoft\Windows\Flighting\OneSettings\', 'RefreshCache'),
            @('\Microsoft\Windows\PI\', 'Sqm-Tasks'),
            @('\Microsoft\Windows\Feedback\Siuf\', 'DmClient'),
            @('\Microsoft\Windows\Feedback\Siuf\', 'DmClientOnScenarioDownload')
        )
        Feat = @()
    },
    @{
        Id = 'tel_wer'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Rapports d''erreurs : ne plus les envoyer à Microsoft'
        Desc = 'Désactive l''envoi des rapports de plantage. Les journaux et vidages mémoire locaux restent disponibles pour diagnostiquer un écran bleu.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting', 'Disabled', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting', 'DontSendAdditionalData', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\PCHealth\ErrorReporting', 'DoReport', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting', 'Disabled', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting', 'DontSendAdditionalData', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting', 'LoggingDisabled', 1, 'DWord')
        )
        Svc = @(,@('WerSvc', 'demand'))
        Task = @(,@('\Microsoft\Windows\Windows Error Reporting\', 'QueueReporting'))
        Feat = @()
    },
    @{
        Id = 'tel_activity'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Historique d''activité et suivi des applications lancées'
        Desc = 'Désactive la chronologie d''activité, sa synchronisation, et le suivi des programmes les plus utilisés dans le menu Démarrer.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'PublishUserActivities', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'UploadUserActivities', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableActivityFeed', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Start_TrackProgs', 0, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\EdgeUI', 'DisableMFUTracking', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_feedback'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Demandes d''avis Windows (Feedback)'
        Desc = 'Supprime les notifications qui demandent de donner son avis sur Windows.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\SOFTWARE\Microsoft\Siuf\Rules', 'NumberOfSIUFInPeriod', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_input'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Saisie et écriture manuscrite : aucune collecte'
        Desc = 'Empêche la collecte implicite de ce que vous tapez ou écrivez, et les rapports d''erreurs de reconnaissance d''écriture.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\InputPersonalization', 'RestrictImplicitInkCollection', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\InputPersonalization', 'RestrictImplicitTextCollection', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\HandwritingErrorReports', 'PreventHandwritingErrorReports', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\TabletPC', 'PreventHandwritingDataSharing', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\TextInput', 'AllowLinguisticDataCollection', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\InputPersonalization', 'RestrictImplicitInkCollection', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\InputPersonalization', 'RestrictImplicitTextCollection', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Personalization\Settings', 'AcceptedPrivacyPolicy', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\InputPersonalization\TrainedDataStore', 'HarvestContacts', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_media'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Windows Media : DRM en ligne et métadonnées'
        Desc = 'Bloque l''accès Internet du DRM Windows Media et la récupération automatique des informations de CD, musiques et radios.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\WMDRM', 'DisableOnline', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\MediaPlayer\Preferences', 'UsageTracking', 0, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\WindowsMediaPlayer', 'PreventCDDVDMetadataRetrieval', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\WindowsMediaPlayer', 'PreventMusicFileMetadataRetrieval', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\WindowsMediaPlayer', 'PreventRadioPresetsRetrieval', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_netcomm'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $true
        Label = 'Connexions de fond de Windows vers Microsoft'
        Desc = 'Liste Microsoft « connexions des composants de Windows » : images des appareils, polices téléchargées à la demande, cartes hors connexion, modèle de santé des disques, validation de licence KMS en ligne, OneDrive avant l''ouverture de session, installation à distance depuis le site du Store, synchronisation des SMS, rapport de l''outil de suppression de logiciels malveillants, astuces en ligne des Paramètres, liens et assistants en ligne d''anciens composants. Aucun effet visible au quotidien.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata', 'PreventDeviceMetadataFromNetwork', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableFontProviders', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps', 'AutoDownloadAndUpdateMapData', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps', 'AllowUntriggeredNetworkTrafficOnSettingsPage', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\StorageHealth', 'AllowDiskHealthModelUpdates', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\CurrentVersion\Software Protection Platform', 'NoGenTicket', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\OneDrive', 'PreventNetworkTrafficPreUserSignIn', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\PushToInstall', 'DisablePushToInstall', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Messaging', 'AllowMessageSync', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\MRT', 'DontReportInfectionInformation', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer', 'AllowOnlineTips', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer', 'NoOnlinePrintsWizard', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer', 'NoPublishingWizard', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer', 'NoWebServices', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\EventViewer', 'MicrosoftEventVwrDisableLinks', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\PCHealth\HelpSvc', 'Headlines', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\PCHealth\HelpSvc', 'MicrosoftKBSearch', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\SearchCompanion', 'DisableContentFileUpdates', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Internet Connection Wizard', 'ExitOnMSICW', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Registration Wizard Control', 'NoRegistration', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Messenger\Client', 'CEIP', 2, 'DWord')
        )
        Svc = @()
        Task = @(
            @('\Microsoft\Windows\Maps\', 'MapsUpdateTask'),
            @('\Microsoft\Windows\Maps\', 'MapsToastTask')
        )
        Feat = @()
    },
    @{
        Id = 'tel_samples'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Defender : ne plus envoyer de fichiers à Microsoft'
        Desc = 'Plus d''envoi automatique d''échantillons ni de rapports Watson. La protection cloud de Defender reste active (elle reconnaît les nouveaux virus) : la couper retirerait une vraie protection. Windows Sécurité peut afficher un avertissement jaune à ignorer. Si la protection contre les falsifications est active, Defender peut ignorer ce réglage.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet', 'SubmitSamplesConsent', 2, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Reporting', 'DisableGenericRePorts', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Reporting', 'DisableEnhancedNotifications', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_cdp'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Partage entre appareils : Mobile connecté, presse-papiers dans le cloud, reprise d''activité'
        Desc = 'Coupe les échanges avec le compte Microsoft pour relier ce PC au téléphone et aux autres PC. Mobile connecté, le Partage de proximité et le presse-papiers synchronisé cessent de fonctionner. L''historique local du presse-papiers (Win+V) reste disponible.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableCdp', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableMmx', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'AllowCrossDeviceClipboard', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_findmy'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Localiser mon appareil désactivé'
        Desc = 'Le PC n''envoie plus sa position à Microsoft. En cas de perte ou de vol, il ne pourra plus être localisé depuis le compte Microsoft.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice', 'AllowFindMyDevice', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_ncsi'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $true
        Label = 'Test de connexion Internet de Windows (msftconnecttest.com)'
        Desc = 'Windows ne contacte plus Microsoft pour savoir si Internet répond. En contrepartie, l''icône réseau peut afficher « Pas d''accès Internet », certaines applications (Store, Office) peuvent se croire hors ligne et la page de connexion des Wi-Fi d''hôtel ou de gare ne s''ouvre plus seule. Pour un utilisateur averti.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator', 'NoActiveProbe', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'tel_speech'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Reconnaissance vocale en ligne'
        Desc = 'Désactive l''envoi de la voix aux serveurs Microsoft. La dictée vocale de Windows (Win+H) cesse alors de fonctionner.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy', 'HasAccepted', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ads_all'; Group = 'Publicités, recherche et suggestions'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Publicités ciblées, contenus sponsorisés et applications suggérées'
        Desc = 'Identifiant publicitaire, expériences personnalisées, suggestions du menu Démarrer et des Paramètres, installation automatique d''applications sponsorisées.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKCU:\Control Panel\International\User Profile', 'HttpAcceptLanguageOptOut', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableSoftLanding', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsConsumerFeatures', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableTailoredExperiencesWithDiagnosticData', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableCloudOptimizedContent', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent', 'DisableTailoredExperiencesWithDiagnosticData', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo', 'DisabledByGroupPolicy', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo', 'Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy', 'TailoredExperiencesWithDiagnosticDataEnabled', 0, 'DWord'),
            @('HKLM:\Software\Microsoft\Windows\CurrentVersion\SystemSettings\AccountNotifications', 'EnableAccountNotifications', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SystemSettings\AccountNotifications', 'EnableAccountNotifications', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'ContentDeliveryAllowed', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContentEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'OemPreInstalledAppsEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'PreInstalledAppsEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'PreInstalledAppsEverEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SilentInstalledAppsEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SystemPaneSuggestionsEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'FeatureManagementEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SoftLandingEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338393Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-353694Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-353696Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338387Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338388Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-338389Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-353698Enabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager', 'SubscribedContent-310093Enabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableConsumerAccountStateContent', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent', 'DisableThirdPartySuggestions', 1, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Start_AccountNotifications', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement', 'ScoobeSystemSettingEnabled', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ads_spotlight'; Group = 'Publicités, recherche et suggestions'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Windows à la une (Spotlight) : images et astuces de l''écran de verrouillage'
        Desc = 'Supprime les images changeantes et les astuces de l''écran de verrouillage. Le fond de l''écran de verrouillage reste fixe.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsSpotlightFeatures', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsSpotlightFeatures', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\CloudContent', 'DisableSpotlightCollectionOnDesktop', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'search_web'; Group = 'Publicités, recherche et suggestions'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Recherche Windows : sans Bing, sans cloud'
        Desc = 'La recherche du menu Démarrer ne consulte plus Internet, la localisation ni le compte Microsoft. L''index local des fichiers est conservé.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'ConnectedSearchPrivacy', 3, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'AllowSearchToUseLocation', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'EnableDynamicContentInWSB', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'ConnectedSearchUseWeb', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'ConnectedSearchUseWebOverMeteredConnections', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'DisableWebSearch', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'PreventRemoteQueries', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'AllowCloudSearch', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer', 'DisableSearchBoxSuggestions', 1, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsDynamicSearchBoxEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsMSACloudSearchEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsAADCloudSearchEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsDeviceSearchHistoryEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Search', 'BingSearchEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Search', 'DeviceHistoryEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Search', 'HistoryViewEnabled', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Search', 'VoiceShortcut', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Start_IrisRecommendations', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    # Retiré en 2.0 : 'maps' (cartes hors connexion). L'application Cartes de Windows a été retirée par Microsoft en 2025.
    @{
        Id = 'ai_copilot'; Group = 'IA et Copilot'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Copilot : masquer le bouton et appliquer la stratégie'
        Desc = 'Depuis Windows 11 24H2, Copilot est une application : pour la retirer complètement, utilisez la liste des applications préinstallées (page Applications). La stratégie couvre les versions antérieures.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot', 'TurnOffWindowsCopilot', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot', 'TurnOffWindowsCopilot', 1, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'ShowCopilotButton', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings', 'AutoOpenCopilotLargeScreens', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ai_recall'; Group = 'IA et Copilot'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Recall et analyse des données par l''IA'
        Desc = 'Bloque l''analyse IA de l''activité et désactive la fonctionnalité Recall si elle est présente (PC Copilot+ uniquement).'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI', 'DisableAIDataAnalysis', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI', 'DisableAIDataAnalysis', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI', 'AllowRecallEnablement', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @(,@('feature', 'Recall'))
    },
    @{
        Id = 'ai_clicktodo'; Group = 'IA et Copilot'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Click to Do, agent des Paramètres et IA de Paint'
        Desc = 'Click to Do (analyse de ce qui est à l''écran), recherche par agent IA dans les Paramètres, Cocréateur, Remplissage génératif et Image Creator dans Paint. Sans effet sur un PC qui n''a pas ces fonctions.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI', 'DisableClickToDo', 1, 'DWord'),
            @('HKCU:\Software\Policies\Microsoft\Windows\WindowsAI', 'DisableClickToDo', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI', 'DisableSettingsAgent', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint', 'DisableCocreator', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint', 'DisableGenerativeFill', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint', 'DisableImageCreator', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ai_notepad'; Group = 'IA et Copilot'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Bloc-notes : fonctions IA (Réécrire)'
        Desc = 'Retire les fonctions d''intelligence artificielle du Bloc-notes.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\WindowsNotepad', 'DisableAIFeatures', 1, 'DWord'),
            @('HKCU:\Software\Microsoft\Notepad', 'ShowRewriteButton', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'app_edge'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Edge : retirer les fonctions superflues (stratégies)'
        Desc = 'Désactive recommandations, boutique, collections, achats, barre latérale, démarrage anticipé, fonctionnement en arrière-plan, fil d''actualités du nouvel onglet, lecture des pages par Copilot, suggestions de recherche envoyées à chaque frappe et télémétrie. Edge affichera « géré par votre organisation » : c''est normal avec les stratégies.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'EdgeEnhanceImagesEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'PersonalizationReportingEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'ShowRecommendationsEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HideFirstRunExperience', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'UserFeedbackAllowed', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'ConfigureDoNotTrack', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'AlternateErrorPagesEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'EdgeCollectionsEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'EdgeShoppingAssistantEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'MicrosoftEdgeInsiderPromotionEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'RelatedMatchesCloudServiceEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'ShowMicrosoftRewards', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'MetricsReportingEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'StartupBoostEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'SendSiteInfoToImproveServices', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'SpotlightExperiencesAndRecommendationsEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'DiagnosticData', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'EdgeAssetDeliveryServiceEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HubsSidebarEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'CopilotPageContext', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'ComposeInlineEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'Microsoft365CopilotChatIconEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'NewTabPageContentEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'EdgeFollowEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'ResolveNavigationErrorsUseWebService', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'WebWidgetAllowed', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'BackgroundModeEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'SearchSuggestEnabled', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'app_brave'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Brave : retirer Rewards, Wallet, Chat IA et télémétrie'
        Desc = 'Appliqué seulement si Brave est installé.'
        Fn = ''
        Needs = @('C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe', 'C:\Program Files (x86)\BraveSoftware\Brave-Browser\Application\brave.exe', '%LOCALAPPDATA%\BraveSoftware\Brave-Browser\Application\brave.exe')
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'BraveRewardsDisabled', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'BraveWalletDisabled', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'BraveAIChatEnabled', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'BraveStatsPingEnabled', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'app_office'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Microsoft Office : télémétrie'
        Desc = 'Appliqué seulement si Office a déjà été utilisé sur ce compte.'
        Fn = ''
        Needs = @('HKCU:\SOFTWARE\Microsoft\Office')
        Reg = @(
            @('HKCU:\SOFTWARE\Microsoft\Office\15.0\Outlook\Options\Mail', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\15.0\Outlook\Options\Calendar', 'EnableCalendarLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\15.0\Word\Options', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\15.0\OSM', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\15.0\OSM', 'EnableUpload', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\15.0\Common', 'QMEnable', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\15.0\Common\Feedback', 'Enabled', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Outlook\Options\Mail', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Outlook\Options\Calendar', 'EnableCalendarLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Word\Options', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\OSM', 'EnableLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\OSM', 'EnableUpload', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Common', 'QMEnable', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\Feedback', 'Enabled', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\Common\ClientTelemetry', 'DisableTelemetry', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\ClientTelemetry', 'DisableTelemetry', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\Common\ClientTelemetry', 'VerboseLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\ClientTelemetry', 'VerboseLogging', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\Common\ClientTelemetry', 'SendTelemetry', 3, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\Common', 'sendcustomerdata', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Policies\Microsoft\Office\16.0\Common\Feedback', 'SurveyEnabled', 0, 'DWord')
        )
        Svc = @()
        Task = @(
            @('\Microsoft\Office\', 'OfficeTelemetryAgentFallBack'),
            @('\Microsoft\Office\', 'OfficeTelemetryAgentLogOn'),
            @('\Microsoft\Office\', 'OfficeTelemetryAgentFallBack2016'),
            @('\Microsoft\Office\', 'OfficeTelemetryAgentLogOn2016'),
            @('\Microsoft\Office\', 'Office 15 Subscription Heartbeat'),
            @('\Microsoft\Office\', 'Office 16 Subscription Heartbeat')
        )
        Feat = @()
    },
    @{
        Id = 'app_nvidia'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'NVIDIA : télémétrie'
        Desc = 'Désactive la collecte NVIDIA et ses tâches planifiées. Le pilote graphique et l''application NVIDIA ne sont pas touchés. Appliqué seulement si un pilote NVIDIA est installé.'
        Fn = ''
        Needs = @('HKLM:\SOFTWARE\NVIDIA Corporation')
        Reg = @(
            @('HKLM:\SOFTWARE\NVIDIA Corporation\NvControlPanel2\Client', 'OptInOrOutPreference', 0, 'DWord'),
            @('HKLM:\SOFTWARE\NVIDIA Corporation\Global\FTS', 'EnableRID44231', 0, 'DWord'),
            @('HKLM:\SOFTWARE\NVIDIA Corporation\Global\FTS', 'EnableRID64640', 0, 'DWord'),
            @('HKLM:\SOFTWARE\NVIDIA Corporation\Global\FTS', 'EnableRID66610', 0, 'DWord'),
            @('HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Global\Startup', 'SendTelemetryData', 0, 'DWord')
        )
        Svc = @(,@('NvTelemetryContainer', 'disabled'))
        Task = @(
            @('\', 'NvTmMon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'),
            @('\', 'NvTmRep_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'),
            @('\', 'NvTmRepOnLogon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}')
        )
        Feat = @()
    },
    @{
        Id = 'app_vs'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Visual Studio : télémétrie et retours'
        Desc = 'Appliqué seulement si Visual Studio est installé.'
        Fn = ''
        Needs = @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\VSCommon')
        Reg = @(
            @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\VSCommon\14.0\SQM', 'OptIn', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\VSCommon\15.0\SQM', 'OptIn', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\VSCommon\16.0\SQM', 'OptIn', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\VSCommon\17.0\SQM', 'OptIn', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\SQM', 'OptIn', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\VisualStudio\Telemetry', 'TurnOffSwitch', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback', 'DisableFeedbackDialog', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback', 'DisableEmailInput', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\Feedback', 'DisableScreenshotCapture', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\VisualStudio\IntelliCode', 'DisableRemoteAnalysis', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\VSCommon\16.0\IntelliCode', 'DisableRemoteAnalysis', 1, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\VSCommon\17.0\IntelliCode', 'DisableRemoteAnalysis', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'app_ccleaner'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'CCleaner : surveillance et télémétrie'
        Desc = 'Appliqué seulement si CCleaner est installé.'
        Fn = ''
        Needs = @('HKCU:\Software\Piriform\CCleaner', 'HKLM:\Software\Piriform\CCleaner')
        Reg = @(
            @('HKCU:\Software\Piriform\CCleaner', 'Monitoring', 0, 'DWord'),
            @('HKCU:\Software\Piriform\CCleaner', 'HelpImproveCCleaner', 0, 'DWord'),
            @('HKCU:\Software\Piriform\CCleaner', 'SystemMonitoring', 0, 'DWord'),
            @('HKCU:\Software\Piriform\CCleaner', 'UpdateAuto', 0, 'DWord'),
            @('HKCU:\Software\Piriform\CCleaner', 'UpdateCheck', 0, 'DWord'),
            @('HKCU:\Software\Piriform\CCleaner', 'CheckTrialOffer', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)HealthCheck', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)QuickClean', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)QuickCleanIpm', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)GetIpmForTrial', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)SoftwareUpdater', 0, 'DWord'),
            @('HKLM:\Software\Piriform\CCleaner', '(Cfg)SoftwareUpdaterIpm', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'app_dev'; Group = 'Navigateurs et logiciels tiers'; Risk = 'safe'; Default = $false; Reboot = $true
        Label = 'PowerShell et .NET : télémétrie désactivée'
        Desc = 'Variables d''environnement système POWERSHELL_TELEMETRY_OPTOUT et DOTNET_CLI_TELEMETRY_OPTOUT. Effet à la prochaine ouverture de session.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment', 'POWERSHELL_TELEMETRY_OPTOUT', '1', 'String'),
            @('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment', 'DOTNET_CLI_TELEMETRY_OPTOUT', '1', 'String')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_location'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Localisation'
        Desc = 'Refuse l''accès à la position. Désactive aussi le fuseau horaire automatique et la météo locale.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_camera'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Caméra'
        Desc = 'Refuse la caméra à toutes les applications : visioconférence impossible tant que ce réglage est actif.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_mic'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Microphone'
        Desc = 'Refuse le microphone à toutes les applications : visioconférence et dictée impossibles.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_files'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Documents, images, vidéos et système de fichiers'
        Desc = 'Refuse l''accès aux bibliothèques aux applications du Store.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\documentsLibrary', 'Value', 'Deny', 'String'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\picturesLibrary', 'Value', 'Deny', 'String'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\videosLibrary', 'Value', 'Deny', 'String'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\broadFileSystemAccess', 'Value', 'Deny', 'String')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_account'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Informations de compte'
        Desc = 'Nom, image et informations du compte Microsoft.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\userAccountInformation', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_contacts'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Contacts'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\contacts', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_calendar'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Calendrier'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\appointments', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_calls'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Historique des appels'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\phoneCallHistory', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_messages'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Messagerie (SMS/MMS)'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\chat', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_email'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Courrier électronique'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\email', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_tasks'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Tâches'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\userDataTasks', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_notif'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Accès aux notifications'
        Desc = 'Empêche les applications de lire vos notifications.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\userNotificationListener', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_diag'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Diagnostics des applications'
        Desc = 'Empêche les applications de lire les informations des autres applications.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\appDiagnostics', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_motion'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Mouvement et activité'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\activity', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_radio'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Radios (Bluetooth, Wi-Fi)'
        Desc = 'Certaines applications ne pourront plus activer ou désactiver le Bluetooth.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\radios', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_capture'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Captures d''écran sans bordure et enregistrements programmatiques'
        Desc = 'Peut gêner certains logiciels d''enregistrement ou de partage d''écran.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\graphicsCaptureWithoutBorder', 'Value', 'Deny', 'String'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\graphicsCaptureProgrammatic', 'Value', 'Deny', 'String')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_ai'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Modèles d''IA du système'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\systemAIModels', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_voice'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Activation vocale des applications'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Speech_OneCore\Settings\VoiceActivation\UserPreferenceForAllApps', 'AgentActivationEnabled', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_trusted'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Appareils de confiance'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeviceAccess\Global\{C1D23ACC-752B-43E5-8448-8D0E519CD6D6}', 'Value', 'Deny', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'perm_phone'; Group = 'Autorisations des applications'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Téléphone (stratégie)'
        Desc = 'Refuse aux applications l''accès aux appels téléphoniques.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy', 'LetAppsAccessPhone', 2, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_endtask'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Terminer la tâche dans le menu de la barre des tâches'
        Desc = 'Clic droit sur une application de la barre des tâches : « Terminer la tâche ».'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings', 'TaskbarEndTask', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_classic'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Menu contextuel classique (clic droit complet)'
        Desc = 'Rétablit le menu complet sans devoir cliquer sur « Afficher plus d''options ». Se défait depuis le Journal.'
        Fn = 'Enable-ClassicContextMenu'
        Needs = @()
        Reg = @()
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_hidden'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Afficher les fichiers cachés'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Hidden', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_fileext'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Afficher les extensions de fichiers'
        Desc = 'Évite d''ouvrir par erreur un fichier piégé (facture.pdf.exe) et facilite le dépannage.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'HideFileExt', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_startdelay'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Applications de démarrage sans délai artificiel'
        Desc = 'Supprime l''attente que Windows impose avant de lancer les programmes de démarrage. Effet à la prochaine session.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize', 'StartupDelayInMSec', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_homegallery'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Retirer Accueil et Galerie du volet de navigation'
        Desc = 'L''Explorateur s''ouvre sur « Ce PC ».'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKCU:\Software\Classes\CLSID\{f874310e-b6b7-47dc-bc84-b9e6b38f5903}', 'System.IsPinnedToNameSpaceTree', 0, 'DWord'),
            @('HKCU:\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}', 'System.IsPinnedToNameSpaceTree', 0, 'DWord'),
            @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'LaunchTo', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_recent'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Masquer les applications récemment ajoutées du menu Démarrer'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Start', 'ShowRecentList', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_snap'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Désactiver le menu d''ancrage au survol du bouton Agrandir'
        Desc = 'Supprime le menu de placement qui s''affiche au survol.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'EnableSnapAssistFlyout', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_left'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Icônes de la barre des tâches alignées à gauche'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'TaskbarAl', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_widgets'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $true
        Label = 'Widgets et fil d''actualités désactivés'
        Desc = 'Stratégie système : le bouton Widgets disparaît (redémarrage de session conseillé).'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Dsh', 'AllowNewsAndInterests', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds', 'EnableFeeds', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_taskview'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Masquer le bouton Vue des tâches'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'ShowTaskViewButton', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_transp'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Désactiver les effets de transparence'
        Desc = 'Interface plus lisible et un peu plus légère pour le GPU.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize', 'EnableTransparency', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_delay'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Menus et infobulles instantanés'
        Desc = 'Supprime le délai d''ouverture des menus (400 ms) et de survol.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKCU:\Control Panel\Desktop', 'MenuShowDelay', '0', 'String'),
            @('HKCU:\Control Panel\Mouse', 'MouseHoverTime', '0', 'String')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_sticky'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Touches rémanentes : plus de fenêtre au 5e appui sur Maj'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Control Panel\Accessibility\StickyKeys', 'Flags', '58', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_numlock'; Group = 'Interface et Explorateur'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Pavé numérique activé à l''ouverture de session'
        Desc = 'Avec le démarrage rapide, l''état peut être conservé de la session précédente.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Control Panel\Keyboard', 'InitialKeyboardIndicators', '2', 'String'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_bsod'; Group = 'Démarrage et diagnostic'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Écran bleu détaillé'
        Desc = 'Affiche les paramètres du code d''arrêt (utile pour le diagnostic).'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl', 'DisplayParameters', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_verbose'; Group = 'Démarrage et diagnostic'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Messages détaillés à l''ouverture et à la fermeture de session'
        Desc = 'Affiche ce que Windows est en train de faire plutôt que « Veuillez patienter ».'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System', 'VerboseStatus', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_gamebar'; Group = 'Barre de jeu et capture'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Désactiver complètement la barre de jeu Xbox et la capture (stratégie)'
        Desc = 'Avec une manette Xbox, Windows peut afficher un message « ms-gamingoverlay » : réactivez ce réglage depuis le Journal si cela arrive.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR', 'AllowGameDVR', 0, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR', 'AppCaptureEnabled', 0, 'DWord'),
            @('HKCU:\SOFTWARE\Microsoft\GameBar', 'ShowStartupPanel', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_notif'; Group = 'Interface et Explorateur'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Désactiver le centre de notifications'
        Desc = 'Les notifications n''apparaissent plus et le panneau est inaccessible.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Policies\Microsoft\Windows\Explorer', 'DisableNotificationCenter', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'ui_utc'; Group = 'Démarrage et diagnostic'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Horloge matérielle en UTC (double démarrage avec Linux)'
        Desc = 'À n''utiliser que si Linux est installé en double démarrage. Sinon, l''heure sera décalée jusqu''à la prochaine synchronisation.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\TimeZoneInformation', 'RealTimeIsUniversal', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'upd_defer'; Group = 'Mises à jour Windows'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Reporter les mises à jour de fonctionnalités d''un an'
        Desc = 'Les mises à jour de sécurité et de qualité continuent d''être installées normalement. Seules les grandes versions (24H2, 25H2…) sont retardées.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferFeatureUpdates', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferFeatureUpdatesPeriodInDays', 365, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'upd_do'; Group = 'Mises à jour Windows'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Optimisation de la distribution : pas de partage entre PC'
        Desc = 'Mode « HTTP seul » : Windows ne partage plus les mises à jour avec d''autres PC d''Internet.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization', 'DODownloadMode', 0, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'upd_drivers'; Group = 'Mises à jour Windows'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Ne pas installer de pilotes via Windows Update'
        Desc = 'Évite que Windows remplace un pilote graphique ou chipset récent. Vous devrez mettre à jour les pilotes vous-même.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'ExcludeWUDriversInQualityUpdate', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching', 'SearchOrderConfig', 0, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'upd_store'; Group = 'Mises à jour Windows'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Mises à jour automatiques du Microsoft Store désactivées'
        Desc = 'Les applications du Store ne seront plus mises à jour seules (winget peut s''en charger).'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore', 'AutoDownload', 2, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'upd_pause'; Group = 'Mises à jour Windows'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Prolonger la durée maximale de suspension à 20 ans'
        Desc = 'Ne suspend rien en soi : permet seulement de suspendre ensuite les mises à jour pour plus de 5 semaines. À éviter sur un PC connecté.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings', 'FlightSettingsMaxPauseDays', 7300, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_defender'; Group = 'Sécurité'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Defender : limiter l''analyse à 25 % du processeur'
        Desc = 'Les analyses planifiées gênent moins. La protection en temps réel n''est pas modifiée.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Scan', 'AvgCPULoadFactor', 25, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_lockcam'; Group = 'Sécurité'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Caméra de l''écran de verrouillage désactivée'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization', 'NoLockScreenCamera', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_wpbt'; Group = 'Sécurité'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Empêcher le BIOS d''installer des logiciels dans Windows (WPBT)'
        Desc = 'Bloque l''exécution des programmes injectés par le firmware au démarrage. Certains fabricants (ASUS Armoury Crate) s''installent ainsi : cela ne les empêche pas de fonctionner une fois installés.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager', 'DisableWpbtExecution', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_bitlocker'; Group = 'Sécurité'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Empêcher le chiffrement automatique de l''appareil'
        Desc = 'Ne déchiffre rien. Évite seulement que Windows chiffre le disque tout seul à la première connexion avec un compte Microsoft.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\BitLocker', 'PreventDeviceEncryption', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_sync'; Group = 'Télémétrie et diagnostics'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Synchronisation des paramètres Windows avec le compte Microsoft désactivée'
        Desc = 'Thèmes, mots de passe Wi-Fi, langue et préférences ne sont plus synchronisés entre vos PC.'
        Fn = ''
        Needs = @()
        Reg = @(
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync', 'DisableSettingSync', 2, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync', 'DisableSettingSyncUserOverride', 1, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync', 'DisableCredentialsSettingSync', 2, 'DWord'),
            @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync', 'DisableCredentialsSettingSyncUserOverride', 1, 'DWord')
        )
        Svc = @()
        Task = @()
        Feat = @()
    },
    @{
        Id = 'sec_ipv4'; Group = 'Pile réseau'; Risk = 'warn'; Default = $false; Reboot = $true
        Label = 'Préférer IPv4 à IPv6'
        Desc = 'Windows essaie IPv4 en premier. IPv6 reste actif (c''est la méthode recommandée plutôt que de le désactiver).'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters', 'DisabledComponents', 32, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    },
    # Retiré en 2.0 : 'feat_ie'. Internet Explorer n'existe plus comme composant de Windows 11.
    @{
        Id = 'feat_fax'; Group = 'Fonctionnalités Windows facultatives'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Télécopie et numérisation Windows'
        Desc = ''
        Fn = ''
        Needs = @()
        Reg = @()
        Svc = @()
        Task = @()
        Feat = @(,@('feature', 'FaxServicesClientPackage'))
    },
    @{
        Id = 'feat_wmp'; Group = 'Fonctionnalités Windows facultatives'; Risk = 'warn'; Default = $false; Reboot = $false
        Label = 'Windows Media Player (version héritée)'
        Desc = 'Retire l''ancien lecteur. Le nouveau lecteur multimédia n''est pas concerné. Réactivation depuis le Journal (nécessite Internet).'
        Fn = ''
        Needs = @()
        Reg = @()
        Svc = @()
        Task = @()
        Feat = @(
            @('feature', 'WindowsMediaPlayer'),
            @('cap', 'Media.WindowsMediaPlayer*')
        )
    },
    @{
        Id = 'imp_defaut'; Group = 'Impression'; Risk = 'safe'; Default = $false; Reboot = $false
        Label = 'Ne plus laisser Windows choisir l''imprimante par défaut'
        Desc = 'Windows prend sinon pour défaut la dernière imprimante utilisée, parfois une imprimante réseau éteinte : Word, Excel et l''impression attendent alors sa réponse. Ce réglage concerne le compte Windows qui lance la Toolbox ; l''imprimante par défaut reste celle choisie à la main.'
        Fn = ''
        Needs = @()
        Reg = @(,@('HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows', 'LegacyDefaultPrinterMode', 1, 'DWord'))
        Svc = @()
        Task = @()
        Feat = @()
    }
)

# ---------------------------------------------------------------- Application des réglages
function Get-Tuples {
    # Normalise une liste de n-uplets. La virgule devant le retour empêche PowerShell d'aplatir
    # une liste qui ne contient qu'un seul n-uplet.
    param($Items)
    $list = @($Items)
    if ($list.Count -eq 0) { return , @() }
    if ($list[0] -is [string]) { return , @(, $list) }
    return , $list
}

function Test-AnyPath {
    param($Paths)
    foreach ($p in @($Paths)) {
        if (-not $p) { continue }
        $e = [Environment]::ExpandEnvironmentVariables([string]$p)
        if (Test-Path -LiteralPath $e) { return $true }
    }
    return $false
}

function Set-OptionalItem {
    # Désactive une fonctionnalité Windows facultative (feature) ou une capacité (cap), avec retour arrière.
    param([string]$Kind, [string]$Name)
    try {
        if ($Kind -eq 'feature') {
            $f = $null
            try { $f = Get-WindowsOptionalFeature -Online -FeatureName $Name -ErrorAction Stop } catch { $f = $null }
            if (-not $f -or [string]$f.State -ne 'Enabled') { Write-Log "Fonctionnalité absente de ce Windows ou déjà désactivée : $Name"; return }
            Add-Orig "feature|$Name" @{ Type = 'feature'; Name = $Name }
            Disable-WindowsOptionalFeature -Online -FeatureName $Name -NoRestart -ErrorAction Stop | Out-Null
            Write-Log "Fonctionnalité désactivée : $Name (redémarrage nécessaire)" 'OK'
            $Script:RebootNeeded = $true
        } elseif ($Kind -eq 'cap') {
            $caps = @(Get-WindowsCapability -Online -ErrorAction Stop | Where-Object { $_.Name -like $Name -and [string]$_.State -eq 'Installed' })
            if ($caps.Count -eq 0) { Write-Log "Capacité absente ou déjà retirée : $Name"; return }
            foreach ($c in $caps) {
                Add-Orig "cap|$($c.Name)" @{ Type = 'cap'; Name = [string]$c.Name }
                Remove-WindowsCapability -Online -Name $c.Name -ErrorAction Stop | Out-Null
                Write-Log "Capacité retirée : $($c.Name)" 'OK'
            }
        }
    } catch {
        Write-Log "Fonctionnalité $Name : $($_.Exception.Message)" 'WARN'
    }
}

function Enable-ClassicContextMenu {
    # Menu contextuel complet de Windows 10 : une clé vide suffit. Annulable (type 'regkey').
    $k   = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
    $sub = "$k\InprocServer32"
    if (Test-Path -LiteralPath $sub) { Write-Log 'Menu contextuel classique déjà actif'; return }
    $created = if (Test-Path -LiteralPath $k) { $sub } else { $k }
    Add-Orig "regkey|$created" @{ Type = 'regkey'; Path = $created }
    try {
        New-Item -Path $sub -Force -Value '' -ErrorAction Stop | Out-Null
        Write-Log 'Menu contextuel classique activé (fermez puis rouvrez l''Explorateur ou la session)' 'OK'
    } catch { Write-Log "Menu contextuel : $($_.Exception.Message)" 'WARN' }
}

function Set-Tweaks {
    param([string[]]$Ids)
    $ok = 0; $skipped = 0
    foreach ($id in $Ids) {
        $t = $Script:TweakCatalog | Where-Object { $_.Id -eq $id } | Select-Object -First 1
        if (-not $t) { Write-Log "Réglage inconnu, ignoré : $id" 'WARN'; $skipped++; continue }
        if (@($t.Needs).Count -gt 0 -and -not (Test-AnyPath $t.Needs)) { Write-Log "Ignoré (logiciel non installé) : $($t.Label)"; $skipped++; continue }
        Write-Log "--- $($t.Label)"
        try {
            foreach ($r in (Get-Tuples $t.Reg))  { Set-Reg ([string]$r[0]) ([string]$r[1]) $r[2] ([string]$r[3]) }
            foreach ($s in (Get-Tuples $t.Svc))  { Set-SvcMode ([string]$s[0]) ([string]$s[1]) }
            foreach ($k in (Get-Tuples $t.Task)) { Disable-TaskSafe ([string]$k[0]) ([string]$k[1]) }
            foreach ($f in (Get-Tuples $t.Feat)) { Set-OptionalItem ([string]$f[0]) ([string]$f[1]) }
            if ($t.Fn) { & $t.Fn }
            if ($t.Reboot) { $Script:RebootNeeded = $true }
            $ok++
        } catch { Write-Log "$($t.Label) : $($_.Exception.Message)" 'WARN' }
    }
    Write-Log ("{0} réglage(s) appliqué(s), {1} ignoré(s). Annulation possible depuis l'onglet Restauration." -f $ok, $skipped) 'OK'
}

# ---------------------------------------------------------------- Pare-feu : programmes de télémétrie
# Blocage SORTANT par programme ou par service (jamais par listes d'adresses IP : celles de Microsoft changent sans cesse
# et sont partagées avec Windows Update, Defender et le Store). Toutes les règles portent le groupe ci-dessous : un clic
# les retire toutes. Une cible absente du PC est ignorée.
$Script:FwGroup = 'BJMPC Confidentialité'
$Script:FwTargets = @(
    @{ Id = 'diagtrack'; Name = 'Service de télémétrie (DiagTrack)'; Service = 'DiagTrack'; Path = '%SystemRoot%\System32\svchost.exe' }
    @{ Id = 'compattel'; Name = 'Inventaire de compatibilité (CompatTelRunner)'; Path = '%SystemRoot%\System32\CompatTelRunner.exe' }
    @{ Id = 'census'; Name = 'Recensement de l''appareil (DeviceCensus)'; Path = '%SystemRoot%\System32\DeviceCensus.exe' }
    @{ Id = 'sqm'; Name = 'Programme d''amélioration (wsqmcons)'; Path = '%SystemRoot%\System32\wsqmcons.exe' }
    @{ Id = 'aitstatic'; Name = 'Télémétrie des applications (aitstatic)'; Path = '%SystemRoot%\System32\aitstatic.exe' }
    @{ Id = 'wermgr'; Name = 'Envoi des rapports d''erreurs (wermgr)'; Path = '%SystemRoot%\System32\wermgr.exe' }
    @{ Id = 'werfault'; Name = 'Rapports de plantage (WerFault)'; Path = '%SystemRoot%\System32\WerFault.exe' }
    @{ Id = 'office'; Name = 'Agent de télémétrie Office (msoia)'; Path = '%ProgramFiles%\Microsoft Office\root\Office16\msoia.exe' }
    @{ Id = 'office86'; Name = 'Agent de télémétrie Office 32 bits (msoia)'; Path = '%ProgramFiles(x86)%\Microsoft Office\root\Office16\msoia.exe' }
    @{ Id = 'nvtelem'; Name = 'Télémétrie NVIDIA (NvTelemetryContainer)'; Path = '%ProgramFiles(x86)%\NVIDIA Corporation\NvTelemetry\NvTelemetryContainer.exe' }
)

function Resolve-FwPath {
    param([string]$Path)
    return [Environment]::ExpandEnvironmentVariables($Path)
}

# Rapporteurs de plantage et de télémétrie des jeux et logiciels : un exécutable séparé, copié dans le dossier de chaque
# jeu (Unreal Engine, Unity, BugSplat, CrashRpt, Crashpad). Les bloquer n'empêche ni de jouer ni le jeu en ligne.
$Script:FwReporterNames = @('CrashReportClient.exe', 'CrashReportClientEditor.exe', 'UnityCrashHandler64.exe', 'UnityCrashHandler32.exe',
    'BsSndRpt.exe', 'BsSndRpt64.exe', 'BugSplatHD.exe', 'BugSplatHD64.exe', 'crashpad_handler.exe', 'CrashSender1402.exe', 'CrashSender1403.exe')
# Jamais bloqués (anti-triche, lanceurs, services de jeu) : leur blocage empêcherait de jouer.
$Script:FwNeverBlock = '(?i)\\(EasyAntiCheat|BattlEye|Riot Vanguard|Vanguard|PunkBuster|FACEIT|nProtect|XignCode|Denuvo)\\|\\(Steam|EpicGamesLauncher|EADesktop|Origin|UbisoftConnect|upc|Battle\.net|GalaxyClient|RiotClientServices)\.exe$'

function Get-GameLibraryRoots {
    # Dossiers de jeux connus : bibliothèques Steam (libraryfolders.vdf), Epic, GOG, EA, Ubisoft, Xbox, Riot, Battle.net.
    $roots = New-Object System.Collections.Generic.List[string]
    $pf = $env:ProgramFiles; $pf86 = ${env:ProgramFiles(x86)}
    foreach ($s in @((Join-Path $pf86 'Steam'), (Join-Path $pf 'Steam'))) {
        $vdf = Join-Path $s 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue), '"path"\s+"([^"]+)"')) {
                $roots.Add((Join-Path ($m.Groups[1].Value -replace '\\\\', '\') 'steamapps\common'))
            }
            $roots.Add((Join-Path $s 'steamapps\common'))
        }
    }
    foreach ($d in @((Join-Path $pf 'Epic Games'), (Join-Path $pf86 'GOG Galaxy\Games'), 'C:\GOG Games', (Join-Path $pf 'EA Games'), (Join-Path $pf 'Electronic Arts'),
            (Join-Path $pf86 'Ubisoft\Ubisoft Game Launcher\games'), (Join-Path $pf 'Riot Games'), (Join-Path $pf86 'Battle.net'), (Join-Path $pf86 'Blizzard Entertainment'))) { $roots.Add($d) }
    foreach ($dr in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Z]:\\$' })) {
        foreach ($n in 'XboxGames', 'Games', 'SteamLibrary\steamapps\common', 'Epic Games', 'GOG Games') { $roots.Add((Join-Path $dr.Root $n)) }
    }
    return @($roots | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Sort-Object -Unique)
}

function Find-TelemetryReporters {
    # Parcours limité (profondeur 7, dossiers illisibles ignorés) des bibliothèques de jeux, puis de Program Files sur 4 niveaux.
    $names = @{}; foreach ($n in $Script:FwReporterNames) { $names[$n.ToLowerInvariant()] = $true }
    $found = New-Object System.Collections.Generic.List[string]
    $plan = @(); foreach ($r in @(Get-GameLibraryRoots)) { $plan += , @($r, 7) }
    foreach ($r in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))) { if ($r -and (Test-Path -LiteralPath $r)) { $plan += , @($r, 4) } }
    $seen = @{}
    foreach ($p in $plan) {
        $stack = New-Object System.Collections.Stack
        $stack.Push(@([string]$p[0], 0))
        while ($stack.Count) {
            $cur = $stack.Pop(); $dir = [string]$cur[0]; $depth = [int]$cur[1]
            if ($seen.ContainsKey($dir.ToLowerInvariant())) { continue }
            $seen[$dir.ToLowerInvariant()] = $true
            try { foreach ($f in [IO.Directory]::GetFiles($dir, '*.exe')) { if ($names.ContainsKey([IO.Path]::GetFileName($f).ToLowerInvariant()) -and $f -notmatch $Script:FwNeverBlock) { $found.Add($f) } } } catch {}
            if ($depth -ge [int]$p[1]) { continue }
            try {
                foreach ($d in [IO.Directory]::GetDirectories($dir)) {
                    $a = [IO.File]::GetAttributes($d)
                    if (($a -band [IO.FileAttributes]::ReparsePoint) -eq 0) { $stack.Push(@($d, $depth + 1)) }
                }
            } catch {}
        }
    }
    return @($found | Sort-Object -Unique)
}

function Get-FwAllTargets {
    # Cibles fixes (Windows, Office, NVIDIA) + rapporteurs trouvés dans les jeux et logiciels installés.
    $all = @()
    foreach ($t in $Script:FwTargets) { $all += [pscustomobject]@{ Id = $t.Id; Name = $t.Name; Path = (Resolve-FwPath $t.Path); Service = $t.Service } }
    foreach ($f in @(Find-TelemetryReporters)) {
        $h = [BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($f.ToLowerInvariant()))).Replace('-', '').Substring(0, 12)
        $app = Split-Path (Split-Path $f -Parent) -Leaf
        foreach ($skip in 'Binaries', 'Win64', 'Win32', 'Engine', 'bin', 'x64', 'CrashReportClient') { if ($app -ieq $skip) { $app = Split-Path (Split-Path (Split-Path $f -Parent) -Parent) -Leaf } }
        $all += [pscustomobject]@{ Id = "rep-$h"; Name = ("Rapporteur de plantage : {0} ({1})" -f $app, [IO.Path]::GetFileName($f)); Path = $f; Service = $null }
    }
    return $all
}

function Get-OutboundAppsReport {
    # « Inconnus » : observe pendant quelques secondes quels programmes ouvrent des connexions Internet, hors Windows.
    # Rien n'est bloqué ici : la liste sert à choisir.
    param([int]$Seconds = 30)
    $Seconds = [math]::Max(5, [math]::Min(120, $Seconds))
    Write-Log ("Observation des connexions Internet pendant {0} s…" -f $Seconds)
    $hits = @{}
    $end = (Get-Date).AddSeconds($Seconds)
    do {
        $procs = @{}; foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) { try { if ($p.Path) { $procs[$p.Id] = $p.Path } } catch {} }
        foreach ($c in @(Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $_.State -in 'Established', 'SynSent' -and $_.RemoteAddress -notmatch '^(127\.|::1$|0\.0\.0\.0|::$|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|fe80:)' })) {
            $path = $procs[[int]$c.OwningProcess]
            if (-not $path) { continue }
            if (-not $hits.ContainsKey($path)) { $hits[$path] = New-Object System.Collections.Generic.HashSet[string] }
            [void]$hits[$path].Add([string]$c.RemoteAddress)
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $end)
    $blocked = @{}
    foreach ($r in @(Get-NetFirewallRule -Group $Script:FwGroup -ErrorAction SilentlyContinue)) { try { $blocked[([string]($r | Get-NetFirewallApplicationFilter).Program).ToLowerInvariant()] = $true } catch {} }
    $win = [regex]::Escape($env:SystemRoot)
    $items = @()
    foreach ($path in @($hits.Keys | Sort-Object)) {
        if ($path -match "^$win\\") { continue }   # composants de Windows : traités par la liste de télémétrie, jamais ici
        $sig = $null; try { $sig = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop } catch {}
        $pub = ''; if ($sig -and $sig.SignerCertificate) { $pub = ([string]$sig.SignerCertificate.Subject -replace '^.*?CN="?([^",]+).*$', '$1') }
        $items += [pscustomobject]@{ Path = $path; Name = [IO.Path]::GetFileName($path); Publisher = $pub; Signed = [bool]($sig -and $sig.Status -eq 'Valid')
            Hosts = $hits[$path].Count; Blocked = $blocked.ContainsKey($path.ToLowerInvariant()); Protected = ($path -match $Script:FwNeverBlock) }
        Write-Log ("{0} · {1} · {2} adresse(s){3}" -f [IO.Path]::GetFileName($path), $(if ($pub) { $pub } else { 'éditeur inconnu' }), $hits[$path].Count, $(if ($blocked.ContainsKey($path.ToLowerInvariant())) { ' · déjà bloqué' } else { '' }))
    }
    if ($items.Count -eq 0) { Write-Log 'Aucun programme hors Windows ne s''est connecté à Internet pendant l''observation.' 'OK' }
    Set-OptResult ([pscustomobject]@{ Items = $items; Seconds = $Seconds })
}

function Block-ProgramsOutbound {
    # Bloque la sortie Internet des programmes cochés (même groupe : retrait en un clic). Anti-triche et lanceurs refusés.
    param([string[]]$Paths = @())
    if (-not $Script:Orig.Contains('fwgroup|' + $Script:FwGroup)) { Add-Orig ('fwgroup|' + $Script:FwGroup) @{ Type = 'fwgroup'; Group = $Script:FwGroup } }
    $n = 0
    foreach ($p in @($Paths)) {
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { Write-Log "Introuvable : $p" 'WARN'; continue }
        if ($p -match $Script:FwNeverBlock) { Write-Log "Refusé (anti-triche ou lanceur de jeux) : $p" 'WARN'; continue }
        if ($p -match ("^" + [regex]::Escape($env:SystemRoot) + "\\")) { Write-Log "Refusé (composant de Windows) : $p" 'WARN'; continue }
        $h = [BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($p.ToLowerInvariant()))).Replace('-', '').Substring(0, 12)
        $name = "BJMPC-App-$h"
        try {
            Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
            New-NetFirewallRule -Name $name -DisplayName ("BJMPC - Internet coupé : " + [IO.Path]::GetFileName($p)) -Group $Script:FwGroup -Direction Outbound -Action Block -Program $p -Profile Any -Enabled True -Description ("Ajoutée par BJMPC Toolbox pour " + $p) -ErrorAction Stop | Out-Null
            Write-Log ("Internet coupé : " + $p) 'OK'; $n++
        } catch { Write-Log ("$p : " + $_.Exception.Message) 'WARN' }
    }
    Save-Orig
    Write-Log ("{0} programme(s) bloqué(s). Retrait : « Retirer les blocages »." -f $n) 'OK'
}

function Get-FirewallStatus {
    # Le pare-feu Windows applique-t-il réellement les règles ? (profils actifs, pare-feu d'un antivirus tiers)
    $st = [ordered]@{ ProfilesOff = @(); ThirdParty = @() }
    try { $st.ProfilesOff = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { -not $_.Enabled } | ForEach-Object { [string]$_.Name }) } catch {}
    try {
        $st.ThirdParty = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName FirewallProduct -ErrorAction Stop |
            Where-Object { [string]$_.displayName -notmatch 'Windows' } | ForEach-Object { [string]$_.displayName })
    } catch {}
    return [pscustomobject]$st
}

function Get-TelemetryFirewallReport {
    # Lecture seule : pour chaque programme de télémétrie, présence sur le PC, règle de blocage, connexions en cours.
    $rules = @{}
    try { foreach ($r in @(Get-NetFirewallRule -Group $Script:FwGroup -ErrorAction SilentlyContinue)) { $rules[[string]$r.Name] = $r } } catch {}
    $conns = @(); try { $conns = @(Get-NetTCPConnection -State Established -ErrorAction Stop | Where-Object { $_.RemoteAddress -notmatch '^(127\.|::1$|0\.0\.0\.0)' }) } catch {}
    $diagPid = 0; try { $diagPid = [int](Get-CimInstance Win32_Service -Filter "Name='DiagTrack'" -ErrorAction Stop).ProcessId } catch {}
    $procs = @{}; foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) { try { if ($p.Path) { $procs[$p.Id] = $p.Path } } catch {} }
    $items = @()
    foreach ($t in @(Get-FwAllTargets)) {
        $path = $t.Path
        $exists = Test-Path -LiteralPath $path
        $pids = @()
        if ($t.Service) { if ($diagPid -gt 0) { $pids = @($diagPid) } }
        else { $pids = @($procs.Keys | Where-Object { [string]$procs[$_] -ieq $path }) }
        $live = @($conns | Where-Object { $pids -contains [int]$_.OwningProcess } | ForEach-Object { "$($_.RemoteAddress):$($_.RemotePort)" } | Select-Object -Unique)
        $rule = $rules["BJMPC-Tel-$($t.Id)"]
        $items += [pscustomobject]@{ Id = $t.Id; Name = $t.Name; Present = $exists; Blocked = [bool]($rule -and [string]$rule.Enabled -eq 'True'); Live = $live }
    }
    $res = [pscustomobject]@{ Items = $items; Firewall = (Get-FirewallStatus) }
    Set-OptResult $res
    foreach ($i in $items | Where-Object { $_.Present }) {
        Write-Log ("{0} : {1}{2}" -f $i.Name, $(if ($i.Blocked) { 'bloqué' } else { 'autorisé' }), $(if ($i.Live.Count) { ' · connecté à ' + ($i.Live -join ', ') } else { '' })) $(if ($i.Blocked) { 'OK' } else { 'INFO' })
    }
    if ($res.Firewall.ProfilesOff.Count) { Write-Log ("Pare-feu Windows désactivé pour : " + ($res.Firewall.ProfilesOff -join ', ') + ' : les règles n''y ont aucun effet.') 'WARN' }
    if ($res.Firewall.ThirdParty.Count) { Write-Log ("Pare-feu tiers actif (" + ($res.Firewall.ThirdParty -join ', ') + ') : il peut remplacer celui de Windows ; les règles de Windows risquent d''être ignorées.') 'WARN' }
}

function Block-TelemetryFirewall {
    # Une règle sortante de blocage par programme présent (le service DiagTrack est visé seul, pas tout svchost).
    $fw = Get-FirewallStatus
    if (-not $Script:Orig.Contains('fwgroup|' + $Script:FwGroup)) { Add-Orig ('fwgroup|' + $Script:FwGroup) @{ Type = 'fwgroup'; Group = $Script:FwGroup } }
    $n = 0
    foreach ($t in @(Get-FwAllTargets)) {
        $path = $t.Path
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $name = "BJMPC-Tel-$($t.Id)"
        try {
            Remove-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
            $prm = @{ Name = $name; DisplayName = "BJMPC - Télémétrie : $($t.Name)"; Group = $Script:FwGroup; Direction = 'Outbound'; Action = 'Block'
                Program = $path; Profile = 'Any'; Enabled = 'True'; Description = 'Ajoutée par BJMPC Toolbox (Confidentialité). Retrait : bouton « Retirer les blocages ».' }
            if ($t.Service) { $prm.Service = $t.Service }
            New-NetFirewallRule @prm -ErrorAction Stop | Out-Null
            if (Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue) { Write-Log "Bloqué : $($t.Name)" 'OK'; $n++ }
            else { Write-Log "Règle non retrouvée après création : $($t.Name)" 'WARN' }
        } catch { Write-Log "$($t.Name) : $($_.Exception.Message)" 'WARN' }
    }
    Save-Orig
    Write-Log ("{0} programme(s) de télémétrie ou rapporteur(s) de plantage bloqué(s) dans le pare-feu (groupe « {1} »)." -f $n, $Script:FwGroup) 'OK'
    if ($fw.ProfilesOff.Count) { Write-Log ("Attention : le pare-feu Windows est désactivé pour " + ($fw.ProfilesOff -join ', ') + ' : ces blocages n''y ont aucun effet.') 'WARN' }
    if ($fw.ThirdParty.Count) { Write-Log ("Attention : pare-feu tiers (" + ($fw.ThirdParty -join ', ') + ') : ajoutez les mêmes blocages dans ce logiciel si celui de Windows est remplacé.') 'WARN' }
}

function Unblock-TelemetryFirewall {
    $r = @(Get-NetFirewallRule -Group $Script:FwGroup -ErrorAction SilentlyContinue)
    if ($r.Count -eq 0) { Write-Log 'Aucun blocage de la Toolbox dans le pare-feu.' 'OK' }
    else { $r | Remove-NetFirewallRule -ErrorAction SilentlyContinue; Write-Log ("{0} règle(s) retirée(s) du pare-feu." -f $r.Count) 'OK' }
    $k = 'fwgroup|' + $Script:FwGroup
    if ($Script:Orig.Contains($k)) { $Script:Orig.Remove($k); Save-Orig }
}

# ---------------------------------------------------------------- DNS chiffré (DNS over HTTPS)
# Servers : adresse -> modèle DoH, dans l'ordre d'utilisation (IPv4 puis IPv6). Strict : le fournisseur ne répond qu'en chiffré.
$Script:DnsPresets = [ordered]@{
    dns4all     = @{ Name = 'DNS4ALL'; Servers = @(
            @('194.0.5.3', 'https://doh.dns4all.eu/dns-query'), @('80.67.169.12', 'https://ns0.fdn.fr/dns-query'),
            @('2001:678:8::3', 'https://doh.dns4all.eu/dns-query'), @('2001:910:800::12', 'https://ns0.fdn.fr/dns-query')) }
    fdn         = @{ Name = 'FDN'; Servers = @(
            @('80.67.169.12', 'https://ns0.fdn.fr/dns-query'), @('80.67.169.40', 'https://ns1.fdn.fr/dns-query'),
            @('2001:910:800::12', 'https://ns0.fdn.fr/dns-query'), @('2001:910:800::40', 'https://ns1.fdn.fr/dns-query')) }
    dns4eu      = @{ Name = 'DNS4EU sans filtre'; Servers = @(
            @('86.54.11.100', 'https://unfiltered.joindns4.eu/dns-query'), @('86.54.11.200', 'https://unfiltered.joindns4.eu/dns-query'),
            @('2a13:1001::86:54:11:100', 'https://unfiltered.joindns4.eu/dns-query'), @('2a13:1001::86:54:11:200', 'https://unfiltered.joindns4.eu/dns-query')) }
    dns4eunoads = @{ Name = 'DNS4EU anti-pub'; Servers = @(
            @('86.54.11.13', 'https://noads.joindns4.eu/dns-query'), @('86.54.11.213', 'https://noads.joindns4.eu/dns-query'),
            @('2a13:1001::86:54:11:13', 'https://noads.joindns4.eu/dns-query'), @('2a13:1001::86:54:11:213', 'https://noads.joindns4.eu/dns-query')) }
    digitale    = @{ Name = 'Digitale Gesellschaft'; Strict = $true; Servers = @(
            @('185.95.218.42', 'https://dns.digitale-gesellschaft.ch/dns-query'), @('185.95.218.43', 'https://dns.digitale-gesellschaft.ch/dns-query'),
            @('2a05:fc84::42', 'https://dns.digitale-gesellschaft.ch/dns-query'), @('2a05:fc84::43', 'https://dns.digitale-gesellschaft.ch/dns-query')) }
    cloudflare  = @{ Name = 'Cloudflare'; Servers = @(
            @('1.1.1.1', 'https://cloudflare-dns.com/dns-query'), @('1.0.0.1', 'https://cloudflare-dns.com/dns-query'),
            @('2606:4700:4700::1111', 'https://cloudflare-dns.com/dns-query'), @('2606:4700:4700::1001', 'https://cloudflare-dns.com/dns-query')) }
    adguard     = @{ Name = 'AdGuard'; Servers = @(
            @('94.140.14.14', 'https://dns.adguard-dns.com/dns-query'), @('94.140.15.15', 'https://dns.adguard-dns.com/dns-query'),
            @('2a10:50c0::ad1:ff', 'https://dns.adguard-dns.com/dns-query'), @('2a10:50c0::ad2:ff', 'https://dns.adguard-dns.com/dns-query')) }
    google      = @{ Name = 'Google'; Servers = @(
            @('8.8.8.8', 'https://dns.google/dns-query'), @('8.8.4.4', 'https://dns.google/dns-query'),
            @('2001:4860:4860::8888', 'https://dns.google/dns-query'), @('2001:4860:4860::8844', 'https://dns.google/dns-query')) }
    opendns     = @{ Name = 'OpenDNS'; Servers = @(
            @('208.67.222.222', 'https://doh.opendns.com/dns-query'), @('208.67.220.220', 'https://doh.opendns.com/dns-query'),
            @('2620:119:35::35', 'https://doh.opendns.com/dns-query'), @('2620:119:53::53', 'https://doh.opendns.com/dns-query')) }
}
$Script:DohIfRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters'

function Set-DnsPreset {
    # DNS chiffré (DoH). Par défaut le repli en clair reste autorisé : si le fournisseur est injoignable, la connexion
    # continue. -Strict (ou un fournisseur qui ne répond qu'en chiffré) : jamais de DNS en clair.
    param([string]$Provider, [switch]$Strict)
    $p = $Script:DnsPresets[$Provider]
    if (-not $p) { Write-Log "Fournisseur DNS inconnu : $Provider" 'WARN'; return }
    $strictMode = ([bool]$Strict -or [bool]$p.Strict)
    $adapters = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    if ($adapters.Count -eq 0) { Write-Log 'Aucune carte physique active détectée' 'WARN'; return }
    $addrs = @($p.Servers | ForEach-Object { [string]$_[0] })
    # 1) Modèle DoH de chaque adresse (connu de Windows pour toutes les cartes)
    foreach ($sv in $p.Servers) {
        $ip = [string]$sv[0]; $tpl = [string]$sv[1]
        try {
            $cur = Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue
            if ($cur) { Set-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $tpl -AllowFallbackToUdp (-not $strictMode) -AutoUpgrade $true -ErrorAction Stop | Out-Null }
            else { Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $tpl -AllowFallbackToUdp (-not $strictMode) -AutoUpgrade $true -ErrorAction Stop | Out-Null }
            Write-Log "Modèle DoH : $ip -> $tpl" 'OK'
        } catch { Write-Log "Modèle DoH de $ip : $($_.Exception.Message)" 'WARN' }
    }
    # 2) Serveurs de chaque carte active, puis chiffrement activé carte par carte (DohFlags = 1 : modèle connu de Windows).
    #    Sans DohFlags, Windows 11 garde le DNS en clair même si le modèle existe.
    foreach ($a in $adapters) {
        $k4 = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        $k6 = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\$($a.InterfaceGuid)"
        Add-Orig "dns|$($a.Name)" @{ Type = 'dns'; Adapter = $a.Name; Index = $a.ifIndex; Static4 = [string](Get-RegValue $k4 'NameServer'); Static6 = [string](Get-RegValue $k6 'NameServer') }
        $used = $addrs
        try {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $addrs -ErrorAction Stop
            Write-Log "DNS de $($a.Name) : $($p.Name) ($($addrs -join ', '))" 'OK'
        } catch {
            # IPv6 désactivé sur la carte : Windows refuse la liste mixte, on garde les adresses IPv4.
            $used = @($addrs | Where-Object { $_ -notmatch ':' })
            try { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $used -ErrorAction Stop; Write-Log "DNS de $($a.Name) : $($p.Name) en IPv4 seulement ($($used -join ', '))" 'OK' }
            catch { Write-Log "DNS de $($a.Name) : $($_.Exception.Message)" 'WARN'; continue }
        }
        foreach ($ip in $used) {
            $fam = $(if ($ip -match ':') { 'Doh6' } else { 'Doh' })
            $kd = "$($Script:DohIfRoot)\$($a.InterfaceGuid)\DohInterfaceSettings\$fam\$ip"
            try {
                if (-not (Test-Path -LiteralPath $kd)) {
                    Add-Orig "regkey|$kd" @{ Type = 'regkey'; Path = $kd }
                    New-Item -Path $kd -Force -ErrorAction Stop | Out-Null
                }
                New-ItemProperty -LiteralPath $kd -Name 'DohFlags' -Value 1 -PropertyType QWord -Force -ErrorAction Stop | Out-Null
            } catch { Write-Log "Chiffrement de $ip sur $($a.Name) : $($_.Exception.Message)" 'WARN' }
        }
    }
    Invoke-Native 'ipconfig.exe' '/flushdns'
    # 3) Contrôle : chaque adresse a-t-elle bien son modèle DoH ?
    $miss = @($addrs | Where-Object { -not (Get-DnsClientDohServerAddress -ServerAddress $_ -ErrorAction SilentlyContinue) })
    if ($miss.Count) { Write-Log ("Chiffrement non confirmé pour : {0}" -f ($miss -join ', ')) 'WARN' }
    $mode = $(if ($strictMode) { 'strict : jamais de DNS en clair' } else { 'repli en clair autorisé si le fournisseur ne répond pas' })
    Write-Log "DNS $($p.Name) configuré et chiffré (DoH, $mode). Retour possible avec « Revenir au DNS d'origine »." 'OK'
}

function Restore-DnsOrigin {
    # Remet les serveurs DNS d'origine et retire le chiffrement ajouté par la Toolbox (seulement ces deux choses).
    $n = 0
    foreach ($k in @($Script:Orig.Keys | Where-Object { $_ -like 'dns|*' -or $_ -like ('regkey|' + $Script:DohIfRoot + '*') })) {
        try { Restore-Record $Script:Orig[$k] } catch { Write-Log "Retour $k : $($_.Exception.Message)" 'ERROR'; continue }
        $Script:Orig.Remove($k); $n++
    }
    Save-Orig
    Invoke-Native 'ipconfig.exe' '/flushdns'
    if ($n) { Write-Log "DNS d'origine rétabli ($n élément(s))." 'INFO' } else { Write-Log "Aucune modification du DNS à annuler." 'INFO' }
}

function Select-DnsPreset {
    # Menu console (ancien mode texte)
    $keys = @($Script:DnsPresets.Keys)
    for ($n = 0; $n -lt $keys.Count; $n++) { Write-Host ("  {0}) {1}" -f ($n + 1), $Script:DnsPresets[$keys[$n]].Name) }
    Write-Host "  R) Revenir au DNS d'origine"
    Write-Host "  0) Annuler"
    $c = Read-Host "  Choix"
    if ($c -match '^[rR]$') { Restore-DnsOrigin; return }
    $i = 0
    if ([int]::TryParse($c, [ref]$i) -and $i -ge 1 -and $i -le $keys.Count) { Set-DnsPreset -Provider $keys[$i - 1] }
}

# ---------------------------------------------------------------- Plans d'alimentation Windows intégrés
function Set-BuiltinPowerPlan {
    param([string]$Mode)
    $src = switch ($Mode) {
        'balanced' { '381b4222-f694-41f0-9685-ff5bb260df2e' }
        'high'     { '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
        'ultimate' { 'e9a42b02-d5df-448d-aa00-03f14749eb61' }
        default    { $null }
    }
    if (-not $src) { Write-Log "Mode d'alimentation inconnu : $Mode" 'WARN'; return }
    $prev = Get-ActivePlanGuid
    $created = ''
    $target = $src
    $list = & powercfg.exe /list | Out-String
    if ($list -notmatch [regex]::Escape($src)) {
        $o = (& powercfg.exe -duplicatescheme $src $src 2>&1 | Out-String)
        if ($o -notmatch $Script:GuidRegex) { $o = (& powercfg.exe -duplicatescheme $src 2>&1 | Out-String) }
        if ($o -notmatch $Script:GuidRegex) {
            Write-Log "Ce mode n'est pas disponible sur ce PC (certains portables en veille moderne ne l'offrent pas)." 'WARN'
            return
        }
        $created = $Matches[1]
        $target = $created
    }
    if ($prev) { Add-Orig "power|builtin|$Mode" @{ Type = 'power'; OriginalGuid = $prev; NewGuid = $created } }
    & powercfg.exe /setactive $target | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Log "Plan d'alimentation actif : $Mode ($target)" 'OK' }
    else { Write-Log "Activation du plan impossible (code $LASTEXITCODE)" 'WARN' }
}

# ---------------------------------------------------------------- Lecture automatique des CD audio et DVD
# Windows ouvre un disque inséré selon : le réglage général de la lecture automatique, les stratégies NoDriveTypeAutoRun,
# la valeur AutoRun du service cdrom, le service Détection matériel Shell, et le choix de l'utilisateur par type de disque
# (UserChosenExecuteHandlers). Rien n'est supposé : les lecteurs proposés sont ceux que Windows a enregistrés pour l'événement.
$Script:AutoplayRoot = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers'
$Script:DiscEvents = @(
    @{ Event = 'PlayCDAudioOnArrival';  Label = 'CD audio' },
    @{ Event = 'PlayDVDMovieOnArrival'; Label = 'DVD vidéo' }
)
$Script:NoDriveTypePaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
)
$Script:CdromDriveBit = 0x20   # NoDriveTypeAutoRun : bit « lecteur de CD/DVD »

function Set-OptResult {
    param($Value)
    $sv = Get-Variable -Name Sync -ErrorAction SilentlyContinue
    if ($sv) { $sv.Value.Result = $Value }
}

function Resolve-IndirectText {
    # Les noms de fournisseur d'un gestionnaire peuvent être des références « @dll,-123 » : on les traduit en texte.
    param([string]$Text)
    if (-not $Text -or $Text -notmatch '^@') { return $Text }
    try {
        if (-not ('BJ.ShlText' -as [type])) {
            Add-Type -Namespace BJ -Name ShlText -MemberDefinition '[DllImport("shlwapi.dll", CharSet = CharSet.Unicode)] public static extern int SHLoadIndirectString(string pszSource, System.Text.StringBuilder pszOutBuf, int cchOutBuf, IntPtr ppvReserved);'
        }
        $sb = New-Object System.Text.StringBuilder 260
        if ([BJ.ShlText]::SHLoadIndirectString($Text, $sb, 260, [IntPtr]::Zero) -eq 0 -and $sb.Length -gt 0) { return $sb.ToString() }
    } catch {}
    return $Text
}

function Get-AutoplayHandlers {
    # Gestionnaires que Windows (ou une application) a enregistrés pour un type de disque.
    param([string]$EventName)
    $out = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($hive in 'HKLM:', 'HKCU:') {
        $ek = "$hive\$($Script:AutoplayRoot)\EventHandlers\$EventName"
        if (-not (Test-Path -LiteralPath $ek)) { continue }
        $names = @()
        try { $names = @((Get-Item -LiteralPath $ek -ErrorAction Stop).GetValueNames()) } catch {}
        foreach ($n in $names) {
            if (-not $n -or $seen.ContainsKey($n)) { continue }
            $seen[$n] = $true
            $info = @{}
            foreach ($h2 in 'HKLM:', 'HKCU:') {
                $hk = "$h2\$($Script:AutoplayRoot)\Handlers\$n"
                if (-not (Test-Path -LiteralPath $hk)) { continue }
                try {
                    $props = Get-ItemProperty -LiteralPath $hk -ErrorAction Stop
                    foreach ($f in 'Provider', 'Action', 'InvokeProgID', 'ProgID', 'InitCmdLine', 'DefaultIcon') {
                        $v = $props.$f
                        if ($v -and -not $info.ContainsKey($f)) { $info[$f] = [string]$v }
                    }
                } catch {}
            }
            $prov = Resolve-IndirectText $info['Provider']
            $act  = Resolve-IndirectText $info['Action']
            $blob = (@($n, $prov, $act, $info['InvokeProgID'], $info['ProgID'], $info['InitCmdLine'], $info['DefaultIcon']) | Where-Object { $_ }) -join ' '
            $isMp = [bool]($blob -match 'wmplayer|Windows Media Player|Lecteur Windows Media|Lecteur multim|Media Player|ZuneMusic')
            $label = $n
            if ($act -and $prov) { $label = "$act ($prov)" } elseif ($act) { $label = $act } elseif ($prov) { $label = "$n ($prov)" }
            [void]$out.Add([pscustomobject]@{ Name = $n; Label = $label; Media = $isMp })
        }
    }
    return @($out)
}

function Get-DiscAutoplayState {
    # Lecture seule : ce qui peut empêcher la lecture automatique d'un CD audio ou d'un DVD, et les lecteurs proposés.
    Write-Log '=== Lecture automatique des CD audio et DVD (lecture seule) ==='
    $checks = New-Object System.Collections.ArrayList
    $dom = $false; try { $dom = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch {}
    $da = Get-RegValue "HKCU:\$($Script:AutoplayRoot)" 'DisableAutoplay'
    [void]$checks.Add([pscustomobject]@{ Label = 'Lecture automatique activée (Paramètres > Périphériques > Exécution automatique)'; Ok = ($da -ne 1); Detail = $(if ($da -eq 1) { 'désactivée' } else { 'activée' }) })
    foreach ($pth in $Script:NoDriveTypePaths) {
        $v = Get-RegValue $pth 'NoDriveTypeAutoRun'
        if ($null -ne $v) {
            $blocked = [bool]([int]$v -band $Script:CdromDriveBit)
            [void]$checks.Add([pscustomobject]@{ Label = ("Stratégie NoDriveTypeAutoRun ({0})" -f $pth.Substring(0, 4)); Ok = (-not $blocked); Detail = $(if ($blocked) { "bloque les lecteurs de CD/DVD (valeur $v)" } else { "ne concerne pas les CD/DVD (valeur $v)" }) })
        }
    }
    $ar = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\cdrom' 'AutoRun'
    [void]$checks.Add([pscustomobject]@{ Label = 'Détection d''insertion du lecteur (service cdrom)'; Ok = ($ar -ne 0); Detail = $(if ($ar -eq 0) { 'désactivée (AutoRun = 0)' } else { 'active' }) })
    $mode = Get-SvcMode 'ShellHWDetection'
    [void]$checks.Add([pscustomobject]@{ Label = 'Service Détection matériel Shell'; Ok = ($mode -eq 'auto' -or $mode -eq 'delayed-auto'); Detail = $(if ($mode) { "démarrage : $mode" } else { 'absent' }) })
    $events = New-Object System.Collections.ArrayList
    foreach ($ev in $Script:DiscEvents) {
        $cur = Get-RegValue "HKCU:\$($Script:AutoplayRoot)\UserChosenExecuteHandlers" $ev.Event
        $hs = @(Get-AutoplayHandlers $ev.Event)
        $sug = @($hs | Where-Object { $_.Media }) | Select-Object -First 1
        [void]$events.Add([pscustomobject]@{ Event = $ev.Event; Label = $ev.Label; Current = [string]$cur; Handlers = @($hs); Suggested = $(if ($sug) { [string]$sug.Name } else { '' }) })
        Write-Log ("{0} : choix actuel « {1} » ; {2} lecteur(s) enregistré(s)" -f $ev.Label, $(if ($cur) { $cur } else { 'aucun (Windows décide)' }), $hs.Count)
    }
    $wmp = Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Windows Media Player\wmplayer.exe')
    $newMp = $false; try { $newMp = [bool](Get-AppxPackage -Name 'Microsoft.ZuneMusic' -ErrorAction Stop) } catch {}
    Write-Log ("Windows Media Player (hérité) : {0} ; Lecteur multimédia (nouveau) : {1}" -f $(if ($wmp) { 'installé' } else { 'absent' }), $(if ($newMp) { 'installé' } else { 'absent' }))
    foreach ($c in $checks) { Write-Log ("{0} : {1}" -f $c.Label, $c.Detail) $(if ($c.Ok) { 'OK' } else { 'WARN' }) }
    Set-OptResult @{ Checks = @($checks); Events = @($events); Wmp = $wmp; NewMediaPlayer = $newMp; Domain = $dom }
}

function Restore-DiscAutoplay {
    # Rétablit la lecture automatique des CD audio / DVD. Chaque modification passe par le Journal (annulable).
    # Les deux lecteurs sont choisis dans l'interface et vérifiés ici : ils doivent être enregistrés par Windows pour ce type de disque.
    param([string]$CdHandler = '', [string]$DvdHandler = '')
    $ok = @(); $bad = @()
    $dom = $false; try { $dom = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch {}
    Write-Log 'Les choix de lecteur concernent le compte Windows qui lance la Toolbox.'
    # 1. Réglage général
    if ((Get-RegValue "HKCU:\$($Script:AutoplayRoot)" 'DisableAutoplay') -eq 1) {
        Set-Reg "HKCU:\$($Script:AutoplayRoot)" 'DisableAutoplay' 0 'DWord'; $ok += 'Lecture automatique réactivée'
    }
    # 2. Stratégie qui bloque les lecteurs de CD/DVD (on ne touche qu'à ce bit ; ignorée sur un PC de domaine)
    foreach ($pth in $Script:NoDriveTypePaths) {
        $v = Get-RegValue $pth 'NoDriveTypeAutoRun'
        if ($null -eq $v -or -not ([int]$v -band $Script:CdromDriveBit)) { continue }
        if ($dom) { Write-Log "PC de domaine : la stratégie $pth\NoDriveTypeAutoRun est gérée par l'administrateur, non modifiée." 'WARN'; $bad += 'Stratégie de domaine'; continue }
        Set-Reg $pth 'NoDriveTypeAutoRun' ([int]([int]$v -band (-bnot $Script:CdromDriveBit))) 'DWord'; $ok += 'Blocage des lecteurs de CD/DVD levé'
    }
    # 3. Détection d'insertion du lecteur
    if ((Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\cdrom' 'AutoRun') -eq 0) {
        Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\cdrom' 'AutoRun' 1 'DWord'; $ok += 'Détection d''insertion du lecteur réactivée'
        $Script:RebootNeeded = $true
    }
    # 4. Service Détection matériel Shell
    $mode = Get-SvcMode 'ShellHWDetection'
    if ($mode -and $mode -ne 'auto' -and $mode -ne 'delayed-auto') {
        Set-SvcMode 'ShellHWDetection' 'auto' 'lecture automatique'
        try { Start-Service -Name ShellHWDetection -ErrorAction Stop } catch { Write-Log ('Démarrage du service impossible : ' + $_.Exception.Message) 'WARN' }
        $ok += 'Service Détection matériel Shell rétabli'
    }
    # 5. Lecteur choisi pour chaque type de disque (uniquement parmi ceux que Windows a enregistrés)
    foreach ($pair in @(@('PlayCDAudioOnArrival', $CdHandler, 'CD audio'), @('PlayDVDMovieOnArrival', $DvdHandler, 'DVD vidéo'))) {
        $name = [string]$pair[1]
        if (-not $name) { continue }
        $reg = @(Get-AutoplayHandlers $pair[0] | Where-Object { $_.Name -eq $name })
        if ($reg.Count -eq 0) { Write-Log ("Lecteur « {0} » non enregistré pour les {1} : ignoré." -f $name, $pair[2]) 'WARN'; $bad += $pair[2]; continue }
        Set-Reg "HKCU:\$($Script:AutoplayRoot)\UserChosenExecuteHandlers" $pair[0] $name 'String'
        Write-Log ("{0} : lecture automatique avec « {1} »" -f $pair[2], $reg[0].Label) 'OK'
        $ok += ("{0} : {1}" -f $pair[2], $reg[0].Label)
    }
    if ($ok.Count -eq 0 -and $bad.Count -eq 0) { Write-Log 'Rien à rétablir : les réglages sont déjà corrects et aucun lecteur n''a été demandé.' 'OK' }
    else { Write-Log ("{0} réglage(s) rétabli(s). Annulable depuis le Journal." -f $ok.Count) 'OK' }
    Set-OptResult @{ Ok = @($ok); Bad = @($bad); Reboot = [bool]$Script:RebootNeeded }
}
