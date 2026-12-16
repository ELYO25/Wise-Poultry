// =====================================================================
// widgets.dart : palette de l'application, composants partagés et « signaux »
// de navigation entre onglets. La courbe est dessinée avec un
// CustomPainter : aucune dépendance de graphiques à maintenir.
// =====================================================================
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../ia/previsions.dart' show formaterNombre;

// ---------------------------------------------------------------------
// Palette : vert d'élevage en couleur principale, ambre (œuf) et bleu en
// accents, gris doux pour le reste. Chaque couleur a un rôle :
//   vert   -> actions, navigation, mesures ;
//   ambre  -> ponte, œufs, prévisions ;
//   bleu   -> informations et rappels ;
//   orange -> points d'attention ;  rouge -> alertes critiques.
// ---------------------------------------------------------------------
class Palette {
  // Principale
  static const Color vert = Color(0xFF1F7A63);
  static const Color vertFonce = Color(0xFF155E4B);
  static const Color vertPale = Color(0xFFE8F3EF);

  // Accents
  static const Color accent = Color(0xFFD9882B); // ambre
  static const Color accentPale = Color(0xFFFCF3E4);
  static const Color accentTexte = Color(0xFF9A5B11);
  static const Color bleu = Color(0xFF2F6FB7);
  static const Color bleuPale = Color(0xFFEAF1FA);
  static const Color bleuTexte = Color(0xFF1F4F87);
  static const Color info = bleu;

  // États
  static const Color succes = Color(0xFF2E9E6B);
  static const Color succesPale = Color(0xFFE7F5EE);
  static const Color succesBord = Color(0xFFBFE3D0);
  static const Color succesTexte = Color(0xFF1E7A50);
  static const Color jaune = Color(0xFFE07B39); // attention (orange doux)
  static const Color jauneTexte = Color(0xFFB8691C); // tracé des prévisions
  static const Color jauneBande = Color(0x33D9882B); // fourchette
  static const Color attentionFond = Color(0xFFFDF0E6);
  static const Color attentionTexte = Color(0xFFA8501A);
  static const Color critique = Color(0xFFD9483B);
  static const Color critiqueFond = Color(0xFFFCEBE9);
  static const Color critiqueTexte = Color(0xFFB3261E);

  // Neutres
  static const Color fond = Color(0xFFF6F7F5);
  static const Color encre = Color(0xFF1F2A37);
  static const Color discret = Color(0xFF6B7785);
  static const Color bord = Color(0xFFE3E7EA);
  static const Color bordChamp = Color(0xFFCBD2D9);

  /// Dégradé discret de la carte « Résumé du jour » (vert vers sarcelle).
  static const LinearGradient degradeMarque = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [vert, Color(0xFF2A8C86)],
  );

  /// Ombre portée sous les éléments de la couleur principale.
  static const Color ombreMarque = Color(0x2E1F7A63);

  static const List<BoxShadow> ombreCarte = [
    BoxShadow(
      color: Color(0x0F1F2A37),
      blurRadius: 14,
      offset: Offset(0, 4),
    ),
  ];
}

// ---------------------------------------------------------------------
// Signaux de navigation (évitent de passer des callbacks partout)
// ---------------------------------------------------------------------
/// Onglet affiché : 0 Accueil, 1 Lots, 2 Suivi, 3 Santé, 4 Assistant, 5 Comptabilité.
final ValueNotifier<int> ongletActif = ValueNotifier<int>(0);

/// Sous-onglet de Santé : 0 Calendrier, 1 Maladies, 2 Diagnostic.
final ValueNotifier<int> santeSousOnglet = ValueNotifier<int>(0);

/// Message à envoyer à l'assistant (posé par l'Accueil, lu par l'Assistant).
final ValueNotifier<String?> messagePourAssistant =
    ValueNotifier<String?>(null);

void allerA(int onglet) => ongletActif.value = onglet;

/// Ouvre l'onglet Santé sur un sous-onglet (voir [santeSousOnglet]).
void allerASante(int sousOnglet) {
  santeSousOnglet.value = sousOnglet;
  allerA(3);
}

/// Repère de la section « Bâtiments » de l'onglet Lots.
final GlobalKey cleBatiments = GlobalKey();

/// Ouvre l'onglet Lots et fait défiler jusqu'aux bâtiments.
void allerAuxBatiments() {
  allerA(1);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final cible = cleBatiments.currentContext;
    if (cible == null) return;
    Scrollable.ensureVisible(cible,
        duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  });
}

// ---------------------------------------------------------------------
// Utilitaires
// ---------------------------------------------------------------------
String jourCourt(DateTime d) => '${d.day}/${d.month}';

double? lireNombre(TextEditingController c) {
  final t = c.text
      .trim()
      .replaceAll(',', '.')
      .replaceAll('\u00A0', '')
      .replaceAll(' ', '');
  return t.isEmpty ? null : double.tryParse(t);
}

String libelleNiveau(NiveauAlerte n) => switch (n) {
      NiveauAlerte.critique => 'Critique',
      NiveauAlerte.attention => 'Attention',
      NiveauAlerte.info => 'À prévoir',
    };

// ---------------------------------------------------------------------
// Cartes et titres
// ---------------------------------------------------------------------
class Carte extends StatelessWidget {
  const Carte({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rayon = BorderRadius.circular(14);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: rayon,
        border: Border.all(color: Palette.bord),
        boxShadow: Palette.ombreCarte,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: rayon,
        child: InkWell(
          onTap: onTap,
          borderRadius: rayon,
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

class TitrePage extends StatelessWidget {
  const TitrePage(this.texte, {super.key, this.action});
  final String texte;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: Palette.encre,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      );
}

class TitreSection extends StatelessWidget {
  const TitreSection(this.texte, {super.key});
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          texte.toUpperCase(),
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: Palette.discret,
          ),
        ),
      );
}

class CarteKpi extends StatelessWidget {
  const CarteKpi({
    super.key,
    required this.titre,
    required this.valeur,
    this.detail,
    this.couleur = Palette.vert,
  });
  final String titre;
  final String valeur;
  final String? detail;

  /// Couleur de la pastille : distingue les indicateurs d'un coup d'œil.
  final Color couleur;

  @override
  Widget build(BuildContext context) => Carte(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: couleur,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    titre.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: Palette.discret,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              valeur,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: Palette.encre,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(
                detail!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Palette.discret,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      );
}

class EtatVide extends StatelessWidget {
  const EtatVide({
    super.key,
    required this.titre,
    required this.message,
    this.libelleBouton,
    this.onPressed,
  });

  final String titre;
  final String message;
  final String? libelleBouton;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Carte(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    gradient: Palette.degradeMarque,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Palette.ombreMarque,
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.egg_outlined,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  titre,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: Palette.encre,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Palette.discret,
                    height: 1.45,
                  ),
                ),
                if (libelleBouton != null) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: onPressed,
                    child: Text(libelleBouton!),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------
// Champ numérique
// ---------------------------------------------------------------------
class ChampNombre extends StatelessWidget {
  const ChampNombre({
    super.key,
    required this.controleur,
    required this.libelle,
    this.suffixe,
    this.aide,
    this.entier = false,
  });

  final TextEditingController controleur;
  final String libelle;
  final String? suffixe;
  final String? aide;
  final bool entier;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controleur,
        keyboardType: TextInputType.numberWithOptions(decimal: !entier),
        style: const TextStyle(
          color: Palette.encre,
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
        ),
        decoration: InputDecoration(
          labelText: libelle,
          suffixText: suffixe,
          helperText: aide,
          helperMaxLines: 2,
          isDense: true,
          filled: true,
          fillColor: Colors.white,
        ),
      );
}

// ---------------------------------------------------------------------
// Alertes
// ---------------------------------------------------------------------
class CarteAlerte extends StatelessWidget {
  const CarteAlerte({super.key, required this.alerte});
  final Alerte alerte;

  @override
  Widget build(BuildContext context) {
    final (fond, texte, accent) = switch (alerte.niveau) {
      NiveauAlerte.critique => (
          Palette.critiqueFond,
          Palette.critiqueTexte,
          Palette.critique,
        ),
      NiveauAlerte.attention => (
          Palette.attentionFond,
          Palette.attentionTexte,
          Palette.jaune,
        ),
      NiveauAlerte.info => (
          Palette.bleuPale,
          Palette.bleuTexte,
          Palette.bleu,
        ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.bord),
        boxShadow: Palette.ombreCarte,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: 76,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: fond,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    libelleNiveau(alerte.niveau).toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: texte,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  alerte.titre,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Palette.encre,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  alerte.detail,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: Palette.discret,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: texte,
                    side: BorderSide(color: fond, width: 1.5),
                    backgroundColor: fond,
                    minimumSize: const Size(0, 38),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: () => afficherAlerte(context, alerte),
                  child: const Text('Voir le conseil'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void afficherAlerte(BuildContext context, Alerte a) {
  final diagnostic = a.code.startsWith('mortalite') ||
      a.code.startsWith('ponte') ||
      a.code == 'poids_bas';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 14, 20, 24 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Palette.bord,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Text(
              libelleNiveau(a.niveau).toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: switch (a.niveau) {
                  NiveauAlerte.critique => Palette.critiqueTexte,
                  NiveauAlerte.attention => Palette.attentionTexte,
                  NiveauAlerte.info => Palette.bleuTexte,
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(
              a.titre,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: Palette.encre,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              a.detail,
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
                color: Palette.encre,
              ),
            ),
            if (a.action != null) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Palette.fond,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Palette.bord),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'CONSEIL',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: Palette.discret,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      a.action!,
                      style: const TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: Palette.encre,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (diagnostic) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    allerASante(2);
                  },
                  child: const Text('Lancer le diagnostic'),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------
// Courbe : mesuré (trait plein), prévu (pointillés) et fourchette
// ---------------------------------------------------------------------
class CourbeGraphique extends StatelessWidget {
  const CourbeGraphique({
    super.key,
    required this.serie,
    this.cible,
    this.unite = '',
    this.hauteur = 170,
    this.description = 'Courbe de prévision',
  });

  final List<PointSerie> serie;
  final double? cible;
  final String unite;
  final double hauteur;
  final String description;

  @override
  Widget build(BuildContext context) => Semantics(
        label: description,
        child: SizedBox(
          height: hauteur,
          width: double.infinity,
          child: CustomPaint(painter: _CourbePainter(serie, cible, unite)),
        ),
      );
}

class _CourbePainter extends CustomPainter {
  _CourbePainter(this.serie, this.cible, this.unite);
  final List<PointSerie> serie;
  final double? cible;
  final String unite;

  static const _style = TextStyle(fontSize: 11, color: Palette.discret);

  void _texte(Canvas canvas, String s, Offset o,
      {TextStyle style = _style, bool droite = false, bool centre = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = o.dx;
    if (droite) dx -= tp.width;
    if (centre) dx -= tp.width / 2;
    tp.paint(canvas, Offset(dx, o.dy));
  }

  void _pointilles(Canvas canvas, Path path, Paint paint,
      {double trait = 6, double vide = 4}) {
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + trait, m.length)), paint);
        d += trait + vide;
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (serie.length < 2) return;
    const gauche = 38.0, bas = 22.0, haut = 8.0, droite = 6.0;
    final zone =
        Rect.fromLTRB(gauche, haut, size.width - droite, size.height - bas);

    var lo = double.infinity;
    var hi = -double.infinity;
    for (final p in serie) {
      lo = math.min(lo, math.min(p.valeur, p.bas ?? p.valeur));
      hi = math.max(hi, math.max(p.valeur, p.haut ?? p.valeur));
    }
    if (cible != null) {
      lo = math.min(lo, cible!);
      hi = math.max(hi, cible!);
    }
    final marge = math.max((hi - lo) * 0.1, 1.0);
    lo -= marge;
    hi += marge;
    if (unite == '%') {
      hi = math.min(hi, 100);
      lo = math.max(lo, 0);
    }
    if (hi - lo < 1) hi = lo + 1;

    final t0 = serie.first.date.millisecondsSinceEpoch;
    final dt = math.max(serie.last.date.millisecondsSinceEpoch - t0, 1);
    double x(PointSerie p) =>
        zone.left + (p.date.millisecondsSinceEpoch - t0) / dt * zone.width;
    double y(double v) => zone.bottom - (v - lo) / (hi - lo) * zone.height;

    // Grille et graduations
    final grille = Paint()
      ..color = Palette.bord
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final v = lo + (hi - lo) * i / 3;
      final yy = y(v);
      canvas.drawLine(Offset(zone.left, yy), Offset(zone.right, yy), grille);
      _texte(canvas, formaterNombre(v, 0), Offset(zone.left - 6, yy - 7),
          droite: true);
    }

    // Cible
    if (cible != null) {
      final yc = y(cible!);
      final p = Path()
        ..moveTo(zone.left, yc)
        ..lineTo(zone.right, yc);
      _pointilles(
          canvas,
          p,
          Paint()
            ..color = Palette.bleu
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
      _texte(canvas, 'Cible ${formaterNombre(cible!, 0)} $unite'.trim(),
          Offset(zone.right, yc - 15),
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Palette.bleuTexte),
          droite: true);
    }

    final mesures = serie.where((p) => !p.prevu).toList();
    final prevus = serie.where((p) => p.prevu).toList();
    final ancre = mesures.isEmpty ? null : mesures.last;

    // Fourchette de la prévision
    if (ancre != null && prevus.isNotEmpty) {
      final bande = Path()..moveTo(x(ancre), y(ancre.valeur));
      for (final p in prevus) {
        bande.lineTo(x(p), y(p.haut ?? p.valeur));
      }
      for (final p in prevus.reversed) {
        bande.lineTo(x(p), y(p.bas ?? p.valeur));
      }
      bande.close();
      canvas.drawPath(bande, Paint()..color = Palette.jauneBande);
    }

    // Ligne « dernier suivi »
    if (ancre != null) {
      final v = Path()
        ..moveTo(x(ancre), zone.top)
        ..lineTo(x(ancre), zone.bottom);
      _pointilles(
          canvas,
          v,
          Paint()
            ..color = Palette.discret
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
          trait: 2,
          vide: 3);
    }

    // Mesuré
    if (mesures.length >= 2) {
      final m = Path()..moveTo(x(mesures.first), y(mesures.first.valeur));
      for (final p in mesures.skip(1)) {
        m.lineTo(x(p), y(p.valeur));
      }
      canvas.drawPath(
          m,
          Paint()
            ..color = Palette.vert
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round);
    }

    // Prévu
    if (ancre != null && prevus.isNotEmpty) {
      final pr = Path()..moveTo(x(ancre), y(ancre.valeur));
      for (final p in prevus) {
        pr.lineTo(x(p), y(p.valeur));
      }
      _pointilles(
          canvas,
          pr,
          Paint()
            ..color = Palette.jauneTexte
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5);
    }

    if (ancre != null) {
      canvas.drawCircle(
          Offset(x(ancre), y(ancre.valeur)), 5, Paint()..color = Palette.vert);
    }

    // Dates
    final yDate = size.height - bas + 5;
    _texte(canvas, jourCourt(serie.first.date), Offset(zone.left, yDate));
    _texte(canvas, jourCourt(serie.last.date), Offset(zone.right, yDate),
        droite: true);
    if (ancre != null && prevus.isNotEmpty && mesures.length > 2) {
      _texte(canvas, 'dernier suivi', Offset(x(ancre), yDate), centre: true);
    }
  }

  @override
  bool shouldRepaint(covariant _CourbePainter old) => true;
}
