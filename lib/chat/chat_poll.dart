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
        normalizedOptions.any((option) => option.isEmpty)) {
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
                enabled: enabled && !poll.isClosed && (!hasVoted || !poll.enforceUniqueVote),
                onVote: onVote,
              ),
            ),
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
    final ratio = poll.voteRatioFor(option).clamp(0.0, 1.0);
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
