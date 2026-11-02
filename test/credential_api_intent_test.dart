import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/credential_api_intent.dart';

void main() {
  test('matches explicit credential API requests', () {
    expect(CredentialApiIntent.matches('Sara, consulta mis datos'), isTrue);
    expect(CredentialApiIntent.matches('Utiliza mi API para consultar'), isTrue);
    expect(CredentialApiIntent.matches('Entra a mi cuenta'), isTrue);
  });

  test('does not route ordinary conversation to the credential planner', () {
    expect(CredentialApiIntent.matches('Hola Sara, ¿cómo estás?'), isFalse);
    expect(CredentialApiIntent.matches('Explícame qué es una API'), isFalse);
    expect(CredentialApiIntent.matches(''), isFalse);
  });
}
