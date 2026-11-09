class SaraProviderPendingAction {
  const SaraProviderPendingAction({
    required this.provider,
    required this.action,
    required this.details,
    required this.approvalId,
    required this.idempotencyKey,
    required this.expiresAt,
  });

  final String provider;
  final String action;
  final Map<String, dynamic> details;
  final String approvalId;
  final String idempotencyKey;
  final String expiresAt;

  bool get isSupported =>
      (provider == 'github' && action == 'create_repository') ||
      (provider == 'slack' && action == 'send_message');

  factory SaraProviderPendingAction.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    return SaraProviderPendingAction(
      provider: json['provider'] is String ? json['provider'] as String : '',
      action: json['action'] is String ? json['action'] as String : '',
      details: rawDetails is Map
          ? Map<String, dynamic>.from(rawDetails)
          : const <String, dynamic>{},
      approvalId: json['approval_id'] is String ? json['approval_id'] as String : '',
      idempotencyKey: json['idempotency_key'] is String
          ? json['idempotency_key'] as String
          : '',
      expiresAt: json['expires_at'] is String ? json['expires_at'] as String : '',
    );
  }

  Map<String, dynamic> toExecuteJson() => {
        'provider': provider,
        'details': details,
        'approval_id': approvalId,
        'idempotency_key': idempotencyKey,
      };
}
