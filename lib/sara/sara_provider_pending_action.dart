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

  bool get isSupported {
    if (provider == 'github') {
      return const {
        'create_repository',
        'create_branch',
        'create_issue',
        'create_pull_request',
        'write_file',
        'comment_issue',
        'update_issue',
        'update_pull_request',
        'merge_pull_request',
        'create_release',
        'workflow_dispatch',
        'create_review',
      }.contains(action);
    }
    if (provider == 'slack') {
      return const {
        'send_message',
        'thread_reply',
        'reaction_add',
        'reaction_remove',
        'pin_message',
        'unpin_message',
      }.contains(action);
    }
    return provider == 'custom_api' &&
        details['connector_id'] is String &&
        const {'POST', 'PUT', 'PATCH', 'DELETE'}
            .contains(details['method']);
  }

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
