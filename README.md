# Fandomaster Raid Simulator

Simulateur de placement Flutter inspiré du Raid Infini de Fandom Master. Il fonctionne hors ligne et conserve localement la collection et les équipes.

## Démarrage

Depuis le dossier du projet avec Flutter 3.41 et Dart 3.11 ou plus récents :

```sh
flutter pub get
flutter run
```

Utilisez `flutter run -d macos` sur macOS 12 ou plus récent. Pour compiler la version Web avec des ressources locales, utilisez `flutter build web --no-web-resources-cdn`.

## Versions Windows et macOS

Le workflow GitHub Actions **Versions ordinateur** peut être lancé manuellement ou lors de la création d'une étiquette `v*`. Il compile les deux versions et fournit leurs archives ZIP dans les artefacts du workflow. Ces artefacts ne constituent pas une publication publique automatique.

Pour compiler localement, lancez `flutter build windows --release` sur Windows avec Visual Studio et les outils de développement C++ installés, ou `flutter build macos --release` sur macOS avec Xcode. Sous Windows, distribuez tout le contenu de `build/windows/x64/runner/Release`, et non le seul fichier EXE. Sous macOS, distribuez l'application située dans `build/macos/Build/Products/Release` en conservant son ensemble `.app`.

Ces versions ne sont pas signées ni, pour macOS, notariées : Windows ou macOS peuvent avertir les utilisateurs lors de leur ouverture. Les données restent locales à chaque appareil ; utilisez l'export et l'import JSON pour transférer votre collection et vos équipes.

## APK Android

Avec Flutter et le SDK Android installés, lancez `./build_apk.sh`. Comme pour Otagami, le script récupère les dépendances, compile en mode release et copie `FandomasterRaidSimulator.apk` à la racine du projet. La compilation utilise la clé de débogage configurée dans le projet.

## Règles communes de combat

Un coup de base inflige 30 % de l’ATK du combattant avant la défense et les effets. Le coefficient s’applique aux alliés et aux ennemis, ainsi qu’aux dégâts dérivés d’un coup comme la zone. Un effet libellé en pourcentage de la statistique d’ATK conserve cette statistique comme base.

Dans **Collection**, les PV max peuvent être saisis pour chaque carte. Un champ vide utilise l’ATK de la carte. Le simulateur de placement et la recherche prennent par défaut une ATK ennemie égale à 125 % de l’ATK moyenne des cartes de référence pour représenter un adversaire de rareté supérieure. Les moteurs de raid avancés utilisent 105 % et reprennent cette ATK pour les PV ennemis par défaut. Les profils personnalisés peuvent fixer les deux valeurs.

## Simulateur de placement

1. Choisissez une équipe enregistrée ou **Équipe libre**. Maintenez la poignée d’une carte puis faites-la glisser pour modifier l’ordre de passage. Touchez un emplacement pour ajouter ou remplacer une carte dans la simulation. Les variantes durent le temps de la session. Choisissez ensuite la carte à déplacer. L’ordre relatif des autres cartes est conservé.
2. À chaque changement d’équipe, les curseurs affichent les attaques moyennes estimées pour l’ordre actuel. L’estimation de survie est recalculée pour chaque ordre comparé. Vous pouvez ajuster le nombre d’attaques d’une carte pour le fixer dans tous les ordres de l’équipe sélectionnée. Une carte qui se transforme dispose aussi d’un curseur indiquant la part d’attaques après transformation.
3. Comparez les cinq placements de cette carte ou suivez l’ordre recommandé pour toute l’équipe. La recommandation compare les 120 permutations des cinq cartes face au même adversaire. En cas d’égalité, l’ordre actuel est préféré quand il fait partie des meilleures options.

Les barres distinguent les dégâts de base, les bonus personnels, la zone et les bonus collectifs. Le placement applique la défense adverse à chaque frappe et utilise les réglages du profil pour les critiques de zone et les bonus d’ATK multiplicatifs. Le modèle de zone part du nombre d’ennemis du profil et suppose une cible de moins à chaque position. Avec cinq ennemis, Toshiro inflige 20 % de ses dégâts à chacune des quatre cibles secondaires lorsqu’il ouvre le combat. Une aura active depuis la réserve s’applique pendant les attaques des cartes qui précèdent son porteur et pendant celles de son porteur. Le nombre de cibles par position est une approximation du simulateur. La survie influe sur les valeurs proposées pour les curseurs. Le placement estime les dégâts de brûlure pendant les tours du porteur et les affiche parmi les bonus personnels. Les attaques à plusieurs frappes lancent un jet par frappe pour le gel et la brûlure.


Les paliers de synergie utilisent le même barème pour chaque univers. Par défaut, 2 cartes du même univers donnent +1 % d’ATK, 3 donnent +3 %, 4 donnent +5 % et 5 donnent +8 %. Seul le palier le plus élevé s’applique. Les anciennes sauvegardes reprennent les réglages Bleach pour les paliers qui différaient selon l’univers.

**Collection** permet d’éditer les cartes et leurs capacités. **Équipes** permet de modifier l’ordre de départ et les synergies. L’icône **Sauvegarde locale** ouvre les commandes d’import et d’export JSON.

## Catalogue de capacités

Dans une fiche, sélectionne **Ajouter une capacité**, puis le type de capacité. Les 57 intitulés des captures sont disponibles pour les cartes, les objets et les lieux. Le formulaire de **Coup critique** limite les chances à 35 % et le multiplicateur à 1–3. **Transformation** expose un seuil de PV jusqu’à 90 % et trois puissances plafonnées à 40 %, 60 % et 30 %. Le simulateur interprète ces valeurs comme soin, gain d’ATK et réduction des dégâts, dans cet ordre.

Le catalogue propose 22 modèles à renseigner, appuyés sur les effets déjà implémentés dans le moteur. Le **Vol de vie** rend au lanceur une part des dégâts qu’il inflige, avec 17,5 % proposés et 35 % au maximum. Le soin se calcule sur les PV effectivement retirés aux adversaires et respecte les PV max du lanceur. Les types affichés à configurer peuvent être ajoutés à la fiche, puis recevoir des effets via **Configuration avancée**. Une capacité sans effet reste inactive dans le calcul. Les capacités créées avant le catalogue restent éditables dans le formulaire avancé.

### Synchroniser depuis Google Sheets

1. Ouvre le [mode d’emploi dans Google Sheets](https://docs.google.com/spreadsheets/d/1ardRqVrW-XyQC2Kc16rYvyM7fk03cH9uQCR0hWtKOuo/edit?gid=11) et modifie les onglets **Capacités · Saisie**, **Champs · Saisie** ou **Effets · Saisie**. L’onglet **Export APK** se met à jour automatiquement. L’application le récupère tant que la feuille est accessible à toute personne disposant du lien.
2. Dans l’application, ouvre **Sauvegarde locale → Catalogue de capacités** et touche **Synchroniser le catalogue**. Pour la feuille configurée par défaut, laisse le lien CSV vide. Le catalogue s’actualise aussi au lancement. Si la récupération échoue, le dernier catalogue valide reste disponible hors ligne.

Si le partage par lien de la feuille est désactivé, tu peux publier uniquement l’onglet **Export APK** au format CSV via **Fichier → Partager → Publier sur le Web**. Laisse la republication automatique active et colle le lien généré dans l’application. Cette publication rend les données de l’onglet accessibles en lecture sur le Web.

La mise à jour concerne les modèles dans l’éditeur. Les fiches gardent les capacités déjà enregistrées. Pour appliquer un modèle modifié à une fiche, ouvre sa capacité et enregistre-la de nouveau. Si un modèle disparaît de la feuille, les fiches qui l’utilisent restent éditables via le formulaire avancé.

### Modifier le catalogue

Le mode d’emploi de la feuille explique les trois étapes et donne un exemple avec **Coup critique**. Les menus déroulants proposent les valeurs prises en charge. Le bouton **+** au-dessus des colonnes ouvre les options avancées.

| Onglet | Rôle |
| --- | --- |
| Capacités · Saisie | Une ligne par capacité. Choisis un identifiant unique et durable, par exemple `shieldPlus`, puis indique le nom et le déclencheur. |
| Champs · Saisie | Une ligne par champ de saisie. Choisis l’identifiant de la capacité, donne une clé au champ, puis renseigne le libellé et les limites. Le minimum et le maximum valent 0 et 100 si les cellules sont vides. La valeur initiale préremplit le formulaire. La valeur par défaut s’applique si la saisie est vide. |
| Effets · Saisie | Une ligne par effet. Choisis l’identifiant de la capacité. Les effets d’une capacité s’exécutent dans l’ordre des lignes. Une capacité sans effet associé reste à configurer. |

Dans les paramètres du moteur, `$power` reprend le nombre saisi dans le champ `power` et `$power%` le divise par 100. Ainsi, une saisie de `25` liée à `$power%` donne `0,25`. Une constante peut aussi être saisie sous la forme `25%` ou `0,25`. Pour le minimum, le maximum et les valeurs initiales des champs affichés en pourcentage, saisis directement des nombres comme `25`. Les colonnes booléennes acceptent `oui` et `non`.

Reprends les codes des lignes existantes pour créer des variantes. Les codes de déclencheur, d’effet, de cible et de base correspondent aux énumérations `Trigger`, `Kind`, `Target` et `Basis` dans `lib/domain/models.dart`. Une nouvelle capacité peut combiner ces effets. Un effet inédit doit être ajouté au moteur de simulation. Une erreur dans la feuille est signalée avec la ligne et la colonne concernées lorsque c’est possible.

## Objets et lieux

**Collection** regroupe les onglets **Personnages**, **Objets** et **Lieux**. Les deux derniers utilisent le même éditeur de capacités que les personnages.

Dans **Équipes → Modifier l’équipe**, touche une carte pour lui attribuer un objet. Cette attribution appartient à la composition, suit le personnage si tu le déplaces et se retire quand le personnage quitte l’équipe. Dans **Simulation**, l’icône de sac d’une carte permet de tester un autre objet pour la session. Les équipements des anciennes fiches sont repris dans les équipes enregistrées qui contiennent ces cartes.

Un lieu s’enregistre dans **Équipes → Modifier l’équipe**. Tu peux aussi en tester un autre dans **Simulation**. Chaque carte reçoit les capacités du lieu. Par exemple, une **Aura au combat** avec un **Bonus d’ATK** de 0,10 et la cible **Lanceur** donne +10 % d’ATK à chaque personnage.

Dans la fiche d’un lieu, les champs **Bonus d’ATK**, **Bonus de PV max** et **Univers des bonus du lieu** permettent d’ajouter des bonus positifs ou nuls. Ils s’appliquent uniquement aux personnages de l’univers choisi. Les capacités du lieu restent configurables séparément et un lieu peut être enregistré avec seulement des bonus de statistiques.

Dans **Collection → Objets**, coche **Possédé** pour rendre un objet disponible à la recherche. Elle compare les porteurs possibles, avec au plus un objet par carte et un exemplaire de chaque objet dans l’équipe. Elle tient compte du lieu sélectionné et reprend les attributions proposées via **Tester dans la simulation**. Le catalogue, le statut des objets et les attributions des équipes enregistrées sont inclus dans les sauvegardes JSON.

Dans **Meilleure équipe théorique**, choisis **Avec équipement** pour inclure les objets possédés ou **Sans équipement** pour chercher une équipe sans objet. Avec équipement, **Remplir les emplacements d’objets** est activé par défaut et utilise jusqu’à cinq objets possédés. Désactive cette option pour que la recherche puisse laisser un emplacement vide si cela augmente les dégâts estimés. Le lieu se choisit séparément.

Le placement estime, à partir de la survie du porteur, la part des attaques qui bénéficie des bonus d’ATK du Hōgyoku, d’Enma et des autres effets du même type. Le moteur de combat vérifie directement les PV du porteur lorsqu’il déclenche une évolution ou applique un bonus d’ATK sous un seuil.

La recherche et le placement utilisent la même estimation théorique des dégâts. Le placement affiche les dégâts de l’ordre actuel et ceux de l’ordre recommandé. Après un déplacement, le total de l’ordre actuel correspond à la ligne « Actuelle » des résultats par position.

## Recommandation parmi mes cartes

Dans **Collection**, touche **Possédé** sous le nom d’une carte pour modifier son statut. Les cartes de départ et les nouvelles cartes sont non cochées par défaut. Le statut est sauvegardé localement et dans le JSON exporté.

Dans **Simulation**, ouvre **Trouver ma meilleure équipe**. À partir de cinq cartes possédées, l’outil compare les compositions, les ordres de passage et les attributions d’objets selon leurs dégâts théoriques. La recherche exhaustive couvre jusqu’à huit cartes et 20 000 combinaisons. Au-delà, la recherche approximative conserve les meilleures possibilités partielles. Avec cinq objets possédés ou moins, elle vérifie toutes les attributions pour plusieurs ordres complets. Si le nombre de combinaisons de la composition retenue respecte le budget de recherche, elle compare toutes ses attributions dans chacun de ses 120 ordres.

La recherche utilise toutes les cartes possédées. Si les cinq cartes de l’équipe ouverte sont marquées comme possédées, ses 120 ordres sont également évalués sans objet. Les soigneurs disposant d’un soin de réserve sans autre condition passent après les autres cartes lorsque les soins de réserve sont actifs et que l’adversaire peut infliger des dégâts. Les objets de soutien de réserve, comme les Boucles Potara, sont attribués en priorité aux soigneurs qui peuvent activer leurs effets. Les dégâts estimés départagent ensuite les équipes. L’ordre actuel est préféré à score égal.

Les curseurs manuels s’appliquent uniquement à la simulation de placement. La recherche et le simulateur calculent l’ATK adverse à partir de toutes les cartes possédées lorsqu’elle est exprimée en pourcentage. Si aucune carte n’est marquée comme possédée, le simulateur utilise l’équipe sélectionnée comme référence. La recherche estime combien de coups chaque carte peut encaisser, compte séparément les vies après résurrection, puis tient compte des esquives et des gels pour estimer le nombre de tours d’attaque. Le calcul utilise les PV adverses et les dégâts par attaque pour estimer la fréquence à laquelle une cible gelée est remplacée par un ennemi qui peut riposter. Le bouclier initial est affiché en PV. Les soins par tour des alliés peuvent agir depuis la réserve tant que le lanceur est vivant. L’Accord des Potara exige en plus un autre allié vivant du même univers et accorde son soin et son bonus d’ATK pendant toute cette période. Le calcul suppose que la moitié des attaques des cartes qui se transforment ont lieu après transformation. L’estimation est plafonnée à 12 attaques par carte.

Le bouton **ATK adverse** permet de modifier le pourcentage de l’ATK moyenne dans les deux écrans. Le réglage est partagé pour la session. **Réinitialiser** rétablit le calcul à 125 % ou l’ATK fixe d’un profil.

Un soin exprimé en pourcentage d’ATK utilise l’ATK du lanceur, y compris lorsqu’il soigne depuis la réserve.

**Tester dans la simulation** ouvre une équipe de session avec l’ordre retenu et les attaques estimées déjà renseignées. Les estimations peuvent ensuite être ajustées manuellement.

## Vérification

```sh
flutter analyze
flutter test
```

Le comparateur est dans `lib/domain/placement.dart`. Les moteurs de raid avancés restent dans le projet avec leurs tests et la compatibilité des sauvegardes précédentes.
