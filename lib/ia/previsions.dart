// =====================================================================
// previsions.dart : prévisions statistiques 100 % hors ligne.
//
// Méthodes (aucun modèle téléchargé, tout tourne sur le téléphone) :
//  - taux de ponte : deux familles de modèles mises en concurrence sur
//    l'historique du lot (voir prevoirPonte) : la courbe du guide recalée
//    sur le lot (écart lissé, décalage en jours) et le lissage de Holt à
//    tendance amortie ; fourchette à 95 % déduite des erreurs passées ;
//  - besoins en aliment et en eau : normes du guide x effectif projeté ;
//  - effectif : moyenne des pertes récentes ;
//  - croissance : écart du poids mesuré à la courbe du guide ;
//  - marge et réforme : taux de ponte projeté x prix saisis dans la compta.
//
// Ce fichier contient aussi les utilitaires partagés avec alertes.dart
// et assistant.dart (texte, statistiques, formats français).
// Toutes les fonctions sont pures : elles ne lisent que le ContexteLot.
// =====================================================================
import 'dart:math' as math;

import '../data/models.dart';

// ---------------------------------------------------------------------
// Texte
// ---------------------------------------------------------------------
const Map<String, String> _accents = {
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'á': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'í': 'i',
  'ô': 'o',
  'ö': 'o',
  'ó': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ú': 'u',
  'ç': 'c',
  'œ': 'oe',
  'æ': 'ae',
  'ñ': 'n',
};

/// Minuscules et sans accents (garde la ponctuation).
String sansAccents(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if (r < 0x80) {
      b.writeCharCode(r);
    } else {
      final ch = String.fromCharCode(r);
      b.write(_accents[ch] ?? ch);
    }
  }
  return b.toString();
}

/// Texte réduit à des mots simples : minuscules, sans accents ni ponctuation.
/// « Perte d'appétit » -> « perte d appetit ».
String normaliserTexte(String s) {
  final b = StringBuffer();
  var espace = true; // évite les espaces en tête et les doublons
  for (final r in sansAccents(s).runes) {
    final alnum = (r >= 0x61 && r <= 0x7A) || (r >= 0x30 && r <= 0x39);
    if (alnum) {
      b.writeCharCode(r);
      espace = false;
    } else if (!espace) {
      b.writeCharCode(0x20);
      espace = true;
    }
  }
  final t = b.toString();
  return espace && t.isNotEmpty ? t.substring(0, t.length - 1) : t;
}

List<String> motsDe(String s) {
  final n = normaliserTexte(s);
  return n.isEmpty ? const [] : n.split(' ');
}

// ---------------------------------------------------------------------
// Formats français
// ---------------------------------------------------------------------
String formaterNombre(double v, [int decimales = 1]) {
  final t = v.toStringAsFixed(decimales);
  // Un petit nombre négatif arrondi à zéro ne doit pas s'afficher « -0 ».
  final nul = t.startsWith('-') && double.parse(t) == 0;
  return (nul ? t.substring(1) : t).replaceAll('.', ',');
}

/// Quantité lisible même quand elle est petite : « 0,46 », « 4,6 », « 46 ».
String formaterQuantite(double v) =>
    formaterNombre(v, v.abs() < 1 ? 2 : (v.abs() < 10 ? 1 : 0));

/// 1240000 -> « 1 240 000 » (espaces insécables).
String formaterMilliers(num v) {
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('\u00A0');
    b.write(s[i]);
  }
  return (v < 0 ? '-' : '') + b.toString();
}

const _jours = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _mois = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.'
];

/// « lun. 30 nov. »
String jourFr(DateTime d) =>
    '${_jours[d.weekday - 1]} ${d.day} ${_mois[d.month - 1]}';

/// « 07/12/2026 »
String dateFr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _signe(double v, [int dec = 1]) {
  final t = formaterNombre(v.abs(), dec);
  final nul = double.parse(t.replaceAll(',', '.')) == 0;
  return '${v >= 0 || nul ? '+' : '−'}$t';
}

// ---------------------------------------------------------------------
// Statistiques
// ---------------------------------------------------------------------
double moyenne(Iterable<double> v) {
  var n = 0;
  var s = 0.0;
  for (final x in v) {
    s += x;
    n++;
  }
  return n == 0 ? 0 : s / n;
}

/// Écart-type d'échantillon (0 s'il y a moins de 2 valeurs).
double ecartType(List<double> v) {
  if (v.length < 2) return 0;
  final m = moyenne(v);
  var s = 0.0;
  for (final x in v) {
    s += (x - m) * (x - m);
  }
  return math.sqrt(s / (v.length - 1));
}

double mediane(Iterable<double> v) {
  final l = v.toList()..sort();
  if (l.isEmpty) return 0;
  final m = l.length ~/ 2;
  return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) / 2;
}

double? _moyenneOuNull(Iterable<double?> v) {
  final l = v.whereType<double>().toList();
  return l.isEmpty ? null : moyenne(l);
}

// ---------------------------------------------------------------------
// Courbes de référence du guide
// ---------------------------------------------------------------------
/// Taux de ponte cible (%) d'une semaine, interpolé entre les semaines
/// données par le guide. Null avant la première semaine de ponte.
double? cibleTauxPonte(ContexteLot c, num semaine) {
  final pts = c.normes.where((n) => n.tauxPonteCible != null).toList();
  if (pts.isEmpty) return null;
  if (semaine < pts.first.semaine) return null;
  if (semaine >= pts.last.semaine) return pts.last.tauxPonteCible;
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i];
    final b = pts[i + 1];
    if (semaine >= a.semaine && semaine <= b.semaine) {
      final t = (semaine - a.semaine) / (b.semaine - a.semaine);
      return a.tauxPonteCible! + (b.tauxPonteCible! - a.tauxPonteCible!) * t;
    }
  }
  return null;
}

/// Taux de ponte cible (%) à un âge en jours : même courbe que
/// [cibleTauxPonte], lue jour par jour (sans saut d'une semaine à l'autre).
double? cibleTauxPonteAge(ContexteLot c, num ageJours) =>
    cibleTauxPonte(c, (ageJours - 1) / 7 + 1);

/// Poids cible (g) à un âge donné, interpolé jour par jour entre les
/// poids de fin de semaine du guide.
double? poidsCibleAge(ContexteLot c, int ageJours) {
  if (ageJours < 1) return null;
  final w = ((ageJours - 1) ~/ 7) + 1;
  final fin = c.normeSemaine(w)?.poidsCibleG;
  if (fin == null) return null;
  if (w <= 1) return fin;
  final debut = c.normeSemaine(w - 1)?.poidsCibleG;
  if (debut == null) return fin;
  final k = ageJours - 7 * (w - 1); // 1..7
  return debut + (fin - debut) * k / 7;
}

// ---------------------------------------------------------------------
// Lissage exponentiel de Holt (tendance amortie)
// ---------------------------------------------------------------------
class ResultatHolt {
  final List<double> valeurs; // prévisions h = 1..horizon
  final List<double> bas; // fourchette à 95 %
  final List<double> haut;
  final double sigma; // écart-type des erreurs passées
  /// Modèle retenu : « holt » ou « guide » (courbe du guide recalée).
  final String methode;
  const ResultatHolt(this.valeurs, this.bas, this.haut, this.sigma,
      [this.methode = 'holt']);
}

ResultatHolt? holt(
  List<double> y,
  int horizon, {
  double alpha = 0.5,
  double beta = 0.2,
  double phi = 0.9,
  double min = 0,
  double max = 100,
}) {
  if (y.length < 5 || horizon < 1) return null;
  double borner(double x) => x < min ? min : (x > max ? max : x);

  var niveau = y[0];
  var pente = y[1] - y[0];
  final erreurs = <double>[];
  for (var t = 1; t < y.length; t++) {
    final prevu = niveau + phi * pente;
    erreurs.add(y[t] - prevu);
    final nouveau = alpha * y[t] + (1 - alpha) * prevu;
    pente = beta * (nouveau - niveau) + (1 - beta) * phi * pente;
    niveau = nouveau;
  }
  final sigma = math.max(ecartType(erreurs), 0.5);

  final valeurs = <double>[];
  final bas = <double>[];
  final haut = <double>[];
  var cumul = 0.0;
  var puiss = 1.0;
  for (var h = 1; h <= horizon; h++) {
    puiss *= phi;
    cumul += puiss;
    final v = borner(niveau + cumul * pente);
    final marge = 1.96 * sigma * math.sqrt(h);
    valeurs.add(v);
    bas.add(borner(v - marge));
    haut.add(borner(v + marge));
  }
  return ResultatHolt(valeurs, bas, haut, sigma);
}

// ---------------------------------------------------------------------
// Prévision du taux de ponte : sélection automatique du modèle
// ---------------------------------------------------------------------
/// Réglages de la prévision de ponte (valeurs prudentes, à ajuster ici).
class ReglagesPonte {
  /// Décalages testés entre le lot et la courbe du guide, en jours
  /// (positif : le lot est en retard sur le guide).
  static const List<int> decalages = [0, -3, 3, -7, 7, -14, 14];
  static const List<double> lissages = [0.3, 0.6];

  /// Variantes de prolongement de l'écart au guide : (part de l'écart
  /// conservée d'un jour à l'autre, part de tendance suivie).
  static const List<(double, double)> prolongements = [
    (1.0, 0.0), // écart stable
    (0.95, 0.0), // écart qui se résorbe
    (1.0, 0.3), // écart qui se creuse ou se comble
  ];

  /// Amortissement de cette tendance d'un jour à l'autre.
  static const double amortissement = 0.8;

  /// Incertitude sur le calendrier du lot, en jours : un lot peut être en
  /// avance ou en retard sur la courbe. Elle élargit la fourchette là où
  /// la courbe varie vite (montée en ponte) et ne change rien au plateau.
  static const double calendrierJours = 2;
  static const double calendrierJoursParJour = 0.5;

  /// Sans guide : part de la variation prévue ajoutée à la fourchette.
  static const double incertitudeVariation = 0.5;

  /// Horizon (jours) au-delà duquel le second avis n'est plus écouté.
  static const int horizonSecondAvis = 14;

  /// Un modèle ne remplace le modèle par défaut que s'il réduit l'erreur
  /// passée d'au moins cette part.
  static const double gainMinimal = 0.05;

  /// Une erreur au-delà de ce nombre d'écarts habituels est écrêtée :
  /// une journée mal saisie ne doit pas emporter la prévision.
  static const double ecretage = 3;

  /// Élargissement de la fourchette, pour compenser le choix du modèle
  /// fait sur les mêmes données.
  static const double prudence = 1.15;
}

/// Puissances et sommes de puissances d'un coefficient, tabulées pour
/// les horizons courants (ces calculs reviennent des milliers de fois).
class _Amorti {
  _Amorti(double phi)
      : puissance = List<double>.filled(_taille, 1),
        cumul = List<double>.filled(_taille, 0) {
    for (var h = 1; h < _taille; h++) {
      puissance[h] = puissance[h - 1] * phi;
      cumul[h] = cumul[h - 1] + puissance[h];
    }
  }

  static const int _taille = 64;
  final List<double> puissance; // phi^h
  final List<double> cumul; // phi + phi² + … + phi^h

  static int _borne(int h) => h < 0 ? 0 : (h >= _taille ? _taille - 1 : h);
  double pow(int h) => puissance[_borne(h)];
  double somme(int h) => cumul[_borne(h)];
}

final Map<double, _Amorti> _amortis = {};
_Amorti _amorti(double phi) => _amortis[phi] ??= _Amorti(phi);

class _Obs {
  final int age;
  final double y;
  const _Obs(this.age, this.y);
}

/// Filtre récursif : avance d'une observation à la fois et sait prévoir
/// à partir de son état courant.
abstract class _Modele {
  void demarrer(_Obs premier, _Obs second);
  void integrer(_Obs o);
  double prevoir(int ageCible);
  String get nom;
}

/// Écrêtage d'une erreur d'après l'ampleur habituelle des erreurs passées.
class _Ecreteur {
  double _echelle = 0;
  int _n = 0;

  double passer(double e) {
    var r = e;
    if (_n >= 4) {
      final borne = ReglagesPonte.ecretage * math.max(_echelle * 1.25, 1.0);
      if (r > borne) r = borne;
      if (r < -borne) r = -borne;
    }
    _echelle = _n == 0 ? e.abs() : 0.8 * _echelle + 0.2 * r.abs();
    _n++;
    return r;
  }
}

/// Courbe du guide décalée de [decalage] jours ; l'écart du lot à cette
/// courbe est lissé puis prolongé.
class _ModeleGuide extends _Modele {
  _ModeleGuide(this.cible, this.decalage, this.alpha, this.rho, this.beta)
      : _garde = _amorti(rho),
        _tendance = _amorti(ReglagesPonte.amortissement);
  final _Amorti _garde;
  final _Amorti _tendance;
  final double Function(int age) cible;
  final int decalage;
  final double alpha;
  final double rho;

  /// Part de tendance suivie sur l'écart (0 : écart supposé stable).
  final double beta;

  double _ecart = 0;
  double _pente = 0; // variation de l'écart par jour, amortie
  int _age = 0;
  final _Ecreteur _ecreteur = _Ecreteur();

  @override
  String get nom => 'guide';

  @override
  void demarrer(_Obs premier, _Obs second) {
    _ecart = premier.y - cible(premier.age - decalage);
    _age = premier.age;
    integrer(second);
  }

  double _ecartPrevu(int h) {
    final e = _ecart * _garde.pow(h);
    return beta == 0 ? e : e + _tendance.somme(h) * _pente;
  }

  @override
  void integrer(_Obs o) {
    final h = math.max(1, o.age - _age);
    final prevu = _ecartPrevu(h);
    final e = o.y - cible(o.age - decalage) - prevu;
    final nouveau = prevu + alpha * _ecreteur.passer(e);
    if (beta > 0) {
      _pente = beta * (nouveau - _ecart) / h +
          (1 - beta) * _tendance.pow(h) * _pente;
    }
    _ecart = nouveau;
    _age = o.age;
  }

  @override
  double prevoir(int ageCible) =>
      cible(ageCible - decalage) + _ecartPrevu(ageCible - _age);
}

/// Lissage de Holt à tendance amortie (sans référence au guide).
class _ModeleHolt extends _Modele {
  _ModeleHolt(this.alpha, this.beta, this.phi) : _amortissement = _amorti(phi);
  final _Amorti _amortissement;
  final double alpha;
  final double beta;
  final double phi;

  double _niveau = 0;
  double _pente = 0;
  int _age = 0;
  final _Ecreteur _ecreteur = _Ecreteur();

  @override
  String get nom => 'holt';

  double _cumul(int h) => _amortissement.somme(h);

  @override
  void demarrer(_Obs premier, _Obs second) {
    final jours = math.max(1, second.age - premier.age);
    _niveau = second.y;
    _pente = (second.y - premier.y) / jours;
    _age = second.age;
  }

  @override
  void integrer(_Obs o) {
    final h = math.max(1, o.age - _age);
    final prevu = _niveau + _cumul(h) * _pente;
    final e = _ecreteur.passer(o.y - prevu);
    final nouveau = prevu + alpha * e;
    final amortie = _amortissement.pow(h) * _pente;
    _pente = beta * (nouveau - _niveau) / h + (1 - beta) * amortie;
    _niveau = nouveau;
    _age = o.age;
  }

  @override
  double prevoir(int ageCible) =>
      _niveau + _cumul(math.max(1, ageCible - _age)) * _pente;
}

class _Essai {
  final _Modele Function() creer;
  double erreur = double.infinity; // erreur moyenne passée, à 1-7 jours
  double sigma1 = 0; // écart-type des erreurs à 1 jour
  double croissance = 0; // hausse de la variance par jour d'horizon
  _Modele? etat; // modèle ayant intégré tout l'historique
  _Essai(this.creer);
}

/// Rejoue l'historique : à chaque date passée, le modèle prévoit les 7
/// observations suivantes, que l'on compare à ce qui a été mesuré.
void _evaluer(_Essai e, List<_Obs> obs) {
  final m = e.creer()..demarrer(obs[0], obs[1]);
  final n = obs.length;
  var somme = 0.0, poids = 0.0;
  final carres = List<double>.filled(8, 0);
  final nb = List<int>.filled(8, 0);
  for (var k = 1; k < n; k++) {
    if (k > 1) m.integrer(obs[k]);
    if (k < 2) continue; // les premières prévisions ne sont pas notées
    final recence = math.pow(0.93, n - 1 - k).toDouble();
    for (var t = k + 1; t < n && t <= k + 7; t++) {
      final h = obs[t].age - obs[k].age;
      if (h > 10) break;
      final err = (m.prevoir(obs[t].age) - obs[t].y).clamp(-100.0, 100.0);
      somme += recence * err.abs();
      poids += recence;
      final i = h.clamp(1, 7).toInt();
      carres[i] += err * err;
      nb[i]++;
    }
  }
  e.etat = m;
  if (poids == 0) return;
  e.erreur = somme / poids;
  if (nb[1] > 0) e.sigma1 = math.sqrt(carres[1] / nb[1]);
  // Croissance de la variance avec l'horizon : var(h) ≈ var(1) x (1 + k (h - 1)).
  var k = 0.0, nk = 0;
  final v1 = math.max(e.sigma1 * e.sigma1, 0.25);
  for (var h = 3; h <= 7; h++) {
    if (nb[h] < 3) continue;
    k += (carres[h] / nb[h] / v1 - 1) / (h - 1);
    nk++;
  }
  e.croissance = nk == 0 ? 0.15 : (k / nk).clamp(0.0, 1.0).toDouble();
}

/// Prévoit le taux de ponte (%) des [horizon] jours qui suivent le dernier
/// suivi de [pts]. Renvoie null s'il y a moins de 5 jours de ponte saisis.
///
/// Deux familles de modèles sont rejouées sur l'historique du lot, et la
/// plus juste est retenue :
///  - « guide » : la courbe du guide, recalée sur le lot (écart lissé,
///    décalage de quelques jours pour un lot précoce ou tardif) ;
///  - « holt » : le lissage exponentiel à tendance amortie, pour un lot
///    qui ne suit pas la forme du guide ou un type de lot sans courbe.
ResultatHolt? prevoirPonte(ContexteLot c, List<SuiviJour> pts, int horizon) {
  final obs = <_Obs>[
    for (final j in pts)
      if (j.tauxPonte != null) _Obs(j.ageJours, j.tauxPonte!.clamp(0.0, 100.0)),
  ];
  if (obs.length < 5 || horizon < 1) return null;

  // Courbe du guide tabulée une fois (0 % avant l'entrée en ponte).
  final avecGuide = c.normes.any((n) => n.tauxPonteCible != null);
  final debut = obs.first.age - 16;
  final table = <double>[];
  if (avecGuide) {
    final fin = obs.last.age + horizon + 16;
    for (var a = debut; a <= fin; a++) {
      table.add(cibleTauxPonteAge(c, a) ?? 0);
    }
  }
  double cible(int age) => table[(age - debut).clamp(0, table.length - 1)];

  final essais = <_Essai>[];
  if (avecGuide) {
    // Le premier essai est le modèle par défaut : guide sans décalage,
    // écart stable.
    for (final d in ReglagesPonte.decalages) {
      for (final a in ReglagesPonte.lissages) {
        for (final (r, b) in ReglagesPonte.prolongements) {
          essais.add(_Essai(() => _ModeleGuide(cible, d, a, r, b)));
        }
      }
    }
  }
  final premierHolt = essais.length;
  for (final a in const [0.3, 0.5, 0.7]) {
    for (final b in const [0.05, 0.2]) {
      for (final p in const [0.85, 0.95]) {
        essais.add(_Essai(() => _ModeleHolt(a, b, p)));
      }
    }
  }
  for (final e in essais) {
    _evaluer(e, obs);
  }

  // Par défaut : guide (ou Holt moyen s'il n'y a pas de guide). Un autre
  // modèle ne l'emporte que s'il a nettement mieux prévu le passé, et
  // seulement quand l'historique est assez long pour en juger.
  var choisi = essais[avecGuide ? 0 : premierHolt + 2];
  if (obs.length >= 8) {
    for (final e in essais) {
      if (e.erreur < choisi.erreur * (1 - ReglagesPonte.gainMinimal)) {
        choisi = e;
      }
    }
  }

  // Second avis : le meilleur modèle de l'autre famille, mélangé au
  // premier selon leurs erreurs passées (deux avis valent mieux qu'un
  // quand ils se valent).
  _Essai? second;
  if (avecGuide && obs.length >= 8) {
    final guide = essais.indexOf(choisi) < premierHolt;
    for (var i = guide ? premierHolt : 0;
        i < (guide ? essais.length : premierHolt);
        i++) {
      if (second == null || essais[i].erreur < second.erreur) {
        second = essais[i];
      }
    }
  }
  var part = 0.0; // poids du second avis
  if (second != null && second.erreur.isFinite && choisi.erreur.isFinite) {
    final a = 1 / math.pow(math.max(choisi.erreur, 0.1), 2);
    final b = 1 / math.pow(math.max(second.erreur, 0.1), 2);
    part = b / (a + b);
    if (part < 0.15) part = 0;
  }
  // Le second avis s'efface avec l'horizon : à long terme, seule la
  // forme de la courbe retenue compte.
  double prevu(int age) {
    final h = age - obs.last.age;
    final p =
        part * (1 - (h - 1) / ReglagesPonte.horizonSecondAvis).clamp(0.0, 1.0);
    final v = choisi.etat!.prevoir(age);
    return p == 0 ? v : (1 - p) * v + p * second!.etat!.prevoir(age);
  }

  final m = choisi.etat!;
  final sigma = math.max(choisi.sigma1, 0.5) * ReglagesPonte.prudence;
  final valeurs = <double>[];
  final bas = <double>[];
  final haut = <double>[];
  final depart = prevu(obs.last.age);
  for (var h = 1; h <= horizon; h++) {
    final brut = prevu(obs.last.age + h);
    final v = brut.clamp(0.0, 100.0).toDouble();
    final bruit =
        1.96 * sigma * math.sqrt(1 + choisi.croissance * math.min(h - 1, 29));
    double calendrier;
    if (avecGuide) {
      final tau = (ReglagesPonte.calendrierJours +
              ReglagesPonte.calendrierJoursParJour * math.min(h, 10))
          .round();
      final a = obs.last.age + h;
      calendrier = (cible(a + tau) - cible(a - tau)) / 2;
    } else {
      calendrier = ReglagesPonte.incertitudeVariation * (brut - depart);
    }
    final marge = math.sqrt(bruit * bruit + calendrier * calendrier);
    valeurs.add(v);
    bas.add((v - marge).clamp(0.0, 100.0).toDouble());
    haut.add((v + marge).clamp(0.0, 100.0).toDouble());
  }
  return ResultatHolt(valeurs, bas, haut, sigma, m.nom);
}

// ---------------------------------------------------------------------
// Point d'entrée : toutes les prévisions du lot courant
// ---------------------------------------------------------------------
///
/// Un ContexteLot ne change jamais après sa création : le résultat est
/// gardé pour ce contexte, ce qui évite de tout recalculer à chaque
/// question posée à l'assistant.
List<Prevision> calculerPrevisions(ContexteLot c) =>
    List.of(_previsionsCalculees[c] ??= List.unmodifiable([
      ..._sur(() => _ponte(c)),
      ..._sur(() => _besoins(c)),
      ..._sur(() => _effectif(c)),
      ..._sur(() => _croissance(c)),
      ..._sur(() => _rentabilite(c)),
      ..._sur(() => _reforme(c)),
    ]));

final Expando<List<Prevision>> _previsionsCalculees = Expando();

/// Une prévision qui échoue ne doit pas empêcher les autres.
List<Prevision> _sur(List<Prevision> Function() f) {
  try {
    return f();
  } catch (_) {
    return const [];
  }
}

/// Nombre de jours déjà écoulés entre le dernier relevé de ponte et
/// aujourd'hui (aujourd'hui non compris : il reste à prévoir). Null si
/// le relevé est trop ancien pour servir de base à une prévision.
int? _joursSansPonte(ContexteLot c, DateTime dernierReleve) {
  final retard = joursEntre(dernierReleve, c.aujourdhui);
  if (retard > 21) return null;
  return math.max(0, retard - 1);
}

/// Prévision de ponte du lot sur 30 jours à partir d'aujourd'hui, avec le
/// nombre de jours déjà écoulés depuis le dernier relevé. Calculée une
/// fois par contexte : la courbe à 7 jours et la marge à 30 jours
/// partent de la même prévision.
(ResultatHolt, int)? _ponteDuLot(ContexteLot c) {
  final connu = _ponteCalculee[c];
  if (connu != null) return connu.$1;
  (ResultatHolt, int)? res;
  final pts = _avecTaux(c, 28);
  final saut = pts.isEmpty ? null : _joursSansPonte(c, pts.last.date);
  if (saut != null) {
    final h = prevoirPonte(c, pts, saut + 30);
    if (h != null) res = (h, saut);
  }
  _ponteCalculee[c] = (res,);
  return res;
}

final Expando<((ResultatHolt, int)?,)> _ponteCalculee = Expando();

double _mortMoy(ContexteLot c) =>
    moyenne(c.serie.reversed.take(14).map((j) => j.nbMorts.toDouble()));

List<SuiviJour> _avecTaux(ContexteLot c, int max) {
  final l = c.serie.where((j) => j.tauxPonte != null).toList();
  return l.length > max ? l.sublist(l.length - max) : l;
}

// ---------------------------------------------------------------------
// Ponte (pondeuses) : courbe + œufs attendus sur 7 jours
// ---------------------------------------------------------------------
List<Prevision> _ponte(ContexteLot c) {
  if (c.elevage.typeProd != TypeProd.pondeuse) return const [];
  final pts = _avecTaux(c, 28);
  final lot = _ponteDuLot(c);
  if (lot == null) return const [];
  final (h, saut) = lot;
  final base = pts.last.date;

  final mort = _mortMoy(c);
  final histo = pts.length > 14 ? pts.sublist(pts.length - 14) : pts;
  final serie = <PointSerie>[
    for (final j in histo) PointSerie(j.date, j.tauxPonte!),
  ];

  var oeufs = 0.0, oBas = 0.0, oHaut = 0.0;
  for (var i = 0; i < saut + 7; i++) {
    serie.add(PointSerie(ajouterJours(base, i + 1), h.valeurs[i],
        prevu: true, bas: h.bas[i], haut: h.haut[i]));
    if (i < saut) continue; // jour déjà passé : tracé, mais pas compté
    final eff = math.max(0.0, c.effectifActuel - mort * (i - saut + 1));
    oeufs += h.valeurs[i] / 100 * eff;
    oBas += h.bas[i] / 100 * eff;
    oHaut += h.haut[i] / 100 * eff;
  }

  final sept = h.valeurs.sublist(saut, saut + 7);
  final pente = (sept.last - sept.first) / 6;
  final cible = cibleTauxPonte(c, c.semaine);
  final detail = StringBuffer('Tendance : ${_signe(pente)} point par jour.');
  if (cible != null) {
    detail.write(
        ' Cible du guide (semaine ${c.semaine}) : ${formaterNombre(cible, 0)} %.');
  }
  if (saut > 0) {
    detail.write(' Dernier relevé de ponte : ${jourFr(base)}.');
  }

  return [
    Prevision(
      code: 'ponte',
      titre: 'Taux de ponte prévu',
      unite: '%',
      valeur: moyenne(sept),
      detail: detail.toString(),
      serie: serie,
    ),
    Prevision(
      code: 'oeufs_7j',
      titre: 'Œufs prévus sur 7 jours',
      unite: 'œufs',
      valeur: oeufs.roundToDouble(),
      detail:
          'Entre ${formaterMilliers(oBas)} et ${formaterMilliers(oHaut)} (fourchette à 95 %), pour environ ${formaterMilliers(c.effectifActuel)} sujets.',
    ),
  ];
}

// ---------------------------------------------------------------------
// Besoins en aliment et en eau sur 7 jours
// ---------------------------------------------------------------------
List<Prevision> _besoins(ContexteLot c) {
  if (c.effectifActuel <= 0) return const [];
  // Part d'aujourd'hui si le suivi du jour n'est pas encore saisi.
  final hier = ajouterJours(c.aujourdhui, -1);
  final dernier = c.dernierJour?.date;
  final base = (dernier == null || dernier.isBefore(hier)) ? hier : dernier;
  final mort = _mortMoy(c);
  final recents =
      c.serie.length > 3 ? c.serie.sublist(c.serie.length - 3) : c.serie;
  final obsA = _moyenneOuNull(recents.map((j) => j.alimentGParSujet));
  final obsE = _moyenneOuNull(recents.map((j) => j.eauMlParSujet));

  final ptsA = <PointSerie>[];
  final ptsE = <PointSerie>[];
  var totA = 0.0, totE = 0.0;
  for (var i = 1; i <= 7; i++) {
    final d = ajouterJours(base, i);
    final n = c.normeSemaine(c.elevage.semaineLe(d));
    final eff = math.max(0.0, c.effectifActuel - mort * i);
    final gA = n?.alimentGJour ?? obsA;
    final mE = n?.eauMlJour ?? obsE;
    if (gA != null) {
      final kg = gA * eff / 1000;
      totA += kg;
      ptsA.add(PointSerie(d, kg, prevu: true));
    }
    if (mE != null) {
      final l = mE * eff / 1000;
      totE += l;
      ptsE.add(PointSerie(d, l, prevu: true));
    }
  }

  final nCur = c.normeSemaine();
  String? compare(double? obs, double? norme, String unite) => (obs == null ||
          norme == null)
      ? null
      : 'Actuellement ${formaterNombre(obs, 0)} $unite par sujet et par jour, contre ${formaterNombre(norme, 0)} recommandés par le guide.';

  final out = <Prevision>[];
  if (ptsA.isNotEmpty) {
    out.add(Prevision(
      code: 'aliment_7j',
      titre: 'Aliment à prévoir sur 7 jours',
      unite: 'kg',
      valeur: totA.roundToDouble(),
      detail: compare(obsA, nCur?.alimentGJour, 'g') ??
          'Estimé d\'après la consommation récente.',
      serie: ptsA,
    ));
  }
  if (ptsE.isNotEmpty) {
    out.add(Prevision(
      code: 'eau_7j',
      titre: 'Eau à prévoir sur 7 jours',
      unite: 'L',
      valeur: totE.roundToDouble(),
      detail: compare(obsE, nCur?.eauMlJour, 'ml') ??
          'Estimé d\'après la consommation récente.',
      serie: ptsE,
    ));
  }
  return out;
}

// ---------------------------------------------------------------------
// Effectif dans 30 jours
// ---------------------------------------------------------------------
List<Prevision> _effectif(ContexteLot c) {
  if (c.serie.length < 3 || c.effectifActuel <= 0) return const [];
  final mort = _mortMoy(c);
  final v = math.max(0.0, c.effectifActuel - mort * 30);
  final pct = (c.effectifActuel - v) / c.effectifActuel * 100;
  return [
    Prevision(
      code: 'effectif_30j',
      titre: 'Effectif dans 30 jours',
      unite: 'sujets',
      valeur: v.roundToDouble(),
      detail:
          'Pertes récentes : ${formaterNombre(mort, 1)} sujet(s) par jour, soit environ ${formaterNombre(pct, 1)} % de l\'effectif sur 30 jours.',
    ),
  ];
}

// ---------------------------------------------------------------------
// Croissance : poids mesuré / courbe du guide
// ---------------------------------------------------------------------
List<Prevision> _croissance(ContexteLot c) {
  final mesures = c.serie.where((j) => j.poidsMoyenG != null).toList();
  if (mesures.length < 2) return const [];

  final ratios = <double>[];
  for (final j in mesures.reversed.take(3)) {
    final cible = poidsCibleAge(c, j.ageJours);
    if (cible != null && cible > 0) ratios.add(j.poidsMoyenG! / cible);
  }
  if (ratios.isEmpty) return const [];
  final r = moyenne(ratios);

  final suivis =
      mesures.length > 6 ? mesures.sublist(mesures.length - 6) : mesures;
  final serie = <PointSerie>[
    for (final j in suivis) PointSerie(j.date, j.poidsMoyenG!),
  ];
  double? prochain;
  for (var w = c.semaine; w <= c.semaine + 3; w++) {
    final fin = c.normeSemaine(w)?.poidsCibleG;
    if (fin == null) continue;
    final date = ajouterJours(c.elevage.dateArrivee, 7 * w - 1);
    if (!date.isAfter(c.aujourdhui)) continue;
    final p = r * fin;
    prochain ??= p;
    serie.add(PointSerie(date, p, prevu: true));
  }

  final ecart = (r - 1) * 100;
  final out = <Prevision>[
    Prevision(
      code: 'croissance',
      titre: 'Poids moyen prévu',
      unite: 'g',
      valeur: prochain?.roundToDouble(),
      detail:
          'Vos sujets sont à ${formaterNombre(r * 100, 0)} % de la courbe du guide (${_signe(ecart, 0)} %).',
      serie: serie,
    ),
  ];

  final vente = c.elevage.ageVenteVise;
  if (c.elevage.typeProd == TypeProd.chair && c.ageJours < vente) {
    final cible = poidsCibleAge(c, vente);
    if (cible != null) {
      final poids = (r * cible).roundToDouble();
      final manque = Elevage.poidsVenteVisedG - poids;
      out.add(Prevision(
        code: 'poids_vente',
        titre: 'Poids prévu à $vente jours',
        unite: 'g',
        valeur: poids,
        detail: manque <= 0
            ? 'Objectif de 2,5 kg atteint pour la vente du ${jourFr(c.elevage.dateVente)}.'
            : 'Il manquerait ${formaterMilliers(manque)} g pour atteindre 2,5 kg le ${jourFr(c.elevage.dateVente)}.',
      ));
    }
  }
  return out;
}

// ---------------------------------------------------------------------
// Marge sur coût d'aliment (pondeuses)
// ---------------------------------------------------------------------
/// Prix unitaire de la ligne la plus récente dont le libellé contient un
/// des mots (les lignes arrivent déjà de la plus récente à la plus ancienne).
double? _prix(ContexteLot c, TypeLigne type, List<String> mots) {
  for (final l in c.lignes) {
    if (l.type != type) continue;
    final lib = normaliserTexte(l.libelle);
    if (mots.any((m) => lib.contains(m))) return l.prixUnitaire;
  }
  return null;
}

double? _prixOeuf(ContexteLot c) =>
    _prix(c, TypeLigne.produit, ['oeuf', 'atody']);

double? _prixAliment(ContexteLot c) =>
    _prix(c, TypeLigne.charge, ['aliment', 'provende', 'provandy', 'sakafo']);

double? _alimentKgJour(ContexteLot c) {
  final r = c.serie.reversed
      .map((j) => j.alimentKg)
      .whereType<double>()
      .take(7)
      .toList();
  if (r.isNotEmpty) return moyenne(r);
  final g = c.normeSemaine()?.alimentGJour;
  return g == null ? null : g * c.effectifActuel / 1000;
}

/// Taux de ponte minimal (%) pour que les œufs paient l'aliment.
double? _seuilRentabilite(ContexteLot c) {
  final pO = _prixOeuf(c);
  final pA = _prixAliment(c);
  final kg = _alimentKgJour(c);
  if (pO == null ||
      pA == null ||
      kg == null ||
      pO <= 0 ||
      c.effectifActuel <= 0) {
    return null;
  }
  return (kg * pA / c.effectifActuel) / pO * 100;
}

String _ar(double v) => '${v < 0 ? '−' : ''}${formaterMilliers(v.abs())} Ar';

List<Prevision> _rentabilite(ContexteLot c) {
  if (c.elevage.typeProd != TypeProd.pondeuse) return const [];
  const titre = 'Marge sur coût d\'aliment (30 jours)';
  final pO = _prixOeuf(c);
  final pA = _prixAliment(c);
  if (pO == null || pA == null || pO <= 0) {
    return const [
      Prevision(
        code: 'marge',
        titre: titre,
        unite: 'Ar',
        detail:
            'Ajoutez dans la comptabilité une ligne de produit « Œufs » (prix à l\'unité) et une ligne de charge « Aliment » (prix au kg) pour estimer la marge.',
      ),
    ];
  }

  final lot = _ponteDuLot(c);
  final kgJour = _alimentKgJour(c);
  if (lot == null || kgJour == null) {
    return const [
      Prevision(
        code: 'marge',
        titre: titre,
        unite: 'Ar',
        detail:
            'Pas assez de données récentes de ponte et d\'aliment (5 jours minimum).',
      ),
    ];
  }

  final (h, saut) = lot;
  final mort = _mortMoy(c);
  var oeufs = 0.0;
  for (var i = 0; i < 30; i++) {
    oeufs += h.valeurs[saut + i] /
        100 *
        math.max(0.0, c.effectifActuel - mort * (i + 1));
  }
  final produits = oeufs * pO;
  final cout = kgJour * 30 * pA;
  final marge = produits - cout;
  final seuil = _seuilRentabilite(c);

  final detail = StringBuffer(
      'Œufs : ${_ar(produits)} (≈ ${formaterMilliers(oeufs)} œufs) − aliment : ${_ar(cout)}.');
  if (seuil != null) {
    detail.write(
        ' Il faut au moins ${formaterNombre(seuil, 0)} % de ponte pour couvrir l\'aliment.');
  }
  detail.write(
      ' Si l\'aliment augmente de 10 % : ${_ar(marge - 0.1 * cout)}. Si l\'œuf baisse de 10 % : ${_ar(marge - 0.1 * produits)}.');

  return [
    Prevision(
        code: 'marge',
        titre: titre,
        unite: 'Ar',
        valeur: marge,
        detail: detail.toString()),
  ];
}

// ---------------------------------------------------------------------
// Réforme : quand vendre les poules (pondeuses)
// ---------------------------------------------------------------------
List<Prevision> _reforme(ContexteLot c) {
  if (c.elevage.typeProd != TypeProd.pondeuse || c.semaine < 21)
    return const [];
  final obs =
      c.serie.reversed.where((j) => j.tauxPonte != null).take(7).toList();
  if (obs.length < 5) return const [];

  final ecarts = <double>[];
  for (final j in obs) {
    final cible = cibleTauxPonteAge(c, j.ageJours);
    if (cible != null) ecarts.add(j.tauxPonte! - cible);
  }
  if (ecarts.isEmpty) return const [];
  var decalage = moyenne(ecarts);

  // La réforme se cherche après le pic de ponte : à la montée en ponte,
  // un taux encore bas est normal et ne doit pas faire vendre les poules.
  var pic = c.semaine;
  var maxi = -1.0;
  for (final n in c.normes) {
    final t = n.tauxPonteCible;
    if (t != null && t > maxi) {
      maxi = t;
      pic = n.semaine;
    }
  }
  // Avant le pic, l'écart au guide reflète surtout la date d'entrée en
  // ponte : il ne dit rien du niveau que le lot tiendra ensuite.
  if (c.semaine < pic) decalage = 0;

  // Le guide conseille de réformer vers 60 % de ponte (72 à 76 semaines).
  var seuil = 60.0;
  var origine = 'seuil du guide';
  final rentab = _seuilRentabilite(c);
  if (rentab != null && rentab > seuil) {
    seuil = rentab;
    origine = 'seuil de rentabilité de l\'aliment';
  }

  for (var w = math.max(c.semaine, pic); w <= 120; w++) {
    final cible = cibleTauxPonte(c, w);
    if (cible == null) break;
    if (cible + decalage <= seuil) {
      final date = ajouterJours(c.elevage.dateArrivee, 7 * (w - 1));
      final jours = math.max(0, joursEntre(c.aujourdhui, date));
      return [
        Prevision(
          code: 'reforme',
          titre: 'Réforme conseillée',
          unite: 'jours',
          valeur: jours.toDouble(),
          detail: jours == 0
              ? 'La ponte est à ou sous le $origine (${formaterNombre(seuil, 0)} %) : la réforme est à envisager maintenant.'
              : 'Vers ${jourFr(date)} (semaine $w), quand la ponte atteindra ${formaterNombre(seuil, 0)} % ($origine), en suivant la courbe du guide${decalage.round() == 0 ? '' : ' décalée de ${_signe(decalage, 0)} points'}.',
        ),
      ];
    }
  }
  return [
    Prevision(
      code: 'reforme',
      titre: 'Réforme conseillée',
      unite: 'jours',
      detail:
          'La ponte ne devrait pas passer sous ${formaterNombre(seuil, 0)} % avant la fin de la courbe du guide (76 semaines).',
    ),
  ];
}
