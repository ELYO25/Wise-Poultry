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
        effectifActuel: 100,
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
    DateTime? date,
  }) async {
    lignes.add(LigneCompta(
      elevageId: 1,
      type: type,
      libelle: libelle,
      prixUnitaire: prixUnitaire,
      quantite: quantite,
      dateLigne: date!,
    ));
    notifyListeners();
    return true;
  }
}

void main() {
  for (final cas in [
    (TypeProd.chair, 'Poulets de chair (kg)', '2,89', 2.89, 31790.0,
        '31\u00a0790'),
    (TypeProd.pondeuse, 'Poules réformées (kg)', '1,005', 1.005, 11055.0,
        '11\u00a0055'),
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
      await tester.pump();
      expect(find.text('Montant : ${cas.$6} Ar'), findsOneWidget);

      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      final ligne = etat.lignes.single;
      expect(ligne.quantite, cas.$4);
      expect(ligne.montant, closeTo(cas.$5, 0.001));
      expect(LigneCompta.fromMap(ligne.toMap()).quantite, cas.$4);
      expect(find.textContaining('${cas.$3} ×'), findsOneWidget);
      expect(etat.contexte.bilan.totalProduits, closeTo(cas.$5, 0.001));
    });
  }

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
