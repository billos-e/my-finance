# Budgétisation dans Cashew et périmètre de My Finance

My Finance part de Cashew. Le premier chantier porte sur la planification par période et la comparaison entre le prévu et le réalisé. La saisie via MCP et l’analyse avancée font partie des évolutions envisagées.

Cette revue s’appuie sur le [code de Cashew au commit `9cfbe50`](https://github.com/jameskokoska/Cashew/tree/9cfbe50c16d95429891d44faf5f2c77a3abdb93b) et sur la [documentation publique des budgets](https://cashewapp.web.app/faq.html#budgets).

## Base du projet et suivi de Cashew

- My Finance sera développé dans un fork de [Cashew sur GitHub](https://github.com/jameskokoska/Cashew). Le projet publie déjà une application Android sur Google Play, utilisée aujourd’hui, et une application web installable (PWA). Le commit cité ci-dessus est celui de la revue de la budgétisation.
- Les modifications propres à My Finance seront modulaires pour faciliter l’intégration des changements de Cashew. Le dépôt d’origine sera suivi pour repérer les correctifs de sécurité et les fonctionnalités utiles à reprendre. Les changements retenus seront intégrés au fork par des pull requests.
- Les décisions de cadrage sont consignées au fil de la discussion dans cette note. Le [glossaire](../GLOSSARY.md) définit les termes de la budgétisation.

## Périmètre de la première version

- La première version vise un usage personnel. Une autre personne doit pouvoir récupérer le code, le compiler et le déployer avec sa propre configuration. Une publication publique est hors du périmètre actuel.
- Android est prioritaire pour l’usage quotidien. Le même projet doit permettre de produire un APK installable sur Android et de déployer une PWA. Le dépôt Cashew contient déjà les deux cibles. [Documentation de compilation Android](https://github.com/jameskokoska/Cashew#android-release), [sources Android](https://github.com/jameskokoska/Cashew/tree/main/budget/android), [sources web](https://github.com/jameskokoska/Cashew/tree/main/budget/web).
- Le tableau de bord personnalisable et les parcours de Cashew servent de base. Les changements d’interface porteront sur les besoins du nouveau modèle de budgétisation.
- La nouvelle planification prend en charge les périodes déjà proposées par Cashew, dont les cycles et plages non calendaires. L’utilisateur peut avoir plusieurs budgets simultanément. Chaque budget utilise ses propres périodes et montants prévus.
- My Finance reprend le mode de connexion et la synchronisation entre appareils de Cashew. La synchronisation couvre aussi les données du nouveau modèle de budgétisation. Les modalités de déploiement seront précisées à l’étape de mise en service.

## Sauvegardes et reprise depuis Cashew

- My Finance doit restaurer ses propres sauvegardes. L’import d’une sauvegarde Cashew sert au transfert initial vers une installation vide.
- L’import adapte les données au schéma My Finance et renseigne les nouveaux champs. Il conserve les libellés, qui restent modifiables, et les liens entre comptes, catégories et transactions. Les identifiants techniques peuvent être réattribués si les références sont adaptées.
- Les transactions historiques sont reprises. Les montants actuels des budgets Cashew servent de point de départ à partir de la période choisie. Pour une période antérieure dont le prévu d’origine est inconnu, l’import initialise une seule fois le prévu à partir du réalisé importé. Après l’import, l’ajout, la modification ou la suppression d’une transaction met uniquement à jour le réalisé. Seule une modification explicite du plan de la période change son prévu. Si mai est importé avec 80 000 francs de dépenses, son prévu initial est de 80 000 francs. L’ajout ultérieur d’une dépense de 5 000 francs datée de mai porte le réalisé à 85 000 francs et l’écart à 5 000 francs au-dessus du prévu.

## Fonctionnement de Cashew

### Un budget récurrent définit plusieurs plages de dates

Cashew stocke un montant global, des dates, une fréquence et des filtres sur une même fiche de budget. `getBudgetDate` détermine la plage à afficher à partir de cette fiche et d’une date de référence. La fréquence peut être quotidienne, hebdomadaire, mensuelle ou annuelle. Un budget personnalisé correspond à une plage datée unique. [Tables des budgets](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/database/tables.dart#L423-L470), [calcul des périodes](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/functions.dart#L575-L682).

### Une limite de catégorie s’applique au budget entier

Une limite est rattachée à une catégorie ou sous-catégorie et à un budget. Elle peut représenter un montant fixe ou un pourcentage du montant global selon le mode du budget. La table contient une date de modification, mais aucune période d’application. Dans l’éditeur, saisir zéro retire la limite existante. Une catégorie peut donc apparaître dans les dépenses même sans limite configurée. [Table des limites](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/database/tables.dart#L376-L390), [éditeur des limites](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/widgets/categoryLimits.dart#L639-L674), [guide des catégories](https://cashewapp.web.app/faq.html#budgets).

### L’historique recalcule les périodes à partir de la fiche courante

L’écran d’historique charge le budget par identifiant, reconstruit ses plages et agrège les transactions payées de chaque plage. Il réutilise le montant, les filtres et la configuration courants. Une modification du montant change donc la comparaison pour les anciennes périodes. Une modification des filtres peut aussi changer les transactions comptabilisées dans ces périodes. [Chargement de l’historique](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/pages/pastBudgetsPage.dart#L39-L140), [comparaison du réalisé au montant prévu](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/pages/pastBudgetsPage.dart#L959-L1051), [explication du mainteneur](https://github.com/jameskokoska/Cashew/issues/335).

Cashew recommande de dupliquer des budgets à dates fixes pour faire varier les montants indépendamment. La duplication crée une nouvelle fiche et copie ses limites. Chaque copie se consulte comme un budget distinct. Dans le calcul du budget récurrent examiné, le reste est calculé à partir du montant de la fiche et des transactions de la période affichée. Le solde de la période précédente n’entre pas dans ce calcul. [FAQ sur les montants par période](https://cashewapp.web.app/faq.html#budget-period-amounts), [duplication](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/pages/editBudgetPage.dart#L759-L800), [calcul du reste](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/pages/pastBudgetsPage.dart#L1034-L1064).

### Les transactions et les budgets suivent des flux distincts

Un budget peut inclure automatiquement les transactions qui correspondent à ses filtres ou ne retenir que les transactions ajoutées explicitement. Dans la requête par catégorie, la plage de dates filtre les transactions et la limite est chargée via l’identifiant du budget. La synchronisation traite les budgets et les limites comme des enregistrements distincts. [Guide des types de budget](https://cashewapp.web.app/faq.html#budgets), [agrégation par catégorie](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/database/tables.dart#L6545-L6665), [synchronisation](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/struct/syncClient.dart#L387-L415).

## Décisions fonctionnelles confirmées pour My Finance

- Une catégorie peut avoir une allocation récurrente ou ponctuelle. Modifier le transport pour janvier uniquement laisse février reprendre son montant récurrent. Prévoir 10 000 francs pour les vêtements en janvier uniquement laisse février sans allocation pour cette catégorie, sauf si une allocation récurrente est définie. Un changement durable prend effet à partir de la période choisie.
- Une période future peut être préparée à l’avance. Une allocation ponctuelle garde la priorité sur l’allocation récurrente applicable, même si cette dernière change après la saisie de l’exception. Retirer l’allocation ponctuelle rétablit le montant récurrent de la période. Un changement durable saisi à partir de la période qui porte l'exception remplace cette exception ; les exceptions des périodes suivantes restent en place. Par exemple, si le transport est fixé ponctuellement à 30 000 francs en juin et que le montant récurrent passe à 25 000 à partir de mai, juin garde 30 000 et mai et juillet utilisent 25 000.
- Le montant global est fixé explicitement. Il peut être modifié pour une seule période ou à partir d’une période choisie. Les règles de priorité des allocations s'appliquent aussi au montant global. L’application compare la somme des allocations au montant global de la période et indique le montant encore à répartir ou l’excédent d’allocations. Par exemple, 110 000 francs d’allocations pour un budget de 100 000 donnent un excédent de 10 000 francs.
- Une allocation en pourcentage se calcule sur le montant global de la période consultée. Si le montant global de juin passe de 100 000 à 120 000 francs, une allocation de 20 % passe de 20 000 à 24 000 francs pour juin.
- Les dépenses d’une catégorie incluse dans le budget figurent dans le réalisé global même si la catégorie n’a aucune allocation. Une allocation explicite à zéro peut remplacer le montant récurrent pour la période. Une dépense de 3 000 francs représente alors un dépassement de 3 000 francs pour cette catégorie.
- Chaque catégorie garde son écart entre prévu et réalisé. Au total, les écarts se compensent par addition. Une catégorie à 2 000 francs au-dessus de son prévu et une autre à 5 000 francs en dessous donnent, ensemble, un réalisé à 3 000 francs sous leur prévu cumulé. L’utilisateur peut réallouer des montants en éditant le plan de la période.
- L’historique compare le réalisé au plan en vigueur à la fin de la période, avec la possibilité de corriger le montant global ou une allocation en ouvrant cette période. Cette correction s’applique uniquement à la période ouverte. Si l’allocation nourriture passe de 10 000 à 12 000 francs en cours de mois et que 11 000 sont dépensés, l’historique affiche 11 000 sur 12 000, sauf correction ultérieure. Le réalisé continue à suivre la date de la transaction. La programmation des transactions récurrentes reste celle de Cashew.
- Le report budgétaire entre périodes est écarté. Les transactions alimentent déjà le solde des comptes. Chaque période démarre avec ses propres montants prévus et l’utilisateur peut ajuster les allocations d’une période s’il souhaite tenir compte d’un écart antérieur.

## Points du code concernés par la planification par période

Le calcul des cycles de Cashew peut servir à retrouver la période désignée par une date, y compris à l’avance. Les lectures du budget actif, de l’historique et des limites de catégories doivent pouvoir obtenir les montants applicables à la période consultée. Le graphique d’historique reçoit aujourd’hui un seul montant de référence pour toutes les périodes qu’il affiche. L’éditeur de Cashew supprime une limite à la saisie de zéro. My Finance doit pouvoir représenter un zéro explicite pour neutraliser une allocation récurrente sur une période. [Calcul des cycles](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/functions.dart#L575-L682), [graphique de l’historique](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/pages/pastBudgetsPage.dart#L470-L489), [éditeur des limites](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/widgets/categoryLimits.dart#L639-L674).

## Exemple tiré du classeur historique

Dans les feuilles vérifiées de `Finance 2024.xlsx`, la colonne « Restes » soustrait du « Solde » les « Dépenses » et la valeur saisie dans « Remboursement ». Cette colonne intervient dans le calcul de la ligne du classeur. L’exemple explique le besoin initial d’ajuster le reste disponible.

## Évolutions envisagées après la budgétisation

- Saisir et catégoriser des transactions depuis les assistants déjà utilisés, via MCP. Cashew documente déjà des liens d’ajout de transaction sur Android, iOS et le Web, un échange avec Google Sheets et des intégrations Gemini et Apple Intelligence. Le code des liens permet d’ouvrir un formulaire prérempli ou de créer une transaction à partir de paramètres. [Guide de l’automatisation](https://cashewapp.web.app/faq.html#automation), [traitement des liens](https://github.com/jameskokoska/Cashew/blob/9cfbe50c16d95429891d44faf5f2c77a3abdb93b/budget/lib/widgets/util/appLinks.dart#L127-L248).
- Composer des tableaux de bord, des tableaux croisés et des graphiques à partir des données de l’application, avec configuration manuelle ou assistée par IA. L’analyse prédictive fait partie des possibilités évoquées.
