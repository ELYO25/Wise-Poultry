// =====================================================================
// sante_page.dart : calendrier des vaccins et soins, fiches maladies,
// diagnostic par symptômes (moteur hors ligne de ia/alertes.dart).
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/alertes.dart';
import '../ia/previsions.dart';
import 'widgets.dart';

class SantePage extends StatefulWidget {
  const SantePage({super.key});

  @override
  State<SantePage> createState() => _SantePageState();
}

class _SantePageState extends State<SantePage>
    with SingleTickerProviderStateMixin {
  late final TabController _onglets = TabController(length: 3, vsync: this);

  @override
  void initState() {
    super.initState();
    santeSousOnglet.addListener(_aller);
    _onglets.addListener(_suivre);
  }

  /// Garde le signal à jour quand l'éleveur change d'onglet à la main :
  /// sans cela, redemander le même sous-onglet ne ferait rien.
  void _suivre() {
    if (!_onglets.indexIsChanging) santeSousOnglet.value = _onglets.index;
  }

  void _aller() =>
      _onglets.animateTo(santeSousOnglet.value.clamp(0, 2).toInt());

  @override
  void dispose() {
    santeSousOnglet.removeListener(_aller);
    _onglets.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.contexte;
    if (c == null) {
      return EtatVide(
        titre: 'Pas de lot',
        message:
            'Créez un lot pour suivre les vaccins et accéder aux fiches maladies.',
        libelleBouton: 'Créer un lot',
        onPressed: () => allerA(1),
      );
    }
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TitrePage('Santé'),
        ),
        TabBar(
          controller: _onglets,
          labelColor: Palette.vertFonce,
          indicatorColor: Palette.vert,
          tabs: const [
            Tab(text: 'Calendrier'),
            Tab(text: 'Maladies'),
            Tab(text: 'Diagnostic'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _onglets,
            children: [
              _Calendrier(c: c, s: s),
              _Maladies(c: c),
              _Diagnostic(c: c),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Calendrier
// ---------------------------------------------------------------------
class _Calendrier extends StatelessWidget {
  const _Calendrier({required this.c, required this.s});
  final ContexteLot c;
  final AppState s;

  @override
  Widget build(BuildContext context) {
    final planifies =
        c.vaccinations.where((v) => v.statut == StatutVaccin.planifie).toList();
    final retard = planifies.where((v) => v.enRetard(c.aujourdhui)).toList();
    final avenir = planifies.where((v) => !v.enRetard(c.aujourdhui)).toList();
    final faits =
        c.vaccinations.where((v) => v.statut != StatutVaccin.planifie).toList();

    if (c.vaccinations.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Aucun vaccin ni soin planifié pour ce type de lot. Vérifiez assets/references.json.',
          style: TextStyle(color: Palette.discret),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (retard.isNotEmpty) ...[
          Row(
            children: [
              Expanded(child: TitreSection('En retard (${retard.length})')),
              TextButton(
                onPressed: () => _toutMarquer(context, retard),
                child: const Text('Tout marquer fait'),
              ),
            ],
          ),
          for (final v in retard) _ligne(context, v, retard: true),
          const SizedBox(height: 14),
        ],
        if (avenir.isNotEmpty) ...[
          TitreSection('À venir (${avenir.length})'),
          for (final v in avenir) _ligne(context, v),
          const SizedBox(height: 14),
        ],
        if (faits.isNotEmpty) ...[
          TitreSection('Faits ou annulés (${faits.length})'),
          for (final v in faits.reversed) _ligne(context, v),
        ],
      ],
    );
  }

  Future<void> _toutMarquer(
      BuildContext context, List<Vaccination> liste) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tout marquer comme fait ?'),
        content: Text(
            '${liste.length} soins en retard seront marqués faits à leur date prévue. À utiliser pour un lot déjà en cours dont les soins ont déjà été donnés.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok != true) return;
    for (final v in liste) {
      await s.marquerVaccin(v.id!, date: v.datePrevue);
    }
  }

  Widget _ligne(BuildContext context, Vaccination v, {bool retard = false}) {
    final fait = v.statut == StatutVaccin.fait;
    final annule = v.statut == StatutVaccin.annule;
    final detail = [
      v.maladieCiblee,
      if (v.mode.isNotEmpty) v.mode,
      if (v.eauLitres != null) '${formaterNombre(v.eauLitres!, 0)} L d\'eau',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Carte(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        onTap: () => _detail(context, v),
        child: Row(
          children: [
            SizedBox(
              width: 78,
              child: Text(
                jourFr(fait && v.dateRealisee != null
                    ? v.dateRealisee!
                    : v.datePrevue),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: retard
                      ? Palette.critiqueTexte
                      : (fait ? Palette.discret : Palette.vert),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.nomVaccin,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        decoration: annule ? TextDecoration.lineThrough : null,
                      )),
                  Text(detail,
                      style: const TextStyle(
                          fontSize: 12.5, color: Palette.discret)),
                ],
              ),
            ),
            if (v.statut == StatutVaccin.planifie)
              FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => s.marquerVaccin(v.id!),
                child: const Text('Fait'),
              )
            else
              Icon(fait ? Icons.check_circle : Icons.cancel_outlined,
                  color: fait ? Palette.vert : Palette.discret),
            PopupMenuButton<String>(
              onSelected: (a) async {
                if (a == 'replanifier') {
                  final dernier =
                      jour(DateTime.now()).add(const Duration(days: 730));
                  final initiale = v.datePrevue.isBefore(c.aujourdhui)
                      ? c.aujourdhui
                      : (v.datePrevue.isAfter(dernier)
                          ? dernier
                          : v.datePrevue);
                  final d = await showDatePicker(
                    context: context,
                    initialDate: initiale,
                    firstDate:
                        jour(DateTime.now()).subtract(const Duration(days: 30)),
                    lastDate: dernier,
                    helpText: 'Nouvelle date',
                  );
                  if (d != null) await s.replanifierVaccin(v.id!, d);
                } else if (a == 'annuler') {
                  await s.marquerVaccin(v.id!, statut: StatutVaccin.annule);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem<String>(
                    value: 'replanifier', child: Text('Replanifier')),
                PopupMenuItem<String>(
                    value: 'annuler', child: Text('Annuler ce soin')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _detail(BuildContext context, Vaccination v) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${v.nomVaccin} · ${v.maladieCiblee}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('Prévu ${jourFr(v.datePrevue)} (jour ${v.jourAge} du lot)',
                  style: const TextStyle(color: Palette.discret)),
              const SizedBox(height: 12),
              Text(consigneVaccin(c, [v]),
                  style: const TextStyle(fontSize: 15, height: 1.45)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Fiches maladies
// ---------------------------------------------------------------------
class _Maladies extends StatefulWidget {
  const _Maladies({required this.c});
  final ContexteLot c;

  @override
  State<_Maladies> createState() => _MaladiesState();
}

class _MaladiesState extends State<_Maladies> {
  String _filtre = '';

  @override
  Widget build(BuildContext context) {
    final f = normaliserTexte(_filtre);
    final liste = widget.c.maladies.where((m) {
      if (f.isEmpty) return true;
      return normaliserTexte('${m.nom} ${m.symptomes}').contains(f);
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        TextField(
          onChanged: (v) => setState(() => _filtre = v),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Rechercher une maladie ou un symptôme',
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (liste.isEmpty)
          const Text('Aucune fiche ne correspond.',
              style: TextStyle(color: Palette.discret)),
        for (final m in liste)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Carte(
              padding: EdgeInsets.zero,
              child: Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: Text(m.nom,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: m.origine == null ? null : Text(m.origine!),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.symptomes,
                        style: const TextStyle(fontSize: 14.5, height: 1.45))
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Diagnostic par symptômes
// ---------------------------------------------------------------------
class _Diagnostic extends StatefulWidget {
  const _Diagnostic({required this.c});
  final ContexteLot c;

  @override
  State<_Diagnostic> createState() => _DiagnosticState();
}

class _DiagnosticState extends State<_Diagnostic> {
  final _texte = TextEditingController();
  List<DiagnosticMaladie>? _resultats;

  static const _symptomes = [
    'toux',
    'diarrhée jaune',
    'diarrhée blanche',
    'plumes hérissées',
    'perte d\'appétit',
    'nodules sur la tête',
    'yeux gonflés',
    'œufs déformés',
    'amaigrissement',
    'mort subite',
  ];

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  void _ajouter(String s) {
    final t = _texte.text.trim();
    setState(() => _texte.text = t.isEmpty ? s : '$t, $s');
  }

  void _analyser() {
    FocusScope.of(context).unfocus();
    setState(() =>
        _resultats = diagnostiquer(widget.c.maladies, _texte.text,
            max: 4, ageJours: widget.c.ageJours));
  }

  @override
  Widget build(BuildContext context) {
    final res = _resultats;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const Text(
          'Décrivez ce que vous observez (en français ou en malgache), ou touchez des signes ci-dessous.',
          style: TextStyle(color: Palette.discret),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _texte,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Ex. : toux, diarrhée jaune, plumes hérissées',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final s in _symptomes)
              ActionChip(label: Text(s), onPressed: () => _ajouter(s)),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _analyser,
          icon: const Icon(Icons.search),
          label: const Text('Analyser'),
        ),
        const SizedBox(height: 16),
        if (res != null && res.isEmpty)
          const Text(
            'Aucune maladie de la base ne correspond à ces signes. Décrivez-les autrement ou appelez un vétérinaire.',
            style: TextStyle(color: Palette.discret),
          ),
        if (res != null && res.isNotEmpty) ...[
          for (final d in res)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Carte(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(d.maladie.nom,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                        Text('${formaterNombre(d.part * 100, 0)} %',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Palette.vertFonce)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: d.part.clamp(0.0, 1.0).toDouble(),
                      color: Palette.vert,
                      backgroundColor: Palette.vertPale,
                      minHeight: 6,
                    ),
                    const SizedBox(height: 8),
                    Text(
                        d.signes.isEmpty
                            ? 'Indices relevés dans la fiche de la maladie'
                            : 'Signes reconnus : ${d.signes.join(', ')}',
                        style: const TextStyle(
                            fontSize: 13, color: Palette.discret)),
                    const SizedBox(height: 8),
                    Text(d.maladie.symptomes,
                        style: const TextStyle(fontSize: 14, height: 1.4)),
                  ],
                ),
              ),
            ),
          const Text(
            'C\'est une aide, pas un diagnostic. Isolez les sujets malades et appelez un vétérinaire si les morts sont rapides, si plusieurs sujets sont touchés ou si la ponte chute.',
            style: TextStyle(fontSize: 13, color: Palette.discret),
          ),
        ],
      ],
    );
  }
}
