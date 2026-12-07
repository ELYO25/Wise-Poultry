// =====================================================================
// langage.dart : briques de compréhension du texte, 100 % hors ligne.
//
//  - racine()        : ramène un mot à sa racine (« toussent », « tousse »
//                      et « toux » se rejoignent grâce aux synonymes) ;
//  - Synonymes       : regroupe les mots français et malgaches d'un même
//                      concept (« provende », « sakafo » -> aliment) ;
//  - distanceBornee(): distance d'édition, pour tolérer les fautes de
//                      frappe (« vacin » -> « vaccin ») ;
//  - Lexique         : retrouve le mot connu le plus proche d'un mot saisi.
//
// Utilisé par assistant.dart (intentions, saisie) et alertes.dart
// (diagnostic par symptômes). Aucune dépendance, aucun état partagé
// en dehors de caches bornés.
// =====================================================================
import 'previsions.dart' show motsDe;

bool _chiffre(int c) => c >= 0x30 && c <= 0x39;

const List<String> _suffixes = [
  'issements',
  'issement',
  'ations',
  'ation',
  'ements',
  'ement',
  'issent',
  'aient',
  'eront',
  'erons',
  'ions',
  'ant',
  'ent',
  'ies',
  'ie',
  'ee',
  'er',
  'ez',
  'es',
  'e',
];

final Map<String, String> _cacheRacines = {};

/// Racine approximative d'un mot déjà normalisé (minuscules, sans accent).
/// Volontairement simple : elle doit seulement être la même pour les
/// variantes d'un mot (pluriel, féminin, conjugaison courante).
String racine(String mot) {
  if (mot.length <= 3 || _chiffre(mot.codeUnitAt(0))) return mot;
  final connu = _cacheRacines[mot];
  if (connu != null) return connu;

  var s = mot;
  if (s.length > 4) {
    if (s.endsWith('aux')) {
      s = '${s.substring(0, s.length - 3)}al';
    } else if (s.endsWith('s') || s.endsWith('x')) {
      s = s.substring(0, s.length - 1);
    }
  }
  for (var tour = 0; tour < 3; tour++) {
    var change = false;
    for (final suf in _suffixes) {
      if (s.length - suf.length >= 3 && s.endsWith(suf)) {
        s = s.substring(0, s.length - suf.length);
        change = true;
        break;
      }
    }
    if (!change) break;
  }
  if (_cacheRacines.length < 4000) _cacheRacines[mot] = s;
  return s;
}

/// Distance d'édition (insertion, suppression, substitution, inversion de
/// deux lettres voisines), abandonnée dès qu'elle dépasse [max].
/// Renvoie max + 1 quand les mots sont trop différents.
int distanceBornee(String a, String b, int max) {
  final la = a.length, lb = b.length;
  if ((la - lb).abs() > max) return max + 1;
  if (a == b) return 0;
  var avant = List<int>.filled(lb + 1, 0);
  var prec = List<int>.generate(lb + 1, (j) => j);
  var cour = List<int>.filled(lb + 1, 0);
  for (var i = 1; i <= la; i++) {
    cour[0] = i;
    var mini = cour[0];
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= lb; j++) {
      final cb = b.codeUnitAt(j - 1);
      var v = prec[j - 1] + (ca == cb ? 0 : 1);
      if (prec[j] + 1 < v) v = prec[j] + 1;
      if (cour[j - 1] + 1 < v) v = cour[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          ca == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == cb &&
          avant[j - 2] + 1 < v) {
        v = avant[j - 2] + 1;
      }
      cour[j] = v;
      if (v < mini) mini = v;
    }
    if (mini > max) return max + 1;
    final t = avant;
    avant = prec;
    prec = cour;
    cour = t;
  }
  return prec[lb];
}

/// Table de synonymes : chaque groupe « concept: mots » associe la racine
/// de chacun de ses mots au concept.
class Synonymes {
  Synonymes(Map<String, String> groupes) {
    groupes.forEach((concept, mots) {
      _table[racine(concept)] = concept;
      for (final m in motsDe(mots)) {
        _table[racine(m)] = concept;
      }
    });
  }

  final Map<String, String> _table = {};

  Iterable<String> get racines => _table.keys;

  /// Concept d'une racine, ou null si elle n'est dans aucun groupe.
  String? operator [](String r) => _table[r];
}

/// Vocabulaire connu, avec recherche approchée pour les fautes de frappe.
class Lexique {
  Lexique(Iterable<String> mots) {
    for (final m in mots) {
      if (m.isEmpty) continue;
      _mots.add(m);
      (_parInitiale[m.codeUnitAt(0)] ??= []).add(m);
    }
  }

  final Set<String> _mots = {};
  final Map<int, List<String>> _parInitiale = {};
  final Map<String, String?> _cache = {};

  bool contient(String m) => _mots.contains(m);

  /// Mot connu le plus proche de [m] (même initiale, une faute pour les
  /// mots de 5 à 7 lettres, deux à partir de 8), ou null.
  String? proche(String m) {
    if (_mots.contains(m)) return m;
    if (m.length < 5 || _chiffre(m.codeUnitAt(0))) return null;
    if (_cache.containsKey(m)) return _cache[m];

    final max = m.length >= 8 ? 2 : 1;
    String? meilleur;
    var dMin = max + 1;
    for (final v in _parInitiale[m.codeUnitAt(0)] ?? const <String>[]) {
      if (v.length < 4) continue;
      final d = distanceBornee(m, v, dMin - 1);
      if (d < dMin) {
        dMin = d;
        meilleur = v;
        if (d == 1) break;
      }
    }
    if (_cache.length < 2000) _cache[m] = meilleur;
    return meilleur;
  }
}
