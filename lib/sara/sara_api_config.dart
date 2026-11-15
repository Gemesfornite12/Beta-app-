/// Canonical Sara API endpoint configuration shared by all Sara features.
class SaraApiConfig {
  SaraApiConfig._();

  static const String stagingUrl =
      'https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev';
  static const String productionUrl =
      'https://ai-agent-ultimate.gonzalez24029.workers.dev';

  static const String configuredBaseUrl = String.fromEnvironment(
    'SARA_API_BASE_URL',
    defaultValue: stagingUrl,
  );

  static Uri get configuredBaseUri => Uri.parse(configuredBaseUrl);

  /// Only the two first-party HTTPS Worker hosts are allowed.
  static bool isAllowedWorkerUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      (uri.port == 443) &&
      (uri.host == Uri.parse(stagingUrl).host ||
          uri.host == Uri.parse(productionUrl).host);
}
