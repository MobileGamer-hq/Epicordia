import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/daily_todo_model.dart';

final dailyTodoProvider =
    NotifierProvider<DailyTodoNotifier, DailyTodoState>(DailyTodoNotifier.new);

class DailyTodoNotifier extends Notifier<DailyTodoState> {
  static const _itemsKeyPrefix = 'daily_todo_items_';
  static const _committedDateKey = 'daily_todo_last_committed_date';
  static const _dismissedDateKey = 'daily_todo_last_dismissed_date';
  static const _streakKey = 'daily_todo_planning_streak';

  final _uuid = const Uuid();

  @override
  DailyTodoState build() {
    final todayKey = dailyTodoDateKey(DateTime.now());
    _load(todayKey);
    return DailyTodoState(todayKey: todayKey);
  }

  Future<void> _load(String todayKey) async {
    final prefs = await SharedPreferences.getInstance();
    final rawItems = prefs.getString('$_itemsKeyPrefix$todayKey');
    final items = DailyTodoItem.decodeList(rawItems);

    final lastCommitted = prefs.getString(_committedDateKey);
    final lastDismissed = prefs.getString(_dismissedDateKey);
    final savedStreak = prefs.getInt(_streakKey) ?? 0;

    final yesterdayKey = dailyTodoDateKey(
      DateTime.now().subtract(const Duration(days: 1)),
    );

    // If the last commit was neither today nor yesterday, streak resets to 0
    final effectiveStreak =
        (lastCommitted == todayKey || lastCommitted == yesterdayKey)
            ? savedStreak
            : 0;

    state = state.copyWith(
      todayKey: todayKey,
      items: items,
      hasLoaded: true,
      hasCommittedToday: lastCommitted == todayKey,
      hasDismissedPromptToday: lastDismissed == todayKey,
      planningStreak: effectiveStreak,
    );
  }

  Future<void> _ensureCurrentDay() async {
    final currentKey = dailyTodoDateKey(DateTime.now());
    if (state.todayKey != currentKey) {
      await _load(currentKey);
    }
  }

  Future<void> _persistItems(List<DailyTodoItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_itemsKeyPrefix${state.todayKey}',
      DailyTodoItem.encodeList(items),
    );
  }

  /// Adds a standalone custom intention item for today.
  Future<void> addCustomItem(String title) async {
    await _ensureCurrentDay();
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;

    final next = [
      ...state.items,
      DailyTodoItem(
        id: _uuid.v4(),
        customTitle: trimmed,
        createdAt: DateTime.now(),
      ),
    ];
    state = state.copyWith(items: next);
    await _persistItems(next);
  }

  /// Connects one or more existing tasks to today's todo list.
  /// Already-linked task IDs are skipped to avoid duplicates.
  Future<void> connectTasks(Iterable<String> taskIds) async {
    await _ensureCurrentDay();
    final existingTaskIds = state.items
        .where((i) => i.isLinkedTask)
        .map((i) => i.linkedTaskId!)
        .toSet();

    final toAdd = <DailyTodoItem>[];
    final now = DateTime.now();
    for (final taskId in taskIds) {
      if (taskId.isEmpty || existingTaskIds.contains(taskId)) continue;
      existingTaskIds.add(taskId);
      toAdd.add(
        DailyTodoItem(
          id: _uuid.v4(),
          linkedTaskId: taskId,
          createdAt: now,
        ),
      );
    }

    if (toAdd.isEmpty) return;
    final next = [...state.items, ...toAdd];
    state = state.copyWith(items: next);
    await _persistItems(next);
  }

  /// Replaces today's list with a curated set of items (used when committing from the prompt).
  Future<void> commitPlan(List<DailyTodoItem> items) async {
    await _ensureCurrentDay();
    final prefs = await SharedPreferences.getInstance();
    final todayKey = state.todayKey;
    final lastCommitted = prefs.getString(_committedDateKey);
    final yesterdayKey = dailyTodoDateKey(
      DateTime.now().subtract(const Duration(days: 1)),
    );

    int nextStreak = state.planningStreak;
    if (lastCommitted != todayKey) {
      nextStreak = (lastCommitted == yesterdayKey) ? (state.planningStreak + 1) : 1;
      await prefs.setString(_committedDateKey, todayKey);
      await prefs.setInt(_streakKey, nextStreak);
    }

    state = state.copyWith(
      items: items,
      hasCommittedToday: true,
      hasDismissedPromptToday: false,
      planningStreak: nextStreak,
    );
    await _persistItems(items);
  }

  /// Toggles the completion state of a standalone custom item.
  Future<void> toggleCustomItem(String itemId) async {
    await _ensureCurrentDay();
    final next = state.items.map((item) {
      if (item.id == itemId && !item.isLinkedTask) {
        return item.copyWith(isCustomDone: !item.isCustomDone);
      }
      return item;
    }).toList();
    state = state.copyWith(items: next);
    await _persistItems(next);
  }

  /// Removes an item from today's todo list (does NOT delete the linked task itself).
  Future<void> removeItem(String itemId) async {
    await _ensureCurrentDay();
    final next = state.items.where((i) => i.id != itemId).toList();
    state = state.copyWith(items: next);
    await _persistItems(next);
  }

  /// Reorders items using standard Flutter ReorderableListView indices.
  Future<void> reorderItems(int oldIndex, int newIndex) async {
    await _ensureCurrentDay();
    final next = List<DailyTodoItem>.from(state.items);
    if (newIndex > oldIndex) newIndex -= 1;
    final moved = next.removeAt(oldIndex);
    next.insert(newIndex, moved);
    state = state.copyWith(items: next);
    await _persistItems(next);
  }

  /// Dismisses the automatic daily prompt for today without marking the day planned.
  Future<void> dismissPromptForToday() async {
    await _ensureCurrentDay();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedDateKey, state.todayKey);
    state = state.copyWith(hasDismissedPromptToday: true);
  }

  /// Reloads state from storage (e.g. when the app resumes on a new day).
  Future<void> refreshForToday() async {
    final todayKey = dailyTodoDateKey(DateTime.now());
    await _load(todayKey);
  }
}
