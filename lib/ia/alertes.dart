// =====================================================================
// alertes.dart : assistance au quotidien, 100 % hors ligne.
//
//  1. Règles : comparaison du suivi aux normes des guides (densité,
//     eau, aliment, température, poids, taux de ponte, vaccins).
//  2. Détection d'anomalies : z-score sur les derniers jours (mortalité),
//     écart à la moyenne récente (eau, aliment), chute brutale de ponte.
//  3. Rappels de phase : arrivée, changement d'aliment, débecquage...
//  4. Diagnostic par symptômes : correspondance pondérée (type TF-IDF)
//     entre les mots de l'éleveur et les mots-clés des maladies.
//
// Les seuils marqués « réglage » ne viennent pas des guides : ce sont des
// valeurs prudentes, à ajuster ici (SeuilsAlertes) selon l'expérience.
// =====================================================================
import 'dart:math' as math;

import '../data/models.dart';
import 'previsions.dart';

class SeuilsAlertes {
  // Mortalité (réglages)
  static const double mortaliteJourAttentionPct = 0.3;
  static const double mortaliteJourCritiquePct = 1.0;
  static const double zAttention = 2;
  static const double zCritique = 3;
  static const double mortaliteCumAttentionPct = 5;
  static const double mortaliteCumCritiquePct = 10;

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
List<Alerte> calculerAlertes(ContexteLot c) {
  final regles = <List<Alerte> Function(ContexteLot)>[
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

  NiveauAlerte? niv;
  if (m >= 3 &&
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

  if (c.effectifInitial >= 50) {
    final cum = c.mortaliteCumPct;
    if (cum >= SeuilsAlertes.mortaliteCumAttentionPct) {
      out.add(_al(
        'mortalite_cumulee',
        cum >= SeuilsAlertes.mortaliteCumCritiquePct
            ? NiveauAlerte.critique
            : NiveauAlerte.attention,
        'Mortalité cumulée : ${_f(cum)} %',
        '${formaterMilliers(c.effectifInitial - c.effectifActuel)} sujets perdus depuis l\'arrivée.',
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

  if (!pondeuse && age >= 40) {
    out.add(_al(
      'vente_chair',
      age > 45 ? NiveauAlerte.attention : NiveauAlerte.info,
      age > 45
          ? 'Au-delà de 45 jours : chaque jour coûte plus qu\'il ne rapporte'
          : 'Fin de cycle proche (45 jours)',
      'Le guide déconseille de garder les poulets de chair après 45 jours : l\'aliment et les soins deviennent une perte.',
      'Arrêtez l\'aliment la veille de l\'abattage, mais laissez l\'eau.',
    ));
  }
  return out;
}

// ---------------------------------------------------------------------
// Diagnostic par symptômes
// ---------------------------------------------------------------------
class DiagnosticMaladie {
  final MaladieRef maladie;
  final double score; // brut, pondéré par la rareté des mots-clés
  final double part; // part du score total, 0 à 1 (correspondance relative)
  final List<String> signes; // mots-clés retrouvés dans le texte

  const DiagnosticMaladie(this.maladie, this.score, this.part, this.signes);
}

/// Classe les maladies selon les symptômes décrits par l'éleveur
/// (français ou malgache). C'est une aide, pas un diagnostic vétérinaire.
///
/// Chaque mot-clé retrouvé rapporte un poids égal à son IDF : un symptôme
/// présent dans une seule maladie compte plus qu'un symptôme partagé par
/// plusieurs. Le score est divisé par la racine du nombre de mots-clés
/// pour ne pas favoriser les maladies très documentées.
List<DiagnosticMaladie> diagnostiquer(
  List<MaladieRef> maladies,
  String texte, {
  int max = 3,
}) {
  final t = normaliserTexte(texte);
  if (t.isEmpty || maladies.isEmpty) return const [];
  final entoure = ' $t ';
  final tokens = t.split(' ').toSet();

  final df = <String, int>{};
  final propres = <MaladieRef, Map<String, String>>{};
  for (final m in maladies) {
    final cles = <String, String>{}; // mot normalisé -> libellé d'origine
    for (final k in m.motsCles) {
      final n = normaliserTexte(k);
      if (n.isNotEmpty) cles[n] = k;
    }
    propres[m] = cles;
    for (final n in cles.keys) {
      df[n] = (df[n] ?? 0) + 1;
    }
  }

  final nb = maladies.length;
  final bruts = <MaladieRef, (double, List<String>)>{};
  var total = 0.0;
  for (final m in maladies) {
    final cles = propres[m]!;
    var score = 0.0;
    final signes = <String>[];
    for (final e in cles.entries) {
      final idf = math.log(1 + nb / (df[e.key] ?? 1));
      var w = 0.0;
      if (entoure.contains(' ${e.key} ')) {
        w = 1;
      } else {
        final parts = e.key.split(' ').where((p) => p.length >= 4).toList();
        if (parts.length >= 2 && parts.every(tokens.contains)) w = 0.6;
      }
      if (w > 0) {
        score += w * idf;
        signes.add(e.value);
      }
    }
    if (score > 0) {
      score /= math.sqrt(cles.length);
      bruts[m] = (score, signes);
      total += score;
    }
  }

  final res = [
    for (final e in bruts.entries)
      DiagnosticMaladie(e.key, e.value.$1, e.value.$1 / total, e.value.$2),
  ]..sort((a, b) => b.score.compareTo(a.score));
  return res.take(max).toList();
}
