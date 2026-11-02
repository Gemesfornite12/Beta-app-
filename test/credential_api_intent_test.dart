import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/credential_api_intent.dart';

void main() {
  test('matches explicit credential API requests', () {
    expect(CredentialApiIntent.matches('Sara, consulta mis datos'), isTrue);
    expect(CredentialApiIntent.matches('Utiliza mi API para consultar'), isTrue);
    expect(CredentialApiIntent.matches('Entra a mi cuenta'), isTrue);
  });

  test('recognizes password login requests across supported languages', () {
    expect(CredentialApiIntent.matchesPasswordAccess('Entra con mi contraseña'), isTrue);
    expect(CredentialApiIntent.matchesPasswordAccess('Use my password to log in'), isTrue);
    expect(CredentialApiIntent.matchesPasswordAccess('Use minha senha para entrar'), isTrue);
    expect(CredentialApiIntent.matchesPasswordAccess('Utilise mon mot de passe pour me connecter'), isTrue);
    expect(CredentialApiIntent.matchesPasswordAccess('Melde dich mit meinem Passwort an'), isTrue);
    expect(CredentialApiIntent.matchesPasswordAccess('Usa la mia password per accedere'), isTrue);
  });

  test('does not route ordinary conversation to credential workflows', () {
    expect(CredentialApiIntent.matches('Hola Sara, ¿cómo estás?'), isFalse);
    expect(CredentialApiIntent.matches('Explícame qué es una API'), isFalse);
    expect(CredentialApiIntent.matches(''), isFalse);
    expect(CredentialApiIntent.matchesPasswordAccess('Hola Sara, ¿cómo estás?'), isFalse);
  });
}
