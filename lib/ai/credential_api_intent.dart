/// Conservative local intent detection for credential-backed API planning.
///
/// This classifier never performs a network request. It only routes clearly
/// phrased requests to the review-only planner UI.
class CredentialApiIntent {
  static bool matches(String input) {
    final text = input.toLowerCase().trim();
    if (text.isEmpty) return false;
    const phrases = [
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
    ];
    return phrases.any(text.contains);
  }
}
