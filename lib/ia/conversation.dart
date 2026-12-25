// =====================================================================
// conversation.dart : discussion courante (hors ligne), en français et en
// malgache. Les messages sont déjà normalisés (minuscules, sans accent).
// =====================================================================
import 'assistant.dart';

const _suites = ['Comment va mon lot ?', 'Quelles alertes ?'];

ReponseAssistant _r(String texte, [String intention = 'discussion']) =>
    ReponseAssistant(texte, suggestions: _suites, intention: intention);

/// Messages de détresse : à traiter avant tout le reste.
final _detresse = RegExp(
    r'\b(me suicider|suicide|envie de mourir|je veux mourir|en finir avec (la|ma) vie|te ho faty|hamono tena)\b');

ReponseAssistant? repondreDetresse(String texte) => _detresse.hasMatch(texte)
    ? _r(
        'Je suis vraiment désolé que vous traversiez cela. Votre vie compte plus que l\'élevage. Ne restez pas seul : parlez-en maintenant à un proche ou à une personne de confiance, et allez au centre de santé ou à l\'hôpital le plus proche. Si vous êtes en danger immédiat, demandez à quelqu\'un de rester avec vous.',
        'soutien')
    : null;

/// Bavardage : le message entier doit correspondre, pour ne jamais
/// détourner une question sur le lot.
final List<(RegExp, List<String>)> _bavardages = [
  (
    RegExp(
        r'^((bonjour|bonsoir|salut|coucou) )?(comment (ca va|vas tu|allez vous|tu vas)|ca va|tu vas bien|vous allez bien)( toi| bien)?$'),
    [
      'Je vais bien, merci ! Et vous, comment se passe la journée au poulailler ?',
      'Très bien, merci de demander. Et de votre côté, tout se passe bien avec les volailles ?',
    ]
  ),
  (
    RegExp(r'^(manao ahoana|inona no vaovao|salama tsara ve)( ianao| e)?$'),
    ['Salama tsara aho, misaotra ! Ary ianao, ahoana ny akoho androany ?']
  ),
  (
    RegExp(
        r'^(oui )?(ca va( tres)? bien|je vais bien|tres bien|tout va bien|salama tsara)( merci)?( et toi| et vous)?$'),
    [
      'Ça fait plaisir ! Voulez-vous noter le relevé du jour ou faire le point sur le lot ?'
    ]
  ),
  (
    RegExp(
        r'^(qui es tu|tu es qui|qui etes vous|comment tu t appelles|tu t appelles comment|tu es un (robot|humain)|iza ianao|iza moa ianao)$'),
    [
      'Je suis Akoho Assistant, un programme (pas un humain) qui fonctionne sans Internet. Je vous aide à suivre vos volailles, et on peut aussi échanger quelques mots.'
    ]
  ),
  (
    RegExp(
        r'^(au revoir|a bientot|a demain|a plus( tard)?|bonne (nuit|journee|soiree)|bye|veloma( e)?)$'),
    [
      'À bientôt ! Bon courage pour l\'élevage.',
      'Au revoir, prenez soin de vous et de vos volailles.',
    ]
  ),
  (
    RegExp(
        r'^(bravo|super|genial|excellent|parfait|tu es (super|genial|fort|utile)|bon travail|tsara be)( merci)?$'),
    ['Merci, c\'est gentil ! Je suis là quand vous voulez.']
  ),
  (
    RegExp(
        r'^(raconte( moi)? une (blague|histoire)|fais moi rire|on peut (discuter|parler)|parle( moi)?|discutons)$'),
    [
      'Avec plaisir de discuter, même si je reste surtout doué pour l\'élevage. Comment s\'est passée votre journée ?'
    ]
  ),
];

ReponseAssistant? repondreBavardage(String texte, int tour) {
  for (final (motif, reponses) in _bavardages) {
    if (motif.hasMatch(texte)) return _r(reponses[tour % reponses.length]);
  }
  return null;
}

/// Ressenti exprimé par l'éleveur : phrase de soutien, ou null.
String? empathie(String texte) {
  if (RegExp(r'\b(pas|plus) (inquiet|triste|fatigue|stresse)').hasMatch(texte)) {
    return null;
  }
  if (RegExp(r'\b(inquiete?|peur|stresse|angoisse|manahy|matahotra)\b')
      .hasMatch(texte)) {
    return 'Je comprends votre inquiétude, regardons cela ensemble.';
  }
  if (RegExp(
          r'\b(triste|decourage|j en ai marre|desespere|kivy|malahelo)\b')
      .hasMatch(texte)) {
    return 'Je suis désolé, c\'est dur quand l\'élevage ne va pas comme on veut.';
  }
  if (RegExp(r'\b(fatiguee?|epuisee?|vizaka|reraka)\b').hasMatch(texte)) {
    return 'L\'élevage demande beaucoup d\'énergie, pensez aussi à vous reposer.';
  }
  return null;
}
