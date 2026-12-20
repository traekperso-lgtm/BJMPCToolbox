# BJMPC Toolbox 3.4.0 · Revue d’atelier

**Version expérimentale pour VM Windows 11 isolée.** La comparaison porte sur les sources, les contrôles isolés et les essais automatisés. Elle ne démontre ni gain de performance généralisé ni compatibilité avec tous les postes.

## Retrouver les versions antérieures

| Version | Branche de sauvegarde du 20 décembre 2026 | Commit |
|---|---|---|
| 3.3.2 publiée | archive/3.3.2-20261220 | 53695e62b25c9a9c6e21a8f15194387a276184b0 |
| 3.3.3 de test | archive/3.3.3-test-20261220 | 572c7426e75565103b187bb40f873f127f8d66ba |

Ces deux références conservent les sources sur le même dépôt. Pour revenir au programme antérieur, extraire le commit dans un autre dossier ou reprendre le paquet d’origine. Conserver séparément les journaux, les sauvegardes client et la configuration des tâches planifiées. Changer de version ne défait pas les modifications Windows. Restaurer l’instantané de VM après essai.

## Parcours et limites

- **Accueil** — Ctrl + K, un symptôme, puis Entrée. Les mots-clés sont interprétés localement. Un résultat ambigu invite à préciser. Les boutons restent disponibles pour éviter la saisie.
- **Son, impression, recherche** — seule une instance arrêtée en mode automatique est éligible. L’utilisateur confirme le démarrage. Le moteur relit le service, refuse un changement d’état et vérifie le démarrage. Un service en marche ne garantit pas la résolution. Un démarrage automatique différé peut être normal au démarrage du poste. Attention aux documents en attente.
- **Sept autres thèmes** — orientation vers une page et un conseil. Ouvrir les erreurs lance une lecture du journal. Les autres réparations se décident dans les pages métier.
- **IA locale facultative** — 15 diagnostics et 14 actions à commandes fixes. Une lecture terminée sans alerte avec résultat précède une proposition. Dix actions exigent une famille de diagnostic précise. Contrôler que le résultat justifie l’action reste indispensable. Ni suppression de fichiers ou de travaux d’impression, ni remise à zéro réseau ou de tous les services, ni mise à jour générale des applications, ni masquage de pilotes Intel par le modèle.
- **Erreurs Windows** — surveillance passive. Aucun correctif présélectionné. Refaire le test à l’origine du signalement. Une erreur historique ne prouve pas une panne actuelle.
- **Interface** — contraste des légendes renforcé, couleurs de statut conservées, titres et étiquettes adaptables, focus clavier et noms accessibles. Les listes complexes et le narrateur restent à vérifier manuellement.

## Changements transversaux

| Domaine | Décision et motif | Vérification terrain |
|---|---|---|
| Réparation groupée | La séquence se limite à DISM, SFC et CHKDSK. Les services et le nettoyage restent séparés. Le profil global recommandé a été retiré du menu console. | Vérifier les codes de retour et les journaux puis reproduire le symptôme. |
| Windows Update | Conserver les copies et les transferts BITS. Tenter de rétablir les dossiers en cas d’échec et relancer les services initialement actifs. | Observer les services et relancer une recherche. Prévoir la place des copies et une purge manuelle décidée séparément. |
| Réseau | Limiter la remise à zéro à Winsock et TCP/IP. Retirer netcfg, purge ARP, NetBIOS, modifications du pare-feu et du proxy de cette séquence. | En dernier recours, en local. Inventorier IP fixes, VPN et DNS avant toute tentative. |
| Énergie et jeux | Conserver les paramètres périphériques du plan copié. Retirer le bouton USB du stockage. HAGS et optimisation immédiate des lecteurs décochés. | Comparer consommation, latences et autonomie sur la machine cible. Revenir au plan initial sans bénéfice reproductible. Les anciens profils existants ne sont pas migrés. |
| Nettoyage rapide | Fichiers .tmp créés et modifiés depuis plus de sept jours, racine du dossier Temp Windows uniquement, sans lien ni récursion. | Sur VM, vérifier qu’un fichier récent, un lien, un sous-dossier et les rapports restent intacts. Le nettoyage de disque Windows et les caches navigateurs restent des outils séparés. |
| Restauration et pilotes | Aucun écart Windows, candidat pilote ou logiciel à désinstaller sélectionné par défaut. | Contrôler les politiques de domaine, l’identité du matériel et la disponibilité d’un retour arrière. |
| Sauvegarde | Reprise des contrôles de la 3.3.3 sur identité du support, succès de copie, reprise et miroir. | Exercer une restauration réelle sur support distinct. Vérifier séparément les anciennes tâches planifiées. |
| Photos, imprimantes, résumé | Aucun droit à supprimer par le guide. Rapport et outils avancés conservés. | Contrôler métadonnées, récupération des doublons, sauvegarde PrintBRM et confidentialité des exports avant remise. |
| Déploiement | Installation intégrée des mises à jour toujours suspendue. Distribution de test distincte. | Vérifier les signatures et la provenance avant déploiement. Aucun certificat à installer pour tester une archive non signée. |

## Décisions sur les 80 options du catalogue initial

Le statut « Sur demande » signifie que le réglage reste disponible sans présélection. « Prudence » exige une analyse des dépendances du poste. Aucun changement de cette liste ne s’applique au lancement. Les réglages retirés ne sont pas annulés sur une installation existante.

| Identifiant | Option | Décision |
|---|---|---|
| `tel_win` | Télémétrie Windows au niveau minimal | Prudence |
| `tel_wer` | Rapports d'erreurs : ne plus les envoyer à Microsoft | Prudence |
| `tel_activity` | Historique d'activité et suivi des applications lancées | Prudence |
| `tel_feedback` | Demandes d'avis Windows (Feedback) | Prudence |
| `tel_input` | Saisie et écriture manuscrite : aucune collecte | Prudence |
| `tel_media` | Windows Media : DRM en ligne et métadonnées | Prudence |
| `tel_netcomm` | Connexions de fond de Windows vers Microsoft | Prudence |
| `tel_samples` | Defender : ne plus envoyer de fichiers à Microsoft | Retiré · Préserver les choix de protection Defender et ses notifications. |
| `tel_cdp` | Partage entre appareils : Mobile connecté, presse-papiers dans le cloud, reprise d'activité | Prudence |
| `tel_findmy` | Localiser mon appareil désactivé | Prudence |
| `tel_ncsi` | Test de connexion Internet de Windows (msftconnecttest.com) | Retiré · Éviter les faux états hors ligne et les difficultés de portail captif. |
| `tel_speech` | Reconnaissance vocale en ligne | Prudence |
| `ads_all` | Publicités ciblées, contenus sponsorisés et applications suggérées | Sur demande |
| `ads_spotlight` | Windows à la une (Spotlight) : images et astuces de l'écran de verrouillage | Prudence |
| `search_web` | Recherche Windows : sans Bing, sans cloud | Sur demande |
| `ai_copilot` | Copilot : masquer le bouton et appliquer la stratégie | Sur demande |
| `ai_recall` | Recall et analyse des données par l'IA | Sur demande |
| `ai_clicktodo` | Click to Do, agent des Paramètres et IA de Paint | Sur demande |
| `ai_notepad` | Bloc-notes : fonctions IA (Réécrire) | Sur demande |
| `app_edge` | Edge : retirer les fonctions superflues (stratégies) | Sur demande |
| `app_brave` | Brave : retirer Rewards, Wallet, Chat IA et télémétrie | Sur demande |
| `app_office` | Microsoft Office : télémétrie | Sur demande |
| `app_nvidia` | NVIDIA : télémétrie | Sur demande |
| `app_vs` | Visual Studio : télémétrie et retours | Sur demande |
| `app_ccleaner` | CCleaner : surveillance et télémétrie | Sur demande |
| `app_dev` | PowerShell et .NET : télémétrie désactivée | Sur demande |
| `perm_location` | Localisation | Prudence |
| `perm_camera` | Caméra | Prudence |
| `perm_mic` | Microphone | Prudence |
| `perm_files` | Documents, images, vidéos et système de fichiers | Prudence |
| `perm_account` | Informations de compte | Prudence |
| `perm_contacts` | Contacts | Prudence |
| `perm_calendar` | Calendrier | Prudence |
| `perm_calls` | Historique des appels | Prudence |
| `perm_messages` | Messagerie (SMS/MMS) | Prudence |
| `perm_email` | Courrier électronique | Prudence |
| `perm_tasks` | Tâches | Prudence |
| `perm_notif` | Accès aux notifications | Prudence |
| `perm_diag` | Diagnostics des applications | Prudence |
| `perm_motion` | Mouvement et activité | Prudence |
| `perm_radio` | Radios (Bluetooth, Wi-Fi) | Prudence |
| `perm_capture` | Captures d'écran sans bordure et enregistrements programmatiques | Prudence |
| `perm_ai` | Modèles d'IA du système | Prudence |
| `perm_voice` | Activation vocale des applications | Prudence |
| `perm_trusted` | Appareils de confiance | Prudence |
| `perm_phone` | Téléphone (stratégie) | Prudence |
| `ui_endtask` | Terminer la tâche dans le menu de la barre des tâches | Sur demande |
| `ui_classic` | Menu contextuel classique (clic droit complet) | Sur demande |
| `ui_hidden` | Afficher les fichiers cachés | Sur demande |
| `ui_fileext` | Afficher les extensions de fichiers | Sur demande |
| `ui_startdelay` | Applications de démarrage sans délai artificiel | Sur demande |
| `ui_homegallery` | Retirer Accueil et Galerie du volet de navigation | Sur demande |
| `ui_recent` | Masquer les applications récemment ajoutées du menu Démarrer | Sur demande |
| `ui_snap` | Désactiver le menu d'ancrage au survol du bouton Agrandir | Sur demande |
| `ui_left` | Icônes de la barre des tâches alignées à gauche | Sur demande |
| `ui_widgets` | Widgets et fil d'actualités désactivés | Sur demande |
| `ui_taskview` | Masquer le bouton Vue des tâches | Sur demande |
| `ui_transp` | Désactiver les effets de transparence | Sur demande |
| `ui_delay` | Menus et infobulles instantanés | Sur demande |
| `ui_sticky` | Touches rémanentes : plus de fenêtre au 5e appui sur Maj | Sur demande |
| `ui_numlock` | Pavé numérique activé à l'ouverture de session | Sur demande |
| `ui_bsod` | Écran bleu détaillé | Sur demande |
| `ui_verbose` | Messages détaillés à l'ouverture et à la fermeture de session | Sur demande |
| `ui_gamebar` | Désactiver complètement la barre de jeu Xbox et la capture (stratégie) | Prudence |
| `ui_notif` | Désactiver le centre de notifications | Prudence |
| `ui_utc` | Horloge matérielle en UTC (double démarrage avec Linux) | Prudence |
| `upd_defer` | Reporter les mises à jour de fonctionnalités d'un an | Prudence |
| `upd_do` | Optimisation de la distribution : pas de partage entre PC | Prudence |
| `upd_drivers` | Ne pas installer de pilotes via Windows Update | Prudence |
| `upd_store` | Mises à jour automatiques du Microsoft Store désactivées | Retiré · Éviter de laisser les applications sans mises à jour automatiques. |
| `upd_pause` | Prolonger la durée maximale de suspension à 20 ans | Retiré · Suspension autorisée jusqu’à vingt ans, incompatible avec un cycle de maintenance suivi. |
| `sec_defender` | Defender : limiter l'analyse à 25 % du processeur | Prudence |
| `sec_lockcam` | Caméra de l'écran de verrouillage désactivée | Prudence |
| `sec_wpbt` | Empêcher le BIOS d'installer des logiciels dans Windows (WPBT) | Prudence |
| `sec_bitlocker` | Empêcher le chiffrement automatique de l'appareil | Retiré · Ne pas empêcher le chiffrement automatique depuis un outil généraliste. |
| `sec_sync` | Synchronisation des paramètres Windows avec le compte Microsoft désactivée | Prudence |
| `sec_ipv4` | Préférer IPv4 à IPv6 | Prudence |
| `feat_fax` | Télécopie et numérisation Windows | Prudence |
| `feat_wmp` | Windows Media Player (version héritée) | Prudence |
| `imp_defaut` | Ne plus laisser Windows choisir l'imprimante par défaut | Sur demande |

## Recette avant toute diffusion

1. Sur une VM jetable avec instantané, lancer les contrôles isolés puis Verif.bat. Pour Pester utiliser exclusivement la machine jetable. Certains tests modifient réellement le système de test.
2. Essayer à 1 366 × 768 et à 1 920 × 1 080, avec mise à l’échelle de 100 à 150 %, Tab, Maj + Tab, Entrée et lecteur d’écran. Vérifier les libellés, les alertes et les barres de défilement.
3. Essayer « plus de son », une demande ambiguë et un texte inconnu. Vérifier le refus puis l’autorisation. Contrôler le cas d’un service désactivé, déjà actif ou modifié entre les deux étapes.
4. Essayer le modèle facultatif hors ligne après installation. Exiger un diagnostic et refuser une action. Vérifier qu’aucune opération différée ne part après arrêt.
5. Contrôler séparément le réseau, les pilotes, la sauvegarde et le rétablissement après échec. Conserver un jeu de fichiers factices et vérifier les empreintes après restauration. Restaurer la VM. Consigner build, matériel, résultat et limites.

## Références techniques

- [Microsoft · suspension sélective USB](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/usb-selective-suspend)
- [Microsoft · réinitialisation réseau en dernier recours](https://support.microsoft.com/en-gb/windows/experience/connectivity-networking/fix-wi-fi-connection-issues-in-windows)
- [Microsoft · état de connectivité et portails captifs](https://learn.microsoft.com/en-us/troubleshoot/windows-client/networking/internet-explorer-edge-open-connect-corporate-public-network)
- [Microsoft · Defender et envoi des échantillons](https://learn.microsoft.com/en-gb/defender-endpoint/cloud-protection-microsoft-antivirus-sample-submission)
- [Microsoft · chiffrement de l’appareil](https://learn.microsoft.com/en-us/windows/security/operating-system-security/data-protection/bitlocker/)
