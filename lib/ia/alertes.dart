// =====================================================================
// alertes.dart : assistance au quotidien, 100 % hors ligne.
//
//  1. Règles : comparaison du suivi aux normes des guides (densité,
//     eau, aliment, température, poids, taux de ponte, vaccins).
//  2. Détection d'anomalies : z-score sur les derniers jours (mortalité),
//     écart à la moyenne récente (eau, aliment), chute brutale de ponte.
//  3. Rappels de phase : arrivée, changement d'aliment, débecquage...
//  4. Diagnostic par symptômes : correspondance pondérée (type TF-IDF)
//     entre les signes décrits par l'éleveur et ceux des fiches maladies,
//     après rapprochement des conjugaisons, synonymes et fautes de frappe.
//
// Les seuils marqués « réglage » ne viennent pas des guides : ce sont des
// valeurs prudentes, à ajuster ici (SeuilsAlertes) selon l'expérience.
// =====================================================================
import 'dart:math' as math;

import '../data/models.dart';
import 'langage.dart';
import 'previsions.dart';

class SeuilsAlertes {
  // Mortalité (réglages)
  static const double mortaliteJourAttentionPct = 0.3;
  static const double mortaliteJourCritiquePct = 1.0;
  static const double zAttention = 2;
  static const double zCritique = 3;
  static const double mortaliteCumAttentionPct = 5;
  static const double mortaliteCumCritiquePct = 10;

  /// Au-delà de ce nombre de jours, le dernier suivi ne décrit plus la
  /// situation : plus d'alerte de mortalité du jour (réglage).
  static const int suiviRecentJours = 3;

  /// Hausse sur 7 jours : au moins tant de morts, tant de fois la semaine
  /// d'avant, et tant de % de l'effectif (réglages).
  static const int tendanceMortsMin = 5;
  static const double tendanceFacteur = 2;
  static const double tendanceSemainePct = 0.5;

  /// Rappel quand rien n'a été saisi depuis tant de jours (réglages).
  static const int suiviManquantJours = 2;
  static const int suiviManquantAttentionJours = 5;

  // Eau et aliment : ratio observé / norme du guide (réglages)
  static const double eauBas = 0.8;
  static const double eauHaut = 1.3;
  static const double alimentBas = 0.85;
  static const double alimentHaut = 1.15;
  static const double variationJour =
      0.15; // écart au niveau des 7 jours précédents

  // Ponte, poids, température (réglages)
  static const double ponteEcartAttention = 5; // points sous la cible
  static const double ponteEcartCritique = 10;
  static const double ponteChuteAttention = 0.10; // chute du jour vs 7 jours
  static const double ponteChuteCritique = 0.20;
  static const double poidsBasAttention = 0.9;
  static const double poidsBasCritique = 0.8;
  static const double poidsHautPondeuse = 1.1;
  static const double tempEcartAttention = 2;
  static const double tempEcartCritique = 4;
}

// ---------------------------------------------------------------------
// Point d'entrée
// ---------------------------------------------------------------------
///
/// Un ContexteLot ne change jamais après sa création : le résultat est
/// gardé pour ce contexte (l'assistant le redemande à chaque question).
List<Alerte> calculerAlertes(ContexteLot c) =>
    List.of(_alertesCalculees[c] ??= List.unmodifiable(_calculer(c)));

final Expando<List<Alerte>> _alertesCalculees = Expando();

List<Alerte> _calculer(ContexteLot c) {
  final regles = <List<Alerte> Function(ContexteLot)>[
    _suiviManquant,
    _densite,
    _mortalite,
    _eau,
    _aliment,
    _ponte,
    _poids,
    _temperature,
    _vaccins,
    _phases,
  ];
  final out = <Alerte>[];
  for (final r in regles) {
    try {
      out.addAll(r(c));
    } catch (_) {
      // Une règle défaillante ne bloque pas les autres.
    }
  }
  return out;
}

Alerte _al(String code, NiveauAlerte n, String titre, String detail,
        [String? action]) =>
    Alerte(code: code, niveau: n, titre: titre, detail: detail, action: action);

String _f(double v, [int d = 1]) => formaterNombre(v, d);

// ---------------------------------------------------------------------
// Suivi non saisi : sans relevé récent, les autres alertes sont aveugles
// ---------------------------------------------------------------------
List<Alerte> _suiviManquant(ContexteLot c) {
  if (c.ageJours < 1 || c.effectifActuel <= 0) return const [];
  final dernier = c.dernierJour;
  final n =
      dernier == null ? c.ageJours - 1 : joursEntre(dernier.date, c.aujourdhui);
  if (n < SeuilsAlertes.suiviManquantJours) return const [];
  return [
    _al(
      'suivi_manquant',
      n >= SeuilsAlertes.suiviManquantAttentionJours
          ? NiveauAlerte.attention
          : NiveauAlerte.info,
      dernier == null
          ? 'Aucun suivi saisi depuis l\'arrivée'
          : 'Aucun suivi saisi depuis $n jours',
      dernier == null
          ? 'Le lot est arrivé il y a $n jours et rien n\'a encore été noté.'
          : 'Dernier suivi : ${jourFr(dernier.date)}. Les alertes et les prévisions s\'appuient sur des relevés qui datent.',
      'Notez chaque jour les morts, l\'aliment, l\'eau et les œufs : dans l\'onglet Suivi, ou en une phrase à l\'assistant (« 230 œufs, 2 morts »).',
    ),
  ];
}

// ---------------------------------------------------------------------
// Densité
// ---------------------------------------------------------------------
List<Alerte> _densite(ContexteLot c) {
  final max = c.normeSemaine()?.densiteMaxM2;
  if (max == null || c.surfaceTotaleM2 <= 0) return const [];
  final d = c.densiteM2;
  if (d <= max) return const [];
  return [
    _al(
      'densite',
      d > max * 1.25 ? NiveauAlerte.critique : NiveauAlerte.attention,
      'Bâtiments trop remplis : ${_f(d)} sujets/m²',
      'La norme de la semaine ${c.semaine} est de $max sujets/m² au maximum (${formaterMilliers(c.effectifActuel)} sujets sur ${_f(c.surfaceTotaleM2, 0)} m²).',
      'Répartissez les sujets dans un bâtiment supplémentaire ou réduisez l\'effectif : un bâtiment trop serré favorise le picage, la chaleur et les maladies.',
    ),
  ];
}

// ---------------------------------------------------------------------
// Mortalité : du jour (z-score) et cumulée
// ---------------------------------------------------------------------
List<Alerte> _mortalite(ContexteLot c) {
  final out = <Alerte>[];
  final j = c.dernierJour;
  if (j == null) return out;

  final fin = c.serie.length - 1;
  final histo = c.serie.sublist(math.max(0, fin - 14), fin);
  final base = [for (final x in histo) x.nbMorts.toDouble()];
  final mu = moyenne(base);
  final sd = math.max(ecartType(base), 1.0);
  final z = base.length >= 5 ? (j.nbMorts - mu) / sd : 0.0;
  final taux = j.effectifDebut > 0 ? j.nbMorts / j.effectifDebut * 100 : 0.0;
  final m = j.nbMorts;

  // Un relevé ancien ne dit plus rien de la mortalité d'aujourd'hui.
  final recent =
      joursEntre(j.date, c.aujourdhui) <= SeuilsAlertes.suiviRecentJours;

  NiveauAlerte? niv;
  if (!recent) {
    niv = null;
  } else if (m >= 3 &&
      (taux >= SeuilsAlertes.mortaliteJourCritiquePct ||
          z >= SeuilsAlertes.zCritique)) {
    niv = NiveauAlerte.critique;
  } else if (m >= 2 &&
      (taux >= SeuilsAlertes.mortaliteJourAttentionPct ||
          z >= SeuilsAlertes.zAttention)) {
    niv = NiveauAlerte.attention;
  }
  if (niv != null) {
    final fois =
        (base.length >= 5 && mu > 0) ? ' (${_f(m / mu)} fois la moyenne)' : '';
    out.add(_al(
      'mortalite_jour',
      niv,
      '$m morts le ${jourFr(j.date)}$fois',
      'Soit ${_f(taux, 2)} % de l\'effectif du jour. Une hausse brutale peut venir de la chaleur, d\'un problème d\'eau ou d\'une maladie.',
      'Isolez les sujets malades, brûlez les morts dans un trou loin de l\'élevage, puis lancez le diagnostic. Si les pertes continuent ou sont très rapides, appelez un vétérinaire.',
    ));
  }

  // Hausse étalée sur plusieurs jours, qu'aucun jour ne signale à lui seul.
  if (niv == null && recent) {
    final debut = ajouterJours(j.date, -6);
    final avant = ajouterJours(j.date, -13);
    var semaine = 0, precedente = 0;
    for (final x in c.serie) {
      if (!x.date.isBefore(debut)) {
        semaine += x.nbMorts;
      } else if (!x.date.isBefore(avant)) {
        precedente += x.nbMorts;
      }
    }
    final connue = c.serie.any((x) => x.date.isBefore(debut));
    final pct = j.effectifDebut > 0 ? semaine / j.effectifDebut * 100 : 0.0;
    if (connue &&
        semaine >= SeuilsAlertes.tendanceMortsMin &&
        semaine >= SeuilsAlertes.tendanceFacteur * math.max(precedente, 1) &&
        pct >= SeuilsAlertes.tendanceSemainePct) {
      out.add(_al(
        'mortalite_tendance',
        NiveauAlerte.attention,
        'Mortalité en hausse : $semaine morts en 7 jours',
        'Contre $precedente les 7 jours précédents, soit ${_f(pct, 1)} % de l\'effectif en une semaine.',
        'Cherchez la cause avant qu\'elle ne s\'aggrave : eau, aliment, chaleur, signes de maladie. Lancez le diagnostic si vous voyez des sujets malades.',
      ));
    }
  }

  if (c.effectifInitial >= 50) {
    final cum = c.mortaliteCumPct;
    if (cum >= SeuilsAlertes.mortaliteCumAttentionPct) {
      out.add(_al(
        'mortalite_cumulee',
        cum >= SeuilsAlertes.mortaliteCumCritiquePct
            ? NiveauAlerte.critique
            : NiveauAlerte.attention,
        'Mortalité cumulée : ${_f(cum)} %',
        '${formaterMilliers(c.effectifMort)} sujets morts depuis l\'arrivée.',
        'Revoyez l\'hygiène, l\'eau, l\'aliment et le calendrier de vaccination.',
      ));
    }
  }
  return out;
}

// ---------------------------------------------------------------------
// Eau et aliment : écart à la norme, puis variation brutale
// ---------------------------------------------------------------------
List<Alerte> _eau(ContexteLot c) => _conso(
      c,
      code: 'eau',
      nom: 'Eau',
      unite: 'ml',
      lire: (j) => j.eauMlParSujet,
      norme: c.normeSemaine()?.eauMlJour,
      bas: SeuilsAlertes.eauBas,
      haut: SeuilsAlertes.eauHaut,
      actionBas:
          'Vérifiez que l\'eau est propre et que les abreuvoirs sont accessibles et assez nombreux (1 abreuvoir rond pour 60 poules, 3 cm de tavy long par sujet). Une baisse de consommation d\'eau est souvent un signe précoce de maladie. L\'eau propre ne doit jamais manquer.',
      actionHaut:
          'Cherchez une fuite d\'abreuvoir et vérifiez la chaleur dans le bâtiment (ventilation, ombre, toiture).',
    );

List<Alerte> _aliment(ContexteLot c) => _conso(
      c,
      code: 'aliment',
      nom: 'Aliment',
      unite: 'g',
      lire: (j) => j.alimentGParSujet,
      norme: c.normeSemaine()?.alimentGJour,
      bas: SeuilsAlertes.alimentBas,
      haut: SeuilsAlertes.alimentHaut,
      actionBas:
          'Contrôlez la quantité distribuée, la place aux mangeoires (2,5 cm par sujet) et la qualité de l\'aliment (frais, sans moisissure). Une sous-alimentation freine la croissance et la ponte.',
      actionHaut: c.elevage.typeProd == TypeProd.pondeuse
          ? 'Vérifiez les pesées : les poules ne doivent pas devenir grasses au début de la ponte. Contrôlez aussi le gaspillage (mangeoires trop pleines).'
          : 'Contrôlez le gaspillage (mangeoires trop pleines, aliment renversé).',
    );

List<Alerte> _conso(
  ContexteLot c, {
  required String code,
  required String nom,
  required String unite,
  required double? Function(SuiviJour) lire,
  required double? norme,
  required double bas,
  required double haut,
  required String actionBas,
  required String actionHaut,
}) {
  final recents =
      c.serie.reversed.map(lire).whereType<double>().take(3).toList();
  if (recents.isEmpty) return const [];
  final obs = moyenne(recents);

  if (norme != null && norme > 0) {
    final r = obs / norme;
    if (r < bas || r > haut) {
      final pct = (r - 1) * 100;
      final sous = r < bas;
      return [
        _al(
          '${code}_norme',
          NiveauAlerte.attention,
          '$nom ${sous ? 'sous' : 'au-dessus de'} la norme : ${_f(obs, 0)} $unite par sujet',
          'Moyenne des derniers jours : ${_f(obs, 0)} $unite par sujet contre ${_f(norme, 0)} recommandés (${pct >= 0 ? '+' : '−'}${_f(pct.abs(), 0)} %).',
          sous ? actionBas : actionHaut,
        ),
      ];
    }
  }

  final tous = c.serie.map(lire).whereType<double>().toList();
  if (tous.length >= 5) {
    final dernier = tous.last;
    final avant = tous.sublist(math.max(0, tous.length - 8), tous.length - 1);
    final m = moyenne(avant);
    if (m > 0) {
      final v = (dernier - m) / m;
      if (v.abs() >= SeuilsAlertes.variationJour) {
        return [
          _al(
            '${code}_variation',
            NiveauAlerte.attention,
            '$nom : ${v >= 0 ? '+' : '−'}${_f(v.abs() * 100, 0)} % par rapport à la semaine',
            'Dernier jour : ${_f(dernier, 0)} $unite par sujet contre ${_f(m, 0)} en moyenne les jours précédents.',
            v < 0 ? actionBas : actionHaut,
          ),
        ];
      }
    }
  }
  return const [];
}

// ---------------------------------------------------------------------
// Ponte (pondeuses)
// ---------------------------------------------------------------------
List<Alerte> _ponte(ContexteLot c) {
  if (c.elevage.typeProd != TypeProd.pondeuse) return const [];
  final out = <Alerte>[];

  // Premiers œufs : le guide demande de changer les sujets de bâtiment.
  final avecOeufs = c.serie.where((j) => (j.nbOeufs ?? 0) > 0).toList();
  if (avecOeufs.isNotEmpty &&
      avecOeufs.length <= 4 &&
      joursEntre(avecOeufs.first.date, c.aujourdhui) <= 3) {
    out.add(_al(
      'premiers_oeufs',
      NiveauAlerte.info,
      'Premiers œufs détectés',
      'Dès le premier œuf, le guide conseille de passer toutes les poulettes dans le bâtiment de ponte.',
      'Transférez tous les sujets, comptez-les, donnez un anti-stress pendant 5 jours, mettez une litière d\'herbe sèche et ramassez les œufs 3 à 4 fois par jour.',
    ));
  }

  final pts = c.serie.where((j) => j.tauxPonte != null).toList();
  if (pts.length < 3 || c.semaine < 21) return out;

  final m3 = moyenne(pts.reversed.take(3).map((j) => j.tauxPonte!));
  final cible = cibleTauxPonte(c, c.semaine);
  if (cible != null) {
    final ecart = cible - m3;
    if (ecart >= SeuilsAlertes.ponteEcartAttention) {
      out.add(_al(
        'ponte_cible',
        ecart >= SeuilsAlertes.ponteEcartCritique
            ? NiveauAlerte.critique
            : NiveauAlerte.attention,
        'Ponte à ${_f(m3, 0)} %, ${_f(ecart, 0)} points sous la cible',
        'Cible du guide pour la semaine ${c.semaine} : ${_f(cible, 0)} %. Moyenne des 3 derniers jours : ${_f(m3)} %.',
        'Vérifiez l\'eau et l\'aliment (quantité et qualité), le stress (bruit, prédateurs, changement récent) et les signes de maladie : toux ou œufs déformés peuvent indiquer une bronchite infectieuse. Ramassez les œufs 3 à 4 fois par jour.',
      ));
    }
  }

  if (pts.length >= 6) {
    final fin = pts.length - 1;
    final avant = moyenne(
        pts.sublist(math.max(0, fin - 7), fin).map((j) => j.tauxPonte!));
    if (avant > 0) {
      final chute = (avant - pts.last.tauxPonte!) / avant;
      if (chute >= SeuilsAlertes.ponteChuteAttention) {
        out.add(_al(
          'ponte_chute',
          chute >= SeuilsAlertes.ponteChuteCritique
              ? NiveauAlerte.critique
              : NiveauAlerte.attention,
          'Chute de ponte : ${_f(pts.last.tauxPonte!, 0)} % contre ${_f(avant, 0)} % la semaine',
          'Baisse de ${_f(chute * 100, 0)} % en un jour par rapport aux 7 jours précédents.',
          'Cherchez la cause : eau coupée, chaleur, bruit, changement d\'aliment ou de bâtiment, maladie. Lancez le diagnostic si d\'autres signes apparaissent.',
        ));
      }
    }
  }

  // Réforme : le guide conseille de vendre vers 60 % de ponte (72 à 76 semaines).
  final m7 = moyenne(pts.reversed.take(7).map((j) => j.tauxPonte!));
  if (c.semaine >= 72 && m7 <= 60) {
    out.add(_al(
      'reforme',
      NiveauAlerte.attention,
      'Seuil de réforme atteint (${_f(m7, 0)} % de ponte)',
      'Autour de 60 % de ponte, entre 72 et 76 semaines, le guide conseille de vendre les poules réformées.',
      'Consultez la prévision de réforme et la marge pour décider.',
    ));
  }
  return out;
}

// ---------------------------------------------------------------------
// Poids : pesée hebdomadaire et écart à la courbe
// ---------------------------------------------------------------------
List<Alerte> _poids(ContexteLot c) {
  final pondeuse = c.elevage.typeProd == TypeProd.pondeuse;
  final finCroissance = pondeuse ? 24 : 7;
  if (c.semaine < 4 || c.semaine > finCroissance) return const [];

  final out = <Alerte>[];
  final mesures = c.serie.where((j) => j.poidsMoyenG != null).toList();
  final recente =
      mesures.isNotEmpty && joursEntre(mesures.last.date, c.aujourdhui) <= 9;

  if (!recente) {
    out.add(_al(
      'pesee_a_faire',
      NiveauAlerte.info,
      'Pesée hebdomadaire à faire',
      mesures.isEmpty
          ? 'Aucune pesée enregistrée alors que le lot a plus de 4 semaines.'
          : 'Dernière pesée le ${jourFr(mesures.last.date)}.',
      'Pesez 1 sujet sur 10 pris au hasard, additionnez les poids et divisez par leur nombre, puis notez la moyenne.',
    ));
    return out;
  }

  final m = mesures.last;
  final cible = poidsCibleAge(c, m.ageJours);
  if (cible == null || cible <= 0) return out;
  final r = m.poidsMoyenG! / cible;
  final detail =
      'Poids moyen ${formaterMilliers(m.poidsMoyenG!)} g contre ${formaterMilliers(cible)} g attendus par le guide (${_f(r * 100, 0)} %).';

  if (r < SeuilsAlertes.poidsBasAttention) {
    out.add(_al(
      'poids_bas',
      r < SeuilsAlertes.poidsBasCritique
          ? NiveauAlerte.critique
          : NiveauAlerte.attention,
      'Croissance en retard : ${_f(r * 100, 0)} % de la courbe',
      detail,
      'Contrôlez l\'aliment (quantité, type), l\'eau, la température et la santé. Si le retard persiste, consultez un vétérinaire.',
    ));
  } else if (pondeuse && r > SeuilsAlertes.poidsHautPondeuse) {
    out.add(_al(
      'poids_haut',
      NiveauAlerte.attention,
      'Sujets trop lourds : ${_f(r * 100, 0)} % de la courbe',
      detail,
      'Les poules ne doivent pas être grasses au début de la ponte : ajustez la ration.',
    ));
  }
  return out;
}

// ---------------------------------------------------------------------
// Température (premières semaines)
// ---------------------------------------------------------------------
List<Alerte> _temperature(ContexteLot c) {
  final j = c.dernierJour;
  final cible = c.normeSemaine()?.tempAmbianteC;
  if (j == null || j.temperatureC == null || cible == null || c.semaine > 5) {
    return const [];
  }
  if (joursEntre(j.date, c.aujourdhui) > 2) return const [];

  final ecart = j.temperatureC! - cible;
  if (ecart.abs() < SeuilsAlertes.tempEcartAttention) return const [];
  final chaud = ecart > 0;
  return [
    _al(
      'temperature',
      ecart.abs() >= SeuilsAlertes.tempEcartCritique
          ? NiveauAlerte.critique
          : NiveauAlerte.attention,
      'Température ${chaud ? 'trop élevée' : 'trop basse'} : ${_f(j.temperatureC!, 0)} °C',
      'Le guide recommande ${_f(cible, 0)} °C en semaine ${c.semaine}.',
      chaud
          ? 'Réduisez le chauffage et ouvrez progressivement les varavarankely. Des poussins éloignés de la source de chaleur ont trop chaud.'
          : 'Augmentez le chauffage et fermez les ouvertures sans bloquer l\'aération. Des poussins entassés sous la source de chaleur ont froid.',
    ),
  ];
}

// ---------------------------------------------------------------------
// Vaccins et soins
// ---------------------------------------------------------------------
List<Alerte> _vaccins(ContexteLot c) {
  final aujourdhui = c.aujourdhui;
  final planifies =
      c.vaccinations.where((v) => v.statut == StatutVaccin.planifie).toList();
  final out = <Alerte>[];

  final retard = planifies.where((v) => v.enRetard(aujourdhui)).toList();
  if (retard.isNotEmpty) {
    final jMax = retard
        .map((v) => joursEntre(v.datePrevue, aujourdhui))
        .reduce(math.max);
    final liste = retard
        .take(4)
        .map((v) => '${v.nomVaccin} (prévu ${jourFr(v.datePrevue)})')
        .join(', ');
    out.add(_al(
      'vaccin_retard',
      jMax >= 7 ? NiveauAlerte.critique : NiveauAlerte.attention,
      retard.length == 1
          ? '${retard.first.nomVaccin} en retard de $jMax jour${jMax > 1 ? 's' : ''}'
          : '${retard.length} soins en retard',
      '$liste${retard.length > 4 ? '…' : ''}.',
      'Faites-les dès que possible. Si c\'est déjà fait, marquez-les comme faits dans l\'onglet Santé.',
    ));
  }

  final prochains = planifies
      .where((v) =>
          !v.enRetard(aujourdhui) && joursEntre(aujourdhui, v.datePrevue) <= 3)
      .toList()
    ..sort((a, b) => a.datePrevue.compareTo(b.datePrevue));
  if (prochains.isNotEmpty) {
    final d0 = prochains.first.datePrevue;
    final groupe = prochains.where((v) => v.datePrevue == d0).toList();
    final n = joursEntre(aujourdhui, d0);
    out.add(_al(
      'vaccin_proche',
      NiveauAlerte.info,
      '${groupe.map((v) => v.nomVaccin).join(' + ')} ${n == 0 ? 'aujourd\'hui' : n == 1 ? 'demain' : 'dans $n jours'}',
      'Prévu ${jourFr(d0)} : ${groupe.map((v) => v.maladieCiblee).join(', ')}.',
      consigneVaccin(c, groupe),
    ));
  }
  return out;
}

String consigneVaccin(ContexteLot c, List<Vaccination> g) {
  final b = <String>[];
  final vaccinEau = g.any((v) =>
      v.mode.toLowerCase().contains('eau') &&
      !v.nomVaccin.toLowerCase().startsWith('vermifuge'));
  final injections =
      g.where((v) => v.mode.toLowerCase().contains('injection')).length;
  final seulementVermifuge =
      g.every((v) => v.nomVaccin.toLowerCase().startsWith('vermifuge'));

  if (seulementVermifuge) {
    b.add(
        'Donnez le vermifuge dans l\'eau de boisson (lévamisole, pipérazine).');
  } else {
    if (vaccinEau) {
      b.add(
          'Vaccin dans l\'eau : laissez les sujets avoir soif 1 à 2 h, utilisez de l\'eau de puits ou de pompe (pas d\'eau du robinet : le chlore affaiblit le vaccin), puis retirez l\'eau vaccinée environ 2 h après.');
    }
    if (injections >= 2) {
      b.add(
          'Deux vaccins le même jour : deux seringues différentes, à deux endroits différents (aile gauche, aile droite).');
    }
    b.add(c.elevage.typeProd == TypeProd.pondeuse
        ? 'Donnez un anti-stress 2 jours avant et 3 jours après.'
        : 'Donnez des vitamines la veille, le jour même et le lendemain.');
  }
  return b.join(' ');
}

// ---------------------------------------------------------------------
// Rappels de phase
// ---------------------------------------------------------------------
List<Alerte> _phases(ContexteLot c) {
  final out = <Alerte>[];
  final age = c.ageJours;
  final sem = c.semaine;
  final pondeuse = c.elevage.typeProd == TypeProd.pondeuse;

  if (age < 1) {
    final n = 1 - age;
    out.add(_al(
      'arrivee_proche',
      NiveauAlerte.info,
      'Arrivée des sujets ${n == 1 ? 'demain' : 'dans $n jours'}',
      'Le guide demande de préparer le bâtiment au moins 3 jours avant : litière, chauffage, éclairage, mangeoires et abreuvoirs.',
      'Chauffez le bâtiment 1 jour avant l\'arrivée.',
    ));
    return out;
  }

  if (age <= 5) {
    out.add(_al(
      'arrivee_soins',
      NiveauAlerte.info,
      'Premiers jours : anti-stress et démarrage',
      'Les sujets sortent d\'un voyage et d\'un changement de lieu.',
      'Anti-stress pendant 5 jours. À l\'arrivée : eau tiède sucrée (15-20 g/L) avec 1 g/L de vitamine C, puis aliment 3 à 4 heures plus tard, en 4 repas par jour. Gardez le bâtiment fermé et chaud.',
    ));
  }

  if (age >= 14 && age <= 21 && sem <= 3) {
    out.add(_al(
      'chauffage_retrait',
      NiveauAlerte.info,
      'Retrait progressif du chauffage',
      'Entre 15 et 21 jours selon le climat, le chauffage peut être retiré.',
      'Baissez la chaleur petit à petit et ouvrez peu à peu les varavarankely, en surveillant le comportement des sujets.',
    ));
  }

  final jourSemaine = ((age - 1) % 7) + 1;
  final actuelle = c.normeSemaine()?.typeAliment;
  final suivante = c.normeSemaine(sem + 1)?.typeAliment;
  if (jourSemaine >= 5 &&
      actuelle != null &&
      suivante != null &&
      actuelle != suivante) {
    out.add(_al(
      'changement_aliment',
      NiveauAlerte.info,
      'Changement d\'aliment à venir : $actuelle → $suivante',
      'Un changement brutal d\'aliment perturbe la digestion.',
      'Passez progressivement en 5 jours : 80 % ancien + 20 % nouveau, puis 60/40, 40/60, 20/80, et enfin 100 % nouveau (donnez un anti-stress).',
    ));
  }

  if (pondeuse && (sem == 8 || sem == 12)) {
    out.add(_al(
      'debecquage',
      NiveauAlerte.info,
      'Débecquage à prévoir (8 ou 12 semaines)',
      'Il évite le picage entre les sujets.',
      'À faire le soir, avec un couteau chauffé : maintenez la tête, coupez le bout du bec et cautérisez. Désinfectez les plaies au permanganate ou à la bétadine, jamais au mercurochrome.',
    ));
  }

  if (pondeuse && sem == 5) {
    out.add(_al(
      'arret_eclairage',
      NiveauAlerte.info,
      'Arrêt de l\'éclairage artificiel',
      'Le guide conseille d\'arrêter la lumière à 5 semaines pour ne pas déclencher la ponte trop tôt.',
      'Passez à la lumière naturelle.',
    ));
  }

  final vente = c.elevage.ageVenteVise;
  if (!pondeuse && age >= vente - 5) {
    out.add(_al(
      'vente_chair',
      age > vente ? NiveauAlerte.attention : NiveauAlerte.info,
      age > vente
          ? 'Âge de vente dépassé ($vente jours)'
          : 'Vente prévue à $vente jours, le ${jourFr(c.elevage.dateVente)}',
      'Un médicament donné trop près de la vente peut rester dans la viande.',
      'Vérifiez le délai d\'attente de chaque traitement. La veille de l\'abattage, arrêtez l\'aliment mais laissez l\'eau.',
    ));
  }
  return out;
}

// ---------------------------------------------------------------------
// Diagnostic par symptômes
// ---------------------------------------------------------------------
class DiagnosticMaladie {
  final MaladieRef maladie;
  final double score; // brut, pondéré par la rareté des signes
  /// Confiance de 0 à 1 : part de cette maladie dans l'ensemble des
  /// indices relevés, en comptant une part d'inconnu. Un seul signe
  /// reconnu ne donne donc jamais 100 %.
  final double part;
  final List<String> signes; // mots-clés retrouvés dans le texte

  const DiagnosticMaladie(this.maladie, this.score, this.part, this.signes);
}

/// Réglages du diagnostic (valeurs prudentes, à ajuster ici).
class ReglagesDiagnostic {
  static const double motsDansLeDesordre = 0.85;
  static const double signePartiel = 0.5;
  static const double motDeLaFiche =
      0.25; // mot de la description, hors mots-clés
  static const double nomCite = 2.0; // l'éleveur nomme la maladie

  /// Tranches d'âge citées par le guide : un lot dans la tranche est
  /// favorisé, un lot nettement plus âgé est défavorisé.
  static const double dansLaTranche = 1.3;
  static const double horsTranche = 0.6;
}

/// Tournures ramenées à un seul mot avant la comparaison, pour que
/// « ne mangent plus », « refuse de manger » et « perte d'appétit »
/// désignent le même signe. S'applique au texte de l'éleveur comme aux
/// mots-clés des fiches.
final List<(RegExp, String)> _tournures = [
  (
    RegExp(r'\b(?:perte|manque|baisse|plus|pas) d appetit\b|\bsans appetit\b'
        r'|\b(?:ne |n )?(?:mang\w*|picor\w*|se nourri\w*) (?:pas|plus|rien|presque plus)\b'
        r'|\brefus\w* (?:de )?(?:manger|se nourrir|l aliment|la nourriture)\b'
        r'|\btsy (?:mety )?(?:mihinana|mihinan kanina|mahinan kanina|misakafo)\b'),
    ' appetitperdu '
  ),
  (
    RegExp(
        r'\b(?:ne |n )?(?:tien\w*|rest\w*|arriv\w*|peu\w*) (?:pas|plus) (?:a )?(?:se tenir |se mettre |rester )?debout\b'
        r'|\b(?:ne |n )?(?:se )?(?:lev\w*|relev\w*) (?:pas|plus)\b'
        r'|\btsy afa\w* (?:mitsangana|mijoro)\b'),
    ' nedebout '
  ),
  (
    RegExp(r'\btourn\w* (?:en rond|sur (?:elle|lui|eux|elles|soi) meme\w*)\b'
        r'|\btournis\b|\bmihodinkodina\b|\bmihodina\b'),
    ' tournerond '
  ),
  (
    RegExp(
        r'\bretard\w* de croissance\b|\bcroissance (?:lente|arretee|bloquee|en retard)\b'
        r'|\b(?:ne |n )?(?:grandi\w*|grossi\w*|pouss\w*|se developp\w*) (?:pas|plus)\b'
        r'|\b(?:ne |n )?pren\w* (?:pas|plus) de poids\b|\btsy (?:mitombo|mihalehibe)\b'),
    ' croissancebloquee '
  ),
  (
    RegExp(
        r'\b(?:ne |n )?boug\w* (?:pas|plus)\b|\b(?:ne |n )?repond\w* (?:pas|plus)\b'
        r'|\bparalys\w*\b|\b(?:qui |se )?train\w*\b|\binerte\w*\b|\bpendant\w*\b|\btombant\w*\b'),
    ' paralyse '
  ),
  (RegExp(r'\b(?:ne |n )?voi\w* (?:pas|plus|rien)\b|\bcecite\b'), ' aveugle '),
  (
    RegExp(
        r'\bboi\w* (?:beaucoup|trop|enormement|sans arret|tout le temps|souvent)\b'
        r'|\bsoif\w*\b|\bmisotro rano be\b|\bmangetaheta\b'),
    ' soif '
  ),
  (
    RegExp(
        r'\bmort\w* (?:tres |trop )?(?:subite\w*|brutale\w*|rapide\w*|soudaine\w*|foudroyante\w*|d un (?:seul )?coup)\b'
        r'|\bmortalite (?:tres )?(?:brutale|subite|rapide|soudaine|foudroyante|massive)\b'
        r'|\bmaty tampoka\b'
        r'|\b(?:meur\w*|mort\w*|crev\w*|maty) (?:tous |toutes |tres |trop |si )?(?:vite|rapidement|subitement|brutalement|d un (?:seul )?coup|haingana)\b'),
    ' mortrapide '
  ),
  (
    RegExp(
        r'\brespir\w* (?:tres )?(?:mal|difficile\w*|fort|bruyant\w*)\b|\bmal a respirer\b'
        r'|\b(?:difficulte\w*|gene|peine|du mal) (?:a |pour |de )?respir\w*\b'
        r'|\bessouffl\w*\b|\bhalet\w*\b|\bsufo\w*\b|\b(?:le )?bec ouvert\b|\bsempotra\b'),
    ' respirmal '
  ),
];

final Synonymes _symptomes = Synonymes(const {
  'diarrhee': 'diarrhees fiente fientes caca cacas crotte crottes selle selles '
      'excrement dejection chiasse liquide mivalana fivalanana tay',
  'toux': 'tousse toussent tousser toussant toussote mikohaka kohaka',
  'nodule': 'nodules bouton boutons pustule pustules croute croutes verrue '
      'verrues bosse bosses grosseur tety',
  'gonfle': 'gonfler gonflement enfle enflee enflure bouffi bouffie '
      'fivontosana mivonto mibontsina',
  'herisse': 'herissee herissent dresse dressee ebouriffe ebouriffee '
      'mitsangana mitsangam',
  'tremble': 'trembler tremblent tremblement tremblote frisson frissonne '
      'mangovitra',
  'maigre': 'maigrir maigrit maigrissent amaigrissement amaigri mahia '
      'mihamahia',
  'aveugle': 'aveugles jamba',
  'faible': 'faiblesse affaibli affaiblie fatigue fatiguee abattu abattue '
      'malemy osa reraka',
  'pale': 'pales blanchatre decolore decoloree',
  'blanc': 'blanche blanches blancs fotsy',
  'jaune': 'jaunes jaunatre mavo',
  'vert': 'verte vertes verdatre maitso',
  'oeil': 'yeux maso',
  'paupiere': 'paupieres',
  'tete': 'loha lohany',
  'patte': 'pattes pied pieds jambe jambes tongotra',
  'aile': 'ailes elatra',
  'plume': 'plumes plumage volo volony bolo',
  'bouche': 'gorge langue vava',
  'nez': 'narine narines orona',
  'ecoulement': 'coule coulent morve jetage',
  'sang': 'saigne saignent saignement ensanglante ra',
  'plaie': 'plaies blessure blessures blesse blessee maratra',
  'pique': 'piquent picore picorent picage becquent arrache arrachent '
      'fifampitsaingohana',
  'oeuf': 'oeufs atody',
  'deforme': 'deformes anormal anormaux bizarre bizarres mou mous fragile '
      'fragiles ride rides',
  'ventre': 'abdomen abdominal abdominale kibo',
  'douleur': 'douloureux douloureuse mal marary',
  'fievre': 'fievreux fievreuse chaud chaude brulant tazo',
  'jeune': 'jeunes kely',
  'crete': 'cretes',
  'ver': 'vers kankana',
});

const Set<String> _vides = {
  'de',
  'd',
  'la',
  'le',
  'les',
  'l',
  'des',
  'du',
  'un',
  'une',
  'et',
  'a',
  'au',
  'aux',
  'en',
  'dans',
  'sur',
  'son',
  'sa',
  'ses',
  'leur',
  'leurs',
  'qui',
  'que',
  'qu',
  'est',
  'sont',
  'ont',
  'il',
  'elle',
  'ils',
  'elles',
  'mes',
  'ma',
  'mon',
  'ny',
  'sy',
  'ary',
  'dia',
  'tres',
  'ou',
  'par',
  'pour',
  'avec',
  'ce',
  'cette',
  'ces',
  'se',
  's',
  'y',
  'ne',
  'n',
  'pas',
  'plus',
  'j',
  'ai',
  'on',
  'c',
  'ca',
  'comme',
  'tout',
  'toute',
  'tous',
  'toutes',
  'eo',
  'amin',
  'izy',
  'ireo',
  'misy',
  'akoho',
  'akohoko',
  'poule',
  'poules',
  'sujet',
  'sujets',
};

/// Mots de la description trop généraux pour servir d'indice.
const Set<String> _generaux = {
  'maladie',
  'traitement',
  'prevention',
  'vaccin',
  'vacciner',
  'temps',
  'possible',
  'possibles',
  'peuvent',
  'peut',
  'touche',
  'environ',
  'apres',
  'premiers',
  'premieres',
  'chez',
  'jours',
  'jour',
  'semaines',
  'signes',
  'malades',
  'nombreuses',
  'preference',
  'avis',
  'veterinaire',
  'hygiene',
  'jusqu',
  'causes',
  'regulierement',
  'recommencer',
  'jamais',
  'soigner',
  'eau',
  'boisson',
  'aviaire',
  'contagieuse',
  'adultes',
  'non',
  'vaccines',
  'mort',
  'morts',
  'mortalite',
  'meurent',
  'apparaissent',
  'apparition',
};

/// Texte prêt à comparer : tournures ramenées à un mot, puis racines et
/// synonymes. [corriger] rattrape les fautes de frappe (texte de l'éleveur).
List<String> _signes(String texte, {Lexique? corriger}) {
  var t = ' ${normaliserTexte(texte)} ';
  for (final (motif, mot) in _tournures) {
    t = t.replaceAll(motif, mot);
  }
  final out = <String>[];
  for (final w in t.split(' ')) {
    if (w.isEmpty || _vides.contains(w)) continue;
    var r = racine(w);
    var concept = _symptomes[r];
    if (concept == null && corriger != null && !corriger.contient(r)) {
      final proche = corriger.proche(r);
      if (proche != null) {
        r = proche;
        concept = _symptomes[r];
      }
    }
    out.add(concept ?? r);
  }
  return out;
}

class _Cle {
  final String libelle; // tel qu'écrit dans la fiche
  final List<String> mots; // signes normalisés
  final String phrase; // mots joints, pour repérer la suite exacte
  double idf = 0;
  _Cle(this.libelle, this.mots) : phrase = ' ${mots.join(' ')} ';
}

class _FicheMaladie {
  final MaladieRef maladie;
  final List<_Cle> cles = [];
  final Map<String, double> texte = {}; // mot de la description -> poids
  final Set<String> nom = {};
  (int, int)? tranche; // âge en semaines cité par la fiche
  _FicheMaladie(this.maladie);
}

class _IndexMaladies {
  final List<_FicheMaladie> fiches = [];
  late final Lexique lexique;
  double reference = 1; // score d'un signe moyen, seul

  _IndexMaladies(List<MaladieRef> maladies) {
    final vocabulaire = <String>{..._symptomes.racines};
    final dfCle = <String, int>{};
    final dfTexte = <String, int>{};

    for (final m in maladies) {
      final f = _FicheMaladie(m);
      final vues = <String>{};
      for (final k in m.motsCles) {
        final mots = _signes(k);
        if (mots.isEmpty) continue;
        final cle = _Cle(k, mots);
        if (!vues.add(cle.phrase)) continue; // deux libellés, un même signe
        f.cles.add(cle);
        dfCle[cle.phrase] = (dfCle[cle.phrase] ?? 0) + 1;
        vocabulaire.addAll(mots);
      }
      final dansCles = {for (final c in f.cles) ...c.mots};
      for (final w in motsDe(m.symptomes)) {
        if (w.length < 4 || _vides.contains(w) || _generaux.contains(w)) {
          continue;
        }
        final r = _symptomes[racine(w)] ?? racine(w);
        if (dansCles.contains(r)) continue;
        f.texte[r] = 0;
      }
      for (final w in motsDe(m.nom)) {
        if (w.length >= 4 && !_generaux.contains(w)) f.nom.add(racine(w));
      }
      for (final r in f.texte.keys) {
        dfTexte[r] = (dfTexte[r] ?? 0) + 1;
      }
      vocabulaire
        ..addAll(f.texte.keys)
        ..addAll(f.nom);

      final t = RegExp(r'(\d+) a (\d+) semaines')
          .firstMatch(normaliserTexte(m.symptomes));
      if (t != null) {
        f.tranche = (int.parse(t.group(1)!), int.parse(t.group(2)!));
      }
      fiches.add(f);
    }

    final nb = maladies.length;
    var somme = 0.0, n = 0;
    for (final f in fiches) {
      for (final c in f.cles) {
        c.idf = math.log(1 + nb / (dfCle[c.phrase] ?? 1));
        somme += c.idf / math.sqrt(f.cles.length);
        n++;
      }
      for (final r in f.texte.keys.toList()) {
        f.texte[r] = math.log(1 + nb / (dfTexte[r] ?? 1));
      }
    }
    if (n > 0) reference = somme / n;
    lexique = Lexique(vocabulaire);
  }
}

final Expando<_IndexMaladies> _index = Expando();

/// Classe les maladies selon les symptômes décrits par l'éleveur
/// (français ou malgache). C'est une aide, pas un diagnostic vétérinaire.
///
/// Le texte est d'abord ramené à des signes (racines des mots, synonymes,
/// tournures comme « ne mange plus », fautes de frappe corrigées). Chaque
/// mot-clé retrouvé rapporte un poids égal à sa rareté : un signe propre
/// à une maladie compte plus qu'un signe partagé. Les mots de la
/// description de la fiche et le nom de la maladie comptent aussi, plus
/// faiblement. Le score est divisé par la racine du nombre de mots-clés
/// pour ne pas favoriser les maladies très documentées.
///
/// [ageJours], s'il est donné, tient compte des tranches d'âge citées par
/// le guide (« sujets de 3 à 6 semaines »).
List<DiagnosticMaladie> diagnostiquer(
  List<MaladieRef> maladies,
  String texte, {
  int max = 3,
  int? ageJours,
}) {
  if (maladies.isEmpty || texte.trim().isEmpty) return const [];
  final index = _index[maladies] ??= _IndexMaladies(maladies);
  final mots = _signes(texte, corriger: index.lexique);
  if (mots.isEmpty) return const [];
  final phrase = ' ${mots.join(' ')} ';
  final presents = mots.toSet();

  final bruts = <(_FicheMaladie, double, List<String>)>[];
  var total = 0.0;
  for (final f in index.fiches) {
    final trouvees = <(_Cle, double)>[];
    for (final c in f.cles) {
      var w = 0.0;
      if (phrase.contains(c.phrase)) {
        w = 1;
      } else {
        final trouves = c.mots.where(presents.contains).length;
        if (trouves == c.mots.length) {
          w = ReglagesDiagnostic.motsDansLeDesordre;
        } else if (c.mots.length >= 3 && trouves * 3 >= c.mots.length * 2) {
          w = ReglagesDiagnostic.signePartiel;
        }
      }
      if (w > 0) trouvees.add((c, w));
    }
    var score = 0.0;
    final signes = <String>[];
    final utilises = <String>{};
    for (final (c, w) in trouvees) {
      // « diarrhée » est déjà comptée dans « diarrhée blanche » : on ne
      // garde que le signe le plus précis.
      final inclus = trouvees.any((autre) =>
          autre.$1.mots.length > c.mots.length &&
          autre.$2 >= ReglagesDiagnostic.motsDansLeDesordre &&
          c.mots.every(autre.$1.mots.contains));
      if (inclus) continue;
      score += w * c.idf;
      signes.add(c.libelle);
      utilises.addAll(c.mots);
    }
    for (final r in presents) {
      if (utilises.contains(r)) continue;
      final poids = f.texte[r];
      if (poids != null) score += ReglagesDiagnostic.motDeLaFiche * poids;
    }
    final nomme = f.nom.any(presents.contains);
    if (score <= 0 && !nomme) continue;

    score /= math.sqrt(math.max(1, f.cles.length));
    if (nomme) {
      score += ReglagesDiagnostic.nomCite * index.reference;
      signes.insert(0, f.maladie.nom);
    }
    final tranche = f.tranche;
    if (ageJours != null && ageJours >= 1 && tranche != null) {
      final sem = (ageJours - 1) ~/ 7 + 1;
      if (sem >= tranche.$1 && sem <= tranche.$2) {
        score *= ReglagesDiagnostic.dansLaTranche;
      } else if (sem > tranche.$2 * 2) {
        score *= ReglagesDiagnostic.horsTranche;
      }
    }
    bruts.add((f, score, signes));
    total += score;
  }
  if (bruts.isEmpty) return const [];

  // Part d'inconnu : l'équivalent d'un signe moyen qui ne désignerait
  // aucune des maladies retenues.
  final inconnu = index.reference;
  final res = [
    for (final (f, score, signes) in bruts)
      DiagnosticMaladie(f.maladie, score, score / (total + inconnu), signes),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return res.take(max).toList();
}
