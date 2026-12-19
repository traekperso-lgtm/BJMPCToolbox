# BJMPC Toolbox

🇫🇷 [Français](#-français) · 🇬🇧 [English](#-english)

> **3.3.3 — version de test / test build** · Windows 11 · Windows PowerShell 5.1 (WPF) · by **BJMPC Informatique**

---

## 🇫🇷 Français

### Qu'est-ce que c'est ?

**BJMPC Toolbox** est une boîte à outils graphique pour **diagnostiquer, réparer, sauvegarder, mettre à jour et optimiser Windows 11**. Elle est pensée pour un technicien qui intervient chez des clients : tout se fait avec des **boutons, des listes déroulantes et des cases à cocher** (aucune question à taper), et **chaque modification est réversible**.

Elle est écrite en Windows PowerShell 5.1 (interface WPF), sans installation : on lance, on travaille, on ferme.

### Nouveautés de la version 2

- **Interface plus simple** : 6 sections au lieu de 14 pages, chacune avec ses onglets.
- **Réparation automatique** : la Toolbox lit l'Observateur d'événements, explique chaque erreur en clair et lance la réparation adaptée quand il en existe une. Surveillance en direct des nouvelles erreurs.
- **Sauvegarde automatique des fichiers du client** vers un autre disque, à la demande ou planifiée.
- **Optimisations dépassées retirées** : Nagle, priorités MMCSS, SysMain désactivé, services « inutiles », Win32PrioritySeparation, compression mémoire, désactivation de HVCI… Elles n'apportent rien de mesurable sur Windows 11 aujourd'hui, ou retirent une protection.
- **Pilotes revus en profondeur** : entre deux familles de pilotes d'une même puce, c'est la date qui départage (comme le fait Windows), plus le seul numéro de version ; retour arrière réel après une mise à jour.

### 3.3.3 en validation

La branche de test suspend la bascule NVMe et la mise à jour intégrée. La vérification de version est manuelle. Chaque réparation IA demande un accord. Le profil de jeu conserve les préférences de capture. Le nettoyage courant préserve la corbeille et les rapports de panne.

Le miroir conserve les retraits sans purge automatique. Surveiller la capacité et tester une restauration. Une tâche déjà installée peut encore utiliser le script antérieur. Contrôler sa version avant toute intervention. Les anciens journaux sans identité fiable ne prouvent pas le succès de la configuration active.

Les essais Pester modifient des paramètres Windows. Utiliser uniquement une machine virtuelle jetable. Les contrôles locaux ne valent pas validation matérielle. Les notes des anciennes versions ci-dessous décrivent les comportements historiques.

### Nouveautés de la version 3.3.2

- **Assistant IA** : 3ᵉ modèle « très léger », **LFM3 1,7B** de Liquid AI (~1,1 Go), conseillé automatiquement aux PC à moins de 8 Go de mémoire ou sans carte graphique. Licence LFM Open 1.0 (usage commercial libre sous 10 M$ de chiffre d'affaires).

### Nouveautés de la version 3.3

- **Assistant IA local** (nouvelle section) : on décrit le problème, l'assistant lance les diagnostics de la Toolbox, explique et propose les réparations. Il ne peut appeler **que** les actions de la Toolbox (aucune commande libre), demande l'accord avant toute modification. Certains outils utilisent Internet. Moteur llama.cpp + modèle Qwen3.5 4B (~2,8 Go) ou 9B (~5,7 Go), téléchargés sur demande avec vérification SHA-256 ; ensuite tout fonctionne hors ligne. Ollama est utilisé s'il est déjà installé. Rien ne tourne en arrière-plan une fois la Toolbox fermée.

### Nouveautés de la version 3.2.2

- **Réparer > Réparer Windows** : carte « Windows Search et SysMain disparus ». Diagnostic, puis réparation : fonctionnalité Windows remise, fichier récupéré par SFC, service recréé avec sa configuration d'origine de Windows 11 s'il a été supprimé, démarrage vérifié. Point de restauration avant.

### Nouveautés de la version 3.2.1

- **Pilotes > Mises à jour** : carte « Windows Update : pilotes Intel plus anciens ». L'analyse dit si le PC est concerné ; « Masquer » cache dans Windows Update uniquement les pilotes Intel plus anciens que ceux en place (comme wushowhide). Réversible.

### Nouveautés de la version 3.2

- **Accueil** : uniquement la fiche d'identité du PC (appareil, n° de série, carte mère et BIOS, Windows et activation, processeur, mémoire, carte graphique, disques, réseau, TPM / Secure Boot / BitLocker), bouton « Copier la fiche », et la mise à jour de la Toolbox (recherche automatique au lancement, rien n'est téléchargé sans clic). Plus de réglages recommandés ni de note sur 10.
- **Optimisation et confidentialité** : une seule section (Jeux et alimentation, Réseau et DNS, Stockage, Confidentialité, Pare-feu). Le nettoyage du disque passe dans Stockage.
- **Réparer > Dépannage et diagnostic** : bilan rapide, dépannage du quotidien et tous les diagnostics (l'onglet Diagnostics disparaît).
- **DISM** : CheckHealth seul ; image saine = rien d'autre ; altération signalée = RestoreHealth directement (plus de ScanHealth).

### Nouveautés de la version 3.1.2

Révision à partir des journaux d'utilisation réelle :

- Les boutons **« Tout cocher » / « Tout décocher »** (mises à jour de pilotes, appareils absents, imprimantes, valeurs par défaut de Windows 11, doublons) ne faisaient rien : corrigé.
- **Surveillance en direct** : la réparation automatique ne partait jamais et son erreur se répétait en boucle dans le journal : corrigé.
- Un **service qui refuse de démarrer** n'est plus noté « réparé » ni reproposé à chaque analyse ; il devient un conseil.
- **Pilote NVMe natif** : sur un PC dont les SSD sont derrière un contrôleur Intel VMD ou RAID, le motif du refus est maintenant exact (au lieu de « Aucun SSD NVMe détecté »).

### Nouveautés de la version 3.1.1

- **NVIDIA** : l'analyse propose de **désactiver NVIDIA Display Container LS** (NVIDIA App et les jeux fonctionnent sans ; seul l'ancien Panneau de configuration en dépend). Bouton « Réactiver » pour revenir au mode d'origine.

### Nouveautés de la version 3.1

- **NVIDIA** (Optimiser > Jeux et alimentation) : analyse (pilote, services, écritures réelles de NVDisplay.Container.exe sur 20 s) ; correctif ciblé du bogue des pilotes 621.14/621.24 qui réécrit sans cesse le journal nvlog.nvlgstg (jusqu'à 30 Go/h) en coupant le seul greffon nvtopps ; **mode à la demande** : services NVIDIA en démarrage manuel, lancés par « Ouvrir NVIDIA App » ou « Ouvrir le Panneau de configuration », arrêtés ensuite. Tout s'annule.

### Nouveautés de la version 3.0

- **Nouvelle organisation** : section **Confidentialité** à part entière, entre Optimiser et Personnalisation (onglets « Télémétrie, publicités et IA » et « Pare-feu ») ; section **Imprimantes** qui regroupe la file d'impression, les imprimantes mortes, l'option d'impression et les pilotes ; le **Registre** devient une partie de Réparer > Réparer Windows.
- **Interface affinée** : taille adaptée automatiquement à l'écran (92 % sur un grand écran, jusqu'à 76 % sur un petit portable, texte toujours net), réglable avec Ctrl + molette, Ctrl + / Ctrl − et Ctrl + 0, mémorisée ; menu et titres plus compacts.

### Nouveautés de la version 2.9

- **Télémétrie des jeux et logiciels** (Confidentialité > Pare-feu) : recherche des rapporteurs de plantage copiés dans chaque jeu ou logiciel (Unreal Engine, Unity, BugSplat, CrashRpt, Crashpad) dans les bibliothèques Steam, Epic, GOG, EA, Ubisoft, Xbox, Riot, Battle.net et Program Files, bloqués avec le reste. Anti-triche et lanceurs jamais touchés.
- **Programmes inconnus** : observation de 30 secondes des programmes (hors Windows) qui se connectent à Internet, avec éditeur et signature ; ceux que vous cochez sont coupés d'Internet, retrait en un clic.

### Nouveautés de la version 2.8

- **Réparer > Pilotes d'imprimante : Microsoft ou fabricant**. Depuis juillet 2026, Windows installe les imprimantes réseau avec le pilote universel IPP de Microsoft (« Windows Ready Print ») et le mode d'impression protégé refuse les pilotes de fabricant. Analyse de chaque imprimante (pilote Microsoft ou fabricant, pilote du fabricant déjà présent sur le PC, état du mode protégé), puis bascule en un clic : même file (nom, imprimante par défaut, partage), pilote du fabricant sur un port TCP/IP classique, sauvegarde avant, retour exact en un clic. Désactivation réversible du mode d'impression protégé.

### Nouveautés de la version 2.7

- **Confidentialité > Pare-feu** : analyse (programmes de télémétrie présents, bloqués ou non, connexions en cours, pare-feu désactivé ou remplacé par un antivirus) puis blocage sortant en un clic du service DiagTrack (seul, pas tout svchost), de CompatTelRunner, DeviceCensus, wsqmcons, aitstatic, des rapports d'erreurs, des agents de télémétrie Office et NVIDIA. Règles regroupées dans « BJMPC Confidentialité », retirées en un clic ou depuis le Journal. Pas de listes d'adresses IP : elles cassent Windows Update et Defender.

### Nouveautés de la version 2.6.1

- **Pilote NVMe natif** : en plus des stratégies d'origine (bloquées par Microsoft depuis mars 2026), la Toolbox écrit l'activation dans le magasin de fonctionnalités de démarrage de Windows (identifiants 60786016 et 48433719, comme ViVeTool, sans outil externe). Le démarrage suivant est marqué « à valider » : en cas d'échec, Windows revient seul à la configuration précédente. « Vérifier » indique combien de disques NVMe sont encore sur la pile SCSI (disk.sys).

### Nouveautés de la version 2.6

- **Optimiser > Stockage** (remplace « Disque ») : analyse des disques (type, santé, température, usure, TRIM, optimisation planifiée, pilote NVMe), entretien (TRIM NTFS/ReFS, optimisation planifiée, bonne méthode par type de disque), économies d'énergie USB, PCI Express, SATA et disques durs sur secteur seulement, chacune annulable.
- **Pilote NVMe natif (nvmedisk)**, carte « Expert » : proposé seulement si tous les SSD NVMe utilisent le pilote Microsoft standard ; point de restauration obligatoire et vérifié, BitLocker suspendu, retour ciblé sans toucher aux autres réglages de Windows.
- **Audit complet, anomalies corrigées** : reconstruction de l'index de recherche (Windows 11 n'utilise plus Windows.edb), réinitialisation de Windows Update sans commandes de Windows 7, Prefetch plus vidé, caches de shaders récents (NVIDIA, AMD, Intel), nettoyages faits dans le profil de la personne connectée et non de l'administrateur, mise à jour de la Toolbox remise en état si la copie échoue, désinstallation de OneDrive par sa vraie commande, programmes de démarrage désactivés reconnus, points de restauration vérifiés et limite Windows remise, ReTrim limité aux SSD, DNS chiffré en IPv4 seul si IPv6 est coupé.

### Nouveautés de la version 2.5

- **DNS chiffré : France et pays voisins** (Optimiser > Réseau et DNS). Mullvad et Quad9 retirés. Au choix : **DNS4ALL** (SIDN, Pays-Bas, conseillé, secours FDN), **FDN** (association française), **DNS4EU** sans filtre ou anti-pub (Union européenne), **Digitale Gesellschaft** (association suisse). Cloudflare, AdGuard, Google et OpenDNS restent dans « Autres DNS chiffrés ».
- **Chiffrement réellement actif sous Windows 11** : en plus du modèle DoH, la Toolbox active le chiffrement sur chaque carte réseau (`DohFlags`), sans quoi Windows reste en clair. « Revenir au DNS d'origine » retire aussi ce réglage.
- **Mode strict** facultatif : jamais de DNS en clair.

### Nouveautés de la version 2.4

- **Télémétrie au plus bas**, comparée à la liste officielle de Microsoft (« Manage connections from Windows operating system components to Microsoft services ») et aux outils reconnus (privacy.sexy, O&O ShutUp10++, WinUtil, guide Privacy Guides) :
  - *Télémétrie Windows* : journaux et vidages limités, inventaire des applications (AppCompat), enregistreur DiagTrack coupé, tâches d'inventaire de l'appareil et OneSettings ;
  - nouveau réglage *Connexions de fond vers Microsoft* (coché d'office) : images des appareils, polices à la demande, cartes, modèle de santé des disques, validation KMS, OneDrive avant connexion, installation à distance, synchronisation des SMS, rapports de l'outil anti-malware, astuces en ligne ;
  - à cocher en connaissance de cause : envoi d'échantillons Defender, partage entre appareils (Mobile connecté, presse-papiers dans le cloud), Localiser mon appareil, test de connexion Internet (NCSI) ;
  - IA : Click to Do, agent des Paramètres, IA de Paint, blocage de Recall par stratégie ; Edge : Copilot dans les pages, fil d'actualités, mode arrière-plan, suggestions de recherche ; Office : niveau de télémétrie « aucun ».
- Volontairement exclus, parce qu'ils retirent une protection ou cassent Windows : couper Windows Update, la mise à jour des certificats racine, la protection cloud de Defender ou SmartScreen, et bloquer des adresses Microsoft dans le pare-feu ou le fichier hosts.
- Sur Windows Famille et Pro, Microsoft ramène la stratégie « aucune » au niveau « Requis » ; c'est l'arrêt du service DiagTrack qui empêche l'envoi. Seules les éditions Entreprise et Éducation respectent « aucune ».

### Nouveautés de la version 2.3

- **Une seule confirmation administrateur** au lancement depuis `BJMPC-Toolbox.bat`.
- **Fenêtre adaptée à l'écran** : taille limitée à la zone utile, plein écran sur les petits écrans ; la barre de titre (réduire, agrandir, fermer) reste toujours accessible.
- **Nouvelle section « Personnalisation et divers »** : Démarrage, Doublons de photos, Affichage et OLED, Confidentialité, Interface et Explorateur, Mises à jour et sécurité. « Disque » (SSD) reste dans Optimiser.
- **Doublons de photos** : aperçus des photos côte à côte par groupe, pages de 8 groupes, « Garder celle-ci » en un clic, double-clic pour ouvrir la photo.

### Nouveautés de la version 2.2

- **Historique** : tout ce qui peut être annulé (retour aux valeurs Windows 11, pilotes, imprimantes, doublons de photos, réglages) au même endroit, avec un bouton « Annuler » par ligne.
- **Rapport d'intervention en PDF** à remettre au client : ce qui a été fait, état du PC en début et en fin d'intervention (place libre, durée de démarrage, programmes au démarrage, erreurs graves, batterie, disques), remarques.
- **Réglages appliqués au bon compte** : les réglages « utilisateur » visent la personne connectée à l'écran, même si la Toolbox est lancée avec un autre compte administrateur.
- **Section « Fichiers et restauration »** : sauvegarde des fichiers, doublons de photos, historique, journal et points de restauration.
- **Mise à jour de la Toolbox depuis GitHub** (Accueil), avec contrôle des fichiers et archive de la version en place.
- **Tests automatiques sur Windows** à chaque envoi sur le dépôt (GitHub Actions, Pester, PSScriptAnalyzer).
- La version 2.1 reste disponible sur la branche `archive/v2.1`.

Le détail, version par version, est dans [`LISEZMOI.txt`](LISEZMOI.txt).

### ⚠️ Statut : mature mais expérimental

- **Mature** : l'outil est utilisé en conditions réelles, chaque fonction est contrôlée (autotest, points de restauration, sauvegardes avant modification, journal).
- **Expérimental** : il agit sur le système (services, registre, pilotes, stratégies). Windows évolue, les configurations matérielles sont infinies, et certaines fonctions (recherche de pilotes sur le Windows Update, valeurs par défaut de Windows 11) reposent sur des sources ou des valeurs qui peuvent varier selon l'édition, la version ou le moment.
- **Nouveautés 2.x encore peu éprouvées sur le terrain** : la tâche planifiée de sauvegarde automatique, la mise à jour puis la restauration d'un pilote, et les réparations lancées depuis l'Observateur d'événements ont été testées hors ligne ou en simulation, pas encore sur un grand nombre de PC. Essayez-les d'abord sur une machine non critique.
- **Utilisez-le en connaissance de cause** : créez un point de restauration (l'outil le fait pour vous avant les opérations sensibles) et relisez les listes avant de cliquer. Aucune garantie n'est fournie ; vous restez responsable de vos machines.

### Lancer l'outil

**Avec l'installateur :** dans les [Releases](https://github.com/traekperso-lgtm/BJMPCToolbox/releases), lancez
`BJMPC-Toolbox-<version>-Setup.exe` après vérification de la provenance et de la signature.
Consultez le statut de chaque publication. La version 3.3.2 est signalée comme non signée.
Ne modifiez pas les magasins de certificats pour rendre un fichier non signé acceptable.

**Sans installation :**

1. Téléchargez tout le dossier (les fichiers vont ensemble, ne les séparez pas).
2. Double-clic sur **`BJMPC-Toolbox.bat`** : la demande d'administrateur s'affiche, puis la fenêtre s'ouvre.
3. Facultatif : `Verif.bat` lance un **autotest en lecture seule** (construit chaque page, vérifie chaque bouton) ; `Apercu.bat` montre l'aperçu du résumé client.

Prérequis : Windows 11, droits administrateur, Windows PowerShell 5.1 (inclus dans Windows). Certaines fonctions ont besoin d'Internet (pilotes, winget).

### Contenu du dossier

| Fichier | Rôle |
|---|---|
| `BJMPC-Toolbox.ps1` | L'application (fenêtre) |
| `BJMPC-Evenements-Win11.ps1` | Réparation guidée par l'Observateur d'événements, surveillance en direct |
| `BJMPC-Sauvegarde-Win11.ps1` | Sauvegarde des fichiers du client, à la demande et automatique |
| `BJMPC-Optimisation-Win11.ps1` | Moteur jeux / réseau / disque / écran (utilisable seul en console) |
| `BJMPC-Reglages-Win11.ps1` | Catalogue de réglages Windows (confidentialité, interface, mises à jour…) |
| `BJMPC-Maintenance-Win11.ps1` | Moteur maintenance et réparation (utilisable seul en console) |
| `BJMPC-Outils-Win11.ps1` | Diagnostics, dépannage, pilotes, catalogue winget, nettoyage, retour aux valeurs Windows |
| `BJMPC-Toolbox.bat` | Lanceur (demande l'élévation administrateur) |
| `Verif.bat` / `Apercu.bat` | Autotest en lecture seule / aperçu du résumé client |
| `tests/`, `.github/workflows/` | Tests automatiques (Pester) lancés sur Windows par GitHub Actions |
| `LICENSE.md` | Licence PolyForm Noncommercial 1.0.0 |

### Les six sections

| Section | Onglets |
|---|---|
| **Accueil** | Vue d'ensemble · Résumé pour le client |
| **Réparer** | Réparation automatique · Réparer Windows · Nettoyage et dépannage · Registre · Diagnostics |
| **Optimiser** | Jeux et alimentation · Réseau et DNS · Stockage |
| **Confidentialité** | Télémétrie, publicités et IA · Pare-feu |
| **Personnalisation et divers** | Démarrage · Doublons de photos · Affichage et OLED · Interface et Explorateur · Mises à jour et sécurité |
| **Imprimantes** | Blocages et nettoyage · Pilotes |
| **Logiciels et pilotes** | Applications · Pilotes |
| **Fichiers et restauration** | Sauvegarde des fichiers · Historique · Journal et points de restauration |

- **Accueil** : ce qui est en ordre sur ce PC et où agir pour le reste (sauvegarde récente, point de restauration, place libre, santé des disques, plantages récents…). Un bouton « Réglages recommandés » applique seulement ce qui est sûr partout. Le *résumé pour le client* raconte l'intervention en langage simple.
- **Réparation automatique** : chaque erreur de l'Observateur d'événements est rangée dans une famille.
  - *À réparer* : services arrêtés, DNS, horloge, échecs répétés de Windows Update, fichiers de Windows abîmés, erreurs de disque, index de recherche, Store, compteurs de performance, plantage du pilote graphique.
  - *À regarder* : pannes matérielles (WHEA, arrêts brutaux, surchauffe) et logiciels tiers qui plantent, avec ce qu'il faut vérifier. Aucun logiciel ne répare cela.
  - *Non reconnues* : affichées telles quelles, jamais « corrigées » au hasard.
  - *Sans gravité* : le bruit connu de Windows (DCOM 10016…).
  - Après une réparation, l'analyse suivante dit si l'erreur est revenue. La *surveillance en direct* affiche chaque nouvelle erreur en quelques secondes.
- **Réparer Windows / Nettoyage et dépannage / Diagnostics** : DISM, SFC, CHKDSK, réinitialisations, dépannage rapide, nettoyage, et des mesures en lecture seule (disques SMART, erreurs matérielles, Wi-Fi, audit de sécurité, licence…). « Nettoyage et dépannage » inclut aussi le diagnostic des imprimantes réseau mortes (TCP/IP, WSD, IPP) qui bloquent Word, Excel et l'impression, avec sauvegarde avant retrait. Il propose aussi de rétablir la lecture automatique des CD audio et DVD (réglages bloquants corrigés, lecteur au choix), annulable depuis le Journal, et un **détecteur de doublons de photos** : seules les photos au contenu identique (SHA-256 puis octet par octet) sont regroupées, jamais sur la seule taille ou la date ; en option, même image avec des métadonnées différentes (pixels comparés). Les doublons sont mis de côté dans un dossier `BJMPC-Doublons`, jamais supprimés, et se remettent en place en un clic.
- **Registre** : « Rétablir les valeurs par défaut de Windows 11 » (référence 24H2 à 26H2). Compare services, sécurité et contrôle de compte, mémoire, priorités, réseau, télémétrie et tâches planifiées à leur valeur d'origine, et détecte toute stratégie (clés *Policies*) posée par un outil d'optimisation ou un logiciel. Les écarts sont remis à la valeur standard quel que soit l'outil qui les a posés, avec point de restauration et annulation en un clic. Ce n'est pas une comparaison de tout le registre : Microsoft ne publie pas de liste complète des valeurs par défaut.
- **Optimiser** : réglages de jeu de Windows, **HAGS** (carte dédiée : état, activer, désactiver), mode d'alimentation, cartes réseau, DNS chiffré européen (DNS4ALL, FDN, DNS4EU, Digitale Gesellschaft), SSD (ReTrim).
- **Personnalisation et divers** : démarrage rapide et hibernation, démarrage et diagnostic, doublons de photos (aperçus côte à côte), échelle d'affichage et protection OLED, catalogue de réglages Windows à cocher (Confidentialité, Interface et Explorateur, Mises à jour et sécurité).
- **Applications** : catalogue de logiciels (winget), mises à jour, inventaire, retrait des applications préinstallées.
- **Pilotes** : analyse de tous les appareils, comparée à ce que Windows Update propose pour ce matériel exact. Jamais un pilote plus ancien que celui en place, et le pilote fourni par Windows est gardé s'il est plus récent que celui du constructeur. Carte graphique : dernier pilote par l'outil officiel (NVIDIA, AMD, Intel). Appareils sans pilote : paquet chipset signé, jamais de pilote non signé. Point de restauration et sauvegarde avant, vérification de l'appareil et retrait de l'ancienne version après. Autres onglets : pilotes installés (anciennes versions), ajouter un pilote, appareils absents, sauvegardes.
- **Sauvegarde des fichiers** : deux modes. *Dossiers choisis* : dossiers personnels et favoris copiés vers un autre disque, seuls les fichiers nouveaux ou modifiés, rien n'est jamais supprimé dans la sauvegarde. *Miroir* : copie exacte du dossier utilisateur (hors AppData, OneDrive et dossiers système) ; un fichier supprimé du PC reste 30 jours dans `Miroir-Corbeille`, et un passage qui retirerait une grande partie du miroir est suspendu jusqu'à confirmation. Tâche planifiée quotidienne ou hebdomadaire, indépendante de la Toolbox.
- **Historique** : chaque action annulable de la Toolbox, avec son bouton « Annuler ».
- **Journal et points de restauration** : valeurs d'origine des réglages (annuler tout ou une catégorie) et points de restauration.

### Sécurité et réversibilité

- Avant chaque modification, la **valeur d'origine** (registre, service, tâche, DNS, carte réseau, plan d'alimentation…) est enregistrée dans `C:\BJMPC-Logs\Backup\` ; l'onglet *Restauration* l'annule.
- **Pilotes** : seuls des pilotes signés proposés par Windows Update pour le matériel exact sont installés automatiquement, après revérification des règles (jamais plus ancien, pilote de Windows gardé s'il est plus récent). Un point de restauration et une copie du pilote en place sont faits avant ; l'ancienne version n'est retirée que si l'appareil fonctionne avec la nouvelle. « Restaurer » retire le nouveau pilote puis remet l'ancien. Un pilote ajouté depuis un dossier doit avoir une signature valide et un INF qui déclare bien l'appareil.
- **Réparations automatiques** : les réparations rapides et sans risque sont cochées d'office ; les lourdes (DISM/SFC, CHKDSK, Windows Update) se cochent à la main et ne partent jamais seules.
- **Retour aux valeurs Windows 11** : compare le PC à un Windows 11 d'origine, tableau *valeur par défaut / valeur actuelle*, cases à cocher, point de restauration puis fichier `AvantDefauts_<PC>_<date>.json` pour tout annuler. Les stratégies posées par un autre outil ou un logiciel sont listées à part et jamais cochées d'office ; rien n'est touché sur un PC en domaine.
- Jamais de désactivation de Defender, du pare-feu ou de Windows Update.
- `C:\BJMPC-Logs\` (journaux, sauvegardes de pilotes) est réservé en écriture aux administrateurs dès le premier lancement.

### Limites connues

- **Sauvegarde des fichiers** : ce sont les fichiers personnels, pas Windows ni les logiciels ; une seule version de chaque fichier est gardée ; un fichier ouvert pendant la copie est repris la fois suivante ; les mots de passe des navigateurs ne sont pas copiés.
- **Réparation automatique** : 33 règles couvrent les erreurs courantes ; le reste est montré sans réparation inventée.
- **Pilotes** : seuls les pilotes que Windows Update propose sont installés automatiquement ; pour le reste (carte graphique, outils du fabricant), la Toolbox indique l'outil officiel.
- La suppression « forcée » de pilotes (DriverStore Explorer) n'est volontairement pas reprise.
- Les valeurs « par défaut de Windows 11 » peuvent varier selon l'édition et la version : comparez avant d'appliquer.

### Licence

BJMPC Toolbox est distribuée sous la licence [PolyForm Noncommercial 1.0.0](LICENSE.md) : vous pouvez l'utiliser, l'étudier et la modifier pour un usage non commercial. Toute utilisation commerciale (par exemple facturer des interventions faites avec l'outil, ou le revendre) demande l'accord de BJMPC Informatique.

### Retours

Ouvrez une *issue* en précisant la version de Windows, la version de l'outil (3.3.3) et, si possible, le journal de `C:\BJMPC-Logs\`.

---

## 🇬🇧 English

### What is it?

**BJMPC Toolbox** is a graphical toolbox to **diagnose, repair, back up, update and optimise Windows 11**. It is designed for a technician working on customers' PCs: everything is driven by **buttons, drop-downs and checkboxes** (nothing to type), and **every change is reversible**.

It is written in Windows PowerShell 5.1 (WPF UI) and needs no installation: launch it, work, close it.

### What's new in version 2

- **Simpler interface**: 6 sections instead of 14 pages, each with its own tabs.
- **Automatic repair**: the Toolbox reads the Event Viewer, explains each error in plain words and runs the matching repair when one exists. Live monitoring of new errors.
- **Automatic backup of the customer's files** to another disk, on demand or scheduled.
- **Outdated tweaks removed**: Nagle, MMCSS priorities, disabling SysMain, "useless" services, Win32PrioritySeparation, memory compression, disabling HVCI… They bring nothing measurable on today's Windows 11, or remove a protection.
- **Drivers reviewed in depth**: between two driver families for the same chip, the date decides (as Windows does), no longer the version number alone; a real rollback after an update.

### 3.3.3 test build

Use a disposable Windows VM only. Pester tests change system settings. In-app installation and NVMe switching are suspended. AI repairs require approval. Mirror trash is retained without automatic expiry. Check the deployed backup task separately before any use.

### What's new in version 3.3.2

- **AI assistant**: third "very light" model, **LFM3 1.7B** by Liquid AI (~1.1 GB), recommended automatically on PCs with under 8 GB of RAM or no usable GPU. LFM Open License 1.0 (free commercial use under $10M annual revenue).

### What's new in version 3.3

- **Local AI assistant** (new section): describe the problem; the assistant runs the Toolbox diagnostics, explains and proposes repairs. It can **only** call Toolbox actions (no free-form commands), asks before any change. Some tools use the Internet. llama.cpp engine + Qwen3.5 4B (~2.8 GB) or 9B (~5.7 GB), downloaded on request with SHA-256 check; then fully offline. Uses Ollama if already installed. Nothing keeps running once the Toolbox is closed.

### What's new in version 3.2.2

- **Repair > Repair Windows**: "Windows Search and SysMain missing" card. Diagnosis, then repair: Windows feature re-enabled, file recovered with SFC, service re-created with its original Windows 11 configuration if deleted, start verified. Restore point first.

### What's new in version 3.2.1

- **Drivers > Updates**: "Windows Update: older Intel drivers" card. Detects whether Windows Update offers Intel drivers older than the installed ones and hides only those (like wushowhide). Reversible.

### What's new in version 3.2

- **Home**: device identity card only (model, serial, board and BIOS, Windows and activation, CPU, RAM, GPU, disks, network, TPM / Secure Boot / BitLocker), "Copy card" button, and Toolbox update (checked at start-up, nothing downloaded without a click). No more recommended settings or score.
- **Optimisation & privacy** merged into one section; disk cleanup moved to Storage.
- **Repair > Troubleshooting & diagnostics**: quick health check, everyday fixes and all diagnostics.
- **DISM**: CheckHealth only; healthy = done; corruption reported = RestoreHealth directly (no ScanHealth).

### What's new in version 3.1.2

A review based on real-world usage logs:

- The **"Tick all" / "Untick all"** buttons (driver updates, absent devices, printers, Windows 11 defaults, duplicates) did nothing: fixed.
- **Live monitoring**: the automatic repair never started and its error repeated in a loop in the log: fixed.
- A **service that refuses to start** is no longer recorded as "repaired" nor offered again at every scan; it becomes an advice.
- **Native NVMe driver**: on a PC whose SSDs sit behind an Intel VMD or RAID controller, the refusal reason is now accurate (instead of "No NVMe SSD detected").

### What's new in version 3.1.1

- **NVIDIA**: the analysis offers to **disable NVIDIA Display Container LS** (NVIDIA App and games work without it; only the legacy Control Panel needs it). "Re-enable" restores the original start mode.

### What's new in version 3.1

- **NVIDIA** (Optimise > Gaming & power): analysis (driver, services, real NVDisplay.Container.exe writes over 20 s); targeted fix for the 621.14/621.24 bug that keeps rewriting nvlog.nvlgstg (up to 30 GB/h) by disabling only the nvtopps plugin; **on-demand mode**: NVIDIA services set to manual, started by "Open NVIDIA App" or "Open Control Panel", stopped afterwards. Everything is reversible.

### What's new in version 3.0

- **New layout**: a standalone **Privacy** section between Optimise and Customisation ("Telemetry, ads & AI" and "Firewall" tabs); a **Printers** section grouping the print queue, dead printers, the printing option and drivers; **Registry** is now part of Repair > Repair Windows.
- **Refined interface**: size adapted to the screen automatically (92 % on large screens, down to 76 % on small laptops, text always sharp), adjustable with Ctrl + wheel, Ctrl + / Ctrl − and Ctrl + 0, remembered; more compact menu and titles.

### What's new in version 2.9

- **Game and software telemetry** (Privacy > Firewall): finds crash reporters shipped inside each game or program (Unreal Engine, Unity, BugSplat, CrashRpt, Crashpad) in Steam, Epic, GOG, EA, Ubisoft, Xbox, Riot, Battle.net libraries and Program Files, blocked with the rest. Anti-cheat and launchers never touched.
- **Unknown programs**: 30-second watch of non-Windows programs connecting to the Internet, with publisher and signature; the ones you tick are cut off, removed in one click.

### What's new in version 2.8

- **Repair > Printer drivers: Microsoft or manufacturer**. Since July 2026 Windows installs network printers with Microsoft's universal IPP driver ("Windows Ready Print") and protected print mode refuses manufacturer drivers. Per-printer analysis (Microsoft or manufacturer driver, manufacturer driver already on the PC, protected mode state), then one-click switch: same queue (name, default printer, sharing), manufacturer driver on a classic TCP/IP port, backup first, exact one-click rollback. Reversible switch-off of protected print mode.

### What's new in version 2.7

- **Privacy > Firewall**: analysis (telemetry programs present, blocked or not, live connections, firewall off or replaced by an antivirus) then one-click outbound blocking of the DiagTrack service (only it, not all of svchost), CompatTelRunner, DeviceCensus, wsqmcons, aitstatic, error reporting, Office and NVIDIA telemetry agents. Rules grouped under "BJMPC Confidentialité", removed in one click or from the Journal. No IP lists: they break Windows Update and Defender.

### What's new in version 2.6.1

- **Native NVMe driver**: besides the original policies (blocked by Microsoft since March 2026), the Toolbox writes the activation to Windows' boot feature store (IDs 60786016 and 48433719, like ViVeTool, no external tool). The next boot is marked "pending": if it fails, Windows rolls back on its own. "Check" shows how many NVMe drives are still on the SCSI stack (disk.sys).

### What's new in version 2.6

- **Optimise > Storage** (replaces "Disk"): drive analysis (type, health, temperature, wear, TRIM, scheduled optimisation, NVMe driver), maintenance (TRIM NTFS/ReFS, scheduled optimisation, right method per drive type), USB, PCI Express, SATA and hard-disk power savings on AC only, each one reversible.
- **Native NVMe driver (nvmedisk)**, "Expert" card: offered only when every NVMe SSD uses Microsoft's standard driver; verified restore point, BitLocker suspended, targeted rollback.
- **Full audit, issues fixed**: search index rebuild (Windows 11 no longer uses Windows.edb), Windows Update reset without Windows 7 commands, Prefetch no longer emptied, current shader caches, cleanups done in the signed-in user's profile, self-update rolled back if copying fails, OneDrive removed with its real uninstall command, disabled startup items recognised, verified restore points, ReTrim on SSDs only, encrypted DNS falls back to IPv4 when IPv6 is off.

### What's new in version 2.5

- **Encrypted DNS: France and neighbouring countries** (Optimise > Network & DNS). Mullvad and Quad9 removed. Choose **DNS4ALL** (SIDN, Netherlands, recommended, FDN as backup), **FDN** (French non-profit), **DNS4EU** unfiltered or ad-blocking (European Union), **Digitale Gesellschaft** (Swiss non-profit). Cloudflare, AdGuard, Google and OpenDNS remain under "Other encrypted DNS".
- **Encryption actually on in Windows 11**: besides the DoH template, the Toolbox turns encryption on for each network adapter (`DohFlags`); otherwise Windows stays in plain text. "Back to original DNS" also removes it.
- Optional **strict mode**: never fall back to plain-text DNS.

### What's new in version 2.4

- **Telemetry brought as low as it goes**, checked against Microsoft's official list ("Manage connections from Windows operating system components to Microsoft services") and well-known tools (privacy.sexy, O&O ShutUp10++, WinUtil, Privacy Guides):
  - *Windows telemetry*: limited logs and dumps, application inventory (AppCompat), DiagTrack autologger off, device inventory and OneSettings tasks;
  - new *Background connections to Microsoft* setting (ticked by default): device images, on-demand fonts, maps, disk health model, KMS validation, OneDrive before sign-in, push-to-install, SMS sync, malware removal tool reports, online tips;
  - opt-in with known trade-offs: Defender sample submission, cross-device features (Phone Link, cloud clipboard), Find My Device, connectivity test (NCSI);
  - AI: Click to Do, Settings agent, Paint AI, Recall blocked by policy; Edge: Copilot page context, news feed, background mode, search suggestions; Office: telemetry level "none".
- Deliberately left out because they remove protection or break Windows: turning off Windows Update, root certificate updates, Defender cloud protection or SmartScreen, and blocking Microsoft addresses in the firewall or hosts file.
- On Windows Home and Pro, Microsoft turns the "off" policy into "Required"; stopping the DiagTrack service is what prevents the upload. Only Enterprise and Education honour "off".

### What's new in version 2.3

- **A single administrator prompt** when starting from `BJMPC-Toolbox.bat`.
- **Window fitted to the screen**: size limited to the work area, maximised on small screens; the title bar (minimise, maximise, close) always stays reachable.
- **New "Customisation & more" section**: Startup, Duplicate photos, Display & OLED, Privacy, Interface & Explorer, Updates & security. "Disk" (SSD) stays in Optimise.
- **Duplicate photos**: side-by-side previews per group, pages of 8 groups, one-click "Keep this one", double-click to open the photo.

### What's new in version 2.2

- **History**: everything that can be undone (Windows 11 defaults restore, drivers, printers, duplicate photos, settings) in one place, with an "Undo" button per line.
- **PDF service report** for the customer: what was done, the PC's state at the start and end of the visit (free space, boot time, startup programs, serious errors, battery, disks), remarks.
- **Settings applied to the right account**: per-user settings target the person signed in on screen, even when the Toolbox runs under another administrator account.
- **"Files & restore" section**: file backup, duplicate photos, history, journal and restore points.
- **Toolbox update from GitHub** (Home), with file checks and an archive of the current version.
- **Automatic tests on Windows** on every push (GitHub Actions, Pester, PSScriptAnalyzer).
- Version 2.1 remains available on the `archive/v2.1` branch.

The version-by-version detail is in [`LISEZMOI.txt`](LISEZMOI.txt) (French).

### ⚠️ Status: mature but experimental

- **Mature**: the tool is used in real-world conditions; each feature is checked (self-test, restore points, backups before changes, logs).
- **Experimental**: it changes the system (services, registry, drivers, policies). Windows keeps evolving, hardware setups are endless, and some features (driver search on the Windows Update, Windows 11 default values) rely on sources or values that can vary with the edition, build or time.
- **2.x features with little field time yet**: the scheduled backup task, updating then restoring a driver, and repairs launched from the Event Viewer were tested offline or in simulation, not yet on many PCs. Try them on a non-critical machine first.
- **Use it knowingly**: create a restore point (the tool does it for you before sensitive operations) and review the lists before clicking. No warranty is provided; you remain responsible for your machines.

### Getting started

1. Download the whole folder (the files belong together; do not separate them).
2. Double-click **`BJMPC-Toolbox.bat`**: the administrator prompt appears, then the window opens.
3. Optional: `Verif.bat` runs a **read-only self-test** (builds every page, checks every button); `Apercu.bat` previews the customer summary.

Requirements: Windows 11, administrator rights, Windows PowerShell 5.1 (built into Windows). Some features need Internet access (drivers, winget). The interface and messages are in French.

### Folder contents

| File | Purpose |
|---|---|
| `BJMPC-Toolbox.ps1` | The application (window) |
| `BJMPC-Evenements-Win11.ps1` | Event Viewer guided repair, live monitoring |
| `BJMPC-Sauvegarde-Win11.ps1` | Backup of the customer's files, on demand and scheduled |
| `BJMPC-Optimisation-Win11.ps1` | Gaming / network / disk / display engine (can be used alone in a console) |
| `BJMPC-Reglages-Win11.ps1` | Catalogue of Windows tweaks (privacy, interface, updates…) |
| `BJMPC-Maintenance-Win11.ps1` | Maintenance and repair engine (can be used alone in a console) |
| `BJMPC-Outils-Win11.ps1` | Diagnostics, troubleshooting, drivers, winget catalogue, cleanup, Windows defaults restore |
| `BJMPC-Toolbox.bat` | Launcher (asks for administrator elevation) |
| `Verif.bat` / `Apercu.bat` | Read-only self-test / customer summary preview |
| `tests/`, `.github/workflows/` | Automatic tests (Pester) run on Windows by GitHub Actions |
| `LICENSE.md` | PolyForm Noncommercial License 1.0.0 |

### The six sections

| Section | Tabs |
|---|---|
| **Home** | Overview · Customer summary |
| **Repair** | Automatic repair · Repair Windows · Cleanup & troubleshooting · Registry · Diagnostics |
| **Optimise** | Gaming & power · Network & DNS · Storage |
| **Privacy** | Telemetry, ads & AI · Firewall |
| **Customisation & more** | Startup · Duplicate photos · Display & OLED · Interface & Explorer · Updates & security |
| **Printers** | Blockages & clean-up · Drivers |
| **Software & drivers** | Applications · Drivers |
| **Files & restore** | File backup · History · Journal & restore points |

- **Home**: what is in order on this PC and where to act for the rest (recent backup, restore point, free space, disk health, recent crashes…). A "Recommended settings" button applies only what is safe everywhere. The *customer summary* tells the story of the visit in plain language.
- **Automatic repair**: each Event Viewer error is sorted into a family.
  - *To repair*: stopped services, DNS, clock, repeated Windows Update failures, damaged Windows files, disk errors, search index, Store, performance counters, graphics driver crashes.
  - *To look at*: hardware faults (WHEA, sudden shutdowns, overheating) and crashing third-party software, with what to check. No software can repair those.
  - *Unrecognised*: shown as they are, never "fixed" at random.
  - *Harmless*: well-known Windows noise (DCOM 10016…).
  - After a repair, the next scan tells whether the error came back. *Live monitoring* shows each new error within seconds.
- **Repair Windows / Cleanup & troubleshooting / Diagnostics**: DISM, SFC, CHKDSK, resets, quick fixes, cleanup, and read-only measurements (SMART disks, hardware errors, Wi-Fi, security audit, licence…). Also: dead network printers (TCP/IP, WSD, IPP), audio CD / DVD AutoPlay, and a **duplicate photo finder** that only groups photos whose content is identical (SHA-256 then byte by byte), never on size or date alone; optionally the same image with different metadata (pixels compared). Duplicates are moved to a `BJMPC-Doublons` folder, never deleted, and can be put back in one click.
- **Registry**: "Restore Windows 11 defaults" (reference: 24H2 to 26H2). Compares services, security and UAC, memory, priorities, network, telemetry and scheduled tasks with their original values, and detects any policy (*Policies* keys) set by a tweaking tool or a program. Differences are put back to the standard value whatever tool set them, with a restore point and one-click undo. This is not a whole-registry comparison: Microsoft does not publish a complete list of default values.
- **Optimise**: Windows gaming settings, **HAGS** (dedicated card: state, enable, disable), power mode, network adapters, European encrypted DNS (DNS4ALL, FDN, DNS4EU, Digitale Gesellschaft), SSD (ReTrim).
- **Customisation & more**: fast startup and hibernation, startup and diagnostics, duplicate photos (side-by-side previews), display scaling and OLED care, a catalogue of Windows tweaks to tick (Privacy, Interface & Explorer, Updates & security).
- **Applications**: software catalogue (winget), updates, inventory, removal of preinstalled apps.
- **Drivers**: every device is checked against what Windows Update offers for that exact hardware. Never a driver older than the installed one, and the Windows in-box driver is kept when it is newer than the vendor's. Graphics card: latest driver through the official vendor tool (NVIDIA, AMD, Intel). Devices without a driver: signed chipset package, never an unsigned driver. Restore point and backup before, device check and removal of the old version after. Other tabs: installed drivers (old versions), add a driver, absent devices, backups.
- **File backup**: two modes. *Chosen folders*: personal folders and bookmarks copied to another disk, only new or changed files, nothing is ever deleted from the backup. *Mirror*: exact copy of the user folder (except AppData, OneDrive and system folders); a file deleted from the PC is kept 30 days in `Miroir-Corbeille`, and a run that would remove a large part of the mirror is suspended until confirmed. Daily or weekly scheduled task, independent of the Toolbox.
- **History**: every undoable Toolbox action, with its "Undo" button.
- **Journal & restore points**: original values of settings (undo everything or one category) and restore points.

### Safety and reversibility

- Before every change, the **original value** (registry, service, task, DNS, network adapter, power plan…) is saved in `C:\BJMPC-Logs\Backup\`; the *Restore* tab undoes it.
- **Drivers**: only signed drivers offered by Windows Update for the exact hardware are installed automatically, after the rules are checked again (never older, Windows in-box driver kept when newer). A restore point and a copy of the installed driver are made first; the old version is removed only if the device works with the new one. "Restore" removes the new driver, then puts the old one back. A driver added from a folder must have a valid signature and an INF that declares the device.
- **Automatic repairs**: quick, risk-free repairs are ticked by default; heavy ones (DISM/SFC, CHKDSK, Windows Update) must be ticked by hand and never start on their own.
- **Windows 11 defaults restore**: compares the PC with a pristine Windows 11, shows a *default value / current value* table with checkboxes, creates a restore point and an `AvantDefauts_<PC>_<date>.json` file so everything can be undone. Policies set by another tool or program are listed separately and never ticked by default; nothing is touched on a domain-joined PC.
- Defender, the firewall and Windows Update are never disabled.
- `C:\BJMPC-Logs\` (logs, driver backups) becomes writable by administrators only on first launch.

### Known limitations

- **File backup**: personal files only, not Windows or installed software; a single version of each file is kept; a file open during the copy is picked up next time; browser passwords are not copied.
- **Automatic repair**: 33 rules cover common errors; the rest is shown without an invented fix.
- **Drivers**: only drivers offered by Windows Update are installed automatically; for the rest (graphics card, PC maker tools), the Toolbox points to the official tool.
- "Forced" driver deletion (as in DriverStore Explorer) is intentionally not implemented.
- "Windows 11 default" values may vary with the edition and build: compare before applying.

### Licence

BJMPC Toolbox is released under the [PolyForm Noncommercial License 1.0.0](LICENSE.md): you may use, study and modify it for noncommercial purposes. Any commercial use (for example billing for work done with the tool, or reselling it) requires permission from BJMPC Informatique.

### Feedback

Open an *issue* with your Windows version, the tool version (2.2) and, if possible, the log from `C:\BJMPC-Logs\`.
