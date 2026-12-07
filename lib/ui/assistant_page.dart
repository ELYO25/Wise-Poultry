// =====================================================================
// assistant_page.dart : conversation avec l'assistant hors ligne.
// - affiche les réponses de ia/assistant.dart et ses suggestions ;
// - enregistre le suivi compris dans une phrase, après confirmation,
//   en le fusionnant avec ce qui était déjà saisi pour la journée ;
// - conserve une discussion indépendante pour chaque lot en mémoire ;
// - reçoit les messages tapés dans la « saisie rapide » de l'Accueil.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../ia/assistant.dart';
import '../ia/previsions.dart';
import 'widgets.dart';

class _Message {
  final bool moi;
  final String texte;
  final List<String> suggestions;
  const _Message(this.moi, this.texte, [this.suggestions = const []]);
}

class _Discussion {
  final Assistant assistant = Assistant();
  final List<_Message> messages = [
    const _Message(
      false,
      'Bonjour ! Dites-moi ce que vous avez relevé aujourd\'hui (par exemple « 230 œufs, 2 morts, 52 kg d\'aliment »), ou posez-moi une question sur ce lot.',
      [
        'Comment va mon lot ?',
        'Quelles alertes ?',
        'Combien d\'œufs cette semaine ?'
      ],
    ),
  ];
}

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _saisie = TextEditingController();
  final _defilement = ScrollController();
  final Map<int, _Discussion> _discussions = {};

  @override
  void initState() {
    super.initState();
    messagePourAssistant.addListener(_depuisAccueil);
  }

  @override
  void dispose() {
    messagePourAssistant.removeListener(_depuisAccueil);
    _saisie.dispose();
    _defilement.dispose();
    super.dispose();
  }

  void _depuisAccueil() {
    final m = messagePourAssistant.value;
    if (m == null) return;
    messagePourAssistant.value = null;
    _envoyer(m);
  }

  void _descendre() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_defilement.hasClients) {
        _defilement.animateTo(
          _defilement.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _envoyer(String texte) async {
    final t = texte.trim();
    if (t.isEmpty) return;
    _saisie.clear();
    final etat = context.read<AppState>();
    final discussion = _discussion(etat);
    final reponse = discussion.assistant.repondre(t, etat.contexte);

    setState(() {
      discussion.messages.add(_Message(true, t));
      discussion.messages
          .add(_Message(false, reponse.texte, reponse.suggestions));
    });
    _descendre();

    final confirmee = reponse.saisieConfirmee;
    if (confirmee != null) {
      final bilan = await _enregistrer(etat, confirmee);
      if (!mounted) return;
      setState(() => discussion.messages
          .add(_Message(false, bilan.$1, bilan.$2)));
      _descendre();
    }
  }

  _Discussion _discussion(AppState etat) {
    final cle = etat.courant?.id ?? -1;
    return _discussions.putIfAbsent(cle, _Discussion.new);
  }

  Future<void> _changerLot(AppState etat, int id) async {
    if (etat.courant?.id == id) return;
    await etat.selectionnerElevage(id);
    if (!mounted) return;
    _saisie.clear();
    setState(() {});
    _descendre();
  }

  Future<void> _nouvelleDiscussion(AppState etat) async {
    final nom = etat.courant?.nom ?? 'ce lot';
    final confirmer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouvelle discussion ?'),
        content: Text(
          'La conversation affichée pour « $nom » sera effacée. '
          'Les données, alertes et suivis enregistrés ne seront pas modifiés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Effacer la discussion'),
          ),
        ],
      ),
    );
    if (confirmer != true || !mounted) return;

    _saisie.clear();
    setState(() {
      _discussions[etat.courant?.id ?? -1] = _Discussion();
    });
  }

  /// Enregistre une saisie, répartie entre les bâtiments, sans écraser
  /// les valeurs déjà saisies pour la même journée.
  Future<(String, List<String>)> _enregistrer(
      AppState etat, SaisieDetectee s) async {
    final c = etat.contexte;
    if (c == null) return ('Aucun lot sélectionné.', const <String>[]);

    final parts = repartirSaisie(s, c.repartition, etat.effectifsTrano);
    final existants = await etat.suivisDuJour(s.date);

    for (final p in parts) {
      Suivi? e;
      for (final x in existants) {
        if (x.elevageTranoId == p.elevageTranoId) e = x;
      }
      final reussi = await etat.saisirSuivi(
        elevageTranoId: p.elevageTranoId,
        date: s.date,
        poidsMoyenG: p.poidsMoyenG ?? e?.poidsMoyenG,
        tailleEchantillon: e?.tailleEchantillon,
        alimentKg: p.alimentKg ?? e?.alimentKg,
        typeAliment: e?.typeAliment,
        eauLitres: p.eauLitres ?? e?.eauLitres,
        nbMorts: cumulerMorts(s, p.nbMorts, e?.nbMorts),
        nbOeufs: p.nbOeufs ?? e?.nbOeufs,
        temperatureC: p.temperatureC ?? e?.temperatureC,
        notes: e?.notes,
      );
      if (!reussi) {
        return (
          'Je n\'ai pas pu tout enregistrer. Vérifiez les nombres puis recommencez.',
          const <String>[]
        );
      }
    }

    final apres = etat.contexte;
    final b = StringBuffer('Enregistré pour ${jourFr(s.date)}.');
    final j = apres?.dernierJour;
    if (j != null && j.date == s.date && j.tauxPonte != null) {
      b.write(' Taux de ponte : ${formaterNombre(j.tauxPonte!, 0)} %.');
    }
    if (s.nbMorts != null && apres != null) {
      b.write(
          ' Effectif : ${formaterMilliers(apres.effectifActuel)} sujets sur ${formaterMilliers(apres.effectifInitial)}.');
    }
    final graves =
        etat.alertes.where((a) => a.niveau == NiveauAlerte.critique).toList();
    if (graves.isNotEmpty) {
      b.write(' Alerte : ${graves.first.titre}.');
    }
    return (b.toString(), const ['Quelles alertes ?', 'Comment va mon lot ?']);
  }

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<AppState>();
    final discussion = _discussion(etat);
    final largeur = MediaQuery.of(context).size.width * 0.85;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TitrePage(
                'Assistant',
                action: IconButton(
                  tooltip: 'Nouvelle discussion pour ce lot',
                  onPressed: () => _nouvelleDiscussion(etat),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
              const SizedBox(height: 6),
              _selecteurLot(etat),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _defilement,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            itemCount: discussion.messages.length,
            itemBuilder: (_, i) => _bulle(
              discussion.messages[i],
              largeur,
              i == discussion.messages.length - 1,
            ),
          ),
        ),
        _barreSaisie(),
      ],
    );
  }

  Widget _selecteurLot(AppState etat) {
    final lots = etat.elevagesEnCours;
    final courant = etat.courant;
    return PopupMenuButton<int>(
      tooltip: 'Choisir le lot dont parle l\'assistant',
      enabled: lots.length > 1,
      onSelected: (id) => _changerLot(etat, id),
      itemBuilder: (_) => [
        for (final lot in lots)
          PopupMenuItem<int>(
            value: lot.id!,
            child: Row(
              children: [
                Icon(
                  lot.id == courant?.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                  color: Palette.vert,
                ),
                const SizedBox(width: 10),
                Text(lot.nom),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Palette.vertPale,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Palette.bord),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.layers_outlined, size: 16, color: Palette.vert),
            const SizedBox(width: 7),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                courant?.nom ?? 'Aucun lot sélectionné',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Palette.vertFonce,
                ),
              ),
            ),
            if (lots.length > 1) ...[
              const SizedBox(width: 3),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 17,
                color: Palette.vert,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bulle(_Message m, double largeur, bool dernier) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment:
            m.moi ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: largeur),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: m.moi ? Palette.vert : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: m.moi ? null : Border.all(color: Palette.bord),
            ),
            child: SelectableText(
              m.texte,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: m.moi ? Colors.white : Palette.encre,
              ),
            ),
          ),
          if (!m.moi && dernier && m.suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in m.suggestions)
                    ActionChip(label: Text(s), onPressed: () => _envoyer(s)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _barreSaisie() => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Palette.bord)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _saisie,
                textInputAction: TextInputAction.send,
                onSubmitted: _envoyer,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Ex. : 230 œufs, 2 morts',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: Palette.vert,
                minimumSize: const Size(48, 48),
              ),
              tooltip: 'Envoyer',
              onPressed: () => _envoyer(_saisie.text),
              icon: const Icon(Icons.send),
            ),
          ],
        ),
      );
}
