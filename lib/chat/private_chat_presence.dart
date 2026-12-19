class PrivateChatPresence {
  const PrivateChatPresence({
    required this.isOnline,
    required this.lastSeenMilliseconds,
  });

  final bool isOnline;
  final int lastSeenMilliseconds;

  factory PrivateChatPresence.fromMap(Object? value) {
    if (value is! Map) {
      return const PrivateChatPresence(isOnline: false, lastSeenMilliseconds: 0);
    }
    final rawTimestamp = value['lastSeen'];
    return PrivateChatPresence(
      isOnline: value['online'] == true,
      lastSeenMilliseconds: rawTimestamp is num && rawTimestamp > 0
          ? rawTimestamp.toInt()
          : 0,
    );
  }

  DateTime? get lastSeen => lastSeenMilliseconds <= 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(lastSeenMilliseconds).toLocal();
}

class PrivateChatTyping {
  const PrivateChatTyping({
    required this.isTyping,
    required this.updatedAtMilliseconds,
  });

  static const inactive = PrivateChatTyping(
    isTyping: false,
    updatedAtMilliseconds: 0,
  );

  final bool isTyping;
  final int updatedAtMilliseconds;

  factory PrivateChatTyping.fromMap(
    Object? value, {
    required DateTime now,
    Duration timeout = const Duration(seconds: 8),
  }) {
    if (value is! Map || value['isTyping'] != true) return inactive;
    final rawTimestamp = value['updatedAt'];
    if (rawTimestamp is! num || rawTimestamp <= 0) return inactive;
    final timestamp = rawTimestamp.toInt();
    final age = now.millisecondsSinceEpoch - timestamp;
    if (age < 0 || age >= timeout.inMilliseconds) return inactive;
    return PrivateChatTyping(
      isTyping: true,
      updatedAtMilliseconds: timestamp,
    );
  }
}

String formatPrivateLastSeen(DateTime lastSeen, DateTime now) {
  final localLastSeen = lastSeen.toLocal();
  final difference = now.difference(localLastSeen);
  final safeDifference = difference.isNegative ? Duration.zero : difference;
  final days = safeDifference.inDays;
  final hours = safeDifference.inHours % 24;
  final minutes = safeDifference.inMinutes % 60;
  if (days >= 1) {
    final date = '${_twoDigits(localLastSeen.day)}/${_twoDigits(localLastSeen.month)}/${localLastSeen.year}';
    final time = '${_twoDigits(localLastSeen.hour)}:${_twoDigits(localLastSeen.minute)}';
    final dayLabel = days == 1 ? 'día' : 'días';
    final hourLabel = hours == 1 ? 'hora' : 'horas';
    final minuteLabel = minutes == 1 ? 'minuto' : 'minutos';
    final duration = hours == 0 && minutes == 0
        ? 'hace $days $dayLabel'
        : hours == 0
            ? 'hace $days $dayLabel y $minutes $minuteLabel'
            : minutes == 0
                ? 'hace $days $dayLabel y $hours $hourLabel'
                : 'hace $days $dayLabel, $hours $hourLabel y $minutes $minuteLabel';
    return '$duration · $date $time';
  }
  final totalHours = safeDifference.inHours;
  if (totalHours >= 1) {
    final hourLabel = totalHours == 1 ? 'hora' : 'horas';
    return minutes == 0
        ? 'hace $totalHours $hourLabel'
        : 'hace $totalHours $hourLabel y $minutes ${minutes == 1 ? 'minuto' : 'minutos'}';
  }
  final totalMinutes = safeDifference.inMinutes;
  if (totalMinutes >= 1) {
    return 'hace $totalMinutes ${totalMinutes == 1 ? 'minuto' : 'minutos'}';
  }
  final seconds = safeDifference.inSeconds;
  return seconds <= 1 ? 'hace unos segundos' : 'hace $seconds segundos';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
