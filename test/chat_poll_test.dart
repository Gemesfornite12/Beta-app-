import 'package:flutter_test/flutter_test.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'package:omnistudio_flutter_prototype/chat/chat_poll.dart';

void main() {
  group('ChatPollDraft', () {
    test('trims the question and options before creating a poll', () {
      final draft = ChatPollDraft.validate(
        question: '  ¿Qué día hacemos la reunión?  ',
        options: ['  Lunes ', ' Viernes  '],
      );

      expect(draft.question, '¿Qué día hacemos la reunión?');
      expect(draft.options, ['Lunes', 'Viernes']);
    });

    test('rejects an empty question', () {
      expect(
        () => ChatPollDraft.validate(question: '  ', options: ['A', 'B']),
        throwsArgumentError,
      );
    });

    test('requires between two and ten non-empty options', () {
      expect(
        () => ChatPollDraft.validate(question: 'Pregunta', options: ['Solo una']),
        throwsArgumentError,
      );
      expect(
        () => ChatPollDraft.validate(
          question: 'Pregunta',
          options: List.generate(11, (index) => 'Opción $index'),
        ),
        throwsArgumentError,
      );
      expect(
        () => ChatPollDraft.validate(question: 'Pregunta', options: ['A', '  ']),
        throwsArgumentError,
      );
    });


    test('creates a single-choice public Stream poll from validated input', () {
      final poll = ChatPollDraft.validate(
        question: '  ¿Qué día? ',
        options: ['Lunes', 'Viernes'],
      ).toStreamPoll();

      expect(poll.name, '¿Qué día?');
      expect(poll.options.map((option) => option.text), ['Lunes', 'Viernes']);
      expect(poll.enforceUniqueVote, isTrue);
      expect(poll.maxVotesAllowed, 1);
      expect(poll.votingVisibility, VotingVisibility.public);
    });

    test('rejects questions and options longer than the Stream limit', () {
      expect(
        () => ChatPollDraft.validate(
          question: List.filled(81, 'Q').join(),
          options: ['A', 'B'],
        ),
        throwsArgumentError,
      );
      expect(
        () => ChatPollDraft.validate(
          question: 'Pregunta',
          options: [List.filled(81, 'A').join(), 'B'],
        ),
        throwsArgumentError,
      );
    });

    test('rejects duplicate options ignoring case and surrounding whitespace', () {
      expect(
        () => ChatPollDraft.validate(
          question: 'Pregunta',
          options: ['Sí', ' sí '],
        ),
        throwsArgumentError,
      );
    });

    test('maps a Stream poll to the RTDB poll schema without embedding votes', () {
      final poll = Poll(
        id: 'stream-poll-1',
        name: '¿Qué día?',
        options: [
          PollOption(id: 'option-1', text: 'Lunes'),
          PollOption(id: 'option-2', text: 'Viernes'),
        ],
      );

      final record = chatPollRtdbPayload(
        poll: poll,
        messageId: 'message-1',
        createdBy: 'user-1',
        createdAt: 1234,
      );

      expect(record, {
        'pollId': 'stream-poll-1',
        'messageId': 'message-1',
        'createdBy': 'user-1',
        'question': '¿Qué día?',
        'createdAt': 1234,
        'options': {'option-1': 'Lunes', 'option-2': 'Viernes'},
      });
      expect(record.containsKey('votes'), isFalse);
    });

    test('maps a confirmed vote to the per-user RTDB vote record', () {
      expect(
        chatPollVoteRtdbPayload(optionId: 'option-2', votedAt: 5678),
        {'optionId': 'option-2', 'votedAt': 5678},
      );
    });

    test('rejects invalid RTDB vote records', () {
      expect(() => chatPollVoteRtdbPayload(optionId: ' ', votedAt: 5678), throwsArgumentError);
      expect(() => chatPollVoteRtdbPayload(optionId: 'option-1', votedAt: 0), throwsArgumentError);
    });

    test('reconstructs a poll and vote totals from its RTDB record', () {
      final poll = chatPollFromRtdbPayload({
        'pollId': 'poll-1',
        'messageId': 'message-1',
        'createdBy': 'user-1',
        'question': '¿Qué día?',
        'createdAt': 1234,
        'options': {'mon': 'Lunes', 'fri': 'Viernes'},
        'votes': {
          'user-1': {'optionId': 'mon', 'votedAt': 1300},
          'user-2': {'optionId': 'fri', 'votedAt': 1400},
          'user-3': {'optionId': 'fri', 'votedAt': 1500},
        },
      });

      expect(poll, isNotNull);
      expect(poll!.id, 'poll-1');
      expect(poll.name, '¿Qué día?');
      expect(poll.options.map((option) => option.id), ['mon', 'fri']);
      expect(poll.voteCount, 3);
      expect(poll.extraData['omni_rtdb_fallback'], isTrue);
      expect(poll.voteCountsByOption, {'mon': 1, 'fri': 2});
    });

    test('rejects malformed RTDB poll records during reconstruction', () {
      expect(chatPollFromRtdbPayload(null), isNull);
      expect(chatPollFromRtdbPayload({
        'pollId': 'poll-1',
        'messageId': 'message-1',
        'createdBy': 'user-1',
        'question': 'Pregunta',
        'createdAt': 1234,
        'options': {'bad': ''},
      }), isNull);
    });

    test('rejects a Stream poll without stable option identifiers', () {
      final poll = Poll(
        id: 'stream-poll-1',
        name: '¿Qué día?',
        options: [PollOption(text: 'Lunes'), PollOption(text: 'Viernes')],
      );

      expect(
        () => chatPollRtdbPayload(
          poll: poll,
          messageId: 'message-1',
          createdBy: 'user-1',
          createdAt: 1234,
        ),
        throwsArgumentError,
      );
    });
  });
}
