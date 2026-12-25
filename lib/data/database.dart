// =====================================================================
// database.dart : SQLite local (sqflite), 100 % hors ligne.
// Contient : schéma, import des références, requêtes métier,
// règles de validation, sauvegarde / restauration du fichier .db.
//
// Format attendu de assets/references.json :
// {
//   "version": 1,
//   "normes": [
//     { "type_prod": "PONDEUSE", "semaine": 24, "densite_max_m2": 6,
//       "temp_ambiante_c": 22, "temp_fatana_min_c": null, "temp_fatana_max_c": null,
//       "lumiere_w_m2": "3", "lumiere_heures": "16", "aliment_g_jour": 115,
//       "type_aliment": "Ponte", "poids_cible_g": 1800, "eau_ml_jour": 230,
//       "taux_ponte_cible": 90 }
//   ],
//   "vaccins": [
//     { "type_prod": "PONDEUSE", "jour_age": 6, "nom_vaccin": "HB1",
//       "maladie_ciblee": "Pesta", "eau_litres": 8, "mode": "Eau de boisson" }
//   ],
//   "maladies": [
//     { "nom": "Gumboro", "symptomes": "...", "origine": null,
//       "mots_cles": ["diarrhée", "abattement", "plumes ébouriffées"] }
//   ]
// }
// Pour corriger une norme : modifier le JSON et augmenter "version".
// Les références sont alors réimportées au prochain lancement
// (les données de suivi de l'utilisateur ne sont jamais touchées).
// =====================================================================
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  static const _fichier = 'akoho.db';
  static const _assetReferences = 'assets/references.json';
  static const int effectifMin = 50;
  static const int effectifMax = 10000;

  Future<Database>? _ouverture;

  Future<Database> get db => _ouverture ??= _ouvrir();

  Future<String> get chemin async => p.join(await getDatabasesPath(), _fichier);

  Future<Database> _ouvrir() async {
    return openDatabase(
      await chemin,
      version: 3,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: (d, version) => _creerSchema(d),
      onUpgrade: (d, ancienne, nouvelle) async {
        if (ancienne < 2) {
          await d.execute('''
ALTER TABLE ligne_comptable
ADD COLUMN nombre_sujets INTEGER
CHECK (nombre_sujets IS NULL OR nombre_sujets > 0)''');
        }
        if (ancienne < 3) {
          await d.execute('ALTER TABLE elevage ADD COLUMN age_vente INTEGER');
        }
      },
      onOpen: _synchroniserReferences,
    );
  }

  Future<void> fermer() async {
    final o = _ouverture;
    _ouverture = null;
    if (o != null) {
      final d = await o;
      await d.close();
    }
  }

  // -------------------------------------------------------------------
  // Schéma
  // -------------------------------------------------------------------
  Future<void> _creerSchema(Database d) async {
    final b = d.batch();

    b.execute('CREATE TABLE meta (cle TEXT PRIMARY KEY, valeur TEXT NOT NULL)');

    b.execute('''
CREATE TABLE trano (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nom TEXT NOT NULL UNIQUE,
  surface_m2 REAL NOT NULL CHECK (surface_m2 > 0)
)''');

    b.execute('''
CREATE TABLE elevage (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nom TEXT NOT NULL,
  type_prod TEXT NOT NULL CHECK (type_prod IN ('CHAIR','PONDEUSE')),
  race TEXT,
  fournisseur TEXT,
  date_arrivee TEXT NOT NULL,
  statut TEXT NOT NULL DEFAULT 'EN_COURS' CHECK (statut IN ('EN_COURS','TERMINE','ANNULE')),
  cree_le TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  age_vente INTEGER
)''');

    // Relation elevage 1-n trano : un lot réparti sur plusieurs bâtiments.
    // La règle 50 à 10 000 sujets s'applique au TOTAL du lot (voir creerElevage).
    b.execute('''
CREATE TABLE elevage_trano (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  elevage_id INTEGER NOT NULL REFERENCES elevage(id) ON DELETE CASCADE,
  trano_id INTEGER NOT NULL REFERENCES trano(id),
  effectif_initial INTEGER NOT NULL CHECK (effectif_initial > 0),
  UNIQUE (elevage_id, trano_id)
)''');

    b.execute('''
CREATE TABLE suivi_quotidien (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  elevage_trano_id INTEGER NOT NULL REFERENCES elevage_trano(id) ON DELETE CASCADE,
  date_suivi TEXT NOT NULL,
  age_jours INTEGER NOT NULL CHECK (age_jours >= 1),
  poids_moyen_g REAL,
  taille_echantillon INTEGER,
  aliment_kg REAL,
  type_aliment TEXT,
  eau_litres REAL,
  nb_morts INTEGER NOT NULL DEFAULT 0 CHECK (nb_morts >= 0),
  nb_oeufs INTEGER,
  temperature_c REAL,
  notes TEXT,
  UNIQUE (elevage_trano_id, date_suivi)
)''');

    b.execute('''
CREATE TABLE vaccin_reference (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type_prod TEXT NOT NULL,
  jour_age INTEGER NOT NULL,
  nom_vaccin TEXT NOT NULL,
  maladie_ciblee TEXT NOT NULL,
  eau_litres REAL,
  mode TEXT DEFAULT 'Eau de boisson',
  UNIQUE (type_prod, jour_age, nom_vaccin)
)''');

    b.execute('''
CREATE TABLE vaccination (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  elevage_id INTEGER NOT NULL REFERENCES elevage(id) ON DELETE CASCADE,
  vaccin_ref_id INTEGER NOT NULL REFERENCES vaccin_reference(id),
  date_prevue TEXT NOT NULL,
  date_realisee TEXT,
  statut TEXT NOT NULL DEFAULT 'PLANIFIE' CHECK (statut IN ('PLANIFIE','FAIT','ANNULE')),
  notes TEXT
)''');

    b.execute('''
CREATE TABLE norme_semaine (
  type_prod TEXT NOT NULL,
  semaine INTEGER NOT NULL CHECK (semaine > 0),
  densite_max_m2 INTEGER,
  temp_ambiante_c REAL,
  temp_fatana_min_c REAL,
  temp_fatana_max_c REAL,
  lumiere_w_m2 TEXT,
  lumiere_heures TEXT,
  aliment_g_jour REAL,
  type_aliment TEXT,
  poids_cible_g REAL,
  eau_ml_jour REAL,
  taux_ponte_cible REAL,
  PRIMARY KEY (type_prod, semaine)
)''');

    b.execute('''
CREATE TABLE maladie_reference (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  nom TEXT NOT NULL UNIQUE,
  symptomes TEXT NOT NULL,
  origine TEXT,
  mots_cles TEXT NOT NULL DEFAULT '[]'
)''');

    b.execute('''
CREATE TABLE ligne_comptable (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  elevage_id INTEGER NOT NULL REFERENCES elevage(id) ON DELETE CASCADE,
  type TEXT NOT NULL CHECK (type IN ('CHARGE','PRODUIT')),
  libelle TEXT NOT NULL,
  prix_unitaire REAL NOT NULL CHECK (prix_unitaire >= 0),
  quantite REAL NOT NULL CHECK (quantite >= 0),
  nombre_sujets INTEGER CHECK (nombre_sujets IS NULL OR nombre_sujets > 0),
  date_ligne TEXT NOT NULL
)''');

    b.execute(
        'CREATE INDEX idx_suivi_date ON suivi_quotidien (elevage_trano_id, date_suivi DESC)');
    b.execute('CREATE INDEX idx_elevage_statut ON elevage (statut)');
    b.execute(
        'CREATE INDEX idx_vaccination_elevage ON vaccination (elevage_id, date_prevue)');
    b.execute(
        'CREATE INDEX idx_compta_elevage ON ligne_comptable (elevage_id, type)');

    await b.commit(noResult: true);
  }

  // -------------------------------------------------------------------
  // Import des références (normes, vaccins, maladies) depuis le JSON
  // -------------------------------------------------------------------
  Future<void> _upsert(
    DatabaseExecutor e,
    String table,
    Map<String, Object?> valeurs,
    String where,
    List<Object?> args,
  ) async {
    final n = await e.update(table, valeurs, where: where, whereArgs: args);
    if (n == 0) await e.insert(table, valeurs);
  }

  Future<void> _synchroniserReferences(Database d) async {
    final brut = await rootBundle.loadString(_assetReferences);
    final j = jsonDecode(brut) as Map<String, dynamic>;
    final version = (j['version'] as num?)?.toInt() ?? 1;

    final r =
        await d.query('meta', where: 'cle = ?', whereArgs: ['ref_version']);
    final actuelle =
        r.isEmpty ? 0 : int.tryParse(r.first['valeur'] as String) ?? 0;
    if (version <= actuelle) return;

    final normes = (j['normes'] as List?) ?? const [];
    final vaccins = (j['vaccins'] as List?) ?? const [];
    final maladies = (j['maladies'] as List?) ?? const [];

    await d.transaction((txn) async {
      for (final raw in normes) {
        final n = NormeSemaine.fromMap((raw as Map).cast<String, Object?>());
        await _upsert(txn, 'norme_semaine', n.toMap(),
            'type_prod = ? AND semaine = ?', [n.typeProd.code, n.semaine]);
      }
      for (final raw in vaccins) {
        final v = VaccinRef.fromMap((raw as Map).cast<String, Object?>());
        await _upsert(
            txn,
            'vaccin_reference',
            v.toMap(),
            'type_prod = ? AND jour_age = ? AND nom_vaccin = ?',
            [v.typeProd.code, v.jourAge, v.nomVaccin]);
      }
      for (final raw in maladies) {
        final m = MaladieRef.fromMap((raw as Map).cast<String, Object?>());
        await _upsert(txn, 'maladie_reference', m.toMap(), 'nom = ?', [m.nom]);
      }
      await txn.insert(
        'meta',
        {'cle': 'ref_version', 'valeur': '$version'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  // -------------------------------------------------------------------
  // Bâtiments (trano)
  // -------------------------------------------------------------------
  Future<List<Trano>> tranos() async {
    final d = await db;
    final rows = await d.query('trano', orderBy: 'nom COLLATE NOCASE');
    return rows.map(Trano.fromMap).toList();
  }

  Future<int> insererTrano(Trano t) async {
    if (t.nom.trim().isEmpty)
      throw const RegleException('Donnez un nom au bâtiment.');
    if (t.surfaceM2 <= 0)
      throw const RegleException('La surface doit être supérieure à 0 m².');
    final d = await db;
    try {
      return await d.insert('trano', t.toMap());
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const RegleException('Un bâtiment porte déjà ce nom.');
      }
      rethrow;
    }
  }

  Future<void> modifierTrano(Trano t) async {
    if (t.id == null) return;
    if (t.nom.trim().isEmpty)
      throw const RegleException('Donnez un nom au bâtiment.');
    if (t.surfaceM2 <= 0)
      throw const RegleException('La surface doit être supérieure à 0 m².');
    final d = await db;
    try {
      await d.update('trano', t.toMap(), where: 'id = ?', whereArgs: [t.id]);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const RegleException('Un bâtiment porte déjà ce nom.');
      }
      rethrow;
    }
  }

  Future<void> supprimerTrano(int id) async {
    final d = await db;
    try {
      await d.delete('trano', where: 'id = ?', whereArgs: [id]);
    } on DatabaseException {
      throw const RegleException(
          'Ce bâtiment est rattaché à un lot : suppression impossible.');
    }
  }

  // -------------------------------------------------------------------
  // Lots (elevage) et répartition par bâtiment
  // -------------------------------------------------------------------
  Future<List<Elevage>> elevages({StatutElevage? statut}) async {
    final d = await db;
    final rows = await d.query(
      'elevage',
      where: statut == null ? null : 'statut = ?',
      whereArgs: statut == null ? null : [statut.code],
      orderBy: 'date_arrivee DESC, id DESC',
    );
    return rows.map(Elevage.fromMap).toList();
  }

  Future<Elevage?> elevage(int id) async {
    final d = await db;
    final rows =
        await d.query('elevage', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Elevage.fromMap(rows.first);
  }

  Future<void> modifierAgeVente(int id, int age) async {
    final d = await db;
    await d.update('elevage', {'age_vente': age},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Crée un lot, sa répartition par bâtiment et son calendrier de vaccination.
  /// Règles : 50 à 10 000 sujets au total, bâtiments distincts et libres.
  Future<int> creerElevage(Elevage e, List<ElevageTrano> repartition) async {
    if (e.nom.trim().isEmpty)
      throw const RegleException('Donnez un nom au lot.');
    if (repartition.isEmpty)
      throw const RegleException('Choisissez au moins un bâtiment.');
    if (repartition.any((r) => r.effectifInitial <= 0)) {
      throw const RegleException(
          'Chaque bâtiment doit recevoir au moins 1 sujet.');
    }
    if (repartition.map((r) => r.tranoId).toSet().length !=
        repartition.length) {
      throw const RegleException('Un même bâtiment est sélectionné deux fois.');
    }
    final total = repartition.fold<int>(0, (s, r) => s + r.effectifInitial);
    if (total < effectifMin || total > effectifMax) {
      throw const RegleException(
          'L\'effectif total doit être compris entre 50 et 10 000 sujets.');
    }

    final d = await db;
    return d.transaction((txn) async {
      final ids = repartition.map((r) => r.tranoId).toList();
      final marques = List.filled(ids.length, '?').join(',');
      final occupes = await txn.rawQuery('''
SELECT t.nom AS nom
FROM elevage_trano et
JOIN elevage e ON e.id = et.elevage_id
JOIN trano t ON t.id = et.trano_id
WHERE e.statut = 'EN_COURS' AND et.trano_id IN ($marques)''', ids);
      if (occupes.isNotEmpty) {
        throw RegleException(
            'Bâtiment déjà occupé par un lot en cours : ${occupes.map((o) => o['nom']).join(', ')}.');
      }

      final id = await txn.insert('elevage', e.toMap());
      for (final r in repartition) {
        await txn.insert('elevage_trano', {...r.toMap(), 'elevage_id': id});
      }

      // Calendrier de vaccination planifié automatiquement (jour 1 = arrivée)
      final refs = await txn.query('vaccin_reference',
          where: 'type_prod = ?', whereArgs: [e.typeProd.code]);
      for (final m in refs) {
        final v = VaccinRef.fromMap(m);
        final decalage = v.jourAge > 1 ? v.jourAge - 1 : 0;
        await txn.insert('vaccination', {
          'elevage_id': id,
          'vaccin_ref_id': v.id,
          'date_prevue': dateIso(ajouterJours(e.dateArrivee, decalage)),
          'statut': StatutVaccin.planifie.code,
        });
      }
      return id;
    });
  }

  Future<void> terminerElevage(int id) async {
    final d = await db;
    await d.update('elevage', {'statut': StatutElevage.termine.code},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> supprimerElevage(int id) async {
    final d = await db;
    await d.delete('elevage', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ElevageTrano>> repartition(int elevageId) async {
    final d = await db;
    final rows = await d.rawQuery('''
SELECT et.*, t.nom AS trano_nom, t.surface_m2 AS surface_m2
FROM elevage_trano et
JOIN trano t ON t.id = et.trano_id
WHERE et.elevage_id = ?
ORDER BY t.nom COLLATE NOCASE''', [elevageId]);
    return rows.map(ElevageTrano.fromMap).toList();
  }

  /// Effectif actuel par bâtiment : {elevage_trano_id: effectif}.
  Future<Map<int, int>> effectifs(int elevageId) async {
    final d = await db;
    final rows = await d.rawQuery('''
SELECT et.id AS id,
       et.effectif_initial - COALESCE(SUM(s.nb_morts), 0) AS effectif
FROM elevage_trano et
LEFT JOIN suivi_quotidien s ON s.elevage_trano_id = et.id
WHERE et.elevage_id = ?
GROUP BY et.id''', [elevageId]);
    return {
      for (final r in rows)
        (r['id'] as num).toInt(): (r['effectif'] as num).toInt(),
    };
  }

  // -------------------------------------------------------------------
  // Suivi quotidien
  // -------------------------------------------------------------------
  /// Enregistre (ou remplace) le suivi d'un bâtiment pour une date.
  Future<void> saisirSuivi(Suivi s) async {
    if (s.ageJours < 1) {
      throw const RegleException('La date précède l\'arrivée des sujets.');
    }
    if (s.nbMorts < 0)
      throw const RegleException('Le nombre de morts est invalide.');
    if ((s.nbOeufs ?? 0) < 0)
      throw const RegleException('Le nombre d\'œufs est invalide.');

    final d = await db;
    await d.transaction((txn) async {
      final et = await txn.query('elevage_trano',
          where: 'id = ?', whereArgs: [s.elevageTranoId], limit: 1);
      if (et.isEmpty)
        throw const RegleException('Bâtiment du lot introuvable.');
      final initial = (et.first['effectif_initial'] as num).toInt();
      final elevageId = (et.first['elevage_id'] as num).toInt();

      final autres = await txn.rawQuery('''
SELECT COALESCE(SUM(nb_morts), 0) AS m
FROM suivi_quotidien
WHERE elevage_trano_id = ? AND date_suivi <> ?''',
          [s.elevageTranoId, dateIso(s.dateSuivi)]);
      final mortsAutres = (autres.first['m'] as num).toInt();

      final mortsLot = await txn.rawQuery('''
SELECT COALESCE(SUM(s.nb_morts), 0) AS n
FROM suivi_quotidien s
JOIN elevage_trano et ON et.id = s.elevage_trano_id
WHERE et.elevage_id = ?
AND NOT (s.elevage_trano_id = ? AND s.date_suivi = ?)''',
          [elevageId, s.elevageTranoId, dateIso(s.dateSuivi)]);
      final vendus = await txn.rawQuery('''
SELECT COALESCE(SUM(nombre_sujets), 0) AS n
FROM ligne_comptable
WHERE elevage_id = ?''', [elevageId]);
      final initialLot = await txn.rawQuery('''
SELECT COALESCE(SUM(effectif_initial), 0) AS n
FROM elevage_trano
WHERE elevage_id = ?''', [elevageId]);
      final sujetsVendus = (vendus.first['n'] as num).toInt();

      if (s.nbMorts > initial - mortsAutres ||
          s.nbMorts >
              (initialLot.first['n'] as num).toInt() -
                  (mortsLot.first['n'] as num).toInt() -
                  sujetsVendus) {
        throw const RegleException(
            'Il y a plus de morts que de sujets restants.');
      }
      await txn.insert('suivi_quotidien', s.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> supprimerSuivi(int id) async {
    final d = await db;
    await d.delete('suivi_quotidien', where: 'id = ?', whereArgs: [id]);
  }

  /// Suivis d'une date, un par bâtiment (pour préremplir le formulaire).
  Future<List<Suivi>> suivisDuJour(int elevageId, DateTime date) async {
    final d = await db;
    final rows = await d.rawQuery('''
SELECT s.*
FROM suivi_quotidien s
JOIN elevage_trano et ON et.id = s.elevage_trano_id
WHERE et.elevage_id = ? AND s.date_suivi = ?''', [elevageId, dateIso(date)]);
    return rows.map(Suivi.fromMap).toList();
  }

  /// Historique détaillé d'un bâtiment.
  Future<List<Suivi>> suivisTrano(int elevageTranoId, {int? limite}) async {
    final d = await db;
    final rows = await d.query('suivi_quotidien',
        where: 'elevage_trano_id = ?',
        whereArgs: [elevageTranoId],
        orderBy: 'date_suivi DESC',
        limit: limite);
    return rows.map(Suivi.fromMap).toList();
  }

  /// Série journalière agrégée sur tous les bâtiments d'un lot.
  /// Alimente les graphiques et tous les moteurs IA.
  Future<List<SuiviJour>> serieJournaliere(int elevageId) async {
    final d = await db;
    final rows = await d.rawQuery('''
SELECT s.date_suivi AS date_suivi,
       MAX(s.age_jours) AS age_jours,
       SUM(s.nb_morts) AS morts,
       SUM(s.aliment_kg) AS aliment_kg,
       SUM(s.eau_litres) AS eau_litres,
       SUM(s.nb_oeufs) AS nb_oeufs,
       AVG(s.poids_moyen_g) AS poids,
       AVG(s.temperature_c) AS temp
FROM suivi_quotidien s
JOIN elevage_trano et ON et.id = s.elevage_trano_id
WHERE et.elevage_id = ?
GROUP BY s.date_suivi
ORDER BY s.date_suivi''', [elevageId]);

    final ventes = await d.rawQuery('''
SELECT date_ligne, SUM(nombre_sujets) AS vendus
FROM ligne_comptable
WHERE elevage_id = ? AND type = 'PRODUIT' AND nombre_sujets IS NOT NULL
GROUP BY date_ligne''', [elevageId]);
    final vendusParDate = {
      for (final r in ventes)
        r['date_ligne'] as String: (r['vendus'] as num).toInt(),
    };
    final datesVentes = vendusParDate.keys.toList()..sort();

    final init = await d.rawQuery(
        'SELECT COALESCE(SUM(effectif_initial), 0) AS n FROM elevage_trano WHERE elevage_id = ?',
        [elevageId]);
    var restant = (init.first['n'] as num).toInt();

    final out = <SuiviJour>[];
    var indexVente = 0;
    for (final r in rows) {
      final date = r['date_suivi'] as String;
      while (indexVente < datesVentes.length &&
          datesVentes[indexVente].compareTo(date) <= 0) {
        restant -= vendusParDate[datesVentes[indexVente]]!;
        indexVente++;
      }
      final morts = (r['morts'] as num?)?.toInt() ?? 0;
      restant -= morts;
      out.add(SuiviJour(
        date: parseDate(date),
        ageJours: (r['age_jours'] as num).toInt(),
        nbMorts: morts,
        alimentKg: (r['aliment_kg'] as num?)?.toDouble(),
        eauLitres: (r['eau_litres'] as num?)?.toDouble(),
        nbOeufs: (r['nb_oeufs'] as num?)?.toInt(),
        poidsMoyenG: (r['poids'] as num?)?.toDouble(),
        temperatureC: (r['temp'] as num?)?.toDouble(),
        effectifFin: restant,
      ));
    }
    return out;
  }

  // -------------------------------------------------------------------
  // Vaccinations
  // -------------------------------------------------------------------
  Future<List<Vaccination>> vaccinations(int elevageId) async {
    final d = await db;
    final rows = await d.rawQuery('''
SELECT v.*, r.nom_vaccin, r.maladie_ciblee, r.jour_age, r.eau_litres, r.mode
FROM vaccination v
JOIN vaccin_reference r ON r.id = v.vaccin_ref_id
WHERE v.elevage_id = ?
ORDER BY v.date_prevue''', [elevageId]);
    return rows.map(Vaccination.fromMap).toList();
  }

  Future<void> marquerVaccin(
    int id, {
    StatutVaccin statut = StatutVaccin.fait,
    DateTime? date,
    String? notes,
  }) async {
    final d = await db;
    await d.update(
      'vaccination',
      {
        'statut': statut.code,
        'date_realisee': statut == StatutVaccin.fait
            ? dateIso(date ?? DateTime.now())
            : null,
        'notes': notes,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> replanifierVaccin(int id, DateTime nouvelleDate) async {
    final d = await db;
    await d.update(
      'vaccination',
      {
        'date_prevue': dateIso(nouvelleDate),
        'statut': StatutVaccin.planifie.code
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // -------------------------------------------------------------------
  // Références
  // -------------------------------------------------------------------
  Future<List<NormeSemaine>> normes(TypeProd type) async {
    final d = await db;
    final rows = await d.query('norme_semaine',
        where: 'type_prod = ?', whereArgs: [type.code], orderBy: 'semaine');
    return rows.map(NormeSemaine.fromMap).toList();
  }

  Future<List<VaccinRef>> vaccinsRef(TypeProd type) async {
    final d = await db;
    final rows = await d.query('vaccin_reference',
        where: 'type_prod = ?', whereArgs: [type.code], orderBy: 'jour_age');
    return rows.map(VaccinRef.fromMap).toList();
  }

  Future<List<MaladieRef>> maladies() async {
    final d = await db;
    final rows =
        await d.query('maladie_reference', orderBy: 'nom COLLATE NOCASE');
    return rows.map(MaladieRef.fromMap).toList();
  }

  // -------------------------------------------------------------------
  // Comptabilité
  // -------------------------------------------------------------------
  Future<List<LigneCompta>> lignes(int elevageId) async {
    final d = await db;
    final rows = await d.query('ligne_comptable',
        where: 'elevage_id = ?',
        whereArgs: [elevageId],
        orderBy: 'date_ligne DESC, id DESC');
    return rows.map(LigneCompta.fromMap).toList();
  }

  void _controlerLigne(LigneCompta l) {
    if (l.libelle.trim().isEmpty)
      throw const RegleException('Ajoutez un libellé.');
    if (l.prixUnitaire < 0 || l.quantite < 0) {
      throw const RegleException(
          'Le prix et la quantité doivent être positifs.');
    }
    if (l.nombreVolailles != null &&
        (l.type != TypeLigne.produit || l.nombreVolailles! <= 0)) {
      throw const RegleException(
          'Le nombre de volailles vendues doit être positif.');
    }
  }

  /// Vérifie que le lot a assez de volailles pour cette vente.
  /// L'écriture en cours de modification n'est pas comptée deux fois.
  Future<void> _controlerStock(Transaction txn, LigneCompta l) async {
    final nombre = l.nombreVolailles;
    if (nombre == null) return;
    final r = await txn.rawQuery('''
SELECT
  (SELECT COALESCE(SUM(effectif_initial), 0) FROM elevage_trano
   WHERE elevage_id = ?)
- (SELECT COALESCE(SUM(s.nb_morts), 0) FROM suivi_quotidien s
   JOIN elevage_trano et ON et.id = s.elevage_trano_id
   WHERE et.elevage_id = ?)
- (SELECT COALESCE(SUM(nombre_sujets), 0) FROM ligne_comptable
   WHERE elevage_id = ? AND id <> ?) AS n''',
        [l.elevageId, l.elevageId, l.elevageId, l.id ?? -1]);
    final disponibles = (r.first['n'] as num).toInt();
    if (nombre > disponibles) {
      throw RegleException(
          'Il ne reste que $disponibles volailles dans ce lot.');
    }
  }

  Future<int> ajouterLigne(LigneCompta l) async {
    _controlerLigne(l);
    final d = await db;
    return d.transaction((txn) async {
      await _controlerStock(txn, l);
      return txn.insert('ligne_comptable', l.toMap());
    });
  }

  Future<void> modifierLigne(LigneCompta l) async {
    _controlerLigne(l);
    final d = await db;
    await d.transaction((txn) async {
      await _controlerStock(txn, l);
      await txn.update('ligne_comptable', l.toMap(),
          where: 'id = ?', whereArgs: [l.id]);
    });
  }

  Future<void> supprimerLigne(int id) async {
    final d = await db;
    await d.delete('ligne_comptable', where: 'id = ?', whereArgs: [id]);
  }

  // -------------------------------------------------------------------
  // Sauvegarde / restauration (partage du fichier via share_plus côté UI)
  // -------------------------------------------------------------------
  /// Copie la base dans un fichier daté et renvoie son chemin.
  Future<String> sauvegarder() async {
    final d = await db;
    await d.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final dest = p.join(await getDatabasesPath(),
        'akoho_sauvegarde_${dateIso(DateTime.now())}.db');
    await File(await chemin).copy(dest);
    return dest;
  }

  /// Remplace la base actuelle par un fichier de sauvegarde valide.
  Future<void> restaurer(String source) async {
    final f = File(source);
    if (!await f.exists()) {
      throw const RegleException('Fichier de sauvegarde introuvable.');
    }
    final raf = await f.open();
    final entete = await raf.read(16);
    await raf.close();
    if (String.fromCharCodes(entete) != 'SQLite format 3\u0000') {
      throw const RegleException(
          'Ce fichier n\'est pas une sauvegarde valide.');
    }

    await fermer();
    final cible = await chemin;
    for (final suffixe in ['-wal', '-shm', '-journal']) {
      final x = File('$cible$suffixe');
      if (await x.exists()) await x.delete();
    }
    await f.copy(cible);
    await db; // rouvre la base (et resynchronise les références)
  }
}
