import 'dart:convert';

/// Represents a single entry in the user's "Today's Todo" daily intention list.
///
/// An item can either be:
/// - Connected to an existing [TaskEntity] via [linkedTaskId] (its title and
///   completion status stay synced with the task and its subtasks), OR
/// - A standalone custom intention created directly for today ([customTitle], [isCustomDone]).
class DailyTodoItem {
  final String id;
  final String? linkedTaskId;
  final String? customTitle;
  final bool isCustomDone;
  final DateTime createdAt;

  const DailyTodoItem({
    required this.id,
    this.linkedTaskId,
    this.customTitle,
    this.isCustomDone = false,
    required this.createdAt,
  });

  bool get isLinkedTask => linkedTaskId != null && linkedTaskId!.isNotEmpty;

  DailyTodoItem copyWith({
    String? id,
    String? linkedTaskId,
    String? customTitle,
    bool? isCustomDone,
    DateTime? createdAt,
  }) {
    return DailyTodoItem(
      id: id ?? this.id,
      linkedTaskId: linkedTaskId ?? this.linkedTaskId,
      customTitle: customTitle ?? this.customTitle,
      isCustomDone: isCustomDone ?? this.isCustomDone,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'linkedTaskId': linkedTaskId,
      'customTitle': customTitle,
      'isCustomDone': isCustomDone,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory DailyTodoItem.fromJson(Map<String, dynamic> json) {
    return DailyTodoItem(
      id: json['id'] as String,
      linkedTaskId: json['linkedTaskId'] as String?,
      customTitle: json['customTitle'] as String?,
      isCustomDone: (json['isCustomDone'] as bool?) ?? false,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    );
  }

  static String encodeList(List<DailyTodoItem> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  static List<DailyTodoItem> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(DailyTodoItem.fromJson)
            .toList();
      }
    } catch (_) {}
    return const [];
  }
}

/// Formats a [DateTime] into a local calendar day key: `YYYY-MM-DD`.
String dailyTodoDateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Immutable state for the Today's Todo daily planning ritual.
class DailyTodoState {
  final String todayKey;
  final List<DailyTodoItem> items;
  final bool hasLoaded;
  final bool hasCommittedToday;
  final bool hasDismissedPromptToday;
  final int planningStreak;

  const DailyTodoState({
    required this.todayKey,
    this.items = const [],
    this.hasLoaded = false,
    this.hasCommittedToday = false,
    this.hasDismissedPromptToday = false,
    this.planningStreak = 0,
  });

  /// True when the daily morning planning prompt should automatically open.
  bool get shouldPromptToday =>
      hasLoaded && !hasCommittedToday && !hasDismissedPromptToday && items.isEmpty;

  DailyTodoState copyWith({
    String? todayKey,
    List<DailyTodoItem>? items,
    bool? hasLoaded,
    bool? hasCommittedToday,
    bool? hasDismissedPromptToday,
    int? planningStreak,
  }) {
    return DailyTodoState(
      todayKey: todayKey ?? this.todayKey,
      items: items ?? this.items,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      hasCommittedToday: hasCommittedToday ?? this.hasCommittedToday,
      hasDismissedPromptToday: hasDismissedPromptToday ?? this.hasDismissedPromptToday,
      planningStreak: planningStreak ?? this.planningStreak,
    );
  }
}
