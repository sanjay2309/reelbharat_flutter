/// App-wide date display format: "03-12-2026 3:15 PM" — always in device local time (no diff from current date/time).
String formatAppDateTime(String? dateTimeStr) {
  if (dateTimeStr == null || dateTimeStr.trim().isEmpty) return '';
  try {
    final dt = DateTime.tryParse(dateTimeStr.trim());
    if (dt == null) return dateTimeStr;
    final local = dt.isUtc ? dt.toLocal() : dt;
    final d =
        '${local.day.toString().padLeft(2, '0')}-${local.month.toString().padLeft(2, '0')}-${local.year}';
    final h = local.hour == 0 ? 12 : (local.hour > 12 ? local.hour - 12 : local.hour);
    final m = local.minute.toString().padLeft(2, '0');
    final am = local.hour < 12 ? 'AM' : 'PM';
    return '$d $h:$m $am';
  } catch (_) {
    return dateTimeStr;
  }
}

/// Date only: "03-12-2026" — in device local time.
String formatAppDate(String? dateStr) {
  if (dateStr == null || dateStr.trim().isEmpty) return '';
  try {
    final dt = DateTime.tryParse(dateStr.trim());
    if (dt == null) return dateStr;
    final local = dt.isUtc ? dt.toLocal() : dt;
    return '${local.day.toString().padLeft(2, '0')}-${local.month.toString().padLeft(2, '0')}-${local.year}';
  } catch (_) {
    return dateStr;
  }
}

/// "Time ago" for notifications: "2m ago", "1h ago", "5h ago", "1d ago", "2w ago", etc.
String formatTimeAgo(String? dateTimeStr) {
  if (dateTimeStr == null || dateTimeStr.trim().isEmpty) return '';
  try {
    final dt = DateTime.tryParse(dateTimeStr.trim());
    if (dt == null) return dateTimeStr;
    final local = dt.isUtc ? dt.toLocal() : dt;
    final now = DateTime.now();
    final diff = now.difference(local);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
    if (diff.inDays < 365) return '${(diff.inDays / 30).floor()}mo ago';
    return '${(diff.inDays / 365).floor()}y ago';
  } catch (_) {
    return dateTimeStr;
  }
}
