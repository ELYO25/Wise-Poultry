// =====================================================================
// detail_lot_page.dart : fiche complète d'un lot (clôturé ou en cours).
// Seules les dépenses et les ventes sont modifiables. Ne change pas le lot
// affiché dans l'application.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../ia/previsions.dart';
import 'finances_page.dart';
import 'widgets.dart';

class _Detail {
  _Detail(this.repartition, this.effectifs, this.serie, this.lignes,
      this.vaccinations);
  final List<ElevageTrano> repartition;
  final Map<int, int> effectifs; // initial - morts, par bâtiment
  final List<SuiviJour> serie;
  final List<LigneCompta> lignes;
  final List<Vaccination> vaccinations;
}

Future<_Detail> _charger(int id) async {
  final db = AppDatabase.instance;
  return _Detail(
    await db.repartition(id),
    await db.effectifs(id),
    await db.serieJournaliere(id),
    await db.lignes(id),
    await db.vaccinations(id),
  );
}

String _date(DateTime d) => '${jourFr(d)} ${d.year}';
String _montant(double v) => '${formaterMilliers(v)} Ar';

class DetailLotPage extends StatefulWidget {
  const DetailLotPage({super.key, required this.lot});
  final Elevage lot;

  @override
  State<DetailLotPage> createState() => _DetailLotPageState();
}

class _DetailLotPageState extends State<DetailLotPage> {
  late Future<_Detail> _detail = _charger(widget.lot.id!);
  int _disponible = 0;

  void _recharger() {
    if (!mounted) return;
    setState(() {
      _detail = _charger(widget.lot.id!);
    });
  }

  Future<void> _saisir([LigneCompta? ligne]) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (_) => FormulaireLigne(
          lot: widget.lot, existante: ligne, disponible: _disponible),
    );
    _recharger();
  }

  Future<void> _supprimer(LigneCompta l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cette écriture ?'),
        content: Text('${l.libelle} : ${_montant(l.montant)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<AppState>().supprimerLigne(l.id!);
    _recharger();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.lot.nom)),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            await _detail; // l'effectif disponible doit être connu
            if (mounted) await _saisir();
          },
          icon: const Icon(Icons.add),
          label: const Text('Dépense / vente'),
        ),
        body: FutureBuilder<_Detail>(
          future: _detail,
          builder: (context, snap) {
            if (snap.hasError) {
              return const EtatVide(
                  titre: 'Erreur',
                  message: 'Impossible de charger ce lot. Réessayez.');
            }
            final d = snap.data;
            if (d == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return _contenu(d);
          },
        ),
      );

  Widget _contenu(_Detail d) {
    final lot = widget.lot;
    final bilan = Bilan.depuis(d.lignes);
    final initial =
        d.repartition.fold<int>(0, (s, r) => s + r.effectifInitial);
    final morts = d.serie.fold<int>(0, (s, j) => s + j.nbMorts);
    final vendus =
        d.lignes.fold<int>(0, (s, l) => s + (l.nombreVolailles ?? 0));
    final oeufs = d.serie.fold<int>(0, (s, j) => s + (j.nbOeufs ?? 0));
    final aliment =
        d.serie.fold<double>(0, (s, j) => s + (j.alimentKg ?? 0));
    final eau = d.serie.fold<double>(0, (s, j) => s + (j.eauLitres ?? 0));
    _disponible = initial - morts - vendus;
    double? poids;
    for (final j in d.serie) {
      poids = j.poidsMoyenG ?? poids;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        _bloc('Informations', [
          _info('Type', lot.typeProd.libelle),
          if (lot.race != null) _info('Race', lot.race!),
          if (lot.fournisseur != null) _info('Fournisseur', lot.fournisseur!),
          _info('Arrivée', _date(lot.dateArrivee)),
          if (d.serie.isNotEmpty)
            _info('Dernier suivi',
                '${_date(d.serie.last.date)} (jour ${d.serie.last.ageJours})'),
        ]),
        _bloc('Résultats', [
          _info('Effectif initial', formaterMilliers(initial)),
          _info(
              'Morts',
              '$morts'
                  '${initial > 0 ? ' (${formaterNombre(morts * 100 / initial)} %)' : ''}'),
          _info('Volailles vendues', formaterMilliers(vendus)),
          _info('Restantes', formaterMilliers(initial - morts - vendus)),
          if (oeufs > 0) _info('Œufs ramassés', formaterMilliers(oeufs)),
          _info('Aliment distribué', '${formaterNombre(aliment)} kg'),
          _info('Eau distribuée', '${formaterNombre(eau)} L'),
          if (poids != null)
            _info('Dernier poids moyen', '${formaterMilliers(poids)} g'),
        ]),
        _bloc('Bilan', [
          _info('Produits', _montant(bilan.totalProduits)),
          _info('Dépenses', _montant(bilan.totalCharges)),
          _info('Marge', _montant(bilan.marge)),
        ]),
        ..._ecritures('Dépenses détaillées', 'Aucune dépense enregistrée.',
            d.lignes.where((l) => l.type != TypeLigne.produit).toList()),
        ..._ecritures('Ventes détaillées', 'Aucune vente enregistrée.',
            d.lignes.where((l) => l.type == TypeLigne.produit).toList()),
        _bloc('Bâtiments', [
          for (final r in d.repartition)
            _info(
                r.tranoNom ?? 'Bâtiment',
                '${formaterMilliers(r.effectifInitial)} au départ, '
                    '${r.effectifInitial - (d.effectifs[r.id] ?? r.effectifInitial)} morts'),
        ]),
        _depliant(
          'Vaccinations (${d.vaccinations.length})',
          null,
          [
            for (final v in d.vaccinations)
              ListTile(
                dense: true,
                title: Text(v.nomVaccin),
                subtitle: Text('${v.maladieCiblee} · prévu le '
                    '${_date(v.datePrevue)}'
                    '${v.dateRealisee == null ? '' : ' · fait le ${_date(v.dateRealisee!)}'}'
                    '${v.notes == null || v.notes!.isEmpty ? '' : '\n${v.notes}'}'),
              ),
          ],
        ),
        _depliant(
          'Suivi quotidien (${d.serie.length} jours)',
          null,
          [
            for (final j in d.serie.reversed)
              ListTile(
                dense: true,
                title: Text('${_date(j.date)} · jour ${j.ageJours}'),
                subtitle: Text([
                  '${j.nbMorts} mort(s)',
                  if (j.nbOeufs != null) '${j.nbOeufs} œufs',
                  if (j.alimentKg != null)
                    '${formaterNombre(j.alimentKg!)} kg d\'aliment',
                  if (j.eauLitres != null)
                    '${formaterNombre(j.eauLitres!)} L d\'eau',
                  if (j.poidsMoyenG != null)
                    '${formaterMilliers(j.poidsMoyenG!)} g',
                  if (j.temperatureC != null)
                    '${formaterNombre(j.temperatureC!)} °C',
                ].join(' · ')),
              ),
          ],
        ),
      ],
    );
  }

  /// Écritures regroupées par libellé ; chaque groupe se déplie.
  List<Widget> _ecritures(
      String titre, String vide, List<LigneCompta> lignes) {
    final groupes = <String, List<LigneCompta>>{};
    for (final l in lignes) {
      (groupes[l.libelle] ??= []).add(l);
    }
    double total(List<LigneCompta> ls) =>
        ls.fold<double>(0, (s, l) => s + l.montant);
    final tries = groupes.entries.toList()
      ..sort((a, b) => total(b.value).compareTo(total(a.value)));

    return [
      TitreSection(titre),
      if (lignes.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(vide, style: const TextStyle(color: Palette.discret)),
        ),
      for (final g in tries)
        _depliant(
          g.key,
          '${_montant(total(g.value))} · ${g.value.length} écriture(s)',
          [
            for (final l in g.value)
              ListTile(
                dense: true,
                title: Text(_date(l.dateLigne)),
                subtitle: Text(
                    '${formaterNombre(l.quantite, l.quantite % 1 == 0 ? 0 : 2)}'
                    '${l.libelle.endsWith('(kg)') ? ' kg' : ''}'
                    ' × ${_montant(l.prixUnitaire)}'
                    '${l.nombreVolailles == null ? '' : ' · ${l.nombreVolailles} volaille(s)'}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_montant(l.montant)),
                    PopupMenuButton<String>(
                      onSelected: (v) =>
                          v == 'modifier' ? _saisir(l) : _supprimer(l),
                      itemBuilder: (_) => const [
                        PopupMenuItem<String>(
                            value: 'modifier', child: Text('Modifier')),
                        PopupMenuItem<String>(
                            value: 'supprimer', child: Text('Supprimer')),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      const SizedBox(height: 8),
    ];
  }

  Widget _bloc(String titre, List<Widget> enfants) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Carte(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [TitreSection(titre), ...enfants],
          ),
        ),
      );

  Widget _depliant(String titre, String? resume, List<Widget> enfants) =>
      Card(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          title: Text(titre,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: resume == null ? null : Text(resume),
          children: enfants,
        ),
      );

  Widget _info(String nom, String valeur) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                child: Text(nom,
                    style: const TextStyle(color: Palette.discret))),
            const SizedBox(width: 12),
            Flexible(
              child: Text(valeur,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}
