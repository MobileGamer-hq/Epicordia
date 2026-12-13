import 'dart:convert';

/// Controls whether Google Drive syncs only items the user explicitly picks
/// (offline-first default) or everything in Epicordia.
enum SyncScopeMode {
  /// Offline-first default: only selected notes, boards, tasks, and toggled
  /// sections are backed up & synced to Google Drive. Everything else stays
  /// strictly local on the device.
  selectedOnly,

  /// Sync all boards, notes, tasks, timetables, Epi chats, and preferences.
  allData,
}

/// Persisted selection of which Epicordia items participate in Google Drive sync.
class SyncSelection {
  final SyncScopeMode mode;
  final Set<String> noteIds;
  final Set<String> boardIds;
  final Set<String> taskIds;
  final bool syncTimetable;
  final bool syncEpiChats;
  final bool syncPreferences;

  const SyncSelection({
    this.mode = SyncScopeMode.selectedOnly,
    this.noteIds = const <String>{},
    this.boardIds = const <String>{},
    this.taskIds = const <String>{},
    this.syncTimetable = false,
    this.syncEpiChats = false,
    this.syncPreferences = false,
  });

  const SyncSelection.all()
      : mode = SyncScopeMode.allData,
        noteIds = const <String>{},
        boardIds = const <String>{},
        taskIds = const <String>{},
        syncTimetable = true,
        syncEpiChats = true,
        syncPreferences = true;

  bool get isAllData => mode == SyncScopeMode.allData;

  int get totalSelectedCount =>
      noteIds.length +
      boardIds.length +
      taskIds.length +
      (syncTimetable ? 1 : 0) +
      (syncEpiChats ? 1 : 0) +
      (syncPreferences ? 1 : 0);

  SyncSelection copyWith({
    SyncScopeMode? mode,
    Set<String>? noteIds,
    Set<String>? boardIds,
    Set<String>? taskIds,
    bool? syncTimetable,
    bool? syncEpiChats,
    bool? syncPreferences,
  }) {
    return SyncSelection(
      mode: mode ?? this.mode,
      noteIds: noteIds ?? this.noteIds,
      boardIds: boardIds ?? this.boardIds,
      taskIds: taskIds ?? this.taskIds,
      syncTimetable: syncTimetable ?? this.syncTimetable,
      syncEpiChats: syncEpiChats ?? this.syncEpiChats,
      syncPreferences: syncPreferences ?? this.syncPreferences,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'noteIds': noteIds.toList(),
        'boardIds': boardIds.toList(),
        'taskIds': taskIds.toList(),
        'syncTimetable': syncTimetable,
        'syncEpiChats': syncEpiChats,
        'syncPreferences': syncPreferences,
      };

  String toJsonString() => jsonEncode(toJson());

  factory SyncSelection.fromJsonString(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return SyncSelection.fromJson(map);
  }

  factory SyncSelection.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode'] as String?;
    final mode = modeStr == SyncScopeMode.allData.name
        ? SyncScopeMode.allData
        : SyncScopeMode.selectedOnly;
    return SyncSelection(
      mode: mode,
      noteIds: Set<String>.from(json['noteIds'] as List<dynamic>? ?? const []),
      boardIds:
          Set<String>.from(json['boardIds'] as List<dynamic>? ?? const []),
      taskIds: Set<String>.from(json['taskIds'] as List<dynamic>? ?? const []),
      syncTimetable: (json['syncTimetable'] as bool?) ?? false,
      syncEpiChats: (json['syncEpiChats'] as bool?) ?? false,
      syncPreferences: (json['syncPreferences'] as bool?) ?? false,
    );
  }
}
