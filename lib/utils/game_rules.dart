import 'score_sheets.dart';

typedef RuleText = ({String title, String text});
typedef RuleLink = ({String fr, String en, String url});

/// A reminder of the rules, in our own words, and where to read them whole.
class GameRules {
  final List<RuleText> fr, en;
  final List<RuleLink> links;
  const GameRules({required this.fr, required this.en, required this.links});

  static GameRules? of(ScoreSheet sheet) => _all[sheet];

  /// For the games without a sheet of their own.
  static String searchUrl(String title, {bool french = true}) =>
      Uri.https('www.google.com', '/search', {'q': french ? 'règles du jeu $title' : '$title board game rules'}).toString();

  static const _all = {
    ScoreSheet.akropolis: GameRules(fr: [
      (title: 'À ton tour', text: 'Prends une tuile du chantier : la première est gratuite, chaque tuile sautée coûte 1 pierre.\nPose-la contre ta cité, ou en hauteur sur 3 hexagones pleins, à cheval sur au moins 2 tuiles.\nRecouvrir une carrière rapporte 1 pierre.'),
      (title: 'Fin', text: 'Quand il ne reste qu\'une tuile et plus aucune pile.'),
      (title: 'Quartiers qui comptent', text: 'Habitations : seulement le plus grand groupe.\nMarchés : à côté d\'aucun autre marché.\nCasernes : au bord de la cité.\nTemples : entourés de tous les côtés.\nJardins : toujours.'),
      (title: 'Points', text: 'Pour chaque couleur : la valeur des quartiers qui comptent × les étoiles de tes places. Un quartier vaut son niveau (1, 2, 3…). Sans place de la couleur, 0 point.\nChaque pierre vaut 1 point.'),
    ], en: [
      (title: 'Your turn', text: 'Take a tile: the first one is free, each tile skipped costs 1 stone.\nPlace it next to your city, or above 3 full hexagons, over at least 2 tiles.\nCovering a quarry gives 1 stone.'),
      (title: 'End', text: 'When one tile is left and no stack.'),
      (title: 'Districts that count', text: 'Houses: only the largest group.\nMarkets: next to no other market.\nBarracks: on the edge of the city.\nTemples: surrounded on every side.\nGardens: always.'),
      (title: 'Points', text: 'For each colour: the value of the districts that count × the stars of your plazas. A district is worth its level (1, 2, 3…). Without a plaza, 0 points.\nEach stone is worth 1 point.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://en.play-in.com/pdf/rules_games/akropolis_regles_fr.pdf'),
    ]),
    ScoreSheet.carcassonne: GameRules(fr: [
      (title: 'À ton tour', text: 'Pioche et pose une tuile, puis, si tu veux, un pion sur cette tuile, dans une zone encore libre.\nUne zone terminée se compte tout de suite, et ses pions reviennent.'),
      (title: 'Pendant la partie', text: 'Route : 1 point par tuile.\nVille : 2 points par tuile et par blason.\nAbbaye entourée : 9 points.\nLe plus de pions prend tous les points ; à égalité, chacun les marque tous.'),
      (title: 'À la fin', text: 'Route : 1 point par tuile.\nVille pas terminée : 1 point par tuile et par blason.\nAbbaye : 1 point, plus 1 par tuile autour.\nPré : 3 points par ville terminée qu\'il touche.'),
      (title: 'La Tour', text: 'Poser un étage permet de capturer un pion à portée.\nDeux joueurs qui ont chacun un prisonnier de l\'autre les échangent.\nRacheter un pion coûte 3 points, donnés à qui l\'a capturé.'),
      (title: 'La fée (Princesse et Dragon)', text: '1 point si elle est avec un de tes pions au début de ton tour.\n3 points de plus quand sa zone est comptée. Elle protège aussi ce pion du dragon.'),
    ], en: [
      (title: 'Your turn', text: 'Draw and place a tile, then, if you want, a meeple on it, in a zone nobody has.\nA completed zone is scored at once, and its meeples come back.'),
      (title: 'During the game', text: 'Road: 1 point per tile.\nCity: 2 points per tile and shield.\nSurrounded monastery: 9 points.\nMost meeples takes all the points; when tied, each player gets them all.'),
      (title: 'At the end', text: 'Road: 1 point per tile.\nIncomplete city: 1 point per tile and shield.\nMonastery: 1 point, plus 1 per tile around it.\nField: 3 points per completed city it touches.'),
      (title: 'The Tower', text: 'Adding a floor captures a meeple in range.\nTwo players who each hold a prisoner of the other swap them.\nBuying one back costs 3 points, given to its captor.'),
      (title: 'The fairy (Princess & Dragon)', text: '1 point if she is with one of your meeples when your turn starts.\n3 more points when her zone is scored. She also protects that meeple from the dragon.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2023/01/HIGCARCHI01FR_Rules_FR-LOW.pdf'),
      (fr: 'Princesse et Dragon (PDF)', en: 'Princess & Dragon, in French (PDF)', url: 'https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2023/07/ed-carcassonne-extension-3-princesse-et-dragon-regle.pdf'),
      (fr: 'La Tour (PDF, en anglais)', en: 'The Tower (PDF)', url: 'https://www.hans-im-glueck.de/wp-content/uploads/2023/07/carcassonne-ii-ext4-rules.pdf'),
    ]),
    ScoreSheet.rail: GameRules(fr: [
      (title: 'À ton tour, une seule action', text: 'Prendre 2 cartes wagon (une seule si c\'est une locomotive visible).\nPrendre une route, avec autant de cartes de sa couleur que de wagons.\nPiocher 3 destinations et en garder au moins 1.'),
      (title: 'Fin', text: 'Quand un joueur n\'a plus que 0, 1 ou 2 wagons, chacun joue encore un tour, lui aussi.'),
      (title: 'Points', text: 'Routes de 1 à 6 wagons : 1, 2, 4, 7, 10 et 15 points.\nDestinations réussies en plus, ratées en moins.\nChemin le plus long : 10 points, pour chacun en cas d\'égalité.'),
      (title: 'Europe', text: 'Route de 8 : 21 points.\nTunnel : retourne 3 cartes, et ajoute une carte pour chacune de la même couleur ou locomotive.\nFerry : une locomotive par symbole.\nGare : permet d\'emprunter une route d\'un autre. Chaque gare gardée vaut 4 points.'),
    ], en: [
      (title: 'Your turn, one action', text: 'Take 2 train cards (only one if it is a visible locomotive).\nClaim a route, with as many cards of its colour as trains.\nDraw 3 tickets and keep at least 1.'),
      (title: 'End', text: 'When a player has 0, 1 or 2 trains left, everybody plays one more turn, that player too.'),
      (title: 'Points', text: 'Routes of 1 to 6 trains: 1, 2, 4, 7, 10 and 15 points.\nCompleted tickets add, failed ones subtract.\nLongest route: 10 points, for each player when tied.'),
      (title: 'Europe', text: 'Route of 8: 21 points.\nTunnel: turn 3 cards, and add a card for each one of the same colour or locomotive.\nFerry: a locomotive per symbol.\nStation: lets you use a route of another player. Each one kept is worth 4 points.'),
    ], links: [
      (fr: 'États-Unis (PDF)', en: 'United States, in French (PDF)', url: 'https://cdn.svc.asmodee.net/production-daysofwonder/uploads/2024/07/7221N_TICKET2RIDEV2_RULES_FR_20250507_WEB.pdf'),
      (fr: 'Europe (PDF)', en: 'Europe, in French (PDF)', url: 'https://www.1fotrade.com/ressources/site/document/product/regles-du-jeu-pour-jeu-les-aventuriers-du-rail-europe_3503.pdf'),
    ]),
    ScoreSheet.faraway: GameRules(fr: [
      (title: 'Chaque tour, 8 en tout', text: 'Tous posent une région en même temps, à droite des autres.\nSi ta région a une durée plus grande que la précédente, tu pioches des sanctuaires (1, plus 1 par indice) et tu en gardes un.\nPuis, de la plus petite durée à la plus grande, chacun prend une nouvelle région.'),
      (title: 'Points', text: 'Retourne tes 8 régions, puis révèle-les de la dernière posée à la première.\nUne quête compte seulement ce qui est visible à ce moment-là, sanctuaires compris.\nLes sanctuaires se comptent à la fin.'),
    ], en: [
      (title: 'Each round, 8 in all', text: 'Everybody plays a region at the same time, to the right of the others.\nIf it has a longer duration than the one before, draw sanctuaries (1, plus 1 per clue) and keep one.\nThen, from the shortest duration to the longest, each player takes a new region.'),
      (title: 'Points', text: 'Turn your 8 regions over, then reveal them from the last one played to the first.\nA quest only counts what is visible at that time, with the sanctuaries.\nSanctuaries are counted last.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://media.play-in.com/pdf/rules_games/faraway_-_regles_fr.pdf'),
    ]),
    ScoreSheet.naishi: GameRules(fr: [
      (title: 'À ton tour, une action', text: 'Développer : défausse une carte de ta Ligne ou de ta Main, et prends celle de la Rivière à la même position. Un émissaire libre permet une action de plus.\nImposer le décret, une seule fois par partie : échange avec l\'adversaire deux cartes de même position.\nRappeler tes émissaires.\nDéclarer la fin, si une pile de la Rivière est vide.'),
      (title: 'Fin', text: 'Deux piles vides, ou fin déclarée. L\'autre joue un dernier tour s\'il lui en reste un.\nLa Main se place sous la Ligne. Les cartes voisines se touchent par un côté, jamais en diagonale.'),
      (title: 'Provinces', text: 'Montagne : 1 = 5 points, 2 ou plus = −5.\nFortin : 6 par fortin à gauche ou à droite du territoire.\nTorii : 1 = −5, 2 = 0, 3 ou plus = 30.\nRizière, par groupe : 2 = 10, 3 = 20, 4 ou plus = 30.\nÉtendard, dans la Ligne : 1 = 3, 2 = 8.'),
      (title: 'Personnages', text: 'Naishi au centre : 12 dans la Ligne, 8 dans la Main.\nConseiller : 2, 4, 3, 4 ou 2 selon sa place, et 4 par Naishi voisine.\nSentinelle : 3 sans autre sentinelle voisine, et 4 par fortin voisin.\nMoine : 5 dans la Main, et 2 par torii voisin.\nCavalier : 3 dans la Main, et 10 sous un étendard.\nRonin : 8 types de cartes = 8, 9 = 15, 10 = 45, sans montagne ni ninja.\nNinja : copie un personnage de ton territoire.'),
      (title: 'Légendes', text: 'Naishi : 10 au centre, ou au bout de la Ligne.\nConseiller : 5 par conseiller, si tu n\'as pas de Naishi.\nSentinelle : 5 sans autre sentinelle voisine, et 3 par rizière ou fortin de sa rangée.\nMoine : 2 par personnage voisin. Compte aussi comme torii.\nCavalier : 4 par bâtiment ou étendard voisin.\nRonin : 3 cartes identiques = 8, 4 = 15, 5 ou plus = 25.\nNinja : copie un personnage de l\'adversaire, sauf une légende.'),
      (title: 'Voyageurs et Ryokan', text: 'Un voyageur ne vaut aucun point.\nQuand il entre chez toi, tu prends le Ryokan (4 points), ou tu le retournes si tu l\'as déjà (7 points).\nLe Ryokan compte comme une 11e carte.'),
    ], en: [
      (title: 'Your turn, one action', text: 'Develop: discard a card of your Line or Hand, and take the River card at the same position. A free emissary gives one more action.\nImpose the decree, once per game: swap two cards at the same position with the opponent.\nRecall your emissaries.\nDeclare the end, if a River pile is empty.'),
      (title: 'End', text: 'Two empty piles, or the end declared. The other player gets a last turn if one is left.\nThe Hand goes under the Line. Adjacent cards share a side, never a corner.'),
      (title: 'Provinces', text: 'Mountain: 1 = 5 points, 2 or more = −5.\nFort: 6 for each at the left or right edge.\nTorii: 1 = −5, 2 = 0, 3 or more = 30.\nRice field, by group: 2 = 10, 3 = 20, 4 or more = 30.\nBanner, in the Line: 1 = 3, 2 = 8.'),
      (title: 'Characters', text: 'Naishi in the centre: 12 in the Line, 8 in the Hand.\nCounselor: 2, 4, 3, 4 or 2 by position, and 4 per adjacent Naishi.\nSentinel: 3 with no adjacent sentinel, and 4 per adjacent fort.\nMonk: 5 in the Hand, and 2 per adjacent torii.\nRider: 3 in the Hand, and 10 under a banner.\nRonin: 8 kinds of cards = 8, 9 = 15, 10 = 45, without mountain or ninja.\nNinja: copies a character of your territory.'),
      (title: 'Legends', text: 'Naishi: 10 in the centre, or at an end of the Line.\nCounselor: 5 per counselor, if you have no Naishi.\nSentinel: 5 with no adjacent sentinel, and 3 per rice field or fort in its row.\nMonk: 2 per adjacent character. Also counts as a torii.\nRider: 4 per adjacent building or banner.\nRonin: 3 identical cards = 8, 4 = 15, 5 or more = 25.\nNinja: copies a character of the opponent, but no legend.'),
      (title: 'Travellers and Ryokan', text: 'A traveller is worth nothing.\nWhen one enters, take the Ryokan (4 points), or flip it if you have it (7 points).\nThe Ryokan counts as an 11th card.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://www.merle-editions.fr/download/naishi-regles-fr.pdf'),
      (fr: 'Légendes et Voyageurs (PDF)', en: 'Legends and Travellers, in French (PDF)', url: 'https://www.merle-editions.fr/download/naishilv-regles-fr.pdf'),
    ]),
    ScoreSheet.tarot: GameRules(fr: [
      (title: 'Jouer une carte', text: 'Fournis la couleur demandée.\nSinon, coupe avec un atout, plus fort que ceux déjà joués si tu peux.\nSans couleur ni atout, joue ce que tu veux.\nL\'Excuse se joue à tout moment et ne prend pas le pli.'),
      (title: 'Le chien', text: 'Le preneur le prend et écarte autant de cartes, sans roi ni bout.\nGarde sans : personne ne le voit, il compte pour le preneur.\nGarde contre : il compte pour la défense.'),
      (title: 'Compter les cartes, par deux', text: 'Avec une petite carte : bout ou roi 5, dame 4, cavalier 3, valet 2, deux petites 1.\nTotal : 91.'),
      (title: 'Points à faire', text: 'Sans bout 56, avec un 51, avec deux 41, avec trois 36.'),
      (title: 'Marque', text: '(25 + l\'écart) × 1 en prise, × 2 en garde, × 4 en garde sans, × 6 en garde contre.\nPetit au bout : 10 × le contrat.\nPoignée : 20, 30 ou 40, pour le camp qui gagne.\nChelem : 400 annoncé, 200 sinon, −200 si annoncé et raté.\nÀ cinq, le preneur prend deux parts et son partenaire une.'),
    ], en: [
      (title: 'Playing a card', text: 'Follow suit.\nOtherwise play a trump, higher than those played if you can.\nWith neither, play anything.\nThe Excuse can be played at any time and does not win the trick.'),
      (title: 'The dog', text: 'The taker picks it up and discards as many cards, no king and no oudler.\nGuard without: nobody sees it, it counts for the taker.\nGuard against: it counts for the defence.'),
      (title: 'Counting cards, in pairs', text: 'With a low card: oudler or king 5, queen 4, knight 3, jack 2, two low cards 1.\nTotal: 91.'),
      (title: 'Points to make', text: 'No oudler 56, one 51, two 41, three 36.'),
      (title: 'Score', text: '(25 + the difference) × 1 for a take, × 2 guard, × 4 guard without, × 6 guard against.\nPetit in the last trick: 10 × the contract.\nHandful: 20, 30 or 40, for the side that wins.\nSlam: 400 announced, 200 otherwise, −200 if announced and failed.\nWith five, the taker has two shares and the partner one.'),
    ], links: [
      (fr: 'Règlement de la Fédération (PDF)', en: 'Rules of the French federation (PDF)', url: 'https://fftarot.fr/assets/documents/ReglementFFT_DonnesLibres.pdf'),
    ]),
    ScoreSheet.rummikub: GameRules(fr: [
      (title: 'Début', text: '14 tuiles chacun. La première pose vaut au moins 30 points, avec tes seules tuiles.'),
      (title: 'À ton tour', text: 'Pose des séries (même nombre, couleurs différentes) ou des suites (même couleur), de 3 tuiles ou plus.\nTu peux réarranger la table, si tout y est valable à la fin.\nSi tu ne poses rien, pioche une tuile.'),
      (title: 'Joker', text: 'Il remplace n\'importe quelle tuile. Pour le reprendre, mets la bonne tuile à sa place et rejoue-le dans le même tour.'),
      (title: 'Points', text: 'Quand un joueur n\'a plus de tuile, les autres perdent ce qui leur reste, et il gagne ce total. Un joker gardé vaut 30.'),
    ], en: [
      (title: 'Start', text: '14 tiles each. The first play is worth at least 30 points, from your own tiles.'),
      (title: 'Your turn', text: 'Play groups (same number, different colours) or runs (same colour) of 3 tiles or more.\nYou may rearrange the table, if everything is valid at the end.\nIf you play nothing, draw a tile.'),
      (title: 'Joker', text: 'It replaces any tile. To take it back, put the right tile in its place and play it again in the same turn.'),
      (title: 'Points', text: 'When a player has no tile left, the others lose what they still have, and that player gets the total. A joker kept is worth 30.'),
    ], links: [
      (fr: 'Règles détaillées', en: 'Detailed rules, in French', url: 'https://www.regles-du-jeu.net/regles-rummikub/'),
    ]),
    ScoreSheet.skyjo: GameRules(fr: [
      (title: 'Début', text: '12 cartes cachées chacun, en 4 colonnes de 3. Retournes-en 2. Le plus grand total commence.'),
      (title: 'À ton tour', text: 'Prends la carte de la défausse, ou une carte de la pioche, et échange-la avec une des tiennes.\nUne carte piochée peut aussi être défaussée : retourne alors une de tes cartes.\nTrois cartes égales dans une colonne : la colonne s\'en va.'),
      (title: 'Fin de manche', text: 'Quand un joueur a tout retourné, les autres jouent encore une fois.\nS\'il n\'a pas seul le plus petit total, ses points sont doublés, sauf s\'ils sont nuls ou négatifs.'),
      (title: 'Fin de partie', text: 'Dès qu\'un joueur atteint 100 points. Le plus petit total gagne.'),
    ], en: [
      (title: 'Start', text: '12 hidden cards each, in 4 columns of 3. Turn 2 over. The highest total starts.'),
      (title: 'Your turn', text: 'Take the discard, or draw a card, and swap it with one of yours.\nA drawn card can also be discarded: then turn one of your cards over.\nThree equal cards in a column: the column goes away.'),
      (title: 'End of a round', text: 'When a player has turned everything over, the others play once more.\nWithout the single lowest total, that player\'s points are doubled, unless they are zero or less.'),
      (title: 'End of the game', text: 'As soon as a player reaches 100 points. The lowest total wins.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://cdn.shopify.com/s/files/1/0354/4137/7413/files/skyjo-regle-du-jeu.pdf'),
    ]),
    ScoreSheet.flip7: GameRules(fr: [
      (title: 'À ton tour', text: 'Pioche une carte, ou arrête-toi pour garder tes points.\nUn nombre que tu as déjà : tu sautes, 0 point pour la manche.\nSept nombres différents : la manche s\'arrête, et tu gagnes 15 points de plus.'),
      (title: 'Cartes Action', text: 'Stop : un joueur s\'arrête et garde ses points.\nTrois à la suite : un joueur pioche 3 cartes.\nSeconde chance : annule un doublon.'),
      (title: 'Points', text: 'Le total des nombres, doublé avec ×2, puis les bonus +, puis 15 pour un Flip 7.'),
      (title: 'Fin', text: 'À la fin de la manche où un joueur atteint 200 points. Le plus grand total gagne.'),
    ], en: [
      (title: 'Your turn', text: 'Draw a card, or stop to keep your points.\nA number you already have: you bust, 0 points for the round.\nSeven different numbers: the round stops, and you get 15 more points.'),
      (title: 'Action cards', text: 'Freeze: a player stops and keeps their points.\nFlip three: a player draws 3 cards.\nSecond chance: cancels a duplicate.'),
      (title: 'Points', text: 'The total of the numbers, doubled with ×2, then the + bonuses, then 15 for a Flip 7.'),
      (title: 'End', text: 'At the end of the round in which a player reaches 200 points. The highest total wins.'),
    ], links: [
      (fr: 'Règles détaillées', en: 'Detailed rules, in French', url: 'https://www.regles-du-jeu.net/regles-de-flip7/'),
    ]),
    ScoreSheet.sixTakes: GameRules(fr: [
      (title: 'Chaque tour', text: '10 cartes chacun, 4 rangées sur la table. Tous choisissent une carte cachée, puis elles se posent de la plus petite à la plus grande.\nUne carte va dans la rangée dont la dernière carte est juste en dessous.'),
      (title: 'Ramasser', text: 'Ta carte est la 6e de la rangée : tu ramasses les 5 autres.\nTa carte est plus petite que toutes les fins de rangée : tu ramasses la rangée de ton choix.\nTa carte commence alors la nouvelle rangée.'),
      (title: 'Têtes de bœufs', text: 'Carte simple 1, multiple de 5 : 2, multiple de 10 : 3, doublet (11, 22…) : 5, le 55 : 7.'),
      (title: 'Fin', text: 'Quand un joueur arrive à 66 têtes. Le plus petit total gagne.'),
      (title: '6 qui surprend', text: 'Des cartes spéciales s\'ajoutent. Elles bloquent une rangée, par exemple, ou retirent des têtes de ton total : tape alors le total corrigé.'),
    ], en: [
      (title: 'Each turn', text: '10 cards each, 4 rows on the table. Everybody chooses a hidden card, then they are placed from the lowest to the highest.\nA card goes to the row whose last card is just below.'),
      (title: 'Taking', text: 'Your card is the 6th of the row: take the other 5.\nYour card is lower than every end of row: take the row you want.\nYour card then starts the new row.'),
      (title: 'Bull heads', text: 'Plain card 1, multiple of 5: 2, multiple of 10: 3, double (11, 22…): 5, the 55: 7.'),
      (title: 'End', text: 'When a player gets to 66 heads. The lowest total wins.'),
      (title: 'The version with special cards', text: 'They block a row, for example, or take heads off your total: then type the corrected total.'),
    ], links: [
      (fr: '6 qui prend (PDF)', en: 'Basic rules, in French (PDF)', url: 'https://cdn.shopify.com/s/files/1/0354/4137/7413/files/6-qui-prend-regle-de-jeu.pdf'),
      (fr: '6 qui surprend, expliqué', en: 'With special cards, in French', url: 'https://geektest.fr/test-jeu-de-cartes-6-qui-surprend/'),
    ]),
    ScoreSheet.dekal: GameRules(fr: [
      (title: 'Début', text: '16 cartes cachées chacun, en carré de 4 sur 4.'),
      (title: 'Chaque tour, 16 en tout', text: 'Tous retournent une carte de leur grille et la mettent au centre.\nChacun à son tour prend une carte du centre et l\'insère en poussant une ligne ou une colonne, sans la poser directement dans le trou.'),
      (title: 'Points', text: 'Les cartes égales qui se touchent s\'en vont. Le total des autres fait ton score, et le plus petit gagne.'),
      (title: 'Plusieurs manches', text: 'La partie s\'arrête quand un joueur atteint 100 points.'),
    ], en: [
      (title: 'Start', text: '16 hidden cards each, in a 4 by 4 square.'),
      (title: 'Each turn, 16 in all', text: 'Everybody turns a card of their grid over and puts it in the middle.\nEach in turn takes a card from the middle and inserts it by pushing a row or a column, never straight into the gap.'),
      (title: 'Points', text: 'Equal cards that touch go away. The total of the others is your score, and the lowest wins.'),
      (title: 'Several rounds', text: 'The game stops when a player reaches 100 points.'),
    ], links: [
      (fr: 'Règles complètes (PDF)', en: 'Full rules, in French (PDF)', url: 'https://cdn.shopify.com/s/files/1/0354/4137/7413/files/Regles-du-jeu-dekal.pdf'),
    ]),
  };
}
