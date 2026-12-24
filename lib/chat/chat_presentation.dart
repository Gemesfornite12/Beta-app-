String chatDayLabel(DateTime value, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(value.year, value.month, value.day);
  if (day == today) return 'HOY';
  if (day == today.subtract(const Duration(days: 1))) return 'AYER';
  return '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}';
}

String chatTimeLabel(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

String chatInitials(String value) {
  final parts = value.trim().split(RegExp(r'\\s+')).where((part) => part.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return String.fromCharCode(parts.first.runes.first).toUpperCase();
  return '${String.fromCharCode(parts.first.runes.first)}${String.fromCharCode(parts.last.runes.first)}'.toUpperCase();
}
