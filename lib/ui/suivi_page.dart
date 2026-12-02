// =====================================================================
// suivi_page.dart : saisie du suivi d'un jour, un formulaire par
// bâtiment, avec le repère de la norme du guide sous chaque champ,
// puis l'historique des derniers jours.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/previsions.dart';
import 'widgets.dart';

/// Champs d'un bâtiment pour la journée affichée.
class _Champs {
  final oeufs = TextEditingController();
  final morts = TextEditingController();
  final aliment = TextEditingController();
  final eau = TextEditingController();
  final poids = TextEditingController();
  final echantillon = TextEditingController();
  final temperature = TextEditingController();
  final notes = TextEditingController();
  String? typeAliment;

  List<TextEditingController> get tous =>
      [oeufs, morts, aliment, eau, poids, echantillon, temperature, notes];

  bool get vide => tous.every((c) => c.text.trim().isEmpty);

  void remplir(Suivi? s) {
    String t(num? v, [int d = 0]) =>
        v == null ? '' : formaterNombre(v.toDouble(), d);
    oeufs.text = t(s?.nbOeufs);
    morts.text = s == null ? '' : '${s.nbMorts}';
    aliment.text = t(s?.alimentKg, 1);
    eau.text = t(s?.eauLitres, 0);
    poids.text = t(s?.poidsMoyenG, 0);
    echantillon.text = t(s?.tailleEchantillon);
    temperature.text = t(s?.temperatureC, 0);
    notes.text = s?.notes ?? '';
    typeAliment = s?.typeAliment;
  }

  void dispose() {
    for (final c in tous) {
      c.dispose();
    }
  }
}

class SuiviPage extends StatefulWidget {
  const SuiviPage({super.key});

  @override
  State<SuiviPage> createState() => _SuiviPageState();
}

class _SuiviPageState extends State<SuiviPage> {
  DateTime _date = jour(DateTime.now());
  int? _lotId;
  final Map<int, _Champs> _champs = {};

  @override
  void dispose() {
    for (final c in _champs.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Recrée les champs quand le lot affiché change.
  void _synchroniser(ContexteLot c) {
    if (_lotId == c.elevage.id) return;
    // Libération différée : les anciens champs sont encore affichés pendant ce build.
    final anciens = _champs.values.toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final x in anciens) {
        x.dispose();
      }
    });
    _champs.clear();
    for (final r in c.repartition) {
      _champs[r.id!] = _Champs();
    }
    _lotId = c.elevage.id;
    _date = jour(DateTime.now());
    WidgetsBinding.instance.addPostFrameCallback((_) => _chargerDate());
  }

  Future<void> _chargerDate() async {
    final liste = await context.read<AppState>().suivisDuJour(_date);
    if (!mounted) return;
    setState(() {
      for (final e in _champs.entries) {
        Suivi? trouve;
        for (final x in liste) {
          if (x.elevageTranoId == e.key) trouve = x;
        }
        e.value.remplir(trouve);
      }
    });
  }

  void _changerDate(DateTime d) {
    setState(() => _date = jour(d));
    _chargerDate();
  }

  Future<void> _choisirDate(ContexteLot c) async {
    if (c.elevage.dateArrivee.isAfter(jour(DateTime.now()))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Les sujets ne sont pas encore arrivés.')));
      return;
    }
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: c.elevage.dateArrivee,
      lastDate: jour(DateTime.now()),
      helpText: 'Jour du suivi',
    );
    if (d != null) _changerDate(d);
  }

  Future<void> _enregistrer() async {
    final s = context.read<AppState>();
    var nb = 0;
    var ok = true;
    for (final e in _champs.entries) {
      final f = e.value;
      if (f.vide) continue;
      nb++;
      final reussi = await s.saisirSuivi(
        elevageTranoId: e.key,
        date: _date,
        nbOeufs: lireNombre(f.oeufs)?.round(),
        nbMorts: lireNombre(f.morts)?.round() ?? 0,
        alimentKg: lireNombre(f.aliment),
        typeAliment: f.typeAliment,
        eauLitres: lireNombre(f.eau),
        poidsMoyenG: lireNombre(f.poids),
        tailleEchantillon: lireNombre(f.echantillon)?.round(),
        temperatureC: lireNombre(f.temperature),
        notes: f.notes.text.trim().isEmpty ? null : f.notes.text.trim(),
      );
      if (!reussi) {
        ok = false;
        break;
      }
    }
    if (!mounted) return;
    final texte = nb == 0
        ? 'Rien à enregistrer : remplissez au moins un champ.'
        : (ok
            ? 'Suivi enregistré.'
            : 'Enregistrement interrompu : corrigez puis réessayez.');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.contexte;
    if (c == null) {
      return EtatVide(
        titre: 'Pas de lot',
        message: 'Créez un lot pour enregistrer votre suivi quotidien.',
        libelleBouton: 'Créer un lot',
        onPressed: () => allerA(1),
      );
    }
    _synchroniser(c);

    final pondeuse = c.elevage.typeProd == TypeProd.pondeuse;
    final aujourdhui = jour(DateTime.now());
    final peutReculer = _date.isAfter(c.elevage.dateArrivee);
    final peutAvancer = _date.isBefore(aujourdhui);
    final age = c.elevage.ageLe(_date);
    final norme = c.normeSemaine(c.elevage.semaineLe(_date));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const TitrePage('Suivi du jour'),
        const SizedBox(height: 4),
        Text('${c.elevage.nom} · jour $age',
            style: const TextStyle(fontSize: 12.5, color: Palette.discret)),
        const SizedBox(height: 12),
        Row(
          children: [
            IconButton(
              tooltip: 'Jour précédent',
              onPressed: peutReculer
                  ? () => _changerDate(ajouterJours(_date, -1))
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => _choisirDate(c),
                icon: const Icon(Icons.event, size: 18),
                label: Text(_date == aujourdhui
                    ? 'Aujourd\'hui · ${jourFr(_date)}'
                    : jourFr(_date)),
              ),
            ),
            IconButton(
              tooltip: 'Jour suivant',
              onPressed: peutAvancer
                  ? () => _changerDate(ajouterJours(_date, 1))
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final r in c.repartition) ...[
          _formulaire(c, s, r, norme, pondeuse),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: s.chargement ? null : _enregistrer,
          icon: const Icon(Icons.check),
          label: const Text('Enregistrer'),
        ),
        const SizedBox(height: 24),
        _historique(c),
      ],
    );
  }

  Widget _formulaire(ContexteLot c, AppState s, ElevageTrano r, NormeSemaine? n,
      bool pondeuse) {
    final f = _champs[r.id!];
    if (f == null) return const SizedBox.shrink();
    final eff = s.effectifsTrano[r.id] ?? r.effectifInitial;

    String? repere(double? parSujet,
            {required double diviseur, required String unite}) =>
        parSujet == null
            ? null
            : 'Repère du guide : ~${formaterNombre(parSujet * eff / diviseur, 0)} $unite';

    return Carte(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${r.tranoNom ?? 'Bâtiment'} · ${formaterMilliers(eff)} sujets',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (pondeuse) ...[
            ChampNombre(
                controleur: f.oeufs, libelle: 'Œufs ramassés', entier: true),
            const SizedBox(height: 10),
          ],
          ChampNombre(controleur: f.morts, libelle: 'Morts', entier: true),
          const SizedBox(height: 10),
          ChampNombre(
            controleur: f.aliment,
            libelle: 'Aliment distribué',
            suffixe: 'kg',
            aide: repere(n?.alimentGJour, diviseur: 1000, unite: 'kg'),
          ),
          const SizedBox(height: 10),
          ChampNombre(
            controleur: f.eau,
            libelle: 'Eau consommée',
            suffixe: 'L',
            aide: repere(n?.eauMlJour, diviseur: 1000, unite: 'L'),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title:
                  const Text('Plus de mesures', style: TextStyle(fontSize: 14)),
              children: [
                ChampNombre(
                  controleur: f.poids,
                  libelle: 'Poids moyen',
                  suffixe: 'g',
                  aide: 'Pesez 1 sujet sur 10 au hasard, chaque semaine.',
                ),
                const SizedBox(height: 10),
                ChampNombre(
                    controleur: f.echantillon,
                    libelle: 'Sujets pesés',
                    entier: true),
                const SizedBox(height: 10),
                ChampNombre(
                  controleur: f.temperature,
                  libelle: 'Température du bâtiment',
                  suffixe: '°C',
                  aide: n?.tempAmbianteC == null
                      ? null
                      : 'Repère du guide : ${formaterNombre(n!.tempAmbianteC!, 0)} °C',
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: f.notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _historique(ContexteLot c) {
    final jours = c.serie.reversed.take(14).toList();
    return Carte(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TitreSection('Derniers jours'),
          if (jours.isEmpty)
            const Text('Aucun suivi enregistré.',
                style: TextStyle(color: Palette.discret)),
          for (var i = 0; i < jours.length; i++)
            InkWell(
              onTap: () => _changerDate(jours[i].date),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : const Border(top: BorderSide(color: Palette.bord)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        jourFr(jours[i].date),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: jours[i].date == _date
                              ? Palette.vert
                              : Palette.encre,
                        ),
                      ),
                    ),
                    Expanded(
                        child: Text(_resumeJour(jours[i], c),
                            style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _resumeJour(SuiviJour j, ContexteLot c) {
    final p = <String>[
      if (c.elevage.typeProd == TypeProd.pondeuse && j.nbOeufs != null)
        '${formaterMilliers(j.nbOeufs!)} œufs${j.tauxPonte == null ? '' : ' (${formaterNombre(j.tauxPonte!, 0)} %)'}',
      '${j.nbMorts} mort${j.nbMorts > 1 ? 's' : ''}',
      if (j.alimentKg != null) '${formaterNombre(j.alimentKg!, 0)} kg',
      if (j.eauLitres != null) '${formaterNombre(j.eauLitres!, 0)} L',
    ];
    return p.join(' · ');
  }
}
