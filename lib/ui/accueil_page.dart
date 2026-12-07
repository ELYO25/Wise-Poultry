// =====================================================================
// accueil_page.dart : tableau de bord intelligent.
// Résumé du jour, indicateurs, modules (accès aux écrans absents de la
// barre du bas), alertes, prévision, à venir, rentabilité et saisie
// rapide envoyée à l'assistant.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/previsions.dart';
import 'elevages_page.dart' show NouveauLotPage;
import 'finances_page.dart';
import 'widgets.dart';

class AccueilPage extends StatefulWidget {
  const AccueilPage({super.key});

  @override
  State<AccueilPage> createState() => _AccueilPageState();
}

class _AccueilPageState extends State<AccueilPage> {
  final _saisie = TextEditingController();
  bool _toutesAlertes = false;

  @override
  void dispose() {
    _saisie.dispose();
    super.dispose();
  }

  void _envoyer() {
    final t = _saisie.text.trim();
    if (t.isEmpty) return;
    _saisie.clear();
    FocusScope.of(context).unfocus();
    messagePourAssistant.value = t;
    allerA(4);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final c = s.contexte;

    if (c == null) {
      if (s.chargement) return const Center(child: CircularProgressIndicator());
      return EtatVide(
        titre: 'Bienvenue',
        message:
            'Créez votre premier lot pour suivre la ponte, recevoir des alertes et des prévisions.',
        libelleBouton: 'Créer un lot',
        onPressed: () => allerA(1),
      );
    }

    final alertes = s.alertes;
    final visibles = _toutesAlertes ? alertes : alertes.take(3).toList();
    final nbGraves = alertes.where((a) => a.niveau != NiveauAlerte.info).length;
    const esp = SizedBox(height: 16);

    return RefreshIndicator(
      color: Palette.vert,
      onRefresh: s.init,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _entete(s, c),
          esp,
          _resume(c, alertes),
          esp,
          ..._indicateurs(c),
          esp,
          _modules(context),
          esp,
          if (alertes.isNotEmpty) ...[
            TitreSection(nbGraves > 0 ? 'Alertes ($nbGraves)' : 'À prévoir'),
            for (final a in visibles) ...[
              CarteAlerte(alerte: a),
              const SizedBox(height: 10),
            ],
            if (alertes.length > 3)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () =>
                      setState(() => _toutesAlertes = !_toutesAlertes),
                  child: Text(_toutesAlertes
                      ? 'Réduire'
                      : 'Voir les ${alertes.length - 3} autres'),
                ),
              ),
            const SizedBox(height: 6),
          ],
          _prevision(c, s.previsions),
          esp,
          _aVenir(c),
          esp,
          _rentabilite(context, c, s.previsions),
          esp,
          _saisieRapide(),
        ],
      ),
    );
  }

  // ----- En-tête -----
  Widget _entete(AppState s, ContexteLot c) {
    final age = c.ageJours;
    final lieux = [for (final r in c.repartition) r.tranoNom ?? 'Bâtiment'];
    final sousTitre = [
      ...lieux,
      age < 1 ? 'arrivée dans ${1 - age} j' : 'Jour $age',
      if (age >= 1) 'Semaine ${c.semaine}',
    ].join(' · ');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PopupMenuButton<int>(
                tooltip: 'Changer de lot',
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onSelected: s.selectionnerElevage,
                itemBuilder: (_) => [
                  for (final e in s.elevagesEnCours)
                    PopupMenuItem<int>(
                      value: e.id!,
                      child: Text(
                        e.nom,
                        style: const TextStyle(
                          color: Palette.encre,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          c.elevage.nom,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: Palette.encre,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Palette.vert,
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                sousTitre,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: Palette.discret,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: Palette.succesPale,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Palette.succesBord),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 8, color: Palette.succes),
              SizedBox(width: 6),
              Text(
                'Hors ligne',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Palette.succesTexte,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ----- Résumé du jour -----
  String _texteResume(ContexteLot c, List<Alerte> alertes) {
    final j = c.dernierJour;
    final parties = <String>[];
    if (j == null) {
      parties.add(
          'Aucun suivi enregistré : saisissez les données du jour pour activer les alertes et les prévisions.');
    } else if (c.elevage.typeProd == TypeProd.pondeuse && j.tauxPonte != null) {
      final cible = cibleTauxPonte(c, c.semaine);
      var t = 'La ponte est à ${formaterNombre(j.tauxPonte!, 0)} %';
      if (cible != null) {
        final e = j.tauxPonte! - cible;
        t += e.abs() < 1
            ? ', proche de la cible'
            : (e > 0
                ? ', ${formaterNombre(e, 0)} points au-dessus de la cible'
                : ', ${formaterNombre(-e, 0)} points sous la cible');
      }
      parties.add('$t.');
    } else {
      parties.add('Dernier suivi le ${jourFr(j.date)}.');
    }
    final graves = alertes.where((a) => a.niveau != NiveauAlerte.info).toList();
    if (j != null) {
      parties.add(graves.isEmpty
          ? 'Aucune alerte importante.'
          : 'Point d\'attention principal : ${graves.first.titre}.');
    }
    return parties.join(' ');
  }

  Widget _resume(ContexteLot c, List<Alerte> alertes) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: Palette.degradeMarque,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Palette.ombreMarque,
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0x2BFFFFFF),
                borderRadius: BorderRadius.circular(99),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome, size: 14, color: Colors.white),
                  SizedBox(width: 6),
                  Text(
                    'RÉSUMÉ DU JOUR',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _texteResume(c, alertes),
              style: const TextStyle(
                fontSize: 16,
                height: 1.48,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Palette.vert,
                minimumSize: const Size(0, 42),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => allerA(4),
              child: const Text('Demander à l\'assistant'),
            ),
          ],
        ),
      );

  // ----- Indicateurs -----
  Widget _deux(Widget a, Widget b) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: a),
            const SizedBox(width: 12),
            Expanded(child: b),
          ],
        ),
      );

  List<Widget> _indicateurs(ContexteLot c) {
    final j = c.dernierJour;
    final pondeuse = c.elevage.typeProd == TypeProd.pondeuse;
    final effectif = CarteKpi(
      titre: 'Effectif',
      valeur: formaterMilliers(c.effectifActuel),
      detail: 'sur ${formaterMilliers(c.effectifInitial)} au départ',
    );
    final mortalite = CarteKpi(
      titre: 'Mortalité cumulée',
      couleur: Palette.critique,
      valeur: '${formaterNombre(c.mortaliteCumPct)} %',
      detail: j == null
          ? null
          : '${j.nbMorts} mort${j.nbMorts > 1 ? 's' : ''} au dernier suivi',
    );

    Widget deuxieme, troisieme;
    if (pondeuse) {
      final cible = cibleTauxPonte(c, c.semaine);
      deuxieme = CarteKpi(
        titre: 'Taux de ponte',
        couleur: Palette.accent,
        valeur: j?.tauxPonte == null
            ? '-'
            : '${formaterNombre(j!.tauxPonte!, 0)} %',
        detail: cible == null ? null : 'cible ${formaterNombre(cible, 0)} %',
      );
      final aujourdhui = j != null && j.date == c.aujourdhui;
      final veille =
          c.serie.length >= 2 ? c.serie[c.serie.length - 2].nbOeufs : null;
      troisieme = CarteKpi(
        titre: aujourdhui
            ? 'Œufs aujourd\'hui'
            : (j == null ? 'Œufs' : 'Œufs du ${jourCourt(j.date)}'),
        couleur: Palette.bleu,
        valeur: j?.nbOeufs == null ? '-' : formaterMilliers(j!.nbOeufs!),
        detail: veille == null ? null : 'veille : ${formaterMilliers(veille)}',
      );
    } else {
      final mesures = c.serie.where((x) => x.poidsMoyenG != null).toList();
      final m = mesures.isEmpty ? null : mesures.last;
      final cible = m == null ? null : poidsCibleAge(c, m.ageJours);
      deuxieme = CarteKpi(
        titre: 'Poids moyen',
        couleur: Palette.bleu,
        valeur: m == null ? '-' : '${formaterMilliers(m.poidsMoyenG!)} g',
        detail: cible == null ? null : 'guide : ${formaterMilliers(cible)} g',
      );
      troisieme = CarteKpi(
        titre: 'Aliment',
        couleur: Palette.accent,
        valeur: j?.alimentKg == null
            ? '-'
            : '${formaterNombre(j!.alimentKg!, 0)} kg',
        detail: 'dernier suivi',
      );
    }
    return [
      _deux(effectif, deuxieme),
      const SizedBox(height: 12),
      _deux(troisieme, mortalite),
    ];
  }

  // ----- Modules : écrans qui ne sont pas dans la barre du bas -----
  Widget _modules(BuildContext context) {
    void ouvrir(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));

    final modules = <Widget>[
      _CarteModule(
        icone: Icons.account_balance_wallet_outlined,
        titre: 'Comptabilité',
        detail: 'Achats, ventes, marge',
        fond: Palette.vertPale,
        couleur: Palette.vertFonce,
        onTap: () => ouvrir(const FinancesPage()),
      ),
      _CarteModule(
        icone: Icons.medical_services_outlined,
        titre: 'Diagnostic',
        detail: 'Maladie d\'après les signes',
        fond: Palette.attentionFond,
        couleur: Palette.attentionTexte,
        onTap: () => allerASante(2),
      ),
      _CarteModule(
        icone: Icons.menu_book_outlined,
        titre: 'Fiches maladies',
        detail: 'Symptômes et prévention',
        fond: Palette.bleuPale,
        couleur: Palette.bleuTexte,
        onTap: () => allerASante(1),
      ),
      _CarteModule(
        icone: Icons.event_available_outlined,
        titre: 'Vaccins',
        detail: 'Calendrier des soins',
        fond: Palette.accentPale,
        couleur: Palette.accentTexte,
        onTap: () => allerASante(0),
      ),
      const _CarteModule(
        icone: Icons.home_work_outlined,
        titre: 'Bâtiments',
        detail: 'Surfaces et occupation',
        fond: Palette.bleuPale,
        couleur: Palette.bleuTexte,
        onTap: allerAuxBatiments,
      ),
      _CarteModule(
        icone: Icons.add_circle_outline_rounded,
        titre: 'Nouveau lot',
        detail: 'Démarrer une bande',
        fond: Palette.vertPale,
        couleur: Palette.vertFonce,
        onTap: () => ouvrir(const NouveauLotPage()),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const TitreSection('Modules'),
        for (var i = 0; i < modules.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          _deux(modules[i], modules[i + 1]),
        ],
      ],
    );
  }

  // ----- Prévision -----
  Prevision? _p(List<Prevision> ps, String code) {
    for (final x in ps) {
      if (x.code == code) return x;
    }
    return null;
  }

  Widget _stat(String titre, Prevision? p) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titre,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Palette.discret,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              p?.valeur == null
                  ? '-'
                  : '${formaterMilliers(p!.valeur!)} ${p.unite}',
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Palette.encre,
              ),
            ),
          ],
        ),
      );

  Widget _prevision(ContexteLot c, List<Prevision> ps) {
    final pondeuse = c.elevage.typeProd == TypeProd.pondeuse;
    final courbe = _p(ps, pondeuse ? 'ponte' : 'croissance');
    final stats = pondeuse
        ? [
            _stat('Œufs prévus (7 j)', _p(ps, 'oeufs_7j')),
            _stat('Aliment (7 j)', _p(ps, 'aliment_7j')),
            _stat('Eau (7 j)', _p(ps, 'eau_7j')),
          ]
        : [
            _stat('Aliment (7 j)', _p(ps, 'aliment_7j')),
            _stat('Eau (7 j)', _p(ps, 'eau_7j')),
            _stat('Effectif (30 j)', _p(ps, 'effectif_30j')),
          ];

    return Carte(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TitreSection(pondeuse ? 'Prévision de ponte' : 'Croissance prévue'),
          if (courbe != null && courbe.serie.length >= 2) ...[
            CourbeGraphique(
              serie: courbe.serie,
              cible: pondeuse ? cibleTauxPonte(c, c.semaine) : null,
              unite: pondeuse ? '%' : 'g',
              description: pondeuse
                  ? 'Taux de ponte mesuré et prévu sur 7 jours'
                  : 'Poids mesuré et prévu',
            ),
            const SizedBox(height: 8),
            const Row(
              children: [
                Text(
                  '▬ Mesuré',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Palette.vert,
                  ),
                ),
                SizedBox(width: 14),
                Text(
                  '┅ Prévu avec fourchette',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Palette.jauneTexte,
                  ),
                ),
              ],
            ),
            if (courbe.detail != null) ...[
              const SizedBox(height: 6),
              Text(
                courbe.detail!,
                style: const TextStyle(fontSize: 12.5, color: Palette.discret),
              ),
            ],
          ] else
            Text(
              pondeuse
                  ? 'Saisissez au moins 5 jours d\'œufs pour voir la prévision.'
                  : 'Enregistrez au moins 2 pesées pour voir la croissance prévue.',
              style: const TextStyle(color: Palette.discret),
            ),
          const Divider(height: 24),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: stats),
        ],
      ),
    );
  }

  // ----- À venir -----
  Widget _aVenir(ContexteLot c) {
    final planifies = c.vaccinations
        .where((v) => v.statut == StatutVaccin.planifie)
        .toList()
      ..sort((a, b) => a.datePrevue.compareTo(b.datePrevue));
    final prochains = planifies.take(3).toList();

    return Carte(
      onTap: () => allerASante(0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(child: TitreSection('À venir')),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Palette.discret,
              ),
            ],
          ),
          if (prochains.isEmpty)
            const Text('Rien de planifié.',
                style: TextStyle(color: Palette.discret))
          else
            for (var i = 0; i < prochains.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : const Border(top: BorderSide(color: Palette.bord)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: prochains[i].enRetard(c.aujourdhui)
                            ? Palette.critiqueFond
                            : Palette.vertPale,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        jourFr(prochains[i].datePrevue),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: prochains[i].enRetard(c.aujourdhui)
                              ? Palette.critiqueTexte
                              : Palette.vert,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${prochains[i].nomVaccin} (${prochains[i].maladieCiblee})'
                        '${prochains[i].enRetard(c.aujourdhui) ? ' : en retard' : ''}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Palette.encre,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  // ----- Rentabilité -----
  Widget _rentabilite(BuildContext context, ContexteLot c, List<Prevision> ps) {
    final marge = _p(ps, 'marge');
    final bilan = c.bilan;
    void ouvrir() => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const FinancesPage()));

    if (marge != null && marge.valeur != null) {
      final v = marge.valeur!;
      return Carte(
        onTap: ouvrir,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Expanded(
                  child: TitreSection('Rentabilité prévue sur 30 jours'),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Palette.discret,
                ),
              ],
            ),
            Text(
              '${v < 0 ? '−' : '+'} ${formaterMilliers(v.abs())} Ar',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: v < 0 ? Palette.critiqueTexte : Palette.succesTexte,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              marge.detail ?? '',
              style: const TextStyle(fontSize: 12.5, color: Palette.discret),
            ),
          ],
        ),
      );
    }
    return Carte(
      onTap: ouvrir,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(child: TitreSection('Comptabilité')),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Palette.discret,
              ),
            ],
          ),
          if (c.lignes.isEmpty)
            Text(
              marge?.detail ??
                  'Enregistrez vos achats et vos ventes pour suivre le bilan du lot.',
              style: const TextStyle(color: Palette.discret),
            )
          else
            Text(
              'Produits ${formaterMilliers(bilan.totalProduits)} Ar · charges ${formaterMilliers(bilan.totalCharges)} Ar · marge ${bilan.marge < 0 ? '−' : ''}${formaterMilliers(bilan.marge.abs())} Ar',
              style: const TextStyle(fontSize: 14, color: Palette.encre),
            ),
        ],
      ),
    );
  }

  // ----- Saisie rapide -----
  Widget _saisieRapide() => Carte(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SAISIE RAPIDE OU QUESTION',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: Palette.discret,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _saisie,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _envoyer(),
                    style: const TextStyle(color: Palette.encre, fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Ex. : ce matin 230 œufs, 2 morts',
                      isDense: true,
                      filled: true,
                      fillColor: Palette.fond,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Palette.vert,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  tooltip: 'Envoyer',
                  onPressed: _envoyer,
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ],
            ),
          ],
        ),
      );
}

/// Carte d'accès à un écran qui n'est pas dans la barre du bas.
class _CarteModule extends StatelessWidget {
  const _CarteModule({
    required this.icone,
    required this.titre,
    required this.detail,
    required this.fond,
    required this.couleur,
    required this.onTap,
  });

  final IconData icone;
  final String titre;
  final String detail;
  final Color fond;
  final Color couleur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Carte(
          onTap: onTap,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: fond,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icone, size: 21, color: couleur),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: Palette.encre,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Palette.discret,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
