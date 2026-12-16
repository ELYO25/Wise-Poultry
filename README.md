# Akoho Assistant

Assistant d'élevage avicole 100 % hors ligne (poulets de chair et pondeuses) :
suivi quotidien, alertes, prévisions, calendrier de vaccination, comptabilité
et assistant conversationnel en français et en malgache.

Dans l'onglet « Compta », choisissez « Poulets de chair (kg) », « Pondeuses
(kg) » ou « Poules réformées (kg) » pour saisir le prix par kilogramme, le
poids total vendu (grammes compris) et le nombre de volailles. Par exemple,
2,89 kg à 11 000 Ar/kg donnent 31 790 Ar. Le nombre vendu est conservé dans la
comptabilité et déduit de l'effectif disponible du lot. Les ventes à l'unité
restent possibles.

## Organisation

- `lib/data/` : modèles, base SQLite locale, état de l'application.
- `lib/ia/` : moteurs « intelligents », en Dart pur, sans réseau ni modèle à
  télécharger :
  - `assistant.dart` : comprend les messages (intentions, saisie en langage
    naturel comme « 230 œufs, 2 morts, 52 kg d'aliment ») ;
  - `alertes.dart` : règles et détection d'anomalies, diagnostic par symptômes ;
  - `previsions.dart` : ponte, besoins en aliment et en eau, marge, réforme ;
  - `langage.dart` : racines des mots, synonymes, tolérance aux fautes de frappe.
- `lib/ui/` : écrans. Les couleurs sont définies une seule fois, dans la classe
  `Palette` de `lib/ui/widgets.dart`.
- `assets/references.json` : normes hebdomadaires, vaccins et fiches maladies
  tirés des guides d'élevage.

Les valeurs réglables des moteurs sont regroupées dans des classes dédiées :
`SeuilsAlertes`, `ReglagesDiagnostic`, `ReglagesPonte`, `ReglagesAssistant`.

## Commandes

```powershell
flutter pub get
flutter run
flutter test
```

`flutter test` vérifie notamment la compréhension des messages, le diagnostic,
les prévisions, les alertes et la comptabilité.
