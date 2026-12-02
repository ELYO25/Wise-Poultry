// =====================================================================
// assistant.dart : assistant conversationnel 100 % hors ligne.
//
// Comment il comprend un message :
//  1. confirmation d'une saisie en attente (oui / non / eny / tsia) ;
//  2. saisie en langage naturel : « ce matin 230 œufs, 2 morts »,
//     extraction par expressions régulières (français et malgache) ;
//  3. intention : similarité cosinus TF-IDF entre le message et les
//     phrases d'exemple de chaque intention (_intents ci-dessous) ;
//  4. à défaut, essai de diagnostic par symptômes ;
//  5. à défaut, message d'aide avec des exemples.
//
// L'assistant ne modifie jamais la base : une saisie détectée est
// renvoyée à l'écran, qui l'enregistre après confirmation de l'éleveur
// (AppState.saisirSuivi, voir repartirSaisie pour plusieurs bâtiments).
//
// Il comprend le malagasy (mots-clés) mais répond pour l'instant en
// français : les textes de réponse sont dans ce fichier, à traduire.
// =====================================================================
import 'dart:math' as math;

import '../data/models.dart';
import 'alertes.dart';
import 'previsions.dart';

// ---------------------------------------------------------------------
// Types échangés avec l'écran
// ---------------------------------------------------------------------
class SaisieDetectee {
  final DateTime date;
  final int? nbOeufs;
  final int? nbMorts;
  final double? alimentKg;
  final double? eauLitres;
  final double? poidsMoyenG;
  final double? temperatureC;

  const SaisieDetectee({
    required this.date,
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
      if (alimentKg != null) 'aliment ${formaterNombre(alimentKg!, 1)} kg',
      if (eauLitres != null) 'eau ${formaterNombre(eauLitres!, 0)} L',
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
/// Poids et température sont repris tels quels pour chaque bâtiment.
List<SaisieTrano> repartirSaisie(
  SaisieDetectee s,
  List<ElevageTrano> repartition,
  Map<int, int> effectifs,
) {
  if (repartition.isEmpty) return const [];
  final poids = [
    for (final r in repartition)
      math.max(1, effectifs[r.id] ?? r.effectifInitial).toDouble(),
  ];
  final total = poids.fold<double>(0, (a, b) => a + b);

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
// Intentions : phrases d'exemple (français + teny dago)
// ---------------------------------------------------------------------
class _Intent {
  final String id;
  final List<String> phrases;
  const _Intent(this.id, this.phrases);
}

const List<_Intent> _intents = [
  _Intent('salutation', [
    'bonjour',
    'bonsoir',
    'salut',
    'hello',
    'salama',
    'manao ahoana',
    'kaiz',
    'aiz eh',
    'kaiz eh',
    'de aoana',
    'hi'
  ]),
  _Intent('aide', [
    'aide',
    'aidez moi',
    'que sais tu faire',
    'que peux tu faire',
    'comment ca marche',
    'inona no azonao atao',
    'fanampiana',
  ]),
  _Intent('resume', [
    'comment va mon lot',
    'resume du jour',
    'situation du lot',
    'etat du lot',
    'bilan du jour',
    'resume',
    'ahoana ny akoho',
  ]),
  _Intent('alertes', [
    'alertes',
    'problemes',
    'points d attention',
    'y a t il un probleme',
    'quelles alertes',
    'fampitandremana',
    'olana',
    'tsy mety',
  ]),
  _Intent('ponte', [
    'taux de ponte',
    'production d oeufs',
    'combien d oeufs aujourd hui',
    'ma ponte',
    'ponte actuelle',
    'taha panatodizana',
    'isan ny atody',
  ]),
  _Intent('prevision_oeufs', [
    'prevision oeufs',
    'combien d oeufs cette semaine',
    'oeufs semaine prochaine',
    'combien d oeufs vais je avoir',
    'oeufs demain',
    'vinavina atody',
  ]),
  _Intent('aliment', [
    'combien d aliment',
    'quantite d aliment',
    'besoin en aliment',
    'provende a prevoir',
    'alimentation',
    'repas',
    'sakafo ilaina',
    'ohatrinona ny sakafo',
  ]),
  _Intent('eau', [
    'combien d eau',
    'besoin en eau',
    'consommation d eau',
    'abreuvoir',
    'rano ilaina',
    'ohatrinona ny rano',
  ]),
  _Intent('vaccins', [
    'prochain vaccin',
    'calendrier de vaccination',
    'quand vacciner',
    'vaccin',
    'vaksiny',
    'vaksiny manaraka',
    'vermifuge',
    'kankana',
  ]),
  _Intent('mortalite', [
    'mortalite',
    'combien de morts',
    'pertes',
    'poules mortes',
    'nombre de morts',
    'firy ny maty',
  ]),
  _Intent('poids', [
    'poids moyen',
    'croissance',
    'pesee',
    'poids des poules',
    'lanjan ny akoho',
    'lanja',
  ]),
  _Intent('marge', [
    'marge',
    'rentabilite',
    'benefice',
    'combien je gagne',
    'argent',
    'cout',
    'prix de revient',
    'tombony',
    'fandaniana',
  ]),
  _Intent('reforme', [
    'quand vendre les poules',
    'reforme',
    'poule reformee',
    'vendre les poules',
    'poularde',
    'fotoana hamidy',
    'amidy ny akoho',
  ]),
  _Intent('ambiance', [
    'temperature ideale',
    'chauffage',
    'lumiere',
    'densite',
    'combien de poules par m2',
    'normes de la semaine',
    'conditions d elevage',
    'normes',
    'hafanana',
    'hazavana',
  ]),
  _Intent('diagnostic', [
    'mes poules sont malades',
    'symptomes',
    'maladie',
    'diagnostic',
    'poule malade',
    'marary ny akoho',
    'aretina',
  ]),
];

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
  'je',
  'tu',
  'il',
  'elle',
  'on',
  'ce',
  'ca',
  'ne',
  'pas',
  'pour',
  'par',
  'y',
  't',
  's',
  'j',
  'n',
};

const Set<String> _oui = {
  'oui',
  'ok',
  'confirmer',
  'confirme',
  'valider',
  'valide',
  'eny',
  'enregistrer'
};
const Set<String> _non = {
  'non',
  'annuler',
  'annule',
  'tsia',
  'stop',
  'ajanona',
  'alao',
  'alao aloha'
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
};

// ---------------------------------------------------------------------
// Assistant
// ---------------------------------------------------------------------
class Assistant {
  Assistant() {
    _construire();
  }

  late final Map<String, double> _idf;
  late final Map<String, Map<String, double>> _vecteurs;
  SaisieDetectee? _enAttente;

  // ----- Compréhension : TF-IDF + cosinus -----
  List<String> _tokens(String s) => [
        for (final w in motsDe(s))
          if (!_stop.contains(w) && (w.length > 1 || RegExp(r'\d').hasMatch(w)))
            (w.length > 3 && w.endsWith('s'))
                ? w.substring(0, w.length - 1)
                : w,
      ];

  void _construire() {
    final parIntent = {
      for (final i in _intents)
        i.id: [for (final p in i.phrases) ..._tokens(p)],
    };
    final df = <String, int>{};
    for (final t in parIntent.values) {
      for (final w in t.toSet()) {
        df[w] = (df[w] ?? 0) + 1;
      }
    }
    final n = _intents.length;
    _idf = {for (final e in df.entries) e.key: math.log(1 + n / e.value)};
    _vecteurs = {for (final e in parIntent.entries) e.key: _vecteur(e.value)};
  }

  Map<String, double> _vecteur(List<String> toks) {
    final tf = <String, int>{};
    for (final w in toks) {
      tf[w] = (tf[w] ?? 0) + 1;
    }
    final v = <String, double>{};
    var norme = 0.0;
    for (final e in tf.entries) {
      final idf = _idf[e.key];
      if (idf == null) continue; // mot inconnu : ignoré
      final x = (1 + math.log(e.value)) * idf;
      v[e.key] = x;
      norme += x * x;
    }
    if (norme == 0) return v;
    final r = math.sqrt(norme);
    return {for (final e in v.entries) e.key: e.value / r};
  }

  (String, double) _meilleureIntention(String message) {
    final q = _vecteur(_tokens(message));
    if (q.isEmpty) return ('', 0);
    var meilleure = '';
    var score = 0.0;
    for (final e in _vecteurs.entries) {
      var dot = 0.0;
      for (final k in q.entries) {
        final x = e.value[k.key];
        if (x != null) dot += x * k.value;
      }
      if (dot > score) {
        score = dot;
        meilleure = e.key;
      }
    }
    return (meilleure, score);
  }

  // ----- Point d'entrée -----
  ReponseAssistant repondre(String message, ContexteLot? c) {
    final msg = message.trim();
    if (msg.isEmpty) return _aide();
    final tok = motsDe(msg).toSet();

    // 1. Confirmation d'une saisie en attente
    final attente = _enAttente;
    if (attente != null) {
      if (tok.any(_oui.contains)) {
        _enAttente = null;
        return ReponseAssistant('C\'est noté.',
            intention: 'saisie', saisieConfirmee: attente);
      }
      if (tok.any(_non.contains)) {
        _enAttente = null;
        return const ReponseAssistant('D\'accord, j\'annule cette saisie.',
            intention: 'saisie');
      }
    }

    // 2. Saisie en langage naturel
    final interrogatif = msg.contains('?') || tok.any(_questions.contains);
    if (!interrogatif) {
      final s = _extraireSaisie(msg);
      if (!s.vide) return _proposerSaisie(s, c);
    }

    // 3. Intention
    final (id, score) = _meilleureIntention(msg);
    if (score >= 0.2) return _repondreIntention(id, msg, c, tok);

    // 4. Diagnostic par symptômes
    if (c != null && diagnostiquer(c.maladies, msg).isNotEmpty) {
      return _diagnostic(msg, c);
    }

    // 5. Repli
    return _aide(inconnu: true);
  }

  ReponseAssistant _repondreIntention(
      String id, String msg, ContexteLot? c, Set<String> tok) {
    switch (id) {
      case 'salutation':
        final mg = tok.contains('salama') || tok.contains('manao');
        return ReponseAssistant(
          '${mg ? 'Salama ! ' : 'Bonjour ! '}Dites-moi ce que vous avez relevé aujourd\'hui (par exemple « 230 œufs, 2 morts ») ou posez une question sur votre lot.',
          suggestions: const [
            'Comment va mon lot ?',
            '230 œufs, 2 morts',
            'Quelles alertes ?'
          ],
          intention: id,
        );
      case 'aide':
        return _aide();
      case 'diagnostic':
        return c == null ? _sansLot(id) : _diagnostic(msg, c);
    }
    if (c == null) return _sansLot(id);

    switch (id) {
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
  ReponseAssistant _proposerSaisie(SaisieDetectee s, ContexteLot? c) {
    if (c == null) return _sansLot('saisie');
    final eff = c.effectifActuel;
    if (s.nbOeufs != null && s.nbOeufs! > eff * 1.2) {
      return ReponseAssistant(
        'J\'ai compris ${formaterMilliers(s.nbOeufs!)} œufs, mais il reste ${formaterMilliers(eff)} sujets : vérifiez le nombre et recommencez.',
        intention: 'saisie',
      );
    }
    if (s.nbMorts != null && s.nbMorts! > eff) {
      return ReponseAssistant(
        'J\'ai compris ${s.nbMorts} morts, mais il ne reste que ${formaterMilliers(eff)} sujets : vérifiez le nombre et recommencez.',
        intention: 'saisie',
      );
    }
    _enAttente = s;
    final multi = c.repartition.length > 1
        ? ' Elle sera répartie entre vos ${c.repartition.length} bâtiments selon leur effectif.'
        : '';
    return ReponseAssistant(
      'J\'ai compris : ${s.resume()}.$multi Je l\'enregistre ?',
      suggestions: const ['Oui, enregistrer', 'Non, annuler'],
      intention: 'saisie',
      saisieAConfirmer: s,
    );
  }

  SaisieDetectee _extraireSaisie(String msg) {
    var t = sansAccents(msg);
    t = t.replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}');
    t = t.replaceAll(RegExp(r'[^a-z0-9. ]'), ' ');

    var date = jour(DateTime.now());
    if (t.contains('avant hier')) {
      date = ajouterJours(date, -2);
    } else if (t.contains('hier') || t.contains('omaly')) {
      date = ajouterJours(date, -1);
    }

    final oeufs = _nombre(t, r'oeufs?|atody');
    final morts = _nombre(t, r'morts?|mortes?|decedes?|decedees?|maty');
    final aliment =
        _nombre(t, r'aliments?|provendes?|provandy|sakafo|nourriture');
    final eau = _nombre(t, r'eau|rano');
    final poids = _nombre(t, r'poids|lanjany|lanja|pese');
    final temp = _nombre(t, r'temperature|temp|hafanana');

    double? alimentKg;
    if (aliment != null)
      alimentKg = aliment.u == 'g' ? aliment.v / 1000 : aliment.v;
    double? eauL;
    if (eau != null) eauL = eau.u == 'ml' ? eau.v / 1000 : eau.v;
    double? poidsG;
    if (poids != null) {
      final enKg = poids.u == 'kg' || (poids.u == null && poids.v < 10);
      poidsG = enKg ? poids.v * 1000 : poids.v;
    }

    return SaisieDetectee(
      date: date,
      nbOeufs: oeufs?.v.round(),
      nbMorts: morts?.v.round(),
      alimentKg: alimentKg,
      eauLitres: eauL,
      poidsMoyenG: poidsG,
      temperatureC: temp?.v,
    );
  }

  /// Cherche « 230 œufs » (nombre avant) puis « œufs 230 » (nombre après).
  ({double v, String? u})? _nombre(String t, String cles) {
    const nb = r'(\d+(?:\.\d+)?)';
    const unite = r'(kg|g|l|litres?|ml)?';
    const nom = r'(?:(?:poules?|sujets?|poulets?|akoho|poussins?)\s+)?';

    final avant = RegExp(
        nb + r'\s*' + unite + r'\s*(?:de |d )?' + nom + '(?:' + cles + r')\b');
    var m = avant.firstMatch(t);
    m ??= RegExp('(?:' +
            cles +
            r')\w*\s*(?:de |d |est |a )?\s*' +
            nb +
            r'\s*' +
            unite)
        .firstMatch(t);
    if (m == null) return null;
    final v = double.tryParse(m.group(1)!);
    if (v == null) return null;
    return (v: v, u: m.group(2));
  }

  // ----- Réponses -----
  ReponseAssistant _sansLot(String id) => ReponseAssistant(
        'Je n\'ai pas encore de lot à analyser. Créez d\'abord un lot dans l\'onglet Lots.',
        intention: id,
      );

  ReponseAssistant _aide({bool inconnu = false}) => ReponseAssistant(
        '${inconnu ? 'Je n\'ai pas bien compris. ' : ''}Je peux : enregistrer votre suivi du jour (« 230 œufs, 2 morts, 52 kg d\'aliment »), résumer votre lot, lister les alertes, prévoir les œufs, l\'aliment et l\'eau, rappeler les vaccins, estimer la marge, dire quand réformer les poules, et vous aider à repérer une maladie d\'après les symptômes.',
        suggestions: const [
          'Comment va mon lot ?',
          'Quelles alertes ?',
          'Combien d\'œufs cette semaine ?'
        ],
        intention: 'aide',
      );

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
      b.write(
          '\nLe guide donne ${formaterNombre(cible, 0)} % pour la semaine ${c.semaine} : vous êtes ${e >= 0 ? '${formaterNombre(e, 0)} points au-dessus' : '${formaterNombre(-e, 0)} points en dessous'}.');
    }
    return ReponseAssistant(b.toString(),
        suggestions: const [
          'Combien d\'œufs cette semaine ?',
          'Quelles alertes ?'
        ],
        intention: 'ponte');
  }

  ReponseAssistant _previsionOeufs(ContexteLot c) {
    final ps = calculerPrevisions(c);
    final o = _prev(ps, 'oeufs_7j');
    final t = _prev(ps, 'ponte');
    if (o == null || o.valeur == null) {
      return const ReponseAssistant(
          'Il me faut au moins 5 jours de saisie d\'œufs pour faire une prévision.',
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
          'Aujourd\'hui : environ ${formaterNombre(total, aliment ? 0 : 0)} ${aliment ? 'kg d\'aliment' : 'L d\'eau'} pour ${formaterMilliers(c.effectifActuel)} sujets (${formaterNombre(unitaire, 0)} ${aliment ? 'g' : 'ml'} par sujet, norme de la semaine ${c.semaine}).');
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
    final sept = c.serie.reversed.take(7).fold<int>(0, (s, x) => s + x.nbMorts);
    final b = StringBuffer(
        '${formaterMilliers(c.effectifInitial - c.effectifActuel)} sujets perdus depuis l\'arrivée (${formaterNombre(c.mortaliteCumPct)} %).');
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
      return const ReponseAssistant(
          'L\'estimation de marge est disponible pour les pondeuses, à partir de leur comptabilité.',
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
            : 'Pour les poulets de chair, le guide conseille de vendre autour de 45 jours.',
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
    final res = diagnostiquer(c.maladies, msg);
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
          '\n• ${d.maladie.nom} (ressemblance ${formaterNombre(d.part * 100, 0)} %) : signes reconnus : ${d.signes.join(', ')}.');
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
