// =====================================================================
// finances_page.dart : bilan du lot (produits - charges = tombom-barotra),
// estimation de marge de l'IA et lignes de comptabilité.
//
// Pour que l'IA estime la marge des pondeuses, deux lignes suffisent :
//  - produit « Œufs » : prix à l'unité ;
//  - charge « Aliment » : prix au kg.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/previsions.dart';
import 'widgets.dart';

String _ar(double v) => '${v < 0 ? '−' : ''}${formaterMilliers(v.abs())} Ar';

String _quantiteAffichee(double quantite) {
  final texte = quantite.toString();
  return (texte.endsWith('.0') ? texte.substring(0, texte.length - 2) : texte)
      .replaceAll('.', ',');
}

class FinancesPage extends StatelessWidget {
  const FinancesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.contexte;

    return Scaffold(
      appBar: AppBar(title: const Text('Comptabilité')),
      floatingActionButton: c == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _ajouter(context),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter'),
            ),
      body: c == null
          ? const EtatVide(
              titre: 'Pas de lot',
              message: 'Créez un lot pour tenir sa comptabilité.')
          : _contenu(context, s, c),
    );
  }

  Widget _contenu(BuildContext context, AppState s, ContexteLot c) {
    final bilan = c.bilan;
    Prevision? marge;
    for (final p in s.previsions) {
      if (p.code == 'marge') marge = p;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Text(c.elevage.nom,
            style: const TextStyle(fontSize: 12.5, color: Palette.discret)),
        const SizedBox(height: 8),
        Carte(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TitreSection('Bilan du lot'),
              _ligneBilan('Produits', bilan.totalProduits, Palette.vertFonce),
              const SizedBox(height: 6),
              _ligneBilan('Charges', bilan.totalCharges, Palette.critiqueTexte),
              const Divider(height: 22),
              _ligneBilan('Tombom-barotra (marge)', bilan.marge,
                  bilan.marge < 0 ? Palette.critiqueTexte : Palette.vertFonce,
                  gras: true),
            ],
          ),
        ),
        if (marge != null) ...[
          const SizedBox(height: 12),
          Carte(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TitreSection('Prévision sur 30 jours'),
                if (marge.valeur != null)
                  Text(_ar(marge.valeur!),
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: marge.valeur! < 0
                              ? Palette.critiqueTexte
                              : Palette.vertFonce)),
                const SizedBox(height: 6),
                Text(marge.detail ?? '',
                    style:
                        const TextStyle(fontSize: 13, color: Palette.discret)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        const TitreSection('Écritures'),
        if (c.lignes.isEmpty)
          const Text(
            'Aucune écriture. Ajoutez vos achats (poussins, aliment, vaccins, '
            'litière, électricité, main-d\'œuvre) et vos ventes (œufs, poulets, '
            'pondeuses, poules réformées, fumier).',
            style: TextStyle(color: Palette.discret),
          ),
        for (final l in c.lignes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Carte(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.libelle,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        Text(
                          '${jourFr(l.dateLigne)} · ${_quantiteAffichee(l.quantite)}'
                          '${l.libelle.endsWith('(kg)') ? ' kg × ${formaterMilliers(l.prixUnitaire)} Ar/kg' : ' × ${formaterMilliers(l.prixUnitaire)} Ar'}',
                          style: const TextStyle(
                              fontSize: 12.5, color: Palette.discret),
                        ),
                        if (l.nombreVolailles != null)
                          Text(
                            '${l.nombreVolailles} volaille${l.nombreVolailles == 1 ? '' : 's'} '
                            'vendue${l.nombreVolailles == 1 ? '' : 's'}',
                            style: const TextStyle(
                                fontSize: 12.5, color: Palette.discret),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '${l.type == TypeLigne.produit ? '+' : '−'} ${formaterMilliers(l.montant)}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: l.type == TypeLigne.produit
                            ? Palette.vertFonce
                            : Palette.critiqueTexte),
                  ),
                  IconButton(
                    tooltip: 'Supprimer',
                    onPressed: () => _supprimer(context, s, l),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _ligneBilan(String titre, double v, Color couleur,
          {bool gras = false}) =>
      Row(
        children: [
          Expanded(
              child: Text(titre,
                  style: TextStyle(
                      fontWeight: gras ? FontWeight.w700 : FontWeight.w500))),
          Text(_ar(v),
              style: TextStyle(
                  fontSize: gras ? 18 : 15,
                  fontWeight: FontWeight.w700,
                  color: couleur)),
        ],
      );

  Future<void> _supprimer(
      BuildContext context, AppState s, LigneCompta l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cette écriture ?'),
        content: Text('${l.libelle} : ${_ar(l.montant)}'),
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
    if (ok == true) await s.supprimerLigne(l.id!);
  }

  void _ajouter(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const FormulaireLigne(),
    );
  }
}

// ---------------------------------------------------------------------
// Formulaire d'écriture
// ---------------------------------------------------------------------
class FormulaireLigne extends StatefulWidget {
  const FormulaireLigne({super.key, this.lot, this.existante, this.disponible});

  /// Lot concerné ; null = lot affiché.
  final Elevage? lot;

  /// Écriture à corriger ; null = nouvelle écriture.
  final LigneCompta? existante;

  /// Volailles encore vendables dans [lot].
  final int? disponible;

  @override
  State<FormulaireLigne> createState() => FormulaireLigneState();
}

class FormulaireLigneState extends State<FormulaireLigne> {
  final _libelle = TextEditingController();
  final _prix = TextEditingController();
  final _quantite = TextEditingController();
  final _nombreVolailles = TextEditingController();
  TypeLigne _type = TypeLigne.charge;
  DateTime _date = jour(DateTime.now());

  // Libellés d'après les listes du guide (fandaniana / vidim-bokatra).
  static const _charges = [
    'Aliment',
    'Poussins',
    'Poulettes',
    'Vaccins',
    'Médicaments',
    'Litière',
    'Électricité',
    'Chauffage',
    'Transport',
    'Main-d\'œuvre',
  ];
  static const _pouletsKg = 'Poulets de chair (kg)';
  static const _pondeusesKg = 'Pondeuses (kg)';
  static const _poulesKg = 'Poules réformées (kg)';
  static const _produits = [
    'Œufs',
    _pouletsKg,
    _pondeusesKg,
    _poulesKg,
    'Poules réformées',
    'Fumier',
  ];

  bool get _venteAuPoids =>
      _type == TypeLigne.produit &&
      (_libelle.text.trim() == _pouletsKg ||
          _libelle.text.trim() == _pondeusesKg ||
          _libelle.text.trim() == _poulesKg);

  bool get _venteDeVolailles {
    if (_type != TypeLigne.produit) return false;
    final libelle = normaliserTexte(_libelle.text);
    return libelle.contains('poulet') ||
        libelle.contains('pondeuse') ||
        libelle.contains('poule') ||
        libelle.contains('volaille');
  }

  @override
  void initState() {
    super.initState();
    final l = widget.existante;
    if (l == null) return;
    String texte(double v) => v % 1 == 0 ? '${v.toInt()}' : '$v';
    _type = l.type;
    _date = l.dateLigne;
    _libelle.text = l.libelle;
    _prix.text = texte(l.prixUnitaire);
    _quantite.text = texte(l.quantite);
    _nombreVolailles.text = l.nombreVolailles?.toString() ?? '';
  }

  @override
  void dispose() {
    _libelle.dispose();
    _prix.dispose();
    _quantite.dispose();
    _nombreVolailles.dispose();
    super.dispose();
  }

  String? get _aide {
    final l = normaliserTexte(_libelle.text);
    if (_venteAuPoids) {
      return 'Saisissez le prix pour 1 kg et le poids total vendu en kg (ex. 2,89 kg).';
    }
    if (_venteDeVolailles) {
      return 'La quantité correspond au nombre de volailles vendues.';
    }
    if (l.contains('oeuf'))
      return 'Prix d\'un œuf, quantité = nombre d\'œufs. L\'IA s\'en sert pour estimer la marge.';
    if (l.contains('aliment') || l.contains('provende')) {
      return 'Prix d\'un kg, quantité = kg achetés. L\'IA s\'en sert pour estimer la marge.';
    }
    return null;
  }

  Future<void> _valider() async {
    final prix = lireNombre(_prix);
    final quantite = lireNombre(_quantite);
    final nombreVolailles = _venteAuPoids
        ? lireNombre(_nombreVolailles)
        : _venteDeVolailles
            ? quantite
            : null;
    if (_libelle.text.trim().isEmpty || prix == null || quantite == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Renseignez le libellé, le prix et la quantité.')));
      return;
    }
    if (_venteAuPoids && quantite <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Le poids total doit être supérieur à zéro.')));
      return;
    }
    if (_venteDeVolailles &&
        (nombreVolailles == null ||
            nombreVolailles <= 0 ||
            nombreVolailles != nombreVolailles.roundToDouble())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Indiquez un nombre entier de volailles vendues.')));
      return;
    }
    final etat = context.read<AppState>();
    final ancienne = widget.existante;
    final ok = ancienne == null
        ? await etat.ajouterLigne(
            elevageId: widget.lot?.id,
            type: _type,
            libelle: _libelle.text,
            prixUnitaire: prix,
            quantite: quantite,
            nombreVolailles: nombreVolailles?.toInt(),
            date: _date,
          )
        : await etat.modifierLigne(LigneCompta(
            id: ancienne.id,
            elevageId: ancienne.elevageId,
            type: _type,
            libelle: _libelle.text.trim(),
            prixUnitaire: prix,
            quantite: quantite,
            nombreVolailles: nombreVolailles?.toInt(),
            dateLigne: _date,
          ));
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _type == TypeLigne.charge ? _charges : _produits;
    final prix = lireNombre(_prix);
    final quantite = lireNombre(_quantite);
    final montant = (prix != null && quantite != null) ? prix * quantite : null;
    final effectifDisponible = widget.lot == null
        ? context.watch<AppState>().contexte?.effectifActuel
        : widget.disponible;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                widget.existante == null
                    ? 'Nouvelle écriture'
                    : 'Modifier l\'écriture',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            SegmentedButton<TypeLigne>(
              segments: const [
                ButtonSegment(value: TypeLigne.charge, label: Text('Dépense')),
                ButtonSegment(value: TypeLigne.produit, label: Text('Vente')),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() {
                _type = v.first;
                _libelle.clear();
                _nombreVolailles.clear();
              }),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in suggestions)
                  ActionChip(
                    label: Text(s),
                    onPressed: () => setState(() {
                      _libelle.text = s;
                      _nombreVolailles.clear();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _libelle,
              onChanged: (_) => setState(() {
                if (!_venteDeVolailles) _nombreVolailles.clear();
              }),
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Libellé',
                helperText: _aide,
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _prix,
                    onChanged: (_) => setState(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText:
                          _venteAuPoids ? 'Prix par kg' : 'Prix unitaire',
                      suffixText: _venteAuPoids ? 'Ar/kg' : 'Ar',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _quantite,
                    onChanged: (_) => setState(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _venteAuPoids ? 'Poids total' : 'Quantité',
                      suffixText: _venteAuPoids ? 'kg' : null,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            if (_venteAuPoids) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _nombreVolailles,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Nombre de volailles',
                  helperText: effectifDisponible == null
                      ? null
                      : 'Effectif disponible : $effectifDisponible',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(_date.year - 3),
                  lastDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (d != null) setState(() => _date = jour(d));
              },
              icon: const Icon(Icons.event),
              label: Text('Date : ${jourFr(_date)} ${_date.year}'),
            ),
            if (montant != null) ...[
              const SizedBox(height: 10),
              Text('Montant : ${_ar(montant)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: _valider,
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}
