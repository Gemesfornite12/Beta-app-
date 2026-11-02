/// Conservative local intent detection for credential-backed workflows.
///
/// This classifier never performs a network request. It only routes clear
/// credential requests away from the normal model chat so secrets are not
/// accidentally included in a prompt.
class CredentialApiIntent {
  static bool matches(String input) {
    final text = _normalize(input);
    if (text.isEmpty) return false;
    const phrases = [
      // Spanish
      'usa mi api',
      'utiliza mi api',
      'usar mi api',
      'utilizar mi api',
      'consulta mis datos',
      'consultar mis datos',
      'entra a mi cuenta',
      'accede a mi cuenta',
      'conecta con mi api',
      'consulta mi api',
      'usa mi credencial',
      'utiliza mi credencial',
      'usar mi credencial',
      'consulta mi cuenta',
      // English
      'use my api',
      'use the api',
      'call my api',
      'query my data',
      'retrieve my data',
      'access my account',
      'connect to my api',
      'use my credential',
      // Portuguese
      'use minha api',
      'utilize minha api',
      'consulte meus dados',
      'consultar meus dados',
      'acesse minha conta',
      'acessar minha conta',
      'use minha credencial',
      // French
      'utilise mon api',
      'utiliser mon api',
      'consulte mes donnees',
      'consulter mes donnees',
      'accede a mon compte',
      'acceder a mon compte',
      'utilise mon identifiant',
      // German
      'nutze meine api',
      'verwende meine api',
      'frage meine daten ab',
      'greife auf mein konto zu',
      'verwende meine zugangsdaten',
      // Italian
      'usa la mia api',
      'utilizza la mia api',
      'consulta i miei dati',
      'accedi al mio account',
      'usa le mie credenziali',
    ];
    return phrases.any(text.contains);
  }

  /// Detects password-based website/account access requests separately.
  /// These are not API requests and are not sent to the AI model.
  static bool matchesPasswordAccess(String input) {
    final text = _normalize(input);
    if (text.isEmpty) return false;
    const phrases = [
      // Spanish
      'usa mi contrasena para entrar',
      'utiliza mi contrasena para entrar',
      'entra con mi contrasena',
      'inicia sesion con mi contrasena',
      'accede con mi contrasena',
      'usa mi password para entrar',
      // English
      'use my password to log in',
      'use my password to login',
      'sign in with my password',
      'log in with my password',
      'access my account with my password',
      // Portuguese
      'use minha senha para entrar',
      'entre com minha senha',
      'faca login com minha senha',
      // French
      'utilise mon mot de passe pour me connecter',
      'connecte-toi avec mon mot de passe',
      // German
      'melde dich mit meinem passwort an',
      'mit meinem passwort anmelden',
      // Italian
      'usa la mia password per accedere',
      'accedi con la mia password',
    ];
    return phrases.any(text.contains);
  }

  static String _normalize(String input) => input
      .toLowerCase()
      .trim()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .replaceAll('à', 'a')
      .replaceAll('è', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('ç', 'c')
      .replaceAll('ã', 'a')
      .replaceAll('õ', 'o')
      .replaceAll('ñ', 'n')
      .replaceAll('ä', 'a')
      .replaceAll('ö', 'o')
      .replaceAll('ß', 'ss');
}
