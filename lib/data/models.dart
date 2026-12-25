// =====================================================================
// models.dart : toutes les classes de données de l'application.
// Les clés des Map (toMap / fromMap) sont les noms de colonnes SQLite.
// Les mêmes clés sont utilisées dans assets/references.json.
// =====================================================================
import 'dart:convert';

// ---------------------------------------------------------------------
// Utilitaires dates
// ---------------------------------------------------------------------
String dateIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDate(String s) {
  final p = s.substring(0, 10).split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

DateTime jour(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime ajouterJours(DateTime d, int n) =>
    DateTime(d.year, d.month, d.day + n);

/// Nombre de jours entre deux dates (insensible aux changements d'heure).
int joursEntre(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

double? _dbl(Object? v) => (v as num?)?.toDouble();
int? _int(Object? v) => (v as num?)?.toInt();

/// Erreur métier affichable telle quelle à l'utilisateur.
class RegleException implements Exception {
  final String message;
  const RegleException(this.message);
  @override
  String toString() => message;
}

// ---------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------
enum TypeProd {
  chair('CHAIR', 'Poulet de chair'),
  pondeuse('PONDEUSE', 'Pondeuse');

  const TypeProd(this.code, this.libelle);
  final String code;
  final String libelle;

  static TypeProd fromCode(String c) => values.firstWhere(
        (e) => e.code == c.toUpperCase(),
        orElse: () => TypeProd.pondeuse,
      );
}

enum StatutElevage {
  enCours('EN_COURS'),
  termine('TERMINE'),
  annule('ANNULE');

  const StatutElevage(this.code);
  final String code;

  static StatutElevage fromCode(String c) => values
      .firstWhere((e) => e.code == c, orElse: () => StatutElevage.enCours);
}

enum TypeLigne {
  charge('CHARGE'),
  produit('PRODUIT');

  const TypeLigne(this.code);
  final String code;

  static TypeLigne fromCode(String c) =>
      values.firstWhere((e) => e.code == c, orElse: () => TypeLigne.charge);
}

enum StatutVaccin {
  planifie('PLANIFIE'),
  fait('FAIT'),
  annule('ANNULE');

  const StatutVaccin(this.code);
  final String code;

  static StatutVaccin fromCode(String c) => values
      .firstWhere((e) => e.code == c, orElse: () => StatutVaccin.planifie);
}

enum NiveauAlerte {
  info(1),
  attention(2),
  critique(3);

  const NiveauAlerte(this.poids);
  final int poids;
}

// ---------------------------------------------------------------------
// Bâtiment, lot, répartition
// ---------------------------------------------------------------------
class Trano {
  final int? id;
  final String nom;
  final double surfaceM2;

  const Trano({this.id, required this.nom, required this.surfaceM2});

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'nom': nom,
        'surface_m2': surfaceM2,
      };

  factory Trano.fromMap(Map<String, Object?> m) => Trano(
        id: _int(m['id']),
        nom: m['nom'] as String,
        surfaceM2: _dbl(m['surface_m2'])!,
      );
}

class Elevage {
  final int? id;
  final String nom;
  final TypeProd typeProd;
  final String? race;
  final String? fournisseur;
  final DateTime dateArrivee;
  final StatutElevage statut;

  /// Âge de vente visé des poulets de chair (jours), entre 30 et 35.
  final int? ageVente;
  static const int ageVenteMin = 30;
  static const int ageVenteMax = 35;
  static const int poidsVenteVisedG = 2500;

  int get ageVenteVise => ageVente ?? ageVenteMax;
  DateTime get dateVente => ajouterJours(dateArrivee, ageVenteVise - 1);

  const Elevage({
    this.id,
    required this.nom,
    required this.typeProd,
    this.race,
    this.fournisseur,
    required this.dateArrivee,
    this.statut = StatutElevage.enCours,
    this.ageVente,
  });

  /// Jour 1 = jour d'arrivée des sujets.
  int ageLe(DateTime d) => joursEntre(dateArrivee, d) + 1;

  /// Semaine 1 = jours 1 à 7.
  int semaineLe(DateTime d) {
    final a = ageLe(d);
    return a < 1 ? 1 : ((a - 1) ~/ 7) + 1;
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'nom': nom,
        'type_prod': typeProd.code,
        'race': race,
        'fournisseur': fournisseur,
        'date_arrivee': dateIso(dateArrivee),
        'statut': statut.code,
        'age_vente': ageVente,
      };

  factory Elevage.fromMap(Map<String, Object?> m) => Elevage(
        id: _int(m['id']),
        nom: m['nom'] as String,
        typeProd: TypeProd.fromCode(m['type_prod'] as String),
        race: m['race'] as String?,
        fournisseur: m['fournisseur'] as String?,
        dateArrivee: parseDate(m['date_arrivee'] as String),
        statut: StatutElevage.fromCode(m['statut'] as String),
        ageVente: _int(m['age_vente']),
      );
}

/// Un lot réparti sur un ou plusieurs bâtiments (relation elevage 1-n trano).
class ElevageTrano {
  final int? id;
  final int elevageId;
  final int tranoId;
  final int effectifInitial;

  // Champs issus de la jointure avec trano (lecture seule)
  final String? tranoNom;
  final double? surfaceM2;

  const ElevageTrano({
    this.id,
    this.elevageId = 0,
    required this.tranoId,
    required this.effectifInitial,
    this.tranoNom,
    this.surfaceM2,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'elevage_id': elevageId,
        'trano_id': tranoId,
        'effectif_initial': effectifInitial,
      };

  factory ElevageTrano.fromMap(Map<String, Object?> m) => ElevageTrano(
        id: _int(m['id']),
        elevageId: _int(m['elevage_id']) ?? 0,
        tranoId: _int(m['trano_id'])!,
        effectifInitial: _int(m['effectif_initial'])!,
        tranoNom: m['trano_nom'] as String?,
        surfaceM2: _dbl(m['surface_m2']),
      );
}

// ---------------------------------------------------------------------
// Suivi quotidien
// ---------------------------------------------------------------------
class Suivi {
  final int? id;
  final int elevageTranoId;
  final DateTime dateSuivi;
  final int ageJours;
  final double? poidsMoyenG; // moyenne d'un échantillon
  final int? tailleEchantillon;
  final double? alimentKg; // quantité totale distribuée dans le bâtiment
  final String? typeAliment;
  final double? eauLitres;
  final int nbMorts;
  final int? nbOeufs; // pondeuses
  final double? temperatureC;
  final String? notes;

  const Suivi({
    this.id,
    required this.elevageTranoId,
    required this.dateSuivi,
    required this.ageJours,
    this.poidsMoyenG,
    this.tailleEchantillon,
    this.alimentKg,
    this.typeAliment,
    this.eauLitres,
    this.nbMorts = 0,
    this.nbOeufs,
    this.temperatureC,
    this.notes,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'elevage_trano_id': elevageTranoId,
        'date_suivi': dateIso(dateSuivi),
        'age_jours': ageJours,
        'poids_moyen_g': poidsMoyenG,
        'taille_echantillon': tailleEchantillon,
        'aliment_kg': alimentKg,
        'type_aliment': typeAliment,
        'eau_litres': eauLitres,
        'nb_morts': nbMorts,
        'nb_oeufs': nbOeufs,
        'temperature_c': temperatureC,
        'notes': notes,
      };

  factory Suivi.fromMap(Map<String, Object?> m) => Suivi(
        id: _int(m['id']),
        elevageTranoId: _int(m['elevage_trano_id'])!,
        dateSuivi: parseDate(m['date_suivi'] as String),
        ageJours: _int(m['age_jours'])!,
        poidsMoyenG: _dbl(m['poids_moyen_g']),
        tailleEchantillon: _int(m['taille_echantillon']),
        alimentKg: _dbl(m['aliment_kg']),
        typeAliment: m['type_aliment'] as String?,
        eauLitres: _dbl(m['eau_litres']),
        nbMorts: _int(m['nb_morts']) ?? 0,
        nbOeufs: _int(m['nb_oeufs']),
        temperatureC: _dbl(m['temperature_c']),
        notes: m['notes'] as String?,
      );
}

/// Suivi agrégé sur tous les bâtiments d'un lot pour une journée.
/// C'est la série que consomment les graphiques et l'IA.
class SuiviJour {
  final DateTime date;
  final int ageJours;
  final int nbMorts;
  final double? alimentKg;
  final double? eauLitres;
  final int? nbOeufs;
  final double? poidsMoyenG; // moyenne simple des bâtiments renseignés
  final double? temperatureC;
  final int effectifFin; // effectif restant à la fin de la journée

  const SuiviJour({
    required this.date,
    required this.ageJours,
    required this.nbMorts,
    this.alimentKg,
    this.eauLitres,
    this.nbOeufs,
    this.poidsMoyenG,
    this.temperatureC,
    required this.effectifFin,
  });

  int get effectifDebut => effectifFin + nbMorts;

  double? get tauxPonte => (nbOeufs != null && effectifFin > 0)
      ? nbOeufs! / effectifFin * 100
      : null;

  double? get alimentGParSujet => (alimentKg != null && effectifFin > 0)
      ? alimentKg! * 1000 / effectifFin
      : null;

  double? get eauMlParSujet => (eauLitres != null && effectifFin > 0)
      ? eauLitres! * 1000 / effectifFin
      : null;
}

// ---------------------------------------------------------------------
// Références (issues des guides PDF, chargées depuis references.json)
// ---------------------------------------------------------------------
class NormeSemaine {
  final TypeProd typeProd;
  final int semaine;
  final int? densiteMaxM2;
  final double? tempAmbianteC;
  final double? tempFatanaMinC;
  final double? tempFatanaMaxC;
  final String? lumiereWM2; // ex. "3-5"
  final String? lumiereHeures; // ex. "24" ou "10-14"
  final double? alimentGJour; // par sujet
  final String? typeAliment;
  final double? poidsCibleG;
  final double? eauMlJour; // par sujet
  final double? tauxPonteCible; // % (pondeuses)

  const NormeSemaine({
    required this.typeProd,
    required this.semaine,
    this.densiteMaxM2,
    this.tempAmbianteC,
    this.tempFatanaMinC,
    this.tempFatanaMaxC,
    this.lumiereWM2,
    this.lumiereHeures,
    this.alimentGJour,
    this.typeAliment,
    this.poidsCibleG,
    this.eauMlJour,
    this.tauxPonteCible,
  });

  Map<String, Object?> toMap() => {
        'type_prod': typeProd.code,
        'semaine': semaine,
        'densite_max_m2': densiteMaxM2,
        'temp_ambiante_c': tempAmbianteC,
        'temp_fatana_min_c': tempFatanaMinC,
        'temp_fatana_max_c': tempFatanaMaxC,
        'lumiere_w_m2': lumiereWM2,
        'lumiere_heures': lumiereHeures,
        'aliment_g_jour': alimentGJour,
        'type_aliment': typeAliment,
        'poids_cible_g': poidsCibleG,
        'eau_ml_jour': eauMlJour,
        'taux_ponte_cible': tauxPonteCible,
      };

  factory NormeSemaine.fromMap(Map<String, Object?> m) => NormeSemaine(
        typeProd: TypeProd.fromCode(m['type_prod'] as String),
        semaine: _int(m['semaine'])!,
        densiteMaxM2: _int(m['densite_max_m2']),
        tempAmbianteC: _dbl(m['temp_ambiante_c']),
        tempFatanaMinC: _dbl(m['temp_fatana_min_c']),
        tempFatanaMaxC: _dbl(m['temp_fatana_max_c']),
        lumiereWM2: m['lumiere_w_m2'] as String?,
        lumiereHeures: m['lumiere_heures'] as String?,
        alimentGJour: _dbl(m['aliment_g_jour']),
        typeAliment: m['type_aliment'] as String?,
        poidsCibleG: _dbl(m['poids_cible_g']),
        eauMlJour: _dbl(m['eau_ml_jour']),
        tauxPonteCible: _dbl(m['taux_ponte_cible']),
      );
}

class VaccinRef {
  final int? id;
  final TypeProd typeProd;
  final int jourAge;
  final String nomVaccin;
  final String maladieCiblee;
  final double? eauLitres;
  final String mode;

  const VaccinRef({
    this.id,
    required this.typeProd,
    required this.jourAge,
    required this.nomVaccin,
    required this.maladieCiblee,
    this.eauLitres,
    this.mode = 'Eau de boisson',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'type_prod': typeProd.code,
        'jour_age': jourAge,
        'nom_vaccin': nomVaccin,
        'maladie_ciblee': maladieCiblee,
        'eau_litres': eauLitres,
        'mode': mode,
      };

  factory VaccinRef.fromMap(Map<String, Object?> m) => VaccinRef(
        id: _int(m['id']),
        typeProd: TypeProd.fromCode(m['type_prod'] as String),
        jourAge: _int(m['jour_age'])!,
        nomVaccin: m['nom_vaccin'] as String,
        maladieCiblee: m['maladie_ciblee'] as String,
        eauLitres: _dbl(m['eau_litres']),
        mode: (m['mode'] as String?) ?? 'Eau de boisson',
      );
}

class MaladieRef {
  final int? id;
  final String nom;
  final String symptomes;
  final String? origine;
  final List<String> motsCles; // utilisés par le diagnostic hors-ligne

  const MaladieRef({
    this.id,
    required this.nom,
    required this.symptomes,
    this.origine,
    this.motsCles = const [],
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'nom': nom,
        'symptomes': symptomes,
        'origine': origine,
        'mots_cles': jsonEncode(motsCles),
      };

  factory MaladieRef.fromMap(Map<String, Object?> m) {
    final brut = m['mots_cles'];
    List<String> mots = const [];
    if (brut is String) {
      final d = jsonDecode(brut);
      if (d is List) mots = d.map((e) => e.toString()).toList();
    } else if (brut is List) {
      mots = brut.map((e) => e.toString()).toList();
    }
    return MaladieRef(
      id: _int(m['id']),
      nom: m['nom'] as String,
      symptomes: m['symptomes'] as String,
      origine: m['origine'] as String?,
      motsCles: mots,
    );
  }
}

// ---------------------------------------------------------------------
// Vaccination d'un lot
// ---------------------------------------------------------------------
class Vaccination {
  final int? id;
  final int elevageId;
  final int vaccinRefId;
  final DateTime datePrevue;
  final DateTime? dateRealisee;
  final StatutVaccin statut;
  final String? notes;

  // Issus de la jointure avec vaccin_reference
  final String nomVaccin;
  final String maladieCiblee;
  final int jourAge;
  final double? eauLitres;
  final String mode; // « Eau de boisson », « Injection (selon notice) »...

  const Vaccination({
    this.id,
    required this.elevageId,
    required this.vaccinRefId,
    required this.datePrevue,
    this.dateRealisee,
    this.statut = StatutVaccin.planifie,
    this.notes,
    this.nomVaccin = '',
    this.maladieCiblee = '',
    this.jourAge = 0,
    this.eauLitres,
    this.mode = '',
  });

  bool enRetard(DateTime aujourdhui) =>
      statut == StatutVaccin.planifie && datePrevue.isBefore(jour(aujourdhui));

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'elevage_id': elevageId,
        'vaccin_ref_id': vaccinRefId,
        'date_prevue': dateIso(datePrevue),
        'date_realisee': dateRealisee == null ? null : dateIso(dateRealisee!),
        'statut': statut.code,
        'notes': notes,
      };

  factory Vaccination.fromMap(Map<String, Object?> m) => Vaccination(
        id: _int(m['id']),
        elevageId: _int(m['elevage_id'])!,
        vaccinRefId: _int(m['vaccin_ref_id'])!,
        datePrevue: parseDate(m['date_prevue'] as String),
        dateRealisee: m['date_realisee'] == null
            ? null
            : parseDate(m['date_realisee'] as String),
        statut: StatutVaccin.fromCode(m['statut'] as String),
        notes: m['notes'] as String?,
        nomVaccin: (m['nom_vaccin'] as String?) ?? '',
        maladieCiblee: (m['maladie_ciblee'] as String?) ?? '',
        jourAge: _int(m['jour_age']) ?? 0,
        eauLitres: _dbl(m['eau_litres']),
        mode: (m['mode'] as String?) ?? '',
      );
}

// ---------------------------------------------------------------------
// Comptabilité
// ---------------------------------------------------------------------
class LigneCompta {
  final int? id;
  final int elevageId;
  final TypeLigne type;
  final String libelle;
  final double prixUnitaire;
  final double quantite;
  final int? nombreVolailles;
  final DateTime dateLigne;

  const LigneCompta({
    this.id,
    required this.elevageId,
    required this.type,
    required this.libelle,
    required this.prixUnitaire,
    required this.quantite,
    this.nombreVolailles,
    required this.dateLigne,
  });

  double get montant => prixUnitaire * quantite;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'elevage_id': elevageId,
        'type': type.code,
        'libelle': libelle,
        'prix_unitaire': prixUnitaire,
        'quantite': quantite,
        'nombre_sujets': nombreVolailles,
        'date_ligne': dateIso(dateLigne),
      };

  factory LigneCompta.fromMap(Map<String, Object?> m) => LigneCompta(
        id: _int(m['id']),
        elevageId: _int(m['elevage_id'])!,
        type: TypeLigne.fromCode(m['type'] as String),
        libelle: m['libelle'] as String,
        prixUnitaire: _dbl(m['prix_unitaire'])!,
        quantite: _dbl(m['quantite'])!,
        nombreVolailles: _int(m['nombre_sujets']),
        dateLigne: parseDate(m['date_ligne'] as String),
      );
}

class Bilan {
  final double totalProduits;
  final double totalCharges;

  const Bilan({required this.totalProduits, required this.totalCharges});

  /// Tombom-barotra : produits - charges.
  double get marge => totalProduits - totalCharges;

  factory Bilan.depuis(List<LigneCompta> lignes) {
    double p = 0, c = 0;
    for (final l in lignes) {
      if (l.type == TypeLigne.produit) {
        p += l.montant;
      } else {
        c += l.montant;
      }
    }
    return Bilan(totalProduits: p, totalCharges: c);
  }
}

// ---------------------------------------------------------------------
// Sorties de l'IA (calculées, jamais stockées)
// ---------------------------------------------------------------------
class Alerte {
  final String code; // identifiant stable, ex. "mortalite_haute"
  final NiveauAlerte niveau;
  final String titre;
  final String detail;
  final String? action; // conseil concret à appliquer

  const Alerte({
    required this.code,
    required this.niveau,
    required this.titre,
    required this.detail,
    this.action,
  });
}

class PointSerie {
  final DateTime date;
  final double valeur;
  final bool prevu; // false = mesuré, true = projeté
  final double? bas; // borne basse de la fourchette (prévisions)
  final double? haut; // borne haute de la fourchette (prévisions)

  const PointSerie(this.date, this.valeur,
      {this.prevu = false, this.bas, this.haut});
}

class Prevision {
  final String code; // ex. "oeufs_7j", "marge", "aliment_7j"
  final String titre;
  final String unite;
  final double? valeur; // valeur de synthèse (total, date, marge...)
  final String? detail;
  final List<PointSerie> serie; // pour les graphiques

  const Prevision({
    required this.code,
    required this.titre,
    this.unite = '',
    this.valeur,
    this.detail,
    this.serie = const [],
  });
}

// ---------------------------------------------------------------------
// Instantané d'un lot : entrée unique de tous les moteurs IA (fonctions pures)
// ---------------------------------------------------------------------
class ContexteLot {
  final DateTime aujourdhui;
  final Elevage elevage;
  final List<ElevageTrano> repartition;
  final int effectifInitial;
  final int effectifActuel;
  final int effectifVendu;
  final List<SuiviJour> serie; // triée par date croissante
  final List<Vaccination> vaccinations;
  final List<LigneCompta> lignes;
  final List<NormeSemaine> normes; // triées par semaine croissante
  final List<MaladieRef> maladies;

  const ContexteLot({
    required this.aujourdhui,
    required this.elevage,
    required this.repartition,
    required this.effectifInitial,
    required this.effectifActuel,
    this.effectifVendu = 0,
    required this.serie,
    required this.vaccinations,
    required this.lignes,
    required this.normes,
    required this.maladies,
  });

  int get ageJours => elevage.ageLe(aujourdhui);
  int get semaine => elevage.semaineLe(aujourdhui);

  double get surfaceTotaleM2 =>
      repartition.fold<double>(0, (s, r) => s + (r.surfaceM2 ?? 0));

  double get densiteM2 =>
      surfaceTotaleM2 > 0 ? effectifActuel / surfaceTotaleM2 : 0;

  int get effectifMort => effectifInitial - effectifActuel - effectifVendu;

  double get mortaliteCumPct => effectifInitial == 0
      ? 0
      : effectifMort / effectifInitial * 100;

  SuiviJour? get dernierJour => serie.isEmpty ? null : serie.last;

  Bilan get bilan => Bilan.depuis(lignes);

  /// Norme de la semaine demandée (ou de la semaine courante).
  /// Au-delà de la dernière semaine connue, renvoie la dernière norme.
  NormeSemaine? normeSemaine([int? sem]) {
    if (normes.isEmpty) return null;
    final s = sem ?? semaine;
    NormeSemaine? meilleure;
    for (final n in normes) {
      if (n.semaine <= s) meilleure = n;
    }
    return meilleure ?? normes.first;
  }
}
