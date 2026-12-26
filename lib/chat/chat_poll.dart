import 'package:flutter/material.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';

/// Validated input for a Stream Chat poll.
class ChatPollDraft {
  const ChatPollDraft._({required this.question, required this.options});

  final String question;
  final List<String> options;

  static ChatPollDraft validate({
    required String question,
    required List<String> options,
  }) {
    final normalizedQuestion = question.trim();
    final normalizedOptions = options.map((option) => option.trim()).toList(growable: false);
    if (normalizedQuestion.isEmpty || normalizedQuestion.length > 80) {
      throw ArgumentError('La pregunta debe tener entre 1 y 80 caracteres.');
    }
    if (normalizedOptions.length < 2 || normalizedOptions.length > 10 ||
        normalizedOptions.any((option) => option.isEmpty || option.length > 80)) {
      throw ArgumentError('La encuesta necesita entre 2 y 10 opciones no vacías.');
    }
    final unique = normalizedOptions.map((option) => option.toLowerCase()).toSet();
    if (unique.length != normalizedOptions.length) {
      throw ArgumentError('Las opciones de la encuesta no pueden repetirse.');
    }
    return ChatPollDraft._(
      question: normalizedQuestion,
      options: normalizedOptions,
    );
  }

  Poll toStreamPoll() => Poll(
        name: question,
        options: options.map((option) => PollOption(text: option)).toList(growable: false),
        enforceUniqueVote: true,
        maxVotesAllowed: 1,
        votingVisibility: VotingVisibility.public,
      );
}


/// Converts a Stream poll into the separate Firebase RTDB poll record.
/// Votes are deliberately stored under votes/{uid}, never inside this record.
Map<String, Object?> chatPollRtdbPayload({
  required Poll poll,
  required String messageId,
  required String createdBy,
  required int createdAt,
}) {
  if (poll.id.trim().isEmpty ||
      messageId.trim().isEmpty ||
      createdBy.trim().isEmpty ||
      createdAt <= 0) {
    throw ArgumentError('Los datos de la encuesta no son válidos.');
  }
  final options = <String, String>{};
  for (final option in poll.options) {
    final id = option.id;
    if (id == null || id.trim().isEmpty || option.text.trim().isEmpty ||
        options.containsKey(id)) {
      throw ArgumentError('La encuesta no tiene identificadores de opción estables.');
    }
    options[id] = option.text.trim();
  }
  if (options.length < 2 || options.length > 10) {
    throw ArgumentError('La encuesta debe tener entre 2 y 10 opciones.');
  }
  return {
    'pollId': poll.id,
    'messageId': messageId,
    'createdBy': createdBy,
    'question': poll.name,
    'createdAt': createdAt,
    'options': options,
  };
}

Map<String, Object?> chatPollVoteRtdbPayload({
  required String optionId,
  required int votedAt,
}) {
  if (optionId.trim().isEmpty || votedAt <= 0) {
    throw ArgumentError('El voto de la encuesta no es válido.');
  }
  return {'optionId': optionId, 'votedAt': votedAt};
}

/// Rebuilds a native Stream poll model from the durable RTDB mirror.
/// Vote totals are reconstructed from votes/{uid}; no voter identities are
/// exposed in the message model.
Poll? chatPollFromRtdbPayload(Object? value) {
  if (value is! Map) return null;
  try {
    final data = Map<Object?, Object?>.from(value);
    final pollId = data['pollId'];
    final messageId = data['messageId'];
    final createdBy = data['createdBy'];
    final question = data['question'];
    final createdAt = data['createdAt'];
    final rawOptions = data['options'];
    if (pollId is! String || pollId.trim().isEmpty ||
        messageId is! String || messageId.trim().isEmpty ||
        createdBy is! String || createdBy.trim().isEmpty ||
        question is! String || question.trim().isEmpty ||
        createdAt is! num || createdAt <= 0 || rawOptions is! Map) {
      return null;
    }
    final options = <PollOption>[];
    for (final entry in rawOptions.entries) {
      if (entry.key is! String || (entry.key as String).trim().isEmpty ||
          entry.value is! String || (entry.value as String).trim().isEmpty) {
        return null;
      }
      options.add(PollOption(id: entry.key as String, text: (entry.value as String).trim()));
    }
    if (options.length < 2 || options.length > 10) return null;

    final voteCounts = <String, int>{for (final option in options) option.id!: 0};
    final rawVotes = data['votes'];
    if (rawVotes is Map) {
      for (final vote in rawVotes.values) {
        if (vote is! Map) continue;
        final optionId = vote['optionId'];
        if (optionId is String && voteCounts.containsKey(optionId)) {
          voteCounts[optionId] = voteCounts[optionId]! + 1;
        }
      }
    }
    final voteCount = voteCounts.values.fold<int>(0, (sum, count) => sum + count);
    final created = DateTime.fromMillisecondsSinceEpoch(createdAt.toInt());
    return Poll(
      id: pollId,
      name: question.trim(),
      options: options,
      votingVisibility: VotingVisibility.public,
      enforceUniqueVote: true,
      maxVotesAllowed: 1,
      createdAt: created,
      updatedAt: created,
      createdById: createdBy,
      voteCountsByOption: voteCounts,
      voteCount: voteCount,
      extraData: const {'omni_rtdb_fallback': true},
    );
  } catch (_) {
    return null;
  }
}

Poll? parseChatPoll(Object? value) {
  if (value is! Map) return null;
  try {
    return Poll.fromJson(Map<String, dynamic>.from(value));
  } catch (_) {
    return null;
  }
}

/// Opens a validated poll composer for the current channel.
Future<ChatPollDraft?> showChatPollComposer(BuildContext context) async {
  final question = TextEditingController();
  final options = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];
  String? error;
  final result = await showDialog<ChatPollDraft>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Crear encuesta'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: question,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Pregunta'),
              ),
              const SizedBox(height: 8),
              for (var index = 0; index < options.length; index++)
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: options[index],
                      maxLength: 80,
                      decoration: InputDecoration(labelText: 'Opción ${index + 1}', counterText: ''),
                    ),
                  ),
                  if (options.length > 2)
                    IconButton(
                      tooltip: 'Quitar opción',
                      onPressed: () => setDialogState(() => options.removeAt(index).dispose()),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ]),
              if (options.length < 10)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setDialogState(() => options.add(TextEditingController())),
                    icon: const Icon(Icons.add),
                    label: const Text('Añadir opción'),
                  ),
                ),
              if (error != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              try {
                Navigator.pop(
                  dialogContext,
                  ChatPollDraft.validate(
                    question: question.text,
                    options: options.map((option) => option.text).toList(),
                  ),
                );
              } catch (exception) {
                setDialogState(() => error = exception.toString().replaceFirst('ArgumentError: ', ''));
              }
            },
            child: const Text('Crear encuesta'),
          ),
        ],
      ),
    ),
  );
  question.dispose();
  for (final option in options) {
    option.dispose();
  }
  return result;
}

/// Renders the current Stream poll state. The parent supplies a vote callback
/// so membership and channel authorization remain enforced by Stream.
class ChatPollMessage extends StatelessWidget {
  const ChatPollMessage({
    super.key,
    required this.poll,
    required this.onVote,
    this.enabled = true,
  });

  final Poll poll;
  final Future<void> Function(PollOption option) onVote;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasVoted = poll.ownVotes.isNotEmpty;
    final isRtdbFallback = poll.extraData['omni_rtdb_fallback'] == true;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.poll_outlined, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(poll.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
            if (poll.isClosed) const Chip(label: Text('Cerrada')),
          ]),
          if ((poll.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(poll.description!),
          ],
          const SizedBox(height: 10),
          for (final option in poll.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PollOptionTile(
                poll: poll,
                option: option,
                enabled: enabled && !isRtdbFallback && !poll.isClosed && (!hasVoted || !poll.enforceUniqueVote),
                onVote: onVote,
              ),
            ),
          if (isRtdbFallback)
            Text('Vista de respaldo: conecta Stream para votar.', style: theme.textTheme.labelSmall),
          Text(
            '${poll.voteCount} votos',
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _PollOptionTile extends StatelessWidget {
  const _PollOptionTile({
    required this.poll,
    required this.option,
    required this.enabled,
    required this.onVote,
  });

  final Poll poll;
  final PollOption option;
  final bool enabled;
  final Future<void> Function(PollOption option) onVote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = poll.voteCountFor(option);
    final ratio = poll.voteRatioFor(option).clamp(0.0, 1.0).toDouble();
    final selected = poll.hasCurrentUserVotedFor(option);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => onVote(option) : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(option.text)),
                if (selected) Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('$count'),
              ]),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: ratio),
            ],
          ),
        ),
      ),
    );
  }
}
