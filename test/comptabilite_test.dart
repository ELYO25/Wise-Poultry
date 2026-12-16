import 'package:akoho_assistant/data/app_state.dart';
import 'package:akoho_assistant/data/models.dart';
import 'package:akoho_assistant/main.dart';
import 'package:akoho_assistant/ui/finances_page.dart';
import 'package:akoho_assistant/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _EtatTest extends AppState {
  _EtatTest(this.type);

  final TypeProd type;
  final lignes = <LigneCompta>[];

  @override
  ContexteLot get contexte => ContexteLot(
        aujourdhui: DateTime(2026, 12, 16),
        elevage: Elevage(
          id: 1,
          nom: 'Lot test',
          typeProd: type,
          dateArrivee: DateTime(2026, 12, 1),
        ),
        repartition: const [],
        effectifInitial: 100,
        effectifActuel:
            100 - lignes.fold<int>(0, (s, l) => s + (l.nombreVolailles ?? 0)),
        effectifVendu:
            lignes.fold<int>(0, (s, l) => s + (l.nombreVolailles ?? 0)),
        serie: const [],
        vaccinations: const [],
        lignes: lignes,
        normes: const [],
        maladies: const [],
      );

  @override
  Future<bool> ajouterLigne({
    required TypeLigne type,
    required String libelle,
    required double prixUnitaire,
    required double quantite,
    int? nombreVolailles,
    DateTime? date,
  }) async {
    lignes.add(LigneCompta(
      elevageId: 1,
      type: type,
      libelle: libelle,
      prixUnitaire: prixUnitaire,
      quantite: quantite,
      nombreVolailles: nombreVolailles,
      dateLigne: date!,
    ));
    notifyListeners();
    return true;
  }
}

void main() {
  for (final cas in [
    (TypeProd.chair, 'Poulets de chair (kg)', '2,89', 2.89, '2', 2, 98,
        31790.0, '31\u00a0790'),
    (TypeProd.pondeuse, 'Pondeuses (kg)', '1,005', 1.005, '3', 3, 97,
        11055.0, '11\u00a0055'),
  ]) {
    testWidgets('enregistre ${cas.$2} avec les grammes', (tester) async {
      final etat = _EtatTest(cas.$1);
      await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: etat,
        child: const MaterialApp(home: FinancesPage()),
      ));

      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(cas.$2));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Prix par kg'), '11000');
      await tester.enterText(
          find.widgetWithText(TextField, 'Poids total'), cas.$3);
      await tester.enterText(
          find.widgetWithText(TextField, 'Nombre de volailles'), cas.$5);
      await tester.pump();
      expect(find.text('Montant : ${cas.$9} Ar'), findsOneWidget);

      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      final ligne = etat.lignes.single;
      expect(ligne.quantite, cas.$4);
      expect(ligne.nombreVolailles, cas.$6);
      expect(ligne.montant, closeTo(cas.$8, 0.001));
      final restauree = LigneCompta.fromMap(ligne.toMap());
      expect(restauree.quantite, cas.$4);
      expect(restauree.nombreVolailles, cas.$6);
      expect(find.textContaining('${cas.$3} ×'), findsOneWidget);
      expect(find.text('${cas.$6} volailles vendues'), findsOneWidget);
      expect(etat.contexte.effectifActuel, cas.$7);
      expect(etat.contexte.mortaliteCumPct, 0);
      expect(etat.contexte.bilan.totalProduits, closeTo(cas.$8, 0.001));
    });
  }

  testWidgets('exige le nombre de volailles pour une vente au poids',
      (tester) async {
    final etat = _EtatTest(TypeProd.chair);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: etat,
      child: const MaterialApp(home: FinancesPage()),
    ));

    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poulets de chair (kg)'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Prix par kg'), '11000');
    await tester.enterText(
        find.widgetWithText(TextField, 'Poids total'), '2,89');
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(etat.lignes, isEmpty);
    expect(find.text('Indiquez un nombre entier de volailles vendues.'),
        findsOneWidget);
  });

  testWidgets('la comptabilité est accessible depuis la barre du bas',
      (tester) async {
    ongletActif.value = 0;
    final etat = _EtatTest(TypeProd.chair);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: etat,
      child: const MaterialApp(home: CoquePrincipale()),
    ));
    await tester.tap(find.text('Compta'));
    await tester.pumpAndSettle();
    expect(ongletActif.value, 5);
    expect(find.text('Bilan du lot'), findsOneWidget);
    ongletActif.value = 0;
  });
}
