// =====================================================================
// main.dart : initialisation, thème (palette de ui/widgets.dart),
// navigation à 6 onglets.
// Accueil · Lots · Suivi · Santé · Assistant · Comptabilité.
// Tout fonctionne hors ligne : SQLite + moteurs de lib/ia/.
// =====================================================================
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'ia/alertes.dart';
import 'ia/previsions.dart';
import 'ui/accueil_page.dart';
import 'ui/assistant_page.dart';
import 'ui/elevages_page.dart';
import 'ui/finances_page.dart';
import 'ui/sante_page.dart';
import 'ui/suivi_page.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr');

  final state = AppState(
    moteurAlertes: calculerAlertes,
    moteurPrevisions: calculerPrevisions,
  );
  await state.init(); // ouvre SQLite et importe assets/references.json

  runApp(ChangeNotifierProvider.value(value: state, child: const AkohoApp()));
}

class AkohoApp extends StatelessWidget {
  const AkohoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Palette.vert,
      primary: Palette.vert,
      secondary: Palette.accent,
      tertiary: Palette.bleu,
      error: Palette.critiqueTexte,
      surface: Colors.white,
    );

    return MaterialApp(
      title: 'Akoho Assistant',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: Palette.fond,
        appBarTheme: const AppBarTheme(
          backgroundColor: Palette.fond,
          foregroundColor: Palette.encre,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          titleTextStyle: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: Palette.encre,
            letterSpacing: -0.2,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: Palette.vert,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              letterSpacing: 0.2,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: Palette.vert,
            side: const BorderSide(color: Palette.bord, width: 1.2),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: Palette.vert,
            textStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          labelStyle: const TextStyle(color: Palette.discret, fontSize: 14),
          hintStyle: const TextStyle(color: Palette.discret, fontSize: 14),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Palette.bordChamp),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Palette.vert, width: 1.6),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Palette.bordChamp),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: Palette.bord,
          thickness: 1,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: Palette.encre,
          contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      home: const CoquePrincipale(),
    );
  }
}

class CoquePrincipale extends StatelessWidget {
  const CoquePrincipale({super.key});

  // Une page par onglet (IndexedStack conserve l'état de chacune).
  static const List<Widget> _pages = [
    AccueilPage(),
    ElevagesPage(),
    SuiviPage(),
    SantePage(),
    AssistantPage(),
    FinancesPage(),
  ];

  @override
  Widget build(BuildContext context) {
    // Affiche les erreurs métier (ex. « Bâtiment déjà occupé ») dans un SnackBar.
    final erreur = context.select<AppState, String?>((s) => s.erreur);
    if (erreur != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(erreur)));
        context.read<AppState>().effacerErreur();
      });
    }

    return ValueListenableBuilder<int>(
      valueListenable: ongletActif,
      builder: (context, onglet, _) => Scaffold(
        body: SafeArea(child: IndexedStack(index: onglet, children: _pages)),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Palette.bord)),
            boxShadow: [
              BoxShadow(
                color: Color(0x0D1F2A37),
                blurRadius: 16,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: NavigationBarTheme(
            data: NavigationBarThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              indicatorColor: Palette.vertPale,
              height: 68,
              labelTextStyle: WidgetStateProperty.resolveWith((states) {
                final actif = states.contains(WidgetState.selected);
                return TextStyle(
                  fontSize: 11.5,
                  fontWeight: actif ? FontWeight.w700 : FontWeight.w600,
                  color: actif ? Palette.vert : Palette.discret,
                );
              }),
              iconTheme: WidgetStateProperty.resolveWith((states) {
                final actif = states.contains(WidgetState.selected);
                return IconThemeData(
                  size: 22,
                  color: actif ? Palette.vert : Palette.discret,
                );
              }),
            ),
            child: NavigationBar(
              selectedIndex: onglet,
              onDestinationSelected: (i) => ongletActif.value = i,
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Accueil'),
                NavigationDestination(
                    icon: Icon(Icons.layers_outlined),
                    selectedIcon: Icon(Icons.layers_rounded),
                    label: 'Lots'),
                NavigationDestination(
                    icon: Icon(Icons.add_box_outlined),
                    selectedIcon: Icon(Icons.add_box_rounded),
                    label: 'Suivi'),
                NavigationDestination(
                    icon: Icon(Icons.monitor_heart_outlined),
                    selectedIcon: Icon(Icons.monitor_heart_rounded),
                    label: 'Santé'),
                NavigationDestination(
                    icon: Icon(Icons.chat_bubble_outline_rounded),
                    selectedIcon: Icon(Icons.chat_bubble_rounded),
                    label: 'Assistant'),
                NavigationDestination(
                    icon: Icon(Icons.account_balance_wallet_outlined),
                    selectedIcon: Icon(Icons.account_balance_wallet),
                    label: 'Compta'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
