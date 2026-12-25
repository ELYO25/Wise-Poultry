// Tests du moteur IA hors ligne (lib/ia/) : compréhension des messages,
// saisie en langage naturel, diagnostic, prévisions et alertes.
import 'dart:convert';
import 'dart:io';

import 'package:akoho_assistant/data/models.dart';
import 'package:akoho_assistant/ia/alertes.dart';
import 'package:akoho_assistant/ia/assistant.dart';
import 'package:akoho_assistant/ia/previsions.dart';
import 'package:flutter_test/flutter_test.dart';

final Map<String, dynamic> _ref =
    jsonDecode(File('assets/references.json').readAsStringSync())
        as Map<String, dynamic>;

List<NormeSemaine> _normes(String type) => [
      for (final n in _ref['normes'] as List)
        if (n['type_prod'] == type)
          NormeSemaine.fromMap(Map<String, Object?>.from(n as Map)),
    ];

final List<MaladieRef> _maladies = [
  for (final m in _ref['maladies'] as List)
    MaladieRef.fromMap(Map<String, Object?>.from(m as Map)),
];

final DateTime _auj = jour(DateTime.now());

/// Lot de 1 000 sujets âgé de [age] jours. [ponte] donne le taux de ponte
/// (%) saisi à un âge donné (null : pas d'œufs ce jour-là) ; [morts] le
/// nombre de morts ; [dernierSuivi] l'âge du dernier jour saisi.
ContexteLot _lot({
  int age = 210,
  TypeProd type = TypeProd.pondeuse,
  double? Function(int age)? ponte,
  int Function(int age)? morts,
  int? dernierSuivi,
}) {
  final arrivee = ajouterJours(_auj, -(age - 1));
  var eff = 1000;
  final serie = <SuiviJour>[];
  for (var a = 1; a <= (dernierSuivi ?? age); a++) {
    final m = morts?.call(a) ?? 0;
    eff -= m;
    final t = ponte?.call(a);
    serie.add(SuiviJour(
      date: ajouterJours(arrivee, a - 1),
      ageJours: a,
      nbMorts: m,
      nbOeufs: t == null ? null : (t / 100 * eff).round(),
      effectifFin: eff,
    ));
  }
  return ContexteLot(
    aujourdhui: _auj,
    elevage: Elevage(id: 1, nom: 'Lot A', typeProd: type, dateArrivee: arrivee),
    repartition: const [
      ElevageTrano(id: 1, tranoId: 1, effectifInitial: 1000, surfaceM2: 250),
    ],
    effectifInitial: 1000,
    effectifActuel: eff,
    serie: serie,
    vaccinations: const [],
    lignes: const [],
    normes: _normes(type.code),
    maladies: _maladies,
  );
}

/// Courbe de ponte du guide, jour par jour.
double? _guide(int age) => cibleTauxPonteAge(_lot(), age);

List<SuiviJour> _pontes(ContexteLot c, [int max = 28]) {
  final l = c.serie.where((j) => j.tauxPonte != null).toList();
  return l.length > max ? l.sublist(l.length - max) : l;
}

void main() {
  group('Saisie en langage naturel', () {
    final c = _lot();
    SaisieDetectee? lire(String m) =>
        Assistant().repondre(m, c).saisieAConfirmer;

    test('rattache chaque nombre au bon champ, quel que soit l\'ordre', () {
      final s = lire('atody 655, maty 2, sakafo 112 kg, rano 230 L')!;
      expect([s.nbOeufs, s.nbMorts, s.alimentKg, s.eauLitres],
          [655, 2, 112.0, 230.0]);

      final t = lire('oeufs 698 / morts 0 / aliment 120 kg / eau 235 l')!;
      expect([t.nbOeufs, t.nbMorts, t.alimentKg, t.eauLitres],
          [698, 0, 120.0, 235.0]);

      final u = lire('2 mortes et 650 oeufs ramassés')!;
      expect([u.nbOeufs, u.nbMorts], [650, 2]);
    });

    test('comprend les verbes, les unités et les nombres en lettres', () {
      expect(lire('3 poules sont mortes cette nuit')!.nbMorts, 3);
      expect(lire('j\'ai perdu 2 poules')!.nbMorts, 2);
      expect(lire('trois poules mortes')!.nbMorts, 3);
      expect(lire('elles ont mangé 118,5 kg')!.alimentKg, 118.5);
      expect(lire('500 g d\'aliment')!.alimentKg, 0.5);
      expect(lire('elles ont bu 240 litres')!.eauLitres, 240);
      expect(lire('pesée : 1,8 kg')!.poidsMoyenG, 1800);
      expect(lire('poids 1 820 g')!.poidsMoyenG, 1820);
      expect(lire('il fait 31 degrés dans le bâtiment')!.temperatureC, 31);
    });

    test('note zéro mort quand l\'éleveur le dit en mots', () {
      final s = lire('aucun mort aujourd\'hui, 701 oeufs')!;
      expect([s.nbOeufs, s.nbMorts], [701, 0]);
      expect(lire('pas de mort')!.nbMorts, 0);
      expect(lire('tsy nisy maty, atody 677')!.nbMorts, 0);
    });

    test('ne prend pas un mot voisin pour une mesure', () {
      final s = lire('depuis longtemps 2 morts par jour')!;
      expect(s.nbMorts, 2);
      expect(s.temperatureC, isNull); // « longtemps » n'est pas « temp »
      expect(lire('mes poules de 30 semaines ont fait 640 oeufs')!.nbOeufs,
          640); // 30 est un âge
    });

    test('date : hier et avant-hier', () {
      expect(joursEntre(lire('hier 640 oeufs')!.date, _auj), 1);
      expect(joursEntre(lire('avant-hier : 2 morts')!.date, _auj), 2);
      expect(joursEntre(lire('omaly atody 610')!.date, _auj), 1);
    });

    test('une phrase de symptômes avec un nombre n\'est pas un relevé', () {
      for (final m in const [
        '3 poules ne mangent plus',
        '2 poules ont perdu l\'appétit',
        '4 poules ont perdu leurs plumes',
        '2 poules ne boivent plus',
        'j\'ai 3 poules qui ne mangent plus et qui ont la diarrhée',
        'perte de poids chez 5 poules',
      ]) {
        expect(lire(m), isNull, reason: m);
      }
    });

    test('une vente n\'est pas un relevé du jour', () {
      final r = Assistant().repondre('j\'ai vendu 300 oeufs', c);
      expect(r.saisieAConfirmer, isNull);
      expect(r.intention, 'finances');
    });

    test('refuse les œufs d\'un lot de chair et les nombres impossibles', () {
      final chair = _lot(age: 20, type: TypeProd.chair);
      expect(Assistant().repondre('120 oeufs', chair).saisieAConfirmer, isNull);
      expect(lire('5000 oeufs'), isNull);
      expect(lire('2000 morts'), isNull);
    });
  });

  group('Dialogue de confirmation', () {
    final c = _lot();

    test('corrige la saisie en attente au lieu de l\'annuler', () {
      final a = Assistant();
      a.repondre('640 oeufs', c);
      final r = a.repondre('non, 650 oeufs et 2 morts', c).saisieAConfirmer!;
      expect([r.nbOeufs, r.nbMorts], [650, 2]);

      final hier = a.repondre('c\'était hier', c).saisieAConfirmer!;
      expect(joursEntre(hier.date, _auj), 1);
      expect(hier.nbOeufs, 650);

      final fin = a.repondre('oui', c).saisieConfirmee!;
      expect([fin.nbOeufs, fin.nbMorts], [650, 2]);
    });

    test('« non, ce n\'est pas ok » annule : le non l\'emporte sur le ok', () {
      final a = Assistant();
      a.repondre('640 oeufs', c);
      expect(a.repondre('non ce n\'est pas ok', c).saisieConfirmee, isNull);
      expect(a.repondre('oui', c).saisieConfirmee, isNull);
    });
  });

  group('Morts déjà notés le même jour', () {
    // 2 morts déjà notés aujourd'hui.
    final c = _lot(age: 100, morts: (a) => a == 100 ? 2 : 0);

    test('les nouveaux morts s\'ajoutent au lieu de remplacer', () {
      final r = Assistant().repondre('3 morts aujourd\'hui', c);
      final s = r.saisieAConfirmer!;
      expect(s.mortsEnTotal, isFalse);
      expect(cumulerMorts(s, s.nbMorts, 2), 5);
      expect(r.texte, contains('soit 5 au total'));
    });

    test('« au total » remplace le nombre du jour', () {
      final a = Assistant();
      final s = a.repondre('3 morts au total', c).saisieAConfirmer!;
      expect(s.mortsEnTotal, isTrue);
      expect(cumulerMorts(s, s.nbMorts, 2), 3);

      // Précision donnée après coup, pendant la confirmation.
      a.repondre('non', c);
      a.repondre('4 morts', c);
      final t = a.repondre('au total', c).saisieAConfirmer!;
      expect([t.nbMorts, t.mortsEnTotal], [4, true]);
    });

    test('une saisie sans morts garde ceux déjà notés', () {
      final s = Assistant().repondre('640 oeufs', _lot()).saisieAConfirmer!;
      expect(cumulerMorts(s, null, 2), 2);
    });

    test('le résumé du lot liste les pertes par date', () {
      final lot = _lot(age: 100, morts: (a) => a == 96 ? 3 : (a == 98 ? 1 : 0));
      final texte = Assistant().repondre('Comment va mon lot ?', lot).texte;
      expect(
          texte,
          contains('Pertes : 3 morts le ${dateFr(ajouterJours(_auj, -4))}, '
              '1 mort le ${dateFr(ajouterJours(_auj, -2))}.'));
    });
  });

  group('Intentions', () {
    final c = _lot();
    String? intention(String m) => Assistant().repondre(m, c).intention;

    test('reconnaît les demandes malgré les fautes et les tournures', () {
      expect(intention('c\'est quand le prochain vacin ?'), 'vaccins');
      expect(intention('mes poules boivent combien normalement ?'), 'eau');
      expect(intention('mon elevage est il rentable ?'), 'marge');
      expect(intention('combien de poules au mètre carré ?'), 'ambiance');
      expect(intention('j\'ai perdu combien de sujets ?'), 'mortalite');
      expect(intention('combien d\'oeufs je vais avoir demain ?'),
          'prevision_oeufs');
      expect(intention('combien d\'oeufs j\'ai eu aujourd\'hui ?'), 'ponte');
    });

    test('comprend le malgache', () {
      expect(intention('firy ny atody androany ?'), 'ponte');
      expect(intention('ohatrinona ny lanjany ?'), 'poids');
      expect(intention('oviana ny vaksiny manaraka ?'), 'vaccins');
      expect(intention('marary ny akohoko'), 'diagnostic');
    });

    test('la discussion courante reçoit une réponse naturelle', () {
      expect(intention('Comment ça va ?'), 'discussion');
      expect(intention('Qui es-tu ?'), 'discussion');
      expect(intention('au revoir'), 'discussion');
      expect(intention('je suis découragé'), 'soutien');
      expect(intention('je suis inquiet, comment va mon lot ?'), 'resume');
    });

    test('une salutation suivie d\'une question répond à la question', () {
      expect(intention('Bonjour'), 'salutation');
      expect(intention('bonjour, où en est mon élevage ?'), 'resume');
      expect(intention('merci beaucoup'), 'remerciement');
    });

    test('des symptômes mènent au diagnostic, pas à une autre intention', () {
      expect(intention('elles ne mangent plus et ont la diarrhée blanche'),
          'diagnostic');
      expect(intention('salut, j\'ai des poules qui tournent en rond'),
          'diagnostic');
      // « mortalité » est aussi un mot-clé de maladie : la question reste
      // une question de chiffres.
      expect(intention('quel est mon taux de mortalité ?'), 'mortalite');
    });

    test('les questions proposées par l\'assistant sont comprises', () {
      const attendu = {
        'Que sais-tu faire ?': 'aide',
        'Comment va mon lot ?': 'resume',
        'Quelles alertes ?': 'alertes',
        'Quel est mon taux de ponte ?': 'ponte',
        'Combien d\'œufs cette semaine ?': 'prevision_oeufs',
        'Combien d\'aliment ?': 'aliment',
        'Combien d\'eau ?': 'eau',
        'Prochain vaccin ?': 'vaccins',
        'Combien de morts ?': 'mortalite',
        'Quel poids moyen ?': 'poids',
        'Quelle marge ?': 'marge',
        'Quand vendre les poules ?': 'reforme',
        'Quelles normes cette semaine ?': 'ambiance',
        'Mes poules sont malades': 'diagnostic',
      };
      attendu.forEach((q, i) => expect(intention(q), i, reason: q));
    });

    test('un message incompris ne déclenche aucune intention', () {
      final r = Assistant().repondre('blabla truc machin', c);
      expect(r.intention, 'aide');
      expect(r.texte, startsWith('Je n\'ai pas bien compris'));
    });
  });

  test('répartition : un bâtiment vide ne reçoit ni morts ni œufs', () {
    const rep = [
      ElevageTrano(id: 1, tranoId: 1, effectifInitial: 50),
      ElevageTrano(id: 2, tranoId: 2, effectifInitial: 50),
    ];
    final parts = repartirSaisie(
      SaisieDetectee(date: _auj, nbMorts: 3, nbOeufs: 2),
      rep,
      const {1: 0, 2: 3},
    );
    expect([parts[0].nbMorts, parts[1].nbMorts], [0, 3]);
    expect([parts[0].nbOeufs, parts[1].nbOeufs], [0, 2]);
  });

  group('Diagnostic', () {
    String? premier(String t) {
      final r = diagnostiquer(_maladies, t);
      return r.isEmpty ? null : r.first.maladie.nom;
    }

    test('reconnaît conjugaisons, synonymes et tournures', () {
      expect(premier('elles toussent beaucoup et respirent mal'),
          'Bronchite infectieuse');
      expect(
          premier(
              'elles tremblent, tournent en rond et ne tiennent plus debout'),
          'Newcastle (pseudo-peste aviaire)');
      expect(premier('caca blanc et plumes hérissées'), 'Choléra aviaire');
      expect(premier('des boutons sur la crête et autour des yeux'),
          'Variole aviaire');
      expect(premier('beaucoup de morts d\'un coup en une journée'),
          'Grippe aviaire (H5N1)');
    });

    test('un seul signe reconnu ne donne pas une certitude', () {
      final r = diagnostiquer(_maladies, 'picage');
      expect(r, hasLength(1));
      expect(r.first.part, lessThan(0.8));
    });

    test('un signe précis n\'est pas compté deux fois', () {
      final r = diagnostiquer(_maladies, 'diarrhée blanche');
      final cholera = r.firstWhere((d) => d.maladie.nom == 'Choléra aviaire');
      expect(cholera.signes, ['diarrhée blanche']);
    });

    test('tient compte de la tranche d\'âge citée par le guide', () {
      const t = 'ne mangent pas et ne grandissent pas';
      double score(int age) => diagnostiquer(_maladies, t, ageJours: age)
          .firstWhere((d) => d.maladie.nom == 'Gumboro')
          .score;
      expect(score(28), greaterThan(score(300))); // 4 semaines contre 43
    });
  });

  group('Prévision de ponte', () {
    test('suit la montée du guide au lieu de plafonner', () {
      // Lot à l'heure sur le guide, en pleine montée (âge 158 jours).
      final c = _lot(age: 158, ponte: (a) => a < 141 ? null : _guide(a));
      final h = prevoirPonte(c, _pontes(c), 7)!;
      final vrai = _guide(165)!;
      expect(h.valeurs.last, closeTo(vrai, 4));
      expect(h.bas.last, lessThan(vrai));
      expect(h.haut.last, greaterThan(vrai));

      // Le taux annoncé est la moyenne des 7 jours tracés, pas de 30.
      final p = calculerPrevisions(c).firstWhere((x) => x.code == 'ponte');
      final traces = p.serie.where((x) => x.prevu).map((x) => x.valeur);
      expect(traces, hasLength(7));
      expect(p.valeur, closeTo(moyenne(traces), 0.01));
    });

    test('garde l\'écart d\'un lot durablement sous le guide', () {
      final c = _lot(age: 300, ponte: (a) => a < 141 ? null : _guide(a)! - 8);
      final h = prevoirPonte(c, _pontes(c), 7)!;
      expect(h.valeurs.last, closeTo(_guide(307)! - 8, 2));
    });

    test('une journée mal saisie n\'emporte pas la prévision', () {
      final c = _lot(
          age: 300, ponte: (a) => a < 141 ? null : (a == 299 ? 40 : _guide(a)));
      final h = prevoirPonte(c, _pontes(c), 7)!;
      expect(h.valeurs.last, closeTo(_guide(307)!, 5));
    });

    test('prévoit les 7 jours à venir même si le dernier relevé date', () {
      final c = _lot(
          age: 300,
          ponte: (a) => a < 141 ? null : _guide(a),
          dernierSuivi: 296);
      final oeufs =
          calculerPrevisions(c).firstWhere((p) => p.code == 'oeufs_7j').valeur!;
      var attendu = 0.0;
      for (var a = 300; a <= 306; a++) {
        attendu += _guide(a)! / 100 * c.effectifActuel;
      }
      expect(oeufs, closeTo(attendu, attendu * 0.03));
    });
  });

  test('la réforme n\'est pas conseillée à un lot qui commence à pondre', () {
    // Semaine 23 : le taux est encore bas, c'est normal.
    final c = _lot(age: 158, ponte: (a) => a < 141 ? null : _guide(a));
    final r = calculerPrevisions(c).firstWhere((p) => p.code == 'reforme');
    expect(r.valeur, greaterThan(300)); // dans près d'un an, pas maintenant
  });

  group('Alertes', () {
    Set<String> codes(ContexteLot c) =>
        {for (final a in calculerAlertes(c)) a.code};

    test('rappelle un suivi qui n\'est plus saisi', () {
      expect(codes(_lot(age: 100)), isNot(contains('suivi_manquant')));
      expect(
          codes(_lot(age: 100, dernierSuivi: 96)), contains('suivi_manquant'));
    });

    test('un pic de mortalité ancien n\'alerte plus', () {
      int pic(int a) => a == 90 ? 30 : 0;
      expect(codes(_lot(age: 90, morts: pic)), contains('mortalite_jour'));
      expect(codes(_lot(age: 100, morts: pic, dernierSuivi: 90)),
          isNot(contains('mortalite_jour')));
    });

    test('signale une hausse étalée qu\'aucun jour ne révèle seul', () {
      // 1 mort par jour pendant 7 jours : sous les seuils du jour.
      final c = _lot(age: 100, morts: (a) => a > 93 ? 1 : 0);
      expect(codes(c), contains('mortalite_tendance'));
      expect(codes(c), isNot(contains('mortalite_jour')));
    });
  });

  test('un petit nombre négatif ne s\'affiche pas « -0 »', () {
    expect(formaterNombre(-0.04, 0), '0');
    expect(formaterNombre(-0.04, 1), '0,0');
    expect(formaterNombre(-1.26, 1), '-1,3');
  });
}
