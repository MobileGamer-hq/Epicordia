import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/database/database.dart';
import '../../data/repository/board_repository.dart';
import '../../data/repository/task_repository.dart';
import '../../domain/models/daily_todo_model.dart';
import '../../domain/models/task_subitem.dart';
import '../notifiers/daily_todo_provider.dart';
import 'core/custom_circular_checkbox.dart';
import 'daily_todo_prompt_sheet.dart';

/// Dashboard section displaying the user's daily committed intentions ("Today's Todo").
///
/// Features:
/// - Rule of 3 / Ivy Lee numbered priority badges (top 3 highlighted as focus items)
/// - Live sync with connected [TaskEntity] records and inline subtask checkboxes
/// - Standalone custom items
/// - Progress bar + daily planning streak chip
/// - Quick button to open Focus Mode on linked tasks or edit/connect more items
class TodayTodoSection extends ConsumerStatefulWidget {
  const TodayTodoSection({super.key});

  @override
  ConsumerState<TodayTodoSection> createState() => _TodayTodoSectionState();
}

class _TodayTodoSectionState extends ConsumerState<TodayTodoSection> {
  final Set<String> _expandedItemIds = {};

  void _toggleSubtask(TaskEntity task, TaskNotesPayload payload, int index) {
    final subitems = List<TaskSubitem>.from(payload.subitems);
    final current = subitems[index];
    subitems[index] = current.copyWith(isDone: !current.isDone);
    final sorted = TaskSubitem.sortSubtasks(subitems);

    final updatedNotes = TaskSubitem.encodeNotes(
      userNotes: payload.userNotes,
      subitems: sorted,
    );

    final allDone = sorted.isNotEmpty && sorted.every((s) => s.isDone);
    final anyDone = sorted.any((s) => s.isDone);
    final newStatus = allDone
        ? 'done'
        : (anyDone ? 'in_progress' : (task.status == 'done' ? 'todo' : task.status));

    ref.read(taskRepositoryProvider).updateTask(
          task.copyWith(
            notes: updatedNotes.isNotEmpty
                ? drift.Value(updatedNotes)
                : const drift.Value.absent(),
            status: newStatus,
          ),
        );
  }

  void _toggleLinkedTask(TaskEntity task) {
    final nextStatus = task.status == 'done' ? 'todo' : 'done';
    ref.read(taskRepositoryProvider).updateTask(
          task.copyWith(status: nextStatus),
        );
  }

  @override
  Widget build(BuildContext context) {
    final todoState = ref.watch(dailyTodoProvider);
    final allTasks = ref.watch(allTasksProvider).value ?? const <TaskEntity>[];
    final boards = ref.watch(allBoardsProvider).value ?? const <BoardEntity>[];
    final tasksMap = {for (final t in allTasks) t.id: t};
    final boardsMap = {for (final b in boards) b.id: b};

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark
        ? EpicordiaColors.surfaceCardDark
        : EpicordiaColors.surfaceCardLight;
    final sunkenBg = isDark
        ? EpicordiaColors.surfaceSunkenDark
        : EpicordiaColors.surfaceSunkenLight;
    final borderClr = isDark
        ? EpicordiaColors.borderSubtleDark
        : EpicordiaColors.borderSubtleLight;
    final textPrimary = isDark
        ? EpicordiaColors.textPrimaryDark
        : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark
        ? EpicordiaColors.textSecondaryDark
        : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark
        ? EpicordiaColors.textTertiaryDark
        : EpicordiaColors.textTertiaryLight;
    final accent =
        isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;
    final successClr =
        isDark ? EpicordiaColors.successDark : EpicordiaColors.successLight;

    final items = todoState.items;
    int doneCount = 0;
    for (final item in items) {
      if (item.isLinkedTask) {
        final task = tasksMap[item.linkedTaskId];
        if (task != null && task.status == 'done') {
          doneCount++;
        }
      } else if (item.isCustomDone) {
        doneCount++;
      }
    }
    final totalCount = items.length;
    final progress = totalCount == 0 ? 0.0 : doneCount / totalCount;
    final allComplete = totalCount > 0 && doneCount == totalCount;

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: allComplete
              ? successClr.withValues(alpha: 0.45)
              : borderClr,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Icon(
                  allComplete ? Icons.celebration_rounded : Icons.wb_sunny_outlined,
                  size: 18,
                  color: allComplete ? successClr : accent,
                ),
                const SizedBox(width: 8),
                Text(
                  "Today's Todo",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                if (todoState.planningStreak > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 12,
                          color: Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${todoState.planningStreak}d',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                if (totalCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '$doneCount/$totalCount',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: allComplete ? successClr : textSecondary,
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => showDailyTodoPromptModal(context),
                  icon: Icon(
                    totalCount == 0 ? Icons.add_rounded : Icons.edit_outlined,
                    size: 15,
                  ),
                  label: Text(
                    totalCount == 0 ? 'Plan Day' : 'Add / Edit',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: accent.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),

            // Progress bar
            if (totalCount > 0) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: sunkenBg,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    allComplete ? successClr : accent,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Empty state
            if (items.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(
                  color: sunkenBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderClr),
                ),
                child: Row(
                  children: [
                    Icon(Icons.track_changes_rounded, size: 22, color: accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Set your intentions for today',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pick your top 3 tasks or add quick items to build momentum.',
                            style: TextStyle(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              // Completion banner
              if (allComplete)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: successClr.withValues(alpha: isDark ? 0.16 : 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded, size: 16, color: successClr),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'All done for today — great momentum!',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: successClr,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Daily items list
              ...List.generate(items.length, (index) {
                final item = items[index];
                final isTop3 = index < 3;
                final linkedTask =
                    item.isLinkedTask ? tasksMap[item.linkedTaskId] : null;

                return _DailyTodoRow(
                  key: ValueKey(item.id),
                  index: index,
                  isTop3: isTop3,
                  item: item,
                  linkedTask: linkedTask,
                  boardTitle: linkedTask != null
                      ? (boardsMap[linkedTask.boardId]?.title ?? 'Inbox')
                      : null,
                  isExpanded: _expandedItemIds.contains(item.id),
                  onToggleExpand: () {
                    setState(() {
                      if (_expandedItemIds.contains(item.id)) {
                        _expandedItemIds.remove(item.id);
                      } else {
                        _expandedItemIds.add(item.id);
                      }
                    });
                  },
                  onToggleComplete: () {
                    if (item.isLinkedTask && linkedTask != null) {
                      _toggleLinkedTask(linkedTask);
                    } else if (!item.isLinkedTask) {
                      ref.read(dailyTodoProvider.notifier).toggleCustomItem(item.id);
                    }
                  },
                  onToggleSubtask: (payload, subIndex) {
                    if (linkedTask != null) {
                      _toggleSubtask(linkedTask, payload, subIndex);
                    }
                  },
                  onOpenTask: linkedTask != null
                      ? () => context.push('/task/${linkedTask.id}')
                      : null,
                  onFocusTask: linkedTask != null
                      ? () => context.push('/task/${linkedTask.id}/focus')
                      : null,
                  onRemove: () =>
                      ref.read(dailyTodoProvider.notifier).removeItem(item.id),
                  borderClr: borderClr,
                  sunkenBg: sunkenBg,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  textTertiary: textTertiary,
                  accent: accent,
                  successClr: successClr,
                  isDark: isDark,
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _DailyTodoRow extends StatelessWidget {
  final int index;
  final bool isTop3;
  final DailyTodoItem item;
  final TaskEntity? linkedTask;
  final String? boardTitle;
  final bool isExpanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onToggleComplete;
  final void Function(TaskNotesPayload payload, int subIndex) onToggleSubtask;
  final VoidCallback? onOpenTask;
  final VoidCallback? onFocusTask;
  final VoidCallback onRemove;
  final Color borderClr;
  final Color sunkenBg;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color successClr;
  final bool isDark;

  const _DailyTodoRow({
    super.key,
    required this.index,
    required this.isTop3,
    required this.item,
    required this.linkedTask,
    required this.boardTitle,
    required this.isExpanded,
    required this.onToggleExpand,
    required this.onToggleComplete,
    required this.onToggleSubtask,
    required this.onOpenTask,
    required this.onFocusTask,
    required this.onRemove,
    required this.borderClr,
    required this.sunkenBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.successClr,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final isMissingLinkedTask = item.isLinkedTask && linkedTask == null;
    final isDone = item.isLinkedTask
        ? (linkedTask?.status == 'done')
        : item.isCustomDone;
    final title = item.isLinkedTask
        ? (linkedTask?.title ?? 'Deleted task')
        : (item.customTitle ?? '');

    final notesPayload = linkedTask != null
        ? TaskSubitem.decodeNotes(linkedTask!.notes)
        : null;
    final subitems = notesPayload?.subitems ?? const <TaskSubitem>[];
    final subDone = subitems.where((s) => s.isDone).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDone
            ? sunkenBg.withValues(alpha: 0.65)
            : (isTop3 ? accent.withValues(alpha: isDark ? 0.08 : 0.035) : Colors.transparent),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDone
              ? borderClr.withValues(alpha: 0.6)
              : (isTop3 ? accent.withValues(alpha: 0.28) : borderClr),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Priority rank badge (Ivy Lee / Rule of 3)
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDone
                        ? successClr.withValues(alpha: 0.14)
                        : (isTop3 ? accent.withValues(alpha: 0.15) : sunkenBg),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isDone
                          ? successClr
                          : (isTop3 ? accent : textTertiary),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Checkbox
                CustomCircularCheckbox(
                  isChecked: isDone,
                  size: 20,
                  activeColor: successClr,
                  borderColor: isMissingLinkedTask ? textTertiary : null,
                  onTap: isMissingLinkedTask ? null : onToggleComplete,
                ),
                const SizedBox(width: 10),

                // Title & metadata
                Expanded(
                  child: InkWell(
                    onTap: onOpenTask ?? onToggleComplete,
                    borderRadius: BorderRadius.circular(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isDone ? FontWeight.w500 : FontWeight.w600,
                            color: isDone || isMissingLinkedTask
                                ? textTertiary
                                : textPrimary,
                            decoration: isDone ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        if (item.isLinkedTask && !isMissingLinkedTask) ...[
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.link_rounded, size: 11, color: accent),
                                  const SizedBox(width: 3),
                                  Text(
                                    boardTitle ?? 'Inbox',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              if (subitems.isNotEmpty)
                                InkWell(
                                  onTap: onToggleExpand,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '$subDone/${subitems.length} subtasks',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          isExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          size: 13,
                                          color: accent,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Focus mode button for linked tasks
                if (onFocusTask != null && !isDone)
                  IconButton(
                    icon: Icon(
                      Icons.center_focus_strong_rounded,
                      size: 17,
                      color: textTertiary,
                    ),
                    onPressed: onFocusTask,
                    tooltip: 'Focus Mode',
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),

                // Remove from today's list
                IconButton(
                  icon: Icon(Icons.close_rounded, size: 16, color: textTertiary),
                  onPressed: onRemove,
                  tooltip: "Remove from Today's Todo",
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          // Inline expandable subtasks for linked tasks
          if (isExpanded && subitems.isNotEmpty && notesPayload != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(48, 0, 12, 10),
              child: Column(
                children: List.generate(subitems.length, (subIdx) {
                  final sub = subitems[subIdx];
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: InkWell(
                      onTap: () => onToggleSubtask(notesPayload, subIdx),
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        children: [
                          CustomCircularCheckbox(
                            isChecked: sub.isDone,
                            size: 16,
                            activeColor: successClr,
                            onTap: () => onToggleSubtask(notesPayload, subIdx),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              sub.title,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: sub.isDone ? textTertiary : textSecondary,
                                decoration: sub.isDone
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
        ],
      ),
    );
  }
}
