// =====================================================================
// elevages_page.dart : lots, bâtiments (trano) et création d'un lot
// réparti sur un ou plusieurs bâtiments (50 à 10 000 sujets au total).
// =====================================================================
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/previsions.dart';
import 'detail_lot_page.dart';
import 'widgets.dart';

Future<bool> _confirmer(BuildContext context, String titre, String message,
    {String ok = 'Confirmer'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titre),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

class ElevagesPage extends StatelessWidget {
  const ElevagesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final aujourdhui = jour(DateTime.now());

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        TitrePage(
          'Mes lots',
          action: kDebugMode
              ? PopupMenuButton<String>(
                  onSelected: (_) => _donneesTest(s),
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(
                        value: 'test',
                        child: Text('Créer des données de test')),
                  ],
                )
              : null,
        ),
        const SizedBox(height: 14),
        if (s.elevages.isEmpty)
          const Carte(
            child: Text(
                'Aucun lot pour l\'instant. Créez-en un pour commencer le suivi.',
                style: TextStyle(color: Palette.discret)),
          ),
        for (final e in s.elevages) ...[
          _carteLot(context, s, e, aujourdhui),
          const SizedBox(height: 10),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NouveauLotPage())),
          icon: const Icon(Icons.add),
          label: const Text('Nouveau lot'),
        ),
        const SizedBox(height: 24),
        TitreSection('Bâtiments', key: cleBatiments),
        if (s.tranos.isEmpty)
          const Text('Aucun bâtiment. Ajoutez-en un avant de créer un lot.',
              style: TextStyle(color: Palette.discret)),
        for (final t in s.tranos) ...[
          _carteTrano(context, s, t),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          style:
              OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => _dialogueTrano(context, s),
          icon: const Icon(Icons.home_work_outlined),
          label: const Text('Ajouter un bâtiment'),
        ),
      ],
    );
  }

  Widget _carteLot(
      BuildContext context, AppState s, Elevage e, DateTime aujourdhui) {
    final courant = s.courant?.id == e.id;
    final enCours = e.statut == StatutElevage.enCours;
    final age = e.ageLe(aujourdhui);
    final c = courant ? s.contexte : null;

    return Carte(
      onTap: enCours
          ? () async {
              await s.selectionnerElevage(e.id!);
              allerA(0);
            }
          : () => _voirDetails(context, e),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(e.nom,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    if (courant) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: Palette.vertPale,
                            borderRadius: BorderRadius.circular(99)),
                        child: const Text('affiché',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Palette.vertFonce)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${e.typeProd.libelle}${e.race == null ? '' : ' · ${e.race}'} · arrivé le ${jourFr(e.dateArrivee)}',
                  style: const TextStyle(fontSize: 13, color: Palette.discret),
                ),
                if (enCours && e.typeProd == TypeProd.chair) ...[
                  Text('Vente prévue le ${jourFr(e.dateVente)}',
                      style: const TextStyle(fontSize: 13)),
                  _ChoixAgeVente(
                    age: e.ageVenteVise,
                    onChoix: (a) => s.modifierAgeVente(e.id!, a),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  enCours
                      ? (age < 1
                          ? 'Arrivée dans ${1 - age} jour(s)'
                          : 'Jour $age · semaine ${e.semaineLe(aujourdhui)}')
                      : (e.statut == StatutElevage.termine
                          ? 'Terminé'
                          : 'Annulé'),
                  style: const TextStyle(fontSize: 13, color: Palette.discret),
                ),
                if (c != null)
                  Text(
                    '${formaterMilliers(c.effectifActuel)} sujets sur ${formaterMilliers(c.effectifInitial)}',
                    style:
                        const TextStyle(fontSize: 13, color: Palette.discret),
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'details') {
                _voirDetails(context, e);
              } else if (v == 'terminer') {
                final ok = await _confirmer(context, 'Terminer ce lot ?',
                    'Le lot sera archivé et ses bâtiments seront libérés. Pensez au vide sanitaire d\'environ 15 jours.',
                    ok: 'Terminer');
                if (ok) await s.terminerElevage(e.id!);
              } else if (v == 'supprimer') {
                final ok = await _confirmer(context, 'Supprimer ce lot ?',
                    'Tout son suivi, ses vaccinations et sa comptabilité seront effacés. Cette action est définitive.',
                    ok: 'Supprimer');
                if (ok) await s.supprimerElevage(e.id!);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem<String>(
                  value: 'details', child: Text('Voir les détails')),
              if (enCours)
                const PopupMenuItem<String>(
                    value: 'terminer', child: Text('Terminer le lot')),
              const PopupMenuItem<String>(
                  value: 'supprimer', child: Text('Supprimer')),
            ],
          ),
        ],
      ),
    );
  }

  void _voirDetails(BuildContext context, Elevage e) =>
      Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => DetailLotPage(lot: e)));

  Widget _carteTrano(BuildContext context, AppState s, Trano t) => Carte(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(
          children: [
            const Icon(Icons.home_work_outlined, color: Palette.vert),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.nom,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      '${formaterNombre(t.surfaceM2, t.surfaceM2 % 1 == 0 ? 0 : 1)} m²',
                      style: const TextStyle(
                          fontSize: 13, color: Palette.discret)),
                ],
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'modifier') {
                  await _dialogueTrano(context, s, existant: t);
                } else {
                  final ok = await _confirmer(
                      context, 'Supprimer ce bâtiment ?', t.nom,
                      ok: 'Supprimer');
                  if (ok) await s.supprimerTrano(t.id!);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem<String>(
                    value: 'modifier', child: Text('Modifier')),
                PopupMenuItem<String>(
                    value: 'supprimer', child: Text('Supprimer')),
              ],
            ),
          ],
        ),
      );
}

// ---------------------------------------------------------------------
// Dialogue bâtiment (ajout / modification)
// ---------------------------------------------------------------------
Future<void> _dialogueTrano(BuildContext context, AppState s,
    {Trano? existant}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _DialogueTrano(s: s, existant: existant),
  );
}

class _DialogueTrano extends StatefulWidget {
  const _DialogueTrano({required this.s, this.existant});
  final AppState s;
  final Trano? existant;

  @override
  State<_DialogueTrano> createState() => _DialogueTranoState();
}

class _DialogueTranoState extends State<_DialogueTrano> {
  late final _nom = TextEditingController(text: widget.existant?.nom ?? '');
  late final _surface = TextEditingController(
      text: widget.existant == null
          ? ''
          : formaterNombre(widget.existant!.surfaceM2, 0));

  @override
  void dispose() {
    _nom.dispose();
    _surface.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    final surface = lireNombre(_surface);
    if (_nom.text.trim().isEmpty || surface == null || surface <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Indiquez un nom et une surface en m².')));
      return;
    }
    final e = widget.existant;
    final ok = e == null
        ? (await widget.s.ajouterTrano(_nom.text, surface)) != null
        : await widget.s.modifierTrano(
            Trano(id: e.id, nom: _nom.text.trim(), surfaceM2: surface));
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.existant == null
            ? 'Nouveau bâtiment'
            : 'Modifier le bâtiment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nom,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nom (ex. Trano 1)'),
            ),
            const SizedBox(height: 8),
            ChampNombre(
                controleur: _surface, libelle: 'Surface', suffixe: 'm²'),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuler')),
          FilledButton(onPressed: _valider, child: const Text('Enregistrer')),
        ],
      );
}

// ---------------------------------------------------------------------
// Création d'un lot
// ---------------------------------------------------------------------
class NouveauLotPage extends StatefulWidget {
  const NouveauLotPage({super.key});

  @override
  State<NouveauLotPage> createState() => _NouveauLotPageState();
}

class _NouveauLotPageState extends State<NouveauLotPage> {
  final _fournisseur = TextEditingController();
  late final TextEditingController _nom;
  TypeProd _type = TypeProd.pondeuse;
  String? _race;
  DateTime _date = jour(DateTime.now());
  int _ageVente = Elevage.ageVenteMax;
  final Set<int> _choisis = {};
  final Map<int, TextEditingController> _effectifs = {};

  static const _races = {
    TypeProd.pondeuse: ['Shaver 5-7-7', 'Harco', 'Autre'],
    TypeProd.chair: ['Starbro', 'Cobb', 'Hubbard Isa', 'Autre'],
  };

  @override
  void initState() {
    super.initState();
    _nom = TextEditingController(
        text: 'Lot ${context.read<AppState>().elevages.length + 1}');
  }

  @override
  void dispose() {
    _nom.dispose();
    _fournisseur.dispose();
    for (final c in _effectifs.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrl(int id) =>
      _effectifs.putIfAbsent(id, TextEditingController.new);

  int _total() {
    var t = 0;
    for (final id in _choisis) {
      t += (lireNombre(_ctrl(id)) ?? 0).round();
    }
    return t;
  }

  Future<void> _choisirDate() async {
    final maintenant = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(maintenant.year - 3),
      lastDate: maintenant.add(const Duration(days: 60)),
      helpText: 'Date d\'arrivée des sujets',
    );
    if (d != null) setState(() => _date = jour(d));
  }

  Future<void> _creer() async {
    final s = context.read<AppState>();
    void message(String t) =>
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

    if (_nom.text.trim().isEmpty) return message('Donnez un nom au lot.');
    if (_choisis.isEmpty) return message('Choisissez au moins un bâtiment.');
    final repartition = <ElevageTrano>[];
    for (final id in _choisis) {
      final n = lireNombre(_ctrl(id))?.round();
      if (n == null || n <= 0)
        return message('Indiquez le nombre de sujets de chaque bâtiment.');
      repartition.add(ElevageTrano(tranoId: id, effectifInitial: n));
    }
    final id = await s.creerElevage(
      Elevage(
        nom: _nom.text.trim(),
        typeProd: _type,
        race: (_race == null || _race == 'Autre') ? null : _race,
        fournisseur:
            _fournisseur.text.trim().isEmpty ? null : _fournisseur.text.trim(),
        dateArrivee: _date,
        ageVente: _type == TypeProd.chair ? _ageVente : null,
      ),
      repartition,
    );
    if (id != null && mounted) {
      Navigator.pop(context);
      allerA(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final total = _total();
    final surface = s.tranos
        .where((t) => _choisis.contains(t.id))
        .fold<double>(0, (a, t) => a + t.surfaceM2);
    final horsLimites = _choisis.isNotEmpty && (total < 50 || total > 10000);
    final ancien = _date.isBefore(jour(DateTime.now()));

    return Scaffold(
      appBar: AppBar(title: const Text('Nouveau lot')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nom,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Nom du lot', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          SegmentedButton<TypeProd>(
            segments: const [
              ButtonSegment(value: TypeProd.pondeuse, label: Text('Pondeuses')),
              ButtonSegment(
                  value: TypeProd.chair, label: Text('Poulets de chair')),
            ],
            selected: {_type},
            onSelectionChanged: (v) => setState(() {
              _type = v.first;
              _race = null;
            }),
          ),
          const SizedBox(height: 16),
          const TitreSection('Race'),
          Wrap(
            spacing: 8,
            children: [
              for (final r in _races[_type]!)
                ChoiceChip(
                  label: Text(r),
                  selected: _race == r,
                  onSelected: (_) => setState(() => _race = r),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _fournisseur,
            decoration: const InputDecoration(
                labelText: 'Fournisseur (facultatif)',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
            onPressed: _choisirDate,
            icon: const Icon(Icons.event),
            label: Text('Arrivée des sujets : ${jourFr(_date)} ${_date.year}'),
          ),
          if (ancien)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Lot déjà en cours : les vaccins passés apparaîtront en retard. Marquez ceux déjà faits dans l\'onglet Santé.',
                style: TextStyle(fontSize: 12.5, color: Palette.discret),
              ),
            ),
          if (_type == TypeProd.chair) ...[
            const SizedBox(height: 16),
            const TitreSection('Âge de vente visé'),
            _ChoixAgeVente(
              age: _ageVente,
              onChoix: (a) => setState(() => _ageVente = a),
            ),
          ],
          const SizedBox(height: 20),
          const TitreSection('Bâtiments et nombre de sujets'),
          if (s.tranos.isEmpty) ...[
            const Text('Ajoutez d\'abord un bâtiment.',
                style: TextStyle(color: Palette.discret)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _dialogueTrano(context, s),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un bâtiment'),
            ),
          ],
          for (final t in s.tranos)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Carte(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                child: Row(
                  children: [
                    Checkbox(
                      value: _choisis.contains(t.id),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _choisis.add(t.id!);
                        } else {
                          _choisis.remove(t.id);
                        }
                      }),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.nom,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${formaterNombre(t.surfaceM2, 0)} m²',
                              style: const TextStyle(
                                  fontSize: 12.5, color: Palette.discret)),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: _ctrl(t.id!),
                        enabled: _choisis.contains(t.id),
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                            labelText: 'Sujets',
                            isDense: true,
                            border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Total : ${formaterMilliers(total)} sujets (de 50 à 10 000)'
            '${surface > 0 && total > 0 ? ' · ${formaterNombre(total / surface)} sujets/m²' : ''}',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: horsLimites ? Palette.critiqueTexte : Palette.encre),
          ),
          const SizedBox(height: 4),
          Text(
            _type == TypeProd.pondeuse
                ? 'Le guide recommande environ 4 à 5 pondeuses adultes par m².'
                : 'Le guide recommande au plus 10 poulets de chair par m² en fin d\'élevage.',
            style: const TextStyle(fontSize: 12.5, color: Palette.discret),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: s.chargement ? null : _creer,
            child: const Text('Créer le lot'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Données de test (mode debug uniquement)
// ---------------------------------------------------------------------
/// 2 bâtiments, 1 lot de 1 200 pondeuses (jour 168), 7 jours de suivi.
Future<void> _donneesTest(AppState s) async {
  final t1 = await s.ajouterTrano('Trano 1', 100);
  final t2 = await s.ajouterTrano('Trano 2', 100);
  if (t1 == null || t2 == null) return;

  final aujourdhui = jour(DateTime.now());
  final id = await s.creerElevage(
    Elevage(
      nom: 'Lot test pondeuses',
      typeProd: TypeProd.pondeuse,
      dateArrivee: ajouterJours(aujourdhui, -167),
    ),
    [
      ElevageTrano(tranoId: t1, effectifInitial: 600),
      ElevageTrano(tranoId: t2, effectifInitial: 600),
    ],
  );
  if (id == null) return;

  final repartition = s.contexte?.repartition ?? const <ElevageTrano>[];
  for (var i = 6; i >= 0; i--) {
    for (final r in repartition) {
      await s.saisirSuivi(
        elevageTranoId: r.id!,
        date: ajouterJours(aujourdhui, -i),
        alimentKg: 68,
        eauLitres: 135,
        nbMorts: i == 0
            ? 3
            : 0, // 6 morts aujourd'hui : doit déclencher l'alerte critique
        nbOeufs: 515 - i,
      );
    }
  }
}

class _ChoixAgeVente extends StatelessWidget {
  const _ChoixAgeVente({required this.age, required this.onChoix});

  final int age;
  final ValueChanged<int> onChoix;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        children: [
          for (var a = Elevage.ageVenteMin; a <= Elevage.ageVenteMax; a++)
            ChoiceChip(
              label: Text('J$a'),
              selected: age == a,
              onSelected: (_) => onChoix(a),
            ),
        ],
      );
}
