// =====================================================================
// app_state.dart : état global (Provider / ChangeNotifier).
// - charge le lot courant depuis SQLite dans un ContexteLot ;
// - recalcule alertes et prévisions après chaque modification ;
// - expose des méthodes qui renvoient null/false et remplissent `erreur`
//   en cas de problème (l'UI affiche `erreur` dans un SnackBar).
//
// Les moteurs IA sont branchés par injection (voir lib/ia/) :
//   AppState(moteurAlertes: calculerAlertes, moteurPrevisions: calculerPrevisions)
// Ce fichier compile donc sans dépendre de lib/ia/.
// =====================================================================
import 'package:flutter/foundation.dart';

import 'database.dart';
import 'models.dart';

typedef MoteurAlertes = List<Alerte> Function(ContexteLot contexte);
typedef MoteurPrevisions = List<Prevision> Function(ContexteLot contexte);

class AppState extends ChangeNotifier {
  AppState({this.moteurAlertes, this.moteurPrevisions});

  MoteurAlertes? moteurAlertes;
  MoteurPrevisions? moteurPrevisions;

  final AppDatabase _db = AppDatabase.instance;

  bool _chargement = false;
  String? _erreur;
  List<Trano> _tranos = const [];
  List<Elevage> _elevages = const [];
  int? _courantId;
  ContexteLot? _contexte;
  Map<int, int> _effectifsTrano = const {};
  List<Alerte> _alertes = const [];
  List<Prevision> _previsions = const [];

  // ---------------------------- Lecture ------------------------------
  bool get chargement => _chargement;
  String? get erreur => _erreur;
  List<Trano> get tranos => _tranos;
  List<Elevage> get elevages => _elevages;
  List<Elevage> get elevagesEnCours =>
      _elevages.where((e) => e.statut == StatutElevage.enCours).toList();

  /// Lot sélectionné (null s'il n'y en a pas encore).
  Elevage? get courant => _contexte?.elevage;
  ContexteLot? get contexte => _contexte;

  /// Effectif actuel par bâtiment : {elevage_trano_id: effectif}.
  Map<int, int> get effectifsTrano => _effectifsTrano;

  List<Alerte> get alertes => _alertes;
  List<Prevision> get previsions => _previsions;
  NormeSemaine? get normeCourante => _contexte?.normeSemaine();

  void effacerErreur() {
    if (_erreur == null) return;
    _erreur = null;
    notifyListeners();
  }

  // --------------------------- Cycle de vie --------------------------
  /// À appeler une fois au démarrage (après WidgetsFlutterBinding.ensureInitialized).
  Future<void> init() async {
    await _executer<void>(() async {
      await _rafraichir();
    });
  }

  Future<void> selectionnerElevage(int id) async {
    await _executer<void>(() async {
      _courantId = id;
      await _rafraichir();
    });
  }

  // ---------------------------- Bâtiments ----------------------------
  Future<int?> ajouterTrano(String nom, double surfaceM2) =>
      _executer<int>(() async {
        final id = await _db.insererTrano(
          Trano(nom: nom.trim(), surfaceM2: surfaceM2),
        );
        await _rafraichir();
        return id;
      });

  Future<bool> modifierTrano(Trano t) => _ok(() async {
        await _db.modifierTrano(t);
        await _rafraichir();
      });

  Future<bool> supprimerTrano(int id) => _ok(() async {
        await _db.supprimerTrano(id);
        await _rafraichir();
      });

  // ------------------------------- Lots ------------------------------
  /// Crée le lot, le sélectionne et planifie ses vaccinations.
  Future<int?> creerElevage(Elevage e, List<ElevageTrano> repartition) =>
      _executer<int>(() async {
        final id = await _db.creerElevage(e, repartition);
        _courantId = id;
        await _rafraichir();
        return id;
      });

  Future<bool> modifierAgeVente(int id, int age) => _ok(() async {
        await _db.modifierAgeVente(id, age);
        await _rafraichir();
      });

  Future<bool> terminerElevage(int id) => _ok(() async {
        await _db.terminerElevage(id);
        await _rafraichir();
      });

  Future<bool> supprimerElevage(int id) => _ok(() async {
        await _db.supprimerElevage(id);
        if (_courantId == id) _courantId = null;
        await _rafraichir();
      });

  // ------------------------------ Suivi ------------------------------
  /// Saisie du jour pour un bâtiment du lot courant (l'âge est calculé ici).
  Future<bool> saisirSuivi({
    required int elevageTranoId,
    required DateTime date,
    double? poidsMoyenG,
    int? tailleEchantillon,
    double? alimentKg,
    String? typeAliment,
    double? eauLitres,
    int nbMorts = 0,
    int? nbOeufs,
    double? temperatureC,
    String? notes,
  }) =>
      _ok(() async {
        final lot = _contexte?.elevage;
        if (lot == null) throw const RegleException('Aucun lot sélectionné.');
        await _db.saisirSuivi(
          Suivi(
            elevageTranoId: elevageTranoId,
            dateSuivi: jour(date),
            ageJours: lot.ageLe(date),
            poidsMoyenG: poidsMoyenG,
            tailleEchantillon: tailleEchantillon,
            alimentKg: alimentKg,
            typeAliment: typeAliment,
            eauLitres: eauLitres,
            nbMorts: nbMorts,
            nbOeufs: nbOeufs,
            temperatureC: temperatureC,
            notes: notes,
          ),
        );
        await _rafraichir();
      });

  Future<bool> supprimerSuivi(int id) => _ok(() async {
        await _db.supprimerSuivi(id);
        await _rafraichir();
      });

  /// Suivis déjà saisis pour une date (préremplissage du formulaire).
  Future<List<Suivi>> suivisDuJour(DateTime date) async {
    final id = _courantId;
    if (id == null) return const [];
    return _db.suivisDuJour(id, date);
  }

  Future<List<Suivi>> historiqueTrano(int elevageTranoId, {int? limite}) =>
      _db.suivisTrano(elevageTranoId, limite: limite);

  // --------------------------- Vaccinations --------------------------
  Future<bool> marquerVaccin(
    int id, {
    StatutVaccin statut = StatutVaccin.fait,
    DateTime? date,
    String? notes,
  }) =>
      _ok(() async {
        await _db.marquerVaccin(id, statut: statut, date: date, notes: notes);
        await _rafraichir();
      });

  Future<bool> replanifierVaccin(int id, DateTime nouvelleDate) =>
      _ok(() async {
        await _db.replanifierVaccin(id, nouvelleDate);
        await _rafraichir();
      });

  // ---------------------------- Comptabilité -------------------------
  Future<bool> ajouterLigne({
    required TypeLigne type,
    required String libelle,
    required double prixUnitaire,
    required double quantite,
    int? nombreVolailles,
    DateTime? date,
    int? elevageId, // null = lot affiché
  }) =>
      _ok(() async {
        final id = elevageId ?? _courantId;
        if (id == null) throw const RegleException('Aucun lot sélectionné.');
        await _db.ajouterLigne(
          LigneCompta(
            elevageId: id,
            type: type,
            libelle: libelle.trim(),
            prixUnitaire: prixUnitaire,
            quantite: quantite,
            nombreVolailles: nombreVolailles,
            dateLigne: jour(date ?? DateTime.now()),
          ),
        );
        await _rafraichir();
      });

  Future<bool> modifierLigne(LigneCompta l) => _ok(() async {
        await _db.modifierLigne(l);
        await _rafraichir();
      });

  Future<bool> supprimerLigne(int id) => _ok(() async {
        await _db.supprimerLigne(id);
        await _rafraichir();
      });

  // --------------------- Sauvegarde / restauration -------------------
  /// Renvoie le chemin du fichier de sauvegarde (à partager via share_plus).
  Future<String?> sauvegarder() => _executer<String>(() => _db.sauvegarder());

  Future<bool> restaurer(String cheminSource) => _ok(() async {
        await _db.restaurer(cheminSource);
        _courantId = null;
        await _rafraichir();
      });

  // ------------------------------ Interne ----------------------------
  Future<bool> _ok(Future<void> Function() action) async {
    final r = await _executer<bool>(() async {
      await action();
      return true;
    });
    return r ?? false;
  }

  Future<T?> _executer<T>(Future<T> Function() action) async {
    _chargement = true;
    _erreur = null;
    notifyListeners();
    try {
      return await action();
    } on RegleException catch (e) {
      _erreur = e.message;
      return null;
    } catch (e, st) {
      debugPrint('AppState : $e\n$st');
      _erreur = 'Une erreur est survenue. Réessayez.';
      return null;
    } finally {
      _chargement = false;
      notifyListeners();
    }
  }

  Future<void> _rafraichir() async {
    _tranos = await _db.tranos();
    _elevages = await _db.elevages();

    final ids = _elevages.map((e) => e.id).toSet();
    if (_courantId == null || !ids.contains(_courantId)) {
      final enCours = _elevages.where((e) => e.statut == StatutElevage.enCours);
      _courantId = enCours.isNotEmpty ? enCours.first.id : null;
    }
    await _chargerLotCourant();
  }

  Future<void> _chargerLotCourant() async {
    final id = _courantId;
    final lot = id == null ? null : await _db.elevage(id);
    if (id == null || lot == null) {
      _contexte = null;
      _effectifsTrano = const {};
      _alertes = const [];
      _previsions = const [];
      return;
    }

    final repartition = await _db.repartition(id);
    final serie = await _db.serieJournaliere(id);
    final effectifInitial = repartition.fold<int>(
      0,
      (s, r) => s + r.effectifInitial,
    );
    final lignes = await _db.lignes(id);
    final effectifVendu = lignes.fold<int>(
      0,
      (s, l) => s + (l.nombreVolailles ?? 0),
    );
    _effectifsTrano =
        _repartirVentes(await _db.effectifs(id), effectifVendu);
    _contexte = ContexteLot(
      aujourdhui: jour(DateTime.now()),
      elevage: lot,
      repartition: repartition,
      effectifInitial: effectifInitial,
      effectifActuel:
          _effectifsTrano.values.fold<int>(0, (s, effectif) => s + effectif),
      effectifVendu: effectifVendu,
      serie: serie,
      vaccinations: await _db.vaccinations(id),
      lignes: lignes,
      normes: await _db.normes(lot.typeProd),
      maladies: await _db.maladies(),
    );
    _recalculerIA();
  }

  Map<int, int> _repartirVentes(Map<int, int> effectifs, int vendus) {
    final disponibles = effectifs.values.fold<int>(0, (s, n) => s + n);
    if (vendus == 0) return effectifs;
    if (vendus > disponibles) {
      throw StateError('Les ventes dépassent l’effectif disponible.');
    }

    final parts = [
      for (final entree in effectifs.entries)
        (
          id: entree.key,
          effectif: entree.value,
          vendu: vendus * entree.value ~/ disponibles,
          reste: vendus * entree.value % disponibles,
        ),
    ];
    var restant = vendus - parts.fold<int>(0, (s, p) => s + p.vendu);
    final ordre = [...parts]
      ..sort((a, b) {
        final parReste = b.reste.compareTo(a.reste);
        return parReste != 0 ? parReste : a.id.compareTo(b.id);
      });
    final ajouts = <int, int>{};
    for (final part in ordre) {
      if (restant == 0) break;
      if (part.vendu < part.effectif) {
        ajouts[part.id] = 1;
        restant--;
      }
    }
    if (restant != 0) {
      throw StateError('Impossible de répartir les volailles vendues.');
    }

    return {
      for (final part in parts)
        part.id: part.effectif - part.vendu - (ajouts[part.id] ?? 0),
    };
  }

  /// Une panne d'un moteur IA ne doit jamais bloquer l'application.
  void _recalculerIA() {
    final c = _contexte;
    if (c == null) return;
    try {
      final liste = [...?moteurAlertes?.call(c)];
      liste.sort((a, b) => b.niveau.poids.compareTo(a.niveau.poids));
      _alertes = liste;
    } catch (e, st) {
      debugPrint('Moteur d\'alertes : $e\n$st');
      _alertes = const [];
    }
    try {
      _previsions = [...?moteurPrevisions?.call(c)];
    } catch (e, st) {
      debugPrint('Moteur de prévisions : $e\n$st');
      _previsions = const [];
    }
  }
}
