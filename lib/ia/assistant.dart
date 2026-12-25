// =====================================================================
// assistant.dart : assistant conversationnel 100 % hors ligne.
//
// Comment il comprend un message :
//  1. saisie en attente : correction (« non, 240 œufs »), annulation ou
//     confirmation (oui / non / eny / tsia) ;
//  2. saisie en langage naturel : « ce matin 230 œufs, 2 morts ». Chaque
//     nombre est rattaché au mot le plus proche qui le nomme, en tenant
//     compte des unités, des virgules, des nombres en lettres et des
//     tournures (« 3 poules sont mortes », « tsy nisy maty ») ;
//  3. politesse : salutation ou remerciement seuls ;
//  4. intention : similarité TF-IDF entre le message et les phrases
//     d'exemple (_intents), calculée sur des concepts communs au français
//     et au malgache, avec rattrapage des fautes de frappe ; elle est
//     départagée avec les signes de maladie reconnus dans le message ;
//  5. à défaut, « vouliez-vous dire » avec les demandes les plus proches.
//
// L'assistant ne modifie jamais la base : une saisie détectée est
// renvoyée à l'écran, qui l'enregistre après confirmation de l'éleveur
// (AppState.saisirSuivi, voir repartirSaisie pour plusieurs bâtiments).
//
// Il comprend le malagasy (mots-clés) mais répond pour l'instant en
// français : les textes de réponse sont dans ce fichier, à traduire.
// =====================================================================
import 'conversation.dart';
import 'dart:math' as math;

import '../data/models.dart';
import 'alertes.dart';
import 'langage.dart';
import 'previsions.dart';

// ---------------------------------------------------------------------
// Types échangés avec l'écran
// ---------------------------------------------------------------------
class SaisieDetectee {
  final DateTime date;

  /// Vrai si le message cite la date (« hier », « avant-hier »).
  final bool dateExplicite;

  /// Vrai si l'éleveur donne le total des morts de la journée (« 5 morts
  /// au total »). Sinon, les morts s'ajoutent à ceux déjà notés ce jour-là.
  final bool mortsEnTotal;
  final int? nbOeufs;
  final int? nbMorts;
  final double? alimentKg;
  final double? eauLitres;
  final double? poidsMoyenG;
  final double? temperatureC;

  const SaisieDetectee({
    required this.date,
    this.dateExplicite = false,
    this.mortsEnTotal = false,
    this.nbOeufs,
    this.nbMorts,
    this.alimentKg,
    this.eauLitres,
    this.poidsMoyenG,
    this.temperatureC,
  });

  bool get vide =>
      nbOeufs == null &&
      nbMorts == null &&
      alimentKg == null &&
      eauLitres == null &&
      poidsMoyenG == null &&
      temperatureC == null;

  String resume() {
    final p = <String>[
      if (nbOeufs != null) '${formaterMilliers(nbOeufs!)} œufs',
      if (nbMorts != null) '$nbMorts mort${nbMorts! > 1 ? 's' : ''}',
      if (alimentKg != null) 'aliment ${formaterQuantite(alimentKg!)} kg',
      if (eauLitres != null) 'eau ${formaterQuantite(eauLitres!)} L',
      if (poidsMoyenG != null)
        'poids moyen ${formaterMilliers(poidsMoyenG!)} g',
      if (temperatureC != null)
        'température ${formaterNombre(temperatureC!, 0)} °C',
    ];
    final n = joursEntre(date, jour(DateTime.now()));
    final quand = n == 0 ? 'aujourd\'hui' : (n == 1 ? 'hier' : jourFr(date));
    return '${p.join(', ')} ($quand)';
  }
}

/// Morts à enregistrer pour une journée : ceux qui viennent d'être dictés
/// ([nouveaux]) s'ajoutent à ceux déjà notés ce jour-là ([dejaNotes]),
/// sauf si l'éleveur a donné le total de la journée.
int cumulerMorts(SaisieDetectee s, int? nouveaux, int? dejaNotes) {
  if (nouveaux == null) return dejaNotes ?? 0;
  return s.mortsEnTotal ? nouveaux : nouveaux + (dejaNotes ?? 0);
}

/// Part d'une saisie attribuée à un bâtiment.
class SaisieTrano {
  final int elevageTranoId;
  final int? nbOeufs;
  final int? nbMorts;
  final double? alimentKg;
  final double? eauLitres;
  final double? poidsMoyenG;
  final double? temperatureC;

  const SaisieTrano({
    required this.elevageTranoId,
    this.nbOeufs,
    this.nbMorts,
    this.alimentKg,
    this.eauLitres,
    this.poidsMoyenG,
    this.temperatureC,
  });
}

/// Répartit une saisie globale entre les bâtiments au prorata de leur
/// effectif actuel (les entiers sont arrondis par plus fort reste).
/// [effectifs] : effectif actuel par identifiant de répartition.
/// Poids et température sont repris tels quels pour chaque bâtiment.
List<SaisieTrano> repartirSaisie(
  SaisieDetectee s,
  List<ElevageTrano> repartition,
  Map<int, int> effectifs,
) {
  if (repartition.isEmpty) return const [];
  // Un bâtiment vide ne reçoit rien (sinon on lui attribuerait des morts
  // qu'il n'a plus) ; si tous sont vides, on répartit à parts égales.
  var poids = [
    for (final r in repartition)
      math.max(0, effectifs[r.id] ?? r.effectifInitial).toDouble(),
  ];
  var total = poids.fold<double>(0, (a, b) => a + b);
  if (total <= 0) {
    poids = List<double>.filled(repartition.length, 1);
    total = repartition.length.toDouble();
  }

  List<int> partager(int v) {
    final brut = [for (final p in poids) v * p / total];
    final base = [for (final b in brut) b.floor()];
    final reste = v - base.fold<int>(0, (a, b) => a + b);
    final ordre = List<int>.generate(base.length, (i) => i)
      ..sort((a, b) => (brut[b] - base[b]).compareTo(brut[a] - base[a]));
    for (var k = 0; k < reste; k++) {
      base[ordre[k % ordre.length]]++;
    }
    return base;
  }

  final oeufs = s.nbOeufs == null ? null : partager(s.nbOeufs!);
  final morts = s.nbMorts == null ? null : partager(s.nbMorts!);
  return [
    for (var i = 0; i < repartition.length; i++)
      SaisieTrano(
        elevageTranoId: repartition[i].id!,
        nbOeufs: oeufs?[i],
        nbMorts: morts?[i],
        alimentKg: s.alimentKg == null ? null : s.alimentKg! * poids[i] / total,
        eauLitres: s.eauLitres == null ? null : s.eauLitres! * poids[i] / total,
        poidsMoyenG: s.poidsMoyenG,
        temperatureC: s.temperatureC,
      ),
  ];
}

class ReponseAssistant {
  final String texte;
  final List<String> suggestions;
  final String? intention;

  /// Saisie comprise, à faire confirmer à l'éleveur.
  final SaisieDetectee? saisieAConfirmer;

  /// Saisie confirmée : l'écran doit l'enregistrer maintenant.
  final SaisieDetectee? saisieConfirmee;

  const ReponseAssistant(
    this.texte, {
    this.suggestions = const [],
    this.intention,
    this.saisieAConfirmer,
    this.saisieConfirmee,
  });
}

// ---------------------------------------------------------------------
// Intentions : phrases d'exemple (français + teny malagasy)
// ---------------------------------------------------------------------
class _Intent {
  final String id;

  /// Question type, proposée quand l'assistant hésite.
  final String question;
  final List<String> phrases;
  const _Intent(this.id, this.question, this.phrases);
}

const List<_Intent> _intents = [
  _Intent('aide', 'Que sais-tu faire ?', [
    'aide',
    'aidez moi',
    'que sais tu faire',
    'que peux tu faire',
    'comment ca marche',
    'comment t utiliser',
    'a quoi tu sers',
    'quelles sont tes fonctions',
    'mode d emploi',
    'comment utiliser l application',
    'explique moi comment tu fonctionnes',
    'que puis je te demander',
    'quelles questions je peux poser',
    'inona no azonao atao',
    'inona no ataonao',
    'fanampiana',
    'ampio aho',
  ]),
  _Intent('resume', 'Comment va mon lot ?', [
    'comment va mon lot',
    'comment vont mes poules',
    'resume du jour',
    'situation du lot',
    'etat du lot',
    'bilan du jour',
    'resume',
    'fais le point sur le lot',
    'ou en est mon elevage',
    'ca va mon elevage',
    'tout va bien avec mes poules',
    'donne moi un apercu',
    'quoi de neuf sur le lot',
    'comment se porte le lot',
    'etat general des poules',
    'synthese de la journee',
    'recapitulatif du lot',
    'ahoana ny akoho',
    'ahoana ny akohoko androany',
    'manao ahoana ny fiompiana',
    'tatitra androany',
  ]),
  _Intent('alertes', 'Quelles alertes ?', [
    'alertes',
    'problemes',
    'points d attention',
    'y a t il un probleme',
    'quelles alertes',
    'il y a des soucis',
    'quoi surveiller',
    'a quoi faire attention',
    'des anomalies',
    'quelque chose ne va pas',
    'y a t il un danger',
    'un risque pour le lot',
    'des choses urgentes',
    'est ce que tout est normal',
    'avertissements',
    'rien de grave',
    'fampitandremana',
    'olana',
    'tsy mety',
    'misy olana ve',
    'inona no tokony hojerena',
  ]),
  _Intent('ponte', 'Quel est mon taux de ponte ?', [
    'taux de ponte',
    'production d oeufs',
    'combien d oeufs aujourd hui',
    'ma ponte',
    'ponte actuelle',
    'mes poules pondent bien',
    'a combien de pourcent pondent mes poules',
    'pourcentage de ponte',
    'combien d oeufs j ai eu',
    'nombre d oeufs ramasses aujourd hui',
    'la ponte est bonne en ce moment',
    'mes poules pondent combien',
    'production actuelle',
    'niveau de ponte',
    'oeufs du jour',
    'combien d oeufs en ce moment',
    'ponte par rapport a la cible',
    'est ce que la ponte baisse',
    'taha panatodizana',
    'isan ny atody',
    'firy ny atody androany',
    'manatody tsara ve',
  ]),
  _Intent('prevision_oeufs', 'Combien d\'œufs cette semaine ?', [
    'prevision oeufs',
    'combien d oeufs cette semaine',
    'oeufs semaine prochaine',
    'combien d oeufs vais je avoir',
    'oeufs demain',
    'combien d oeufs dans 7 jours',
    'estimation des oeufs a venir',
    'prevision de ponte',
    'ponte des prochains jours',
    'combien d oeufs je peux esperer',
    'production prevue',
    'a quoi m attendre pour les oeufs',
    'combien de plateaux la semaine prochaine',
    'oeufs attendus',
    'evolution de la ponte dans les jours a venir',
    'la ponte va t elle augmenter',
    'vinavina atody',
    'firy ny atody rahampitso',
    'atody amin ny herinandro ho avy',
  ]),
  _Intent('aliment', 'Combien d\'aliment ?', [
    'combien d aliment',
    'quantite d aliment',
    'besoin en aliment',
    'provende a prevoir',
    'alimentation',
    'repas',
    'combien de repas par jour',
    'combien donner a manger',
    'quelle ration',
    'quantite de nourriture par jour',
    'combien de kilos d aliment',
    'combien de sacs de provende',
    'grammes par poule',
    'quel aliment donner',
    'elles mangent combien',
    'stock d aliment a prevoir pour la semaine',
    'sakafo ilaina',
    'ohatrinona ny sakafo',
    'firy kilao ny sakafo',
    'impiry misakafo',
  ]),
  _Intent('eau', 'Combien d\'eau ?', [
    'combien d eau',
    'besoin en eau',
    'consommation d eau',
    'abreuvoir',
    'combien de litres d eau',
    'elles boivent combien',
    'quantite d eau par jour',
    'eau a prevoir',
    'combien boit une poule',
    'litres par jour',
    'mes poules boivent assez',
    'rano ilaina',
    'ohatrinona ny rano',
    'firy litatra ny rano',
  ]),
  _Intent('vaccins', 'Prochain vaccin ?', [
    'prochain vaccin',
    'calendrier de vaccination',
    'quand vacciner',
    'vaccin',
    'quels vaccins restent a faire',
    'programme de vaccination',
    'date du prochain rappel',
    'vermifuge',
    'quand vermifuger',
    'quand deparasiter',
    'planning des soins',
    'vaccins en retard',
    'traitement preventif a faire cette semaine',
    'prophylaxie',
    'quand faire la piqure',
    'vaksiny',
    'vaksiny manaraka',
    'kankana',
    'oviana ny vaksiny',
    'inona ny vaksiny manaraka',
  ]),
  _Intent('mortalite', 'Combien de morts ?', [
    'mortalite',
    'combien de morts',
    'pertes',
    'poules mortes',
    'nombre de morts',
    'taux de mortalite',
    'combien de poules sont mortes',
    'combien j ai perdu de sujets',
    'combien de pertes depuis le debut',
    'morts cette semaine',
    'total des deces',
    'bilan des pertes',
    'combien il me reste de poules',
    'effectif restant',
    'combien de poules vivantes',
    'firy ny maty',
    'firy ny akoho maty',
    'firy sisa ny akoho',
  ]),
  _Intent('poids', 'Quel poids moyen ?', [
    'poids moyen',
    'croissance',
    'pesee',
    'poids des poules',
    'combien pesent mes poules',
    'elles pesent combien',
    'quel poids doivent elles faire',
    'poids cible',
    'la croissance est bonne',
    'elles grossissent bien',
    'est ce qu elles sont assez lourdes',
    'poids ideal a cet age',
    'quand peser',
    'comment peser les poules',
    'courbe de poids',
    'lanjan ny akoho',
    'lanja',
    'ohatrinona ny lanjany',
  ]),
  _Intent('marge', 'Quelle marge ?', [
    'marge',
    'rentabilite',
    'benefice',
    'combien je gagne',
    'argent',
    'cout',
    'prix de revient',
    'est ce que je gagne de l argent',
    'mon elevage est il rentable',
    'combien ca me rapporte',
    'quel est mon profit',
    'mes depenses',
    'bilan financier',
    'comptes',
    'chiffre d affaires',
    'combien coute l aliment par rapport aux oeufs',
    'seuil de rentabilite',
    'je perds de l argent',
    'revenus des oeufs',
    'tombony',
    'fandaniana',
    'ohatrinona ny tombony',
    'mahazo tombony ve',
  ]),
  _Intent('reforme', 'Quand vendre les poules ?', [
    'quand vendre les poules',
    'reforme',
    'poule reformee',
    'vendre les poules',
    'poularde',
    'quand reformer le lot',
    'a quel moment vendre mes vieilles poules',
    'quand remplacer les poules',
    'quand arreter le lot',
    'fin de cycle',
    'jusqu a quand garder les poules',
    'date de reforme',
    'faut il vendre maintenant',
    'quand les poules ne sont plus rentables',
    'changer de bande',
    'fotoana hamidy',
    'amidy ny akoho',
    'oviana no amidy ny akoho',
  ]),
  _Intent('ambiance', 'Quelles normes cette semaine ?', [
    'temperature ideale',
    'chauffage',
    'lumiere',
    'densite',
    'combien de poules par m2',
    'normes de la semaine',
    'conditions d elevage',
    'normes',
    'quelle temperature dans le batiment',
    'faut il chauffer',
    'combien d heures de lumiere',
    'eclairage',
    'combien de poules au metre carre',
    'surface par poule',
    'programme lumineux',
    'il fait trop chaud',
    'il fait trop froid',
    'recommandations de la semaine',
    'consignes du guide',
    'ventilation du batiment',
    'place necessaire',
    'hafanana',
    'hazavana',
    'hafanana tokony ho firy',
  ]),
  _Intent('diagnostic', 'Mes poules sont malades', [
    'mes poules sont malades',
    'symptomes',
    'maladie',
    'diagnostic',
    'poule malade',
    'quelle maladie',
    'qu est ce qu elles ont',
    'pourquoi mes poules meurent',
    'elles ne vont pas bien',
    'identifier la maladie',
    'mes poules ont un probleme de sante',
    'soigner mes poules',
    'quel traitement pour les soigner',
    'quel medicament donner',
    'elles ont l air bizarre',
    'comportement anormal',
    'marary ny akoho',
    'marary ny akohoko',
    'aretina',
    'inona no aretina',
    'fanafody',
  ]),
];

/// Mots d'un même concept, en français et en malgache : ils comptent
/// comme un seul mot pour reconnaître l'intention.
final Synonymes _concepts = Synonymes(const {
  'aliment': 'aliments alimentation provende provandy sakafo nourriture '
      'nourrir manger mange mangent repas ration rations granule misakafo',
  'eau': 'rano boire boit boivent abreuvoir abreuvoirs abreuver',
  'mort': 'morts morte mortes maty deces decede mortalite perte pertes perdu '
      'perdus meurent meurt mourir creve',
  'oeuf': 'oeufs atody plateau plateaux',
  'ponte': 'pondre pond pondent pondu pondeuse pondeuses panatodizana '
      'manatody',
  'poule': 'poules poulet poulets akoho akohoko sujet sujets volaille '
      'volailles',
  'lot': 'elevage troupeau bande cheptel fiompiana',
  'vaccin': 'vaccins vaksiny vacciner vaccination vaccinal piqure injection '
      'rappel',
  'vermifuge': 'vermifuger deparasiter deparasitage kankana',
  'poids': 'lanja lanjany lanjan peser pese pesent pesee pesage lourd lourdes',
  'croissance': 'grossir grossissent grandir grandissent',
  'argent': 'benefice benefices marge gain gagner gagne rentable rentabilite '
      'profit tombony vola revenu revenus rapporte finance finances financier',
  'cout': 'couts couter coute depense depenses fandaniana charge charges prix',
  'vendre': 'vente vends vendu amidy hamidy mivarotra',
  'reforme': 'reformer reformee reformees',
  'temperature': 'hafanana chaleur chaud froid chauffage chauffer chauffe',
  'lumiere': 'eclairage lampe lampes hazavana jiro lumineux',
  'densite': 'm2 metre carre surface',
  'norme': 'normes recommandation recommandations consigne consignes',
  'malade': 'malades maladie maladies marary aretina',
  'alerte': 'alertes probleme problemes souci soucis olana fampitandremana '
      'danger risque anomalie anomalies avertissement avertissements',
  'resume': 'bilan situation etat synthese recapitulatif recap apercu tatitra',
  'futur': 'demain prochain prochaine prochains prochaines venir avenir '
      'prevision previsions prevu prevue attendu attendus estimation '
      'rahampitso manaraka vinavina',
  'present': 'aujourd androany actuel actuelle actuellement maintenant moment',
  'combien': 'firy ohatrinona',
  'quand': 'oviana',
  'comment': 'ahoana',
});

const Set<String> _stop = {
  'le',
  'la',
  'les',
  'l',
  'un',
  'une',
  'des',
  'du',
  'de',
  'd',
  'mon',
  'ma',
  'mes',
  'ton',
  'ta',
  'tes',
  'votre',
  'vos',
  'notre',
  'nos',
  'est',
  'et',
  'a',
  'au',
  'aux',
  'en',
  'sur',
  'dans',
  'que',
  'qui',
  'quoi',
  'qu',
  'je',
  'tu',
  'il',
  'elle',
  'ils',
  'elles',
  'on',
  'nous',
  'vous',
  'ce',
  'ca',
  'c',
  'ne',
  'pas',
  'pour',
  'par',
  'y',
  't',
  's',
  'j',
  'n',
  'm',
  'me',
  'te',
  'se',
  'ai',
  'as',
  'ont',
  'sont',
  'suis',
  'etre',
  'avoir',
  'fait',
  'faire',
  'dois',
  'doit',
  'faut',
  'peux',
  'peut',
  'puis',
  'vais',
  'va',
  'vont',
  'veux',
  'voudrais',
  'svp',
  'stp',
  'plait',
  'moi',
  'leur',
  'leurs',
  'cette',
  'cet',
  'ces',
  'hui',
  'eh',
  'euh',
  'alors',
  'donc',
  'bien',
  'tres',
  'encore',
  'aussi',
  'mais',
  'ou',
  'si',
  'ny',
  'no',
  've',
  'izy',
  'aho',
  'ianao',
  'dia',
  'ho',
  'azafady',
  'tompoko',
  'merci',
  'misaotra',
};

/// Mots de politesse : retirés avant d'analyser la demande.
const Set<String> _salutations = {
  'bonjour',
  'bonsoir',
  'salut',
  'coucou',
  'hello',
  'hi',
  'hey',
  'bjr',
  'slt',
  'cc',
  'salama',
  'manao',
  'ahoana',
  'manahoana',
  'akory',
  'aby',
  'kaiz',
  'aiz',
  'aoana',
  'tompoko',
  'tompo',
  'e',
  'eh',
  'o',
  'ry',
  'de',
  'daholo',
  'tous',
  'tout',
  'le',
  'monde',
  'a',
  'vous',
  'toi',
  'monsieur',
  'madame',
};
const Set<String> _mercis = {
  'merci',
  'mercii',
  'thanks',
  'misaotra',
  'beaucoup',
  'bien',
  'betsaka',
  'indrindra',
  'tompoko',
  'super',
  'top',
  'parfait',
  'genial',
  'c',
  'est',
  'gentil',
  'a',
  'toi',
  'vous',
  'pour',
  'tout',
  'l',
  'aide',
  'ok',
  'd',
  'accord',
};

const Set<String> _oui = {
  'oui',
  'ok',
  'okay',
  'oki',
  'ouais',
  'yes',
  'confirmer',
  'confirme',
  'valider',
  'valide',
  'enregistrer',
  'enregistre',
  'accord',
  'exact',
  'correct',
  'juste',
  'parfait',
  'eny',
  'ie',
  'mety',
  'marina',
};
const Set<String> _non = {
  'non',
  'annuler',
  'annule',
  'stop',
  'faux',
  'erreur',
  'pas',
  'tsia',
  'ajanona',
  'diso',
  'aoka',
};
const Set<String> _questions = {
  'combien',
  'quel',
  'quelle',
  'quels',
  'quelles',
  'quand',
  'comment',
  'pourquoi',
  'ohatrinona',
  'firy',
  'oviana',
  'ahoana',
  'inona',
  'nahoana',
  'aiza',
  've',
  'impiry',
};

/// Tournures interrogatives sans point d'interrogation.
final RegExp _tournureQuestion = RegExp(
    r'\best ce qu|\bqu est ce|\by a t il\b|\b(?:faut|dois|doit|peut|puis|sont|ont|vont|est|vais) (?:il|je|on|elles|ils|elle)\b');

// ---------------------------------------------------------------------
// Reconnaissance d'intention : TF-IDF sur des concepts, plus proche phrase
// ---------------------------------------------------------------------
/// Réglages de la compréhension (valeurs prudentes, à ajuster ici).
class ReglagesAssistant {
  /// Score minimal (0 à 1) pour répondre à une intention.
  static const double seuilIntention = 0.34;

  /// En dessous, l'assistant ne propose même pas « vouliez-vous dire ».
  static const double seuilSuggestion = 0.15;

  /// Part de la phrase d'exemple la plus proche dans le score, le reste
  /// venant de l'ensemble des phrases de l'intention.
  static const double partPhrase = 0.65;

  /// Poids d'un mot inconnu dans la longueur du message : plus il y a de
  /// mots que l'assistant ne connaît pas, moins il est sûr de lui.
  static const double poidsMotInconnu = 0.5;

  /// Face à une question contenant un seul signe de maladie, le diagnostic
  /// passe devant une intention dont le score est sous le premier seuil.
  /// Avec deux signes ou plus, ou si le message décrit sans questionner
  /// (« elles ne mangent plus »), le second seuil s'applique.
  static const double seuilFaceAUnSigne = 0.5;
  static const double seuilFaceAuxSignes = 0.8;
}

class _IndexIntentions {
  final Map<String, int> ids = {};
  final List<double> idf = [];
  final List<int> intentDePhrase = [];
  final List<List<(int, double)>> phrasesParMot = [];
  final List<List<(int, double)>> intentsParMot = [];
  late final Lexique lexique;
  double idfMoyen = 1;

  static final _IndexIntentions instance = _IndexIntentions._();

  _IndexIntentions._() {
    final docs = <List<String>>[];
    for (var i = 0; i < _intents.length; i++) {
      for (final p in _intents[i].phrases) {
        docs.add(mots(p, corriger: false));
        intentDePhrase.add(i);
      }
    }
    final df = <String, int>{};
    for (final d in docs) {
      for (final w in d.toSet()) {
        df[w] = (df[w] ?? 0) + 1;
      }
    }
    var somme = 0.0;
    df.forEach((w, n) {
      ids[w] = idf.length;
      final v = math.log(1 + docs.length / n);
      idf.add(v);
      somme += v;
      phrasesParMot.add([]);
      intentsParMot.add([]);
    });
    idfMoyen = somme / idf.length;
    lexique = Lexique({...ids.keys, ..._concepts.racines});

    // Vecteurs normalisés des phrases, rangés par mot (index inversé).
    final centres = [for (final _ in _intents) <int, double>{}];
    for (var p = 0; p < docs.length; p++) {
      final v = <int, double>{};
      for (final w in docs[p].toSet()) {
        v[ids[w]!] = idf[ids[w]!];
      }
      final norme = math.sqrt(v.values.fold<double>(0, (s, x) => s + x * x));
      v.forEach((k, x) {
        phrasesParMot[k].add((p, x / norme));
        final c = centres[intentDePhrase[p]];
        c[k] = (c[k] ?? 0) + x / norme;
      });
    }
    for (var i = 0; i < centres.length; i++) {
      final c = centres[i];
      final norme = math.sqrt(c.values.fold<double>(0, (s, x) => s + x * x));
      c.forEach((k, x) => intentsParMot[k].add((i, x / norme)));
    }
  }

  /// Mots utiles d'un texte : sans mots vides, ramenés à leur racine puis
  /// à leur concept ; les fautes de frappe sont rattrapées si possible.
  List<String> mots(String texte, {bool corriger = true}) {
    final out = <String>[];
    for (final w in motsDe(texte)) {
      if (_stop.contains(w)) continue;
      if (w.length == 1 && !RegExp(r'\d').hasMatch(w)) continue;
      var r = racine(w);
      var concept = _concepts[r];
      if (concept == null && corriger && !ids.containsKey(r)) {
        final proche = lexique.proche(r);
        if (proche != null) {
          r = proche;
          concept = _concepts[r];
        }
      }
      out.add(concept ?? r);
    }
    return out;
  }

  /// Intentions classées par score décroissant (0 à 1).
  List<(String, double)> classer(List<String> motsMessage) {
    final vus = <int>{};
    var inconnus = 0;
    for (final w in motsMessage.toSet()) {
      final id = ids[w];
      if (id == null) {
        inconnus++;
      } else {
        vus.add(id);
      }
    }
    if (vus.isEmpty) return const [];
    var carre = 0.0;
    for (final id in vus) {
      carre += idf[id] * idf[id];
    }
    final hors = ReglagesAssistant.poidsMotInconnu * idfMoyen;
    final norme = math.sqrt(carre + inconnus * hors * hors);

    final parPhrase = List<double>.filled(intentDePhrase.length, 0);
    final parIntent = List<double>.filled(_intents.length, 0);
    for (final id in vus) {
      final x = idf[id] / norme;
      for (final (p, w) in phrasesParMot[id]) {
        parPhrase[p] += x * w;
      }
      for (final (i, w) in intentsParMot[id]) {
        parIntent[i] += x * w;
      }
    }
    final meilleure = List<double>.filled(_intents.length, 0);
    for (var p = 0; p < parPhrase.length; p++) {
      final i = intentDePhrase[p];
      if (parPhrase[p] > meilleure[i]) meilleure[i] = parPhrase[p];
    }
    final res = <(String, double)>[
      for (var i = 0; i < _intents.length; i++)
        (
          _intents[i].id,
          ReglagesAssistant.partPhrase * meilleure[i] +
              (1 - ReglagesAssistant.partPhrase) * parIntent[i]
        ),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return res;
  }
}

// ---------------------------------------------------------------------
// Saisie en langage naturel : nombres rattachés aux mots qui les nomment
// ---------------------------------------------------------------------
enum _Champ { oeufs, morts, aliment, eau, poids, temp }

/// Mot d'une phrase de saisie, une fois classé.
class _Jeton {
  double? nombre;
  String? unite; // kg, g, l, ml, cl, deg
  bool enLettres = false; // « deux », « aucun » : seulement œufs et morts
  bool article = false; // « un », « une » : seulement juste avant le nom
  bool milliers = false; // « 1.200 » : mille deux cents pour un comptage
  _Champ? champ;
  bool faible = false; // « donné », « mangé », « bu » : demande une unité
  bool apresSeulement = false; // « perdu » : le nombre doit venir après
  bool separateur = false;
  bool neutre = false; // mot de liaison entre un nombre et son nom
  bool pris = false;
}

const Map<String, _Champ> _marqueursExacts = {
  'eau': _Champ.eau,
  'rano': _Champ.eau,
  'temp': _Champ.temp,
  'oeu': _Champ.oeufs,
  'euf': _Champ.oeufs,
  'eufs': _Champ.oeufs,
  'maty': _Champ.morts,
  'lanja': _Champ.poids,
  'lanjany': _Champ.poids,
};

Map<String, _Champ> _racinesDe(Map<_Champ, String> m) => {
      for (final e in m.entries)
        for (final w in e.value.split(' ')) racine(w): e.key,
    };

final Map<String, _Champ> _marqueurs = _racinesDe(const {
  _Champ.oeufs: 'oeuf atody atodiny ramasse ramassage collecte recolte pondu',
  _Champ.morts: 'mort morte decede deces creve cadavre',
  _Champ.aliment: 'aliment provende provandy sakafo nourriture ration granule',
  _Champ.eau: 'abreuve',
  _Champ.poids: 'poids pese pesee pesage',
  _Champ.temp: 'temperature hafanana thermometre',
});

/// Verbes : ils ne nomment une mesure que suivis d'une unité (« ont mangé
/// 110 kg », « ont bu 200 litres »), pas dans « 3 poules ne mangent plus ».
final Map<String, _Champ> _marqueursFaibles = {
  ..._racinesDe(const {
    _Champ.aliment: 'donne distribue consomme consommation servi mange',
  }),
  for (final w in const ['bu', 'bue', 'boit', 'boivent']) w: _Champ.eau,
};

/// « perdu 2 poules », « perte de 3 sujets » : des morts, mais seulement
/// quand le nombre suit le mot (« 2 poules ont perdu l'appétit » n'en est
/// pas).
final Set<String> _pertes = {
  for (final w in const ['perdu', 'perte', 'perd', 'perdre']) racine(w),
};

/// Mots qui décrivent un symptôme : le morceau de phrase n'est pas un
/// relevé, même s'il contient un nombre (« 3 poules ont la diarrhée »).
final Set<String> _motsDeSymptome = {
  for (final w in const [
    'appetit',
    'plume',
    'diarrhee',
    'toux',
    'tousse',
    'malade',
    'maigri',
    'maigre',
    'tremble',
    'paralyse',
    'aveugle',
    'gonfle',
    'boite',
    'faible',
    'marary',
    'mivalana',
    'mikohaka',
  ])
    racine(w),
};

/// Mots qui annoncent autre chose qu'un relevé du jour (vente, achat…) :
/// les nombres de ce morceau de phrase ne sont pas une saisie.
final Set<String> _horsSuivi = {
  for (final w in const [
    'vendu',
    'vendre',
    'vente',
    'achete',
    'achat',
    'commande',
    'livre',
    'casse',
    'fele',
    'prix',
    'coute',
    'cout',
    'restant',
    'stock',
    'namidy',
    'novidina',
  ])
    racine(w),
};

const Map<String, String> _unites = {
  'kg': 'kg',
  'kilo': 'kg',
  'kilos': 'kg',
  'kilogramme': 'kg',
  'kilogrammes': 'kg',
  'kilao': 'kg',
  'g': 'g',
  'gr': 'g',
  'gramme': 'g',
  'grammes': 'g',
  'grama': 'g',
  'l': 'l',
  'litre': 'l',
  'litres': 'l',
  'litatra': 'l',
  'litra': 'l',
  'ml': 'ml',
  'cl': 'cl',
  'degre': 'deg',
  'degres': 'deg',
  'c': 'deg',
};

/// Unités qui montrent qu'un nombre n'est pas une mesure du suivi.
const Set<String> _autresUnites = {
  'semaine',
  'semaines',
  'sem',
  'jour',
  'jours',
  'j',
  'h',
  'heure',
  'heures',
  'an',
  'ans',
  'mois',
  'ar',
  'ariary',
  'fmg',
  'm',
  'm2',
  'metre',
  'metres',
  'min',
  'minute',
  'minutes',
  'herinandro',
  'andro',
  'volana',
  'taona',
  'fois',
  'pourcent',
  'batiment',
  'batiments',
  'trano',
};

/// Mots après lesquels un nombre est un numéro, un âge ou une date.
const Set<String> _avantNumero = {
  'semaine',
  'sem',
  'jour',
  'j',
  'age',
  'lot',
  'batiment',
  'trano',
  'numero',
  'n',
  'no',
  'm',
  'h',
  'vers',
  'herinandro',
  'andro',
};

const Map<String, int> _nombresEnLettres = {
  'zero': 0,
  'aucun': 0,
  'aucune': 0,
  'sans': 0,
  'tsisy': 0,
  'deux': 2,
  'trois': 3,
  'quatre': 4,
  'cinq': 5,
  'six': 6,
  'sept': 7,
  'huit': 8,
  'neuf': 9,
  'dix': 10,
  'onze': 11,
  'douze': 12,
  'treize': 13,
  'quatorze': 14,
  'quinze': 15,
  'seize': 16,
  'vingt': 20,
  'roa': 2,
  'telo': 3,
  'efatra': 4,
  'dimy': 5,
  'enina': 6,
  'fito': 7,
  'valo': 8,
  'sivy': 9,
  'folo': 10,
};
const Set<String> _articles = {'un', 'une', 'iray', 'iraika'};

const Set<String> _neutres = {
  'de',
  'd',
  'des',
  'du',
  'mes',
  'les',
  'la',
  'le',
  'l',
  'nos',
  'poules',
  'poule',
  'poulet',
  'poulets',
  'sujet',
  'sujets',
  'akoho',
  'poussin',
  'poussins',
  'pondeuse',
  'pondeuses',
  'sont',
  'ont',
  'est',
  'a',
  'ete',
  'etaient',
  'y',
  'il',
  'elles',
  'ils',
  'j',
  'ai',
  'on',
  'eu',
  'en',
  'environ',
  'peu',
  'pres',
  'seulement',
  'que',
  'ny',
  'ireo',
  'dia',
  'no',
  'moyen',
  'moyenne',
  'total',
  'totale',
  'nombre',
  'nb',
  'aujourd',
  'hui',
  'ce',
  'matin',
  'soir',
  'cette',
  'nuit',
  'hier',
  'omaly',
  'androany',
  'maraina',
  'c',
  'fait',
  'faisait',
  'tao',
  'nisy',
  'misy',
  'bien',
};
const Set<String> _liaisons = {'et', 'sy', 'ary', 'puis', 'mais', 'avec'};

final RegExp _reMilliers =
    RegExp(r'(?<![\d.,])(\d{1,3})((?:[ \u00a0\u202f]\d{3})+)(?![\d.,])');
final RegExp _reDecimale = RegExp(r'(\d),(\d{1,2})(?!\d)');
final RegExp _reDegre = RegExp(r'°\s*c?(?![a-z])');
final RegExp _reChiffreLettre = RegExp(r'(\d)([a-z])');
final RegExp _reLettreChiffre = RegExp(r'([a-z])(\d)');
final RegExp _reSeparateur = RegExp(r'[,;/|\n+]| - |\.(?!\d)|(?<!\d)\.');
final RegExp _reAutre = RegExp(r'[^a-z0-9.| ]');
final RegExp _reNombre = RegExp(r'^\d+(?:\.\d+)?$');
final RegExp _reEspaces = RegExp(r'\s+');

List<_Jeton> _jetons(String message) {
  var t = sansAccents(message);
  t = t.replaceAllMapped(
      _reMilliers, (m) => '${m[1]}${m[2]!.replaceAll(RegExp(r'\D'), '')}');
  t = t.replaceAllMapped(_reDecimale, (m) => '${m[1]}.${m[2]}');
  t = t.replaceAll(_reDegre, ' degre ');
  t = t.replaceAll(_reSeparateur, ' | ');
  t = t.replaceAll(_reAutre, ' ');
  t = t.replaceAllMapped(_reChiffreLettre, (m) => '${m[1]} ${m[2]}');
  t = t.replaceAllMapped(_reLettreChiffre, (m) => '${m[1]} ${m[2]}');
  final w = t.trim().split(_reEspaces);

  final out = <_Jeton>[];
  for (var i = 0; i < w.length; i++) {
    final mot = w[i];
    if (mot.isEmpty) continue;
    final j = _Jeton();
    out.add(j);

    if (mot == '|' || _liaisons.contains(mot)) {
      j.separateur = true;
      continue;
    }
    if (_reNombre.hasMatch(mot)) {
      j.nombre = double.parse(mot);
      final p = mot.indexOf('.');
      j.milliers = p > 0 && p <= 3 && mot.length - p - 1 == 3;
      final avant = i > 0 ? w[i - 1] : '';
      final apres = i + 1 < w.length ? w[i + 1] : '';
      if (_avantNumero.contains(avant) || _autresUnites.contains(apres)) {
        j.nombre = null; // numéro, âge, durée, prix : pas une mesure
        continue;
      }
      if (apres == 'sac' || apres == 'sacs' || apres == 'gony') {
        // « 2 sacs de 50 kg » : seul le poids total est une mesure.
        var k = i + 2;
        if (k < w.length && w[k] == 'de') k++;
        final poids = k < w.length ? double.tryParse(w[k]) : null;
        if (poids != null && k + 1 < w.length && _unites[w[k + 1]] == 'kg') {
          j.nombre = j.nombre! * poids;
          j.unite = 'kg';
          i = k + 1;
        } else {
          j.nombre = null;
          i++;
        }
        continue;
      }
      final u = _unites[apres];
      if (u != null) {
        j.unite = u;
        i++;
      }
      continue;
    }

    // Zéro écrit en mots : « pas de », « pas eu de », « tsy nisy ».
    final suivant = i + 1 < w.length ? w[i + 1] : '';
    if (mot == 'pas') {
      var k = i + 1;
      if (k < w.length && w[k] == 'eu') k++;
      if (k < w.length && (w[k] == 'de' || w[k] == 'd')) {
        j
          ..nombre = 0
          ..enLettres = true;
        i = k;
        continue;
      }
    }
    if (mot == 'tsy' && (suivant == 'nisy' || suivant == 'misy')) {
      j
        ..nombre = 0
        ..enLettres = true;
      i++;
      continue;
    }
    final lettres = _nombresEnLettres[mot];
    if (lettres != null) {
      j
        ..nombre = lettres.toDouble()
        ..enLettres = true;
      continue;
    }
    if (_articles.contains(mot)) {
      j
        ..nombre = 1
        ..enLettres = true
        ..article = true;
      continue;
    }

    final r = racine(mot);
    final champ = _marqueursExacts[mot] ?? _marqueurs[r];
    if (champ != null && mot != 'temps') {
      j.champ = champ;
    } else if ((_marqueursFaibles[r] ?? _marqueursFaibles[mot]) != null) {
      j
        ..champ = _marqueursFaibles[r] ?? _marqueursFaibles[mot]
        ..faible = true;
    } else if (_pertes.contains(r) &&
        !w.skip(i + 1).take(3).any((x) => x == 'poids' || x == 'vue')) {
      j
        ..champ = _Champ.morts
        ..apresSeulement = true;
    } else if (_horsSuivi.contains(r) ||
        _motsDeSymptome.contains(r) ||
        _pertes.contains(r)) {
      // Tout le morceau de phrase est écarté.
      for (var k = out.length - 2; k >= 0 && !out[k].separateur; k--) {
        out[k].nombre = null;
        out[k].champ = null;
      }
      while (i + 1 < w.length &&
          w[i + 1] != '|' &&
          !_liaisons.contains(w[i + 1])) {
        i++;
      }
    } else if (_neutres.contains(mot)) {
      j.neutre = true;
    }
  }
  return out;
}

bool _compatible(_Jeton n, _Champ champ, bool faible) {
  final u = n.unite;
  if (n.enLettres && champ != _Champ.oeufs && champ != _Champ.morts) {
    return false;
  }
  switch (champ) {
    case _Champ.oeufs:
    case _Champ.morts:
      return u == null;
    case _Champ.aliment:
      return u == 'kg' || u == 'g' || (u == null && !faible);
    case _Champ.eau:
      return u == 'l' || u == 'ml' || u == 'cl' || (u == null && !faible);
    case _Champ.poids:
      return u == null || u == 'g' || u == 'kg';
    case _Champ.temp:
      return (u == null || u == 'deg') && n.nombre! <= 60;
  }
}

/// Rattache chaque nombre au mot le plus proche qui le nomme : juste
/// après (« 230 œufs ») ou juste avant (« œufs : 230 »), sans traverser
/// une virgule ni un autre nombre, et en respectant l'unité.
Map<_Champ, _Jeton> _associer(List<_Jeton> js) {
  final liens = <(double, int, int)>[]; // (coût, nombre, marqueur)
  var debut = 0;
  for (var i = 0; i < js.length; i++) {
    if (js[i].separateur) {
      debut = i + 1;
      continue;
    }
    final n = js[i];
    if (n.nombre == null) continue;

    // Ordre du morceau : « œufs 230 » (nom d'abord) ou « 230 œufs ».
    var nomDabord = false;
    for (var k = debut; k < js.length && !js[k].separateur; k++) {
      if (js[k].champ != null) {
        nomDabord = true;
        break;
      }
      if (js[k].nombre != null) break;
    }

    void chercher(int pas) {
      var d = 0.0;
      for (var k = i + pas; k >= 0 && k < js.length; k += pas) {
        final x = js[k];
        if (x.separateur || x.nombre != null) return;
        if (x.champ != null) {
          if (!_compatible(n, x.champ!, x.faible)) return;
          if (x.apresSeulement && pas > 0) return;
          if (n.enLettres && (pas < 0 ? !nomDabord || n.article : d > 2)) {
            return;
          }
          final contreOrdre = (pas > 0) == nomDabord;
          liens.add((d + (x.faible ? 1 : 0) + (contreOrdre ? 0.5 : 0), i, k));
          return;
        }
        d += x.neutre ? 1 : 2;
        if (d > 6) return;
      }
    }

    chercher(1);
    chercher(-1);
  }

  liens.sort((a, b) => a.$1.compareTo(b.$1));
  final res = <_Champ, _Jeton>{};
  for (final (_, i, k) in liens) {
    final champ = js[k].champ!;
    if (js[i].pris || js[k].pris || res.containsKey(champ)) continue;
    js[i].pris = true;
    js[k].pris = true;
    res[champ] = js[i];
  }
  // Une unité suffit parfois : « il fait 31 degrés », « 200 litres ».
  for (final n in js) {
    if (n.nombre == null || n.pris) continue;
    if (n.unite == 'deg' && n.nombre! <= 60) {
      res.putIfAbsent(_Champ.temp, () => n);
    } else if (n.unite == 'l' || n.unite == 'ml' || n.unite == 'cl') {
      res.putIfAbsent(_Champ.eau, () => n);
    }
  }
  return res;
}

// ---------------------------------------------------------------------
// Assistant
// ---------------------------------------------------------------------
class Assistant {
  SaisieDetectee? _enAttente;

  _IndexIntentions get _index => _IndexIntentions.instance;

  int _tour = 0; // fait varier les formulations

  // ----- Point d'entrée -----
  ReponseAssistant repondre(String message, ContexteLot? c) {
    final texte = motsDe(message).join(' ');
    final detresse = repondreDetresse(texte);
    if (detresse != null) {
      _enAttente = null;
      return detresse;
    }
    final reponse = _analyser(message, c);
    final soutien = empathie(texte);
    if (soutien == null ||
        reponse.saisieAConfirmer != null ||
        reponse.saisieConfirmee != null) {
      return reponse;
    }
    // Rien d'autre compris : on écoute au lieu de dire « pas compris ».
    if (reponse.intention == 'aide') {
      return ReponseAssistant(
        '$soutien Qu\'avez-vous remarqué ? Des morts, moins d\'appétit, des signes de maladie, ou autre chose ?',
        suggestions: const ['Comment va mon lot ?', 'Quelles alertes ?'],
        intention: 'soutien',
      );
    }
    return ReponseAssistant('$soutien\n\n${reponse.texte}',
        suggestions: reponse.suggestions, intention: reponse.intention);
  }

  ReponseAssistant _analyser(String message, ContexteLot? c) {
    final msg = message.trim();
    if (msg.isEmpty) return _aide();
    final liste = motsDe(msg);
    final tok = liste.toSet();
    final interrogatif = msg.contains('?') ||
        tok.any(_questions.contains) ||
        _tournureQuestion.hasMatch(liste.join(' '));
    final saisie = interrogatif ? null : _extraireSaisie(msg);

    // 1. Saisie en attente : correction, annulation ou confirmation
    final attente = _enAttente;
    if (attente != null) {
      // « non, 650 œufs », « et 2 morts », « c'était hier » : on corrige.
      if (saisie != null &&
          (!saisie.vide ||
              saisie.dateExplicite ||
              (saisie.mortsEnTotal && attente.nbMorts != null))) {
        return _proposerSaisie(_fusionner(attente, saisie), c, corrige: true);
      }
      if (!interrogatif && tok.any(_non.contains)) {
        _enAttente = null;
        return const ReponseAssistant('D\'accord, j\'annule cette saisie.',
            intention: 'saisie');
      }
      if (!interrogatif && tok.any(_oui.contains)) {
        _enAttente = null;
        return ReponseAssistant('C\'est noté.',
            intention: 'saisie', saisieConfirmee: attente);
      }
    }

    // 2. Saisie en langage naturel
    if (saisie != null && !saisie.vide) return _proposerSaisie(saisie, c);

    // Vente, achat, prix : ce n'est pas un relevé du jour.
    if (!interrogatif &&
        liste.any((w) => _horsSuivi.contains(racine(w))) &&
        liste.any((w) => double.tryParse(w) != null)) {
      return const ReponseAssistant(
        'Les ventes, les achats et les prix se notent dans Comptabilité : ils servent à calculer votre marge. Ici, je note le suivi du jour : œufs ramassés, morts, aliment, eau, poids, température.',
        suggestions: ['Quelle marge ?', 'Comment va mon lot ?'],
        intention: 'finances',
      );
    }

    // 3. Discussion courante, puis salutation ou remerciement seuls
    final bavardage = repondreBavardage(liste.join(' '), _tour);
    if (bavardage != null) {
      _tour++;
      return bavardage;
    }
    if (tok.every(_mercis.contains) &&
        (tok.contains('merci') ||
            tok.contains('misaotra') ||
            tok.contains('thanks'))) {
      return const ReponseAssistant(
        'Avec plaisir ! Je reste là si vous avez un relevé à noter ou une question sur votre lot.',
        suggestions: ['Comment va mon lot ?', 'Quelles alertes ?'],
        intention: 'remerciement',
      );
    }
    if (tok.every(_salutations.contains) &&
        tok.any(_noyauSalutation.contains)) {
      return _salutation(tok.contains('salama') ||
          tok.contains('manao') ||
          tok.contains('manahoana'));
    }
    if (attente == null &&
        tok.length <= 2 &&
        tok.every((w) => _oui.contains(w) || _non.contains(w))) {
      return const ReponseAssistant(
        'Je n\'ai pas de saisie en attente. Dictez-moi un relevé (« 230 œufs, 2 morts ») ou posez une question.',
        suggestions: ['Comment va mon lot ?', 'Quelles alertes ?'],
        intention: 'saisie',
      );
    }

    // 4. Intention, départagée avec les signes de maladie reconnus
    final classement = _index.classer(_index
        .mots(liste.where((w) => !_salutationsFranches.contains(w)).join(' ')));
    final id = classement.isEmpty ? '' : classement.first.$1;
    final score = classement.isEmpty ? 0.0 : classement.first.$2;

    final signes = c == null
        ? const <DiagnosticMaladie>[]
        : diagnostiquer(c.maladies, msg, ageJours: c.ageJours);
    final nbSignes = signes.isEmpty
        ? 0
        : signes.map((d) => d.signes.length).reduce(math.max);
    final plutotMaladie = id == 'diagnostic' ||
        (nbSignes >= 2 && score < ReglagesAssistant.seuilFaceAuxSignes) ||
        (nbSignes == 1 &&
            score <
                (interrogatif
                    ? ReglagesAssistant.seuilFaceAUnSigne
                    : ReglagesAssistant.seuilFaceAuxSignes));
    if (c != null && nbSignes > 0 && plutotMaladie) return _diagnostic(msg, c);

    if (score >= ReglagesAssistant.seuilIntention) {
      return _repondreIntention(id, msg, c);
    }

    // 5. Repli : proposer les demandes les plus proches
    return _aide(inconnu: true, proches: [
      for (final (i, s) in classement.take(3))
        if (s >= ReglagesAssistant.seuilSuggestion && i != 'aide')
          _intents.firstWhere((x) => x.id == i).question,
    ]);
  }

  /// Mots qui font d'un message une salutation.
  static const Set<String> _noyauSalutation = {
    ..._salutationsFranches,
    'manao',
    'ahoana',
    'akory',
    'kaiz',
    'aiz',
    'aoana',
    'cc',
  };

  /// Salutations sans autre sens possible, ignorées dans une demande
  /// (« Bonjour, comment va mon lot ? »).
  static const Set<String> _salutationsFranches = {
    'bonjour',
    'bonsoir',
    'salut',
    'coucou',
    'hello',
    'hi',
    'hey',
    'bjr',
    'slt',
    'salama',
    'manahoana',
  };

  ReponseAssistant _salutation(bool malgache) => ReponseAssistant(
        '${malgache ? 'Salama ! ' : 'Bonjour ! '}Dites-moi ce que vous avez relevé aujourd\'hui (par exemple « 230 œufs, 2 morts ») ou posez une question sur votre lot.',
        suggestions: const [
          'Comment va mon lot ?',
          '230 œufs, 2 morts',
          'Quelles alertes ?'
        ],
        intention: 'salutation',
      );

  ReponseAssistant _repondreIntention(String id, String msg, ContexteLot? c) {
    if (id == 'aide') return _aide();
    if (c == null) return _sansLot(id);
    switch (id) {
      case 'diagnostic':
        return _diagnostic(msg, c);
      case 'resume':
        return _resume(c);
      case 'alertes':
        return _alertes(c);
      case 'ponte':
        return _ponte(c);
      case 'prevision_oeufs':
        return _previsionOeufs(c);
      case 'aliment':
        return _besoin(c, aliment: true);
      case 'eau':
        return _besoin(c, aliment: false);
      case 'vaccins':
        return _vaccins(c);
      case 'mortalite':
        return _mortalite(c);
      case 'poids':
        return _poids(c);
      case 'marge':
        return _marge(c);
      case 'reforme':
        return _reforme(c);
      case 'ambiance':
        return _ambiance(c);
    }
    return _aide(inconnu: true);
  }

  // ----- Saisie -----
  /// Complète ou corrige la saisie en attente avec ce qui vient d'être dit.
  SaisieDetectee _fusionner(SaisieDetectee a, SaisieDetectee b) =>
      SaisieDetectee(
        date: b.dateExplicite ? b.date : a.date,
        dateExplicite: a.dateExplicite || b.dateExplicite,
        mortsEnTotal:
            b.mortsEnTotal || (b.nbMorts == null && a.mortsEnTotal),
        nbOeufs: b.nbOeufs ?? a.nbOeufs,
        nbMorts: b.nbMorts ?? a.nbMorts,
        alimentKg: b.alimentKg ?? a.alimentKg,
        eauLitres: b.eauLitres ?? a.eauLitres,
        poidsMoyenG: b.poidsMoyenG ?? a.poidsMoyenG,
        temperatureC: b.temperatureC ?? a.temperatureC,
      );

  ReponseAssistant _proposerSaisie(SaisieDetectee s, ContexteLot? c,
      {bool corrige = false}) {
    if (c == null) return _sansLot('saisie');
    ReponseAssistant refus(String texte) =>
        ReponseAssistant(texte, intention: 'saisie');

    final eff = c.effectifActuel;
    if (s.date.isBefore(jour(c.elevage.dateArrivee))) {
      return refus(
          'Ce relevé est daté du ${jourFr(s.date)}, avant l\'arrivée du lot (${jourFr(c.elevage.dateArrivee)}) : vérifiez la date et recommencez.');
    }
    if (s.nbOeufs != null &&
        s.nbOeufs! > 0 &&
        c.elevage.typeProd != TypeProd.pondeuse) {
      return refus(
          'J\'ai compris ${formaterMilliers(s.nbOeufs!)} œufs, mais ce lot est un lot de poulets de chair : je ne note les œufs que pour les pondeuses.');
    }
    if (s.nbOeufs != null && s.nbOeufs! > eff * 1.2) {
      return refus(
          'J\'ai compris ${formaterMilliers(s.nbOeufs!)} œufs, mais il reste ${formaterMilliers(eff)} sujets : vérifiez le nombre et recommencez.');
    }
    // Morts déjà notés ce jour-là : les nouveaux s'y ajoutent.
    var deja = 0;
    for (final j in c.serie) {
      if (j.date == s.date) deja = j.nbMorts;
    }
    final vivants = s.mortsEnTotal ? eff + deja : eff;
    if (s.nbMorts != null && s.nbMorts! > vivants) {
      return refus(
          'J\'ai compris ${s.nbMorts} morts, mais il ne reste que ${formaterMilliers(vivants)} sujets : vérifiez le nombre et recommencez.');
    }
    var cumul = '';
    if (s.nbMorts != null && deja > 0) {
      final quand = s.date == jour(c.aujourdhui) ? 'aujourd\'hui' : 'ce jour-là';
      cumul = s.mortsEnTotal
          ? ' Ce total remplace les $deja mort${deja > 1 ? 's' : ''} déjà noté${deja > 1 ? 's' : ''} $quand.'
          : ' Ces morts s\'ajoutent aux $deja déjà noté${deja > 1 ? 's' : ''} $quand, soit ${s.nbMorts! + deja} au total (si ${s.nbMorts} est le total du jour, dites « ${s.nbMorts} morts au total »).';
    }
    _enAttente = s;
    final multi = c.repartition.length > 1
        ? ' Elle sera répartie entre vos ${c.repartition.length} bâtiments selon leur effectif.'
        : '';
    return ReponseAssistant(
      '${corrige ? 'J\'ai corrigé' : 'J\'ai compris'} : ${s.resume()}.$cumul$multi Je l\'enregistre ?',
      suggestions: const ['Oui, enregistrer', 'Non, annuler'],
      intention: 'saisie',
      saisieAConfirmer: s,
    );
  }

  SaisieDetectee _extraireSaisie(String msg) {
    final js = _jetons(msg);
    final champs = _associer(js);

    final mots = motsDe(msg);
    var recul = 0;
    for (var i = 0; i < mots.length; i++) {
      if (mots[i] == 'hier' || mots[i] == 'omaly') {
        final avant = i > 0 ? mots[i - 1] : '';
        recul =
            (avant == 'avant' || avant == 'afak' || avant == 'afaka') ? 2 : 1;
        break;
      }
    }

    int? entier(_Champ ch) {
      final n = champs[ch];
      if (n == null) return null;
      return (n.milliers ? n.nombre! * 1000 : n.nombre!).round();
    }

    double? mesure(_Champ ch) {
      final n = champs[ch];
      if (n == null) return null;
      final v = n.nombre!;
      switch (ch) {
        case _Champ.aliment:
          return n.unite == 'g' ? v / 1000 : v;
        case _Champ.eau:
          return n.unite == 'ml' ? v / 1000 : (n.unite == 'cl' ? v / 100 : v);
        case _Champ.poids:
          // Sans unité, un petit nombre est en kilos (« poids 1,8 »).
          return (n.unite == 'kg' || (n.unite == null && v < 10))
              ? v * 1000
              : v;
        default:
          return v;
      }
    }

    var total = mots.contains('total');
    for (var i = 1; i < mots.length; i++) {
      if (mots[i] == 'tout' && mots[i - 1] == 'en') total = true;
    }

    return SaisieDetectee(
      date: ajouterJours(jour(DateTime.now()), -recul),
      dateExplicite: recul > 0,
      mortsEnTotal: total,
      nbOeufs: entier(_Champ.oeufs),
      nbMorts: entier(_Champ.morts),
      alimentKg: mesure(_Champ.aliment),
      eauLitres: mesure(_Champ.eau),
      poidsMoyenG: mesure(_Champ.poids),
      temperatureC: mesure(_Champ.temp),
    );
  }

  // ----- Réponses -----
  ReponseAssistant _sansLot(String id) => ReponseAssistant(
        'Je n\'ai pas encore de lot à analyser. Créez d\'abord un lot dans l\'onglet Lots.',
        intention: id,
      );

  ReponseAssistant _aide(
      {bool inconnu = false, List<String> proches = const []}) {
    if (inconnu && proches.isNotEmpty) {
      return ReponseAssistant(
        'Je n\'ai pas bien compris. Vouliez-vous dire : ${proches.map((q) => '« $q »').join(' ou ')} ? Vous pouvez aussi me dicter un relevé, par exemple « 230 œufs, 2 morts ».',
        suggestions: proches,
        intention: 'aide',
      );
    }
    return ReponseAssistant(
      '${inconnu ? 'Je n\'ai pas bien compris. ' : ''}Je peux : enregistrer votre suivi du jour (« 230 œufs, 2 morts, 52 kg d\'aliment »), résumer votre lot, lister les alertes, prévoir les œufs, l\'aliment et l\'eau, rappeler les vaccins, estimer la marge, dire quand réformer les poules, et vous aider à repérer une maladie d\'après les symptômes.',
      suggestions: const [
        'Comment va mon lot ?',
        'Quelles alertes ?',
        'Combien d\'œufs cette semaine ?'
      ],
      intention: 'aide',
    );
  }

  Prevision? _prev(List<Prevision> ps, String code) {
    for (final p in ps) {
      if (p.code == code) return p;
    }
    return null;
  }

  String _puces(Iterable<String> l) => l.map((x) => '• $x').join('\n');

  ReponseAssistant _resume(ContexteLot c) {
    final b = StringBuffer(
        'Lot « ${c.elevage.nom} » : ${formaterMilliers(c.effectifActuel)} sujets sur ${formaterMilliers(c.effectifInitial)} (pertes cumulées ${formaterNombre(c.mortaliteCumPct)} %), jour ${c.ageJours}, semaine ${c.semaine}.');
    final j = c.dernierJour;
    if (j != null) {
      final p = <String>[
        if (j.nbOeufs != null)
          '${formaterMilliers(j.nbOeufs!)} œufs${j.tauxPonte == null ? '' : ' (${formaterNombre(j.tauxPonte!, 0)} %)'}',
        '${j.nbMorts} mort${j.nbMorts > 1 ? 's' : ''}',
        if (j.alimentKg != null)
          '${formaterNombre(j.alimentKg!, 0)} kg d\'aliment',
        if (j.eauLitres != null) '${formaterNombre(j.eauLitres!, 0)} L d\'eau',
      ];
      b.write('\nDernier suivi (${jourFr(j.date)}) : ${p.join(', ')}.');
    } else {
      b.write('\nAucun suivi enregistré pour l\'instant.');
    }
    final pertes = c.serie.where((x) => x.nbMorts > 0).toList();
    if (pertes.isNotEmpty) {
      final recentes =
          pertes.length > 5 ? pertes.sublist(pertes.length - 5) : pertes;
      b.write(
          '\n${pertes.length > 5 ? 'Dernières pertes' : 'Pertes'} : ${recentes.map((x) => '${x.nbMorts} mort${x.nbMorts > 1 ? 's' : ''} le ${dateFr(x.date)}').join(', ')}.');
    }
    final al = calculerAlertes(c)
        .where((a) => a.niveau != NiveauAlerte.info)
        .toList()
      ..sort((a, b) => b.niveau.poids.compareTo(a.niveau.poids));
    b.write(al.isEmpty
        ? '\nAucune alerte importante.'
        : '\nPoints d\'attention :\n${_puces(al.take(3).map((a) => a.titre))}');
    return ReponseAssistant(b.toString(),
        suggestions: const [
          'Quelles alertes ?',
          'Combien d\'œufs cette semaine ?'
        ],
        intention: 'resume');
  }

  ReponseAssistant _alertes(ContexteLot c) {
    final tout = calculerAlertes(c)
      ..sort((a, b) => b.niveau.poids.compareTo(a.niveau.poids));
    final graves = tout.where((a) => a.niveau != NiveauAlerte.info).toList();
    if (graves.isEmpty) {
      final rappels = tout.length;
      return ReponseAssistant(
        'Aucune alerte pour le moment.${rappels > 0 ? ' $rappels rappel${rappels > 1 ? 's' : ''} à consulter : ${tout.first.titre}.' : ''}',
        intention: 'alertes',
      );
    }
    String nom(NiveauAlerte n) =>
        n == NiveauAlerte.critique ? 'Critique' : 'Attention';
    final b = StringBuffer(
        _puces(graves.take(5).map((a) => '${nom(a.niveau)} : ${a.titre}')));
    final premiere = graves.first;
    b.write('\n\n${premiere.detail}');
    if (premiere.action != null) b.write('\nConseil : ${premiere.action}');
    return ReponseAssistant(b.toString(),
        suggestions: const ['Comment va mon lot ?', 'Prochain vaccin ?'],
        intention: 'alertes');
  }

  ReponseAssistant _ponte(ContexteLot c) {
    if (c.elevage.typeProd != TypeProd.pondeuse) {
      return const ReponseAssistant(
          'Le taux de ponte ne concerne que les pondeuses.',
          intention: 'ponte');
    }
    final pts = c.serie.where((j) => j.tauxPonte != null).toList();
    if (pts.isEmpty) {
      return const ReponseAssistant(
          'Je n\'ai pas encore d\'œufs enregistrés. Dites par exemple « 230 œufs ».',
          intention: 'ponte');
    }
    final dernier = pts.last;
    final m7 = moyenne(pts.reversed.take(7).map((j) => j.tauxPonte!));
    final cible = cibleTauxPonte(c, c.semaine);
    final b = StringBuffer(
        'Ponte du ${jourFr(dernier.date)} : ${formaterNombre(dernier.tauxPonte!)} % (${formaterMilliers(dernier.nbOeufs!)} œufs). Moyenne sur 7 jours : ${formaterNombre(m7)} %.');
    if (cible != null) {
      final e = m7 - cible;
      final points = formaterNombre(e.abs(), 0);
      final position = points == '0'
          ? 'au niveau du guide'
          : '$points point${points == '1' ? '' : 's'} ${e >= 0 ? 'au-dessus' : 'en dessous'}';
      b.write(
          '\nLe guide donne ${formaterNombre(cible, 0)} % pour la semaine ${c.semaine} : vous êtes $position.');
    }
    return ReponseAssistant(b.toString(),
        suggestions: const [
          'Combien d\'œufs cette semaine ?',
          'Quelles alertes ?'
        ],
        intention: 'ponte');
  }

  ReponseAssistant _previsionOeufs(ContexteLot c) {
    if (c.elevage.typeProd != TypeProd.pondeuse) {
      return const ReponseAssistant(
          'La prévision d\'œufs ne concerne que les pondeuses.',
          intention: 'prevision_oeufs');
    }
    final ps = calculerPrevisions(c);
    final o = _prev(ps, 'oeufs_7j');
    final t = _prev(ps, 'ponte');
    if (o == null || o.valeur == null) {
      return const ReponseAssistant(
          'Il me faut au moins 5 jours récents de saisie d\'œufs pour faire une prévision.',
          intention: 'prevision_oeufs');
    }
    return ReponseAssistant(
      'Environ ${formaterMilliers(o.valeur!)} œufs sur les 7 prochains jours. ${o.detail ?? ''}\nTaux de ponte prévu : ${formaterNombre(t?.valeur ?? 0, 0)} % en moyenne. ${t?.detail ?? ''}',
      suggestions: const ['Quelle marge ?', 'Combien d\'aliment ?'],
      intention: 'prevision_oeufs',
    );
  }

  String _repas(ContexteLot c) {
    if (c.elevage.typeProd == TypeProd.chair)
      return 'Répartissez en 4 à 5 repas par jour.';
    if (c.semaine <= 8)
      return 'Répartissez en 4 repas par jour, et remplacez l\'aliment non mangé chaque matin.';
    if (c.semaine <= 20)
      return 'Donnez 2 repas à heures fixes (par exemple 8 h et 14 h).';
    return 'Donnez 2 repas à heures fixes (par exemple 8 h et 16 h) : le repas du soir aide la formation des œufs.';
  }

  ReponseAssistant _besoin(ContexteLot c, {required bool aliment}) {
    final n = c.normeSemaine();
    final ps = calculerPrevisions(c);
    final p = _prev(ps, aliment ? 'aliment_7j' : 'eau_7j');
    final b = StringBuffer();
    final unitaire = aliment ? n?.alimentGJour : n?.eauMlJour;
    if (unitaire != null && c.effectifActuel > 0) {
      final total = unitaire * c.effectifActuel / 1000;
      b.write(
          'Aujourd\'hui : environ ${formaterQuantite(total)} ${aliment ? 'kg d\'aliment' : 'L d\'eau'} pour ${formaterMilliers(c.effectifActuel)} sujets (${formaterNombre(unitaire, 0)} ${aliment ? 'g' : 'ml'} par sujet, norme de la semaine ${c.semaine}).');
    }
    if (p != null && p.valeur != null) {
      if (b.isNotEmpty) b.write('\n');
      b.write(
          'Sur 7 jours : ${formaterMilliers(p.valeur!)} ${p.unite}. ${p.detail ?? ''}');
    }
    if (b.isEmpty) {
      b.write(
          'Je n\'ai pas de norme pour cette semaine : saisissez quelques jours de consommation pour que je puisse estimer.');
    }
    if (aliment) {
      b.write('\n${_repas(c)}');
    } else {
      b.write(
          '\nL\'eau propre ne doit jamais manquer ; lavez les abreuvoirs chaque jour.');
    }
    return ReponseAssistant(b.toString(),
        suggestions: const ['Quelle marge ?', 'Quelles alertes ?'],
        intention: aliment ? 'aliment' : 'eau');
  }

  ReponseAssistant _vaccins(ContexteLot c) {
    final aujourdhui = c.aujourdhui;
    final planifies = c.vaccinations
        .where((v) => v.statut == StatutVaccin.planifie)
        .toList()
      ..sort((a, b) => a.datePrevue.compareTo(b.datePrevue));
    if (planifies.isEmpty) {
      return const ReponseAssistant(
          'Aucun vaccin ou soin n\'est planifié pour ce lot.',
          intention: 'vaccins');
    }
    final retard = planifies.where((v) => v.enRetard(aujourdhui)).toList();
    final avenir = planifies.where((v) => !v.enRetard(aujourdhui)).toList();
    final b = StringBuffer();
    if (retard.isNotEmpty) {
      b.write(
          'En retard (${retard.length}) :\n${_puces(retard.take(4).map((v) => '${v.nomVaccin} : prévu ${jourFr(v.datePrevue)}'))}\nSi c\'est déjà fait, marquez-les dans l\'onglet Santé.\n');
    }
    if (avenir.isNotEmpty) {
      b.write(
          'À venir :\n${_puces(avenir.take(3).map((v) => '${jourFr(v.datePrevue)} : ${v.nomVaccin} (${v.maladieCiblee})'))}');
      final d0 = avenir.first.datePrevue;
      b.write(
          '\n${consigneVaccin(c, avenir.where((v) => v.datePrevue == d0).toList())}');
    }
    return ReponseAssistant(b.toString().trim(),
        suggestions: const ['Quelles alertes ?', 'Comment va mon lot ?'],
        intention: 'vaccins');
  }

  ReponseAssistant _mortalite(ContexteLot c) {
    final j = c.dernierJour;
    // Les 7 derniers jours du calendrier, pas les 7 derniers relevés.
    final debut = ajouterJours(c.aujourdhui, -6);
    final sept = c.serie
        .where((x) => !x.date.isBefore(debut))
        .fold<int>(0, (s, x) => s + x.nbMorts);
    final b = StringBuffer(
        '${formaterMilliers(c.effectifMort)} sujets morts depuis l\'arrivée (${formaterNombre(c.mortaliteCumPct)} %).');
    if (j != null) {
      b.write(
          '\nDernier suivi (${jourFr(j.date)}) : ${j.nbMorts} mort${j.nbMorts > 1 ? 's' : ''}. Sur les 7 derniers jours : $sept.');
    }
    final e = _prev(calculerPrevisions(c), 'effectif_30j');
    if (e != null && e.detail != null) b.write('\n${e.detail}');
    return ReponseAssistant(b.toString(),
        suggestions: const ['Quelles alertes ?', 'Mes poules sont malades'],
        intention: 'mortalite');
  }

  ReponseAssistant _poids(ContexteLot c) {
    final mesures = c.serie.where((j) => j.poidsMoyenG != null).toList();
    if (mesures.isEmpty) {
      return const ReponseAssistant(
          'Aucune pesée enregistrée. Pesez 1 sujet sur 10 une fois par semaine, puis dites par exemple « poids 1650 g ».',
          intention: 'poids');
    }
    final m = mesures.last;
    final cible = poidsCibleAge(c, m.ageJours);
    final b = StringBuffer(
        'Dernière pesée (${jourFr(m.date)}) : ${formaterMilliers(m.poidsMoyenG!)} g en moyenne.');
    if (cible != null && cible > 0) {
      b.write(
          ' Le guide attend ${formaterMilliers(cible)} g à cet âge (vous êtes à ${formaterNombre(m.poidsMoyenG! / cible * 100, 0)} %).');
    }
    final p = _prev(calculerPrevisions(c), 'croissance');
    if (p != null && p.valeur != null) {
      b.write(
          '\nPoids prévu à la fin de la semaine : ${formaterMilliers(p.valeur!)} g.');
    }
    return ReponseAssistant(b.toString(), intention: 'poids');
  }

  ReponseAssistant _marge(ContexteLot c) {
    final m = _prev(calculerPrevisions(c), 'marge');
    if (m == null) {
      // Poulets de chair : pas de marge prévue, mais le bilan saisi existe.
      if (c.lignes.isEmpty) {
        return const ReponseAssistant(
            'Je n\'ai pas encore de comptes pour ce lot. Ajoutez vos achats et vos ventes dans Comptabilité pour suivre la marge.',
            intention: 'marge');
      }
      final bilan = c.bilan;
      return ReponseAssistant(
          'Bilan enregistré : produits ${formaterMilliers(bilan.totalProduits)} Ar, charges ${formaterMilliers(bilan.totalCharges)} Ar, soit une marge de ${bilan.marge < 0 ? '−' : ''}${formaterMilliers(bilan.marge.abs())} Ar.',
          intention: 'marge');
    }
    final b = StringBuffer();
    if (m.valeur != null) {
      b.write(
          'Marge estimée sur 30 jours : ${m.valeur! < 0 ? '−' : ''}${formaterMilliers(m.valeur!.abs())} Ar.\n');
    }
    b.write(m.detail ?? '');
    final bilan = c.bilan;
    if (c.lignes.isNotEmpty) {
      b.write(
          '\nBilan enregistré : produits ${formaterMilliers(bilan.totalProduits)} Ar, charges ${formaterMilliers(bilan.totalCharges)} Ar.');
    }
    return ReponseAssistant(b.toString().trim(),
        suggestions: const [
          'Quand vendre les poules ?',
          'Combien d\'œufs cette semaine ?'
        ],
        intention: 'marge');
  }

  ReponseAssistant _reforme(ContexteLot c) {
    final r = _prev(calculerPrevisions(c), 'reforme');
    if (r == null) {
      return ReponseAssistant(
        c.elevage.typeProd == TypeProd.pondeuse
            ? 'La réforme se calcule à partir de la 21e semaine, avec au moins 5 jours de ponte enregistrés.'
            : 'Vente visée pour ce lot : ${c.elevage.ageVenteVise} jours, le ${jourFr(c.elevage.dateVente)}.',
        intention: 'reforme',
      );
    }
    return ReponseAssistant(r.detail ?? '',
        suggestions: const ['Quelle marge ?'], intention: 'reforme');
  }

  ReponseAssistant _ambiance(ContexteLot c) {
    final n = c.normeSemaine();
    if (n == null) {
      return const ReponseAssistant(
          'Je n\'ai pas de normes pour ce type de lot.',
          intention: 'ambiance');
    }
    final p = <String>[
      if (n.tempAmbianteC != null)
        'température du bâtiment : ${formaterNombre(n.tempAmbianteC!, 0)} °C',
      if (n.densiteMaxM2 != null)
        'densité maximale : ${n.densiteMaxM2} sujets/m²',
      if (n.lumiereWM2 != null && n.lumiereWM2 != '0')
        'lumière : ${n.lumiereWM2} W/m²${n.lumiereHeures == null ? '' : ' pendant ${n.lumiereHeures} h'}',
      if (n.lumiereWM2 == '0') 'lumière artificielle : arrêtée',
      if (n.alimentGJour != null)
        'aliment : ${formaterNombre(n.alimentGJour!, 0)} g par sujet et par jour${n.typeAliment == null ? '' : ' (${n.typeAliment})'}',
      if (n.eauMlJour != null)
        'eau : ${formaterNombre(n.eauMlJour!, 0)} ml par sujet et par jour',
      if (n.poidsCibleG != null)
        'poids visé : ${formaterMilliers(n.poidsCibleG!)} g',
    ];
    final actuelle = c.densiteM2;
    return ReponseAssistant(
      'Normes de la semaine ${c.semaine} :\n${_puces(p)}${c.surfaceTotaleM2 > 0 ? '\nVotre densité actuelle : ${formaterNombre(actuelle)} sujets/m².' : ''}',
      suggestions: const ['Quelles alertes ?', 'Combien d\'aliment ?'],
      intention: 'ambiance',
    );
  }

  ReponseAssistant _diagnostic(String msg, ContexteLot c) {
    final res = diagnostiquer(c.maladies, msg, ageJours: c.ageJours);
    if (res.isEmpty) {
      return const ReponseAssistant(
        'Décrivez ce que vous voyez : toux, diarrhée (couleur), plumes hérissées, perte d\'appétit, nodules sur la tête, baisse de ponte, morts rapides…',
        suggestions: [
          'Toux et diarrhée jaune',
          'Nodules sur la tête',
          'Fanina sy tsy mihinana',
          'Plumes hérissées et ne mange pas',
          'mievona ny akoho',
        ],
        intention: 'diagnostic',
      );
    }
    final b = StringBuffer(
        'Selon les signes décrits, voici les maladies qui y ressemblent le plus :\n');
    for (final d in res) {
      b.write(
          '\n• ${d.maladie.nom} (indice ${formaterNombre(d.part * 100, 0)} %)${d.signes.isEmpty ? '' : ' : signes reconnus : ${d.signes.join(', ')}'}.');
    }
    final top = res.first.maladie;
    b.write('\n\n${top.nom} : ${top.symptomes}');
    b.write(
        '\n\nC\'est une aide, pas un diagnostic. Isolez les sujets malades, et appelez un vétérinaire si les morts sont rapides, si plusieurs sujets sont touchés ou si la ponte chute.');
    if (res.any((d) => d.maladie.nom.toLowerCase().contains('grippe'))) {
      b.write(
          ' En cas de mort très rapide de nombreux sujets, signalez-le sans attendre aux services vétérinaires.');
    }
    return ReponseAssistant(b.toString(),
        suggestions: const ['Quelles alertes ?', 'Prochain vaccin ?'],
        intention: 'diagnostic');
  }
}
