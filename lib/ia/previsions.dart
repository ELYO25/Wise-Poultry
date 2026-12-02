// =====================================================================
// previsions.dart : prévisions statistiques 100 % hors ligne.
//
// Méthodes (aucun modèle téléchargé, tout tourne sur le téléphone) :
//  - taux de ponte : lissage exponentiel de Holt à tendance amortie,
//    avec fourchette à 95 % déduite des erreurs passées ;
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

final RegExp _alnum = RegExp(r'[a-z0-9]');

/// Minuscules et sans accents (garde la ponctuation).
String sansAccents(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final ch = String.fromCharCode(r);
    b.write(_accents[ch] ?? ch);
  }
  return b.toString();
}

/// Texte réduit à des mots simples : minuscules, sans accents ni ponctuation.
/// « Perte d'appétit » -> « perte d appetit ».
String normaliserTexte(String s) {
  final b = StringBuffer();
  for (final r in sansAccents(s).runes) {
    final ch = String.fromCharCode(r);
    b.write(_alnum.hasMatch(ch) ? ch : ' ');
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

List<String> motsDe(String s) {
  final n = normaliserTexte(s);
  return n.isEmpty ? const [] : n.split(' ');
}

// ---------------------------------------------------------------------
// Formats français
// ---------------------------------------------------------------------
String formaterNombre(double v, [int decimales = 1]) =>
    v.toStringAsFixed(decimales).replaceAll('.', ',');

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

String _signe(double v, [int dec = 1]) =>
    '${v >= 0 ? '+' : '−'}${formaterNombre(v.abs(), dec)}';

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
  const ResultatHolt(this.valeurs, this.bas, this.haut, this.sigma);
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
// Point d'entrée : toutes les prévisions du lot courant
// ---------------------------------------------------------------------
List<Prevision> calculerPrevisions(ContexteLot c) => [
      ..._sur(() => _ponte(c)),
      ..._sur(() => _besoins(c)),
      ..._sur(() => _effectif(c)),
      ..._sur(() => _croissance(c)),
      ..._sur(() => _rentabilite(c)),
      ..._sur(() => _reforme(c)),
    ];

/// Une prévision qui échoue ne doit pas empêcher les autres.
List<Prevision> _sur(List<Prevision> Function() f) {
  try {
    return f();
  } catch (_) {
    return const [];
  }
}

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
  final h = holt([for (final j in pts) j.tauxPonte!], 7);
  if (h == null) return const [];

  final base = pts.last.date;
  final mort = _mortMoy(c);
  final histo = pts.length > 14 ? pts.sublist(pts.length - 14) : pts;
  final serie = <PointSerie>[
    for (final j in histo) PointSerie(j.date, j.tauxPonte!),
  ];

  var oeufs = 0.0, oBas = 0.0, oHaut = 0.0;
  for (var i = 0; i < 7; i++) {
    serie.add(PointSerie(ajouterJours(base, i + 1), h.valeurs[i],
        prevu: true, bas: h.bas[i], haut: h.haut[i]));
    final eff = math.max(0.0, c.effectifActuel - mort * (i + 1));
    oeufs += h.valeurs[i] / 100 * eff;
    oBas += h.bas[i] / 100 * eff;
    oHaut += h.haut[i] / 100 * eff;
  }

  final pente = (h.valeurs.last - h.valeurs.first) / 6;
  final cible = cibleTauxPonte(c, c.semaine);
  final detail = StringBuffer('Tendance : ${_signe(pente)} point par jour.');
  if (cible != null) {
    detail.write(
        ' Cible du guide (semaine ${c.semaine}) : ${formaterNombre(cible, 0)} %.');
  }

  return [
    Prevision(
      code: 'ponte',
      titre: 'Taux de ponte prévu',
      unite: '%',
      valeur: moyenne(h.valeurs),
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
  final base = c.dernierJour?.date ?? c.aujourdhui;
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

  if (c.elevage.typeProd == TypeProd.chair && c.ageJours < 45) {
    final cible45 = poidsCibleAge(c, 45);
    if (cible45 != null) {
      out.add(Prevision(
        code: 'poids_vente',
        titre: 'Poids prévu à 45 jours',
        unite: 'g',
        valeur: (r * cible45).roundToDouble(),
        detail:
            'Le guide déconseille de garder les poulets de chair au-delà de 45 jours : le coût d\'aliment dépasse alors le gain.',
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

  final pts = _avecTaux(c, 28);
  final h = holt([for (final j in pts) j.tauxPonte!], 30);
  final kgJour = _alimentKgJour(c);
  if (h == null || kgJour == null) {
    return const [
      Prevision(
        code: 'marge',
        titre: titre,
        unite: 'Ar',
        detail:
            'Pas assez de données de ponte et d\'aliment (5 jours minimum).',
      ),
    ];
  }

  final mort = _mortMoy(c);
  var oeufs = 0.0;
  for (var i = 0; i < 30; i++) {
    oeufs +=
        h.valeurs[i] / 100 * math.max(0.0, c.effectifActuel - mort * (i + 1));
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
    final cible = cibleTauxPonte(c, c.elevage.semaineLe(j.date));
    if (cible != null) ecarts.add(j.tauxPonte! - cible);
  }
  if (ecarts.isEmpty) return const [];
  final decalage = moyenne(ecarts);

  // Le guide conseille de réformer vers 60 % de ponte (72 à 76 semaines).
  var seuil = 60.0;
  var origine = 'seuil du guide';
  final rentab = _seuilRentabilite(c);
  if (rentab != null && rentab > seuil) {
    seuil = rentab;
    origine = 'seuil de rentabilité de l\'aliment';
  }

  for (var w = c.semaine; w <= 120; w++) {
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
              ? 'La ponte est à ou sous le ${origine} (${formaterNombre(seuil, 0)} %) : la réforme est à envisager maintenant.'
              : 'Vers ${jourFr(date)} (semaine $w), quand la ponte atteindra ${formaterNombre(seuil, 0)} % ($origine), en suivant la courbe du guide décalée de ${_signe(decalage, 0)} points.',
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
