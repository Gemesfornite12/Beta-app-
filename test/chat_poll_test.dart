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
  });
}
