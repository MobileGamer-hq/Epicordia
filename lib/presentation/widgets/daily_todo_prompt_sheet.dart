import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../core/utils/task_date_formatter.dart';
import '../../data/database/database.dart';
import '../../data/repository/board_repository.dart';
import '../../data/repository/task_repository.dart';
import '../../domain/models/daily_todo_model.dart';
import '../../domain/models/task_subitem.dart';
import '../notifiers/daily_todo_provider.dart';

/// Opens the Daily Intention Prompt modal.
///
/// Used both automatically on the first app open of a new day and manually
/// when the user taps "Plan Day" / "Connect Tasks" on the Today's Todo section.
Future<void> showDailyTodoPromptModal(
  BuildContext context, {
  bool isMorningPrompt = false,
}) {
  final width = MediaQuery.of(context).size.width;
  if (width >= 600) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !isMorningPrompt,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
          child: _DailyTodoPromptContent(
            isMorningPrompt: isMorningPrompt,
            isDialog: true,
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: !isMorningPrompt,
    enableDrag: !isMorningPrompt,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.88,
        ),
        child: _DailyTodoPromptContent(
          isMorningPrompt: isMorningPrompt,
          isDialog: false,
        ),
      ),
    ),
  );
}

class _DailyTodoPromptContent extends ConsumerStatefulWidget {
  final bool isMorningPrompt;
  final bool isDialog;

  const _DailyTodoPromptContent({
    required this.isMorningPrompt,
    required this.isDialog,
  });

  @override
  ConsumerState<_DailyTodoPromptContent> createState() =>
      _DailyTodoPromptContentState();
}

class _DailyTodoPromptContentState
    extends ConsumerState<_DailyTodoPromptContent> {
  final _customController = TextEditingController();
  final _searchController = TextEditingController();
  final _uuid = const Uuid();

  late List<DailyTodoItem> _draftItems;
  String _searchQuery = '';
  bool _initialized = false;

  @override
  void dispose() {
    _customController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _initDraft() {
    if (_initialized) return;
    _initialized = true;
    final current = ref.read(dailyTodoProvider).items;
    _draftItems = List<DailyTodoItem>.from(current);
  }

  void _addCustom() {
    final text = _customController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _draftItems.add(
        DailyTodoItem(
          id: _uuid.v4(),
          customTitle: text,
          createdAt: DateTime.now(),
        ),
      );
      _customController.clear();
    });
  }

  void _toggleTaskConnection(String taskId) {
    setState(() {
      final existingIndex =
          _draftItems.indexWhere((item) => item.linkedTaskId == taskId);
      if (existingIndex >= 0) {
        _draftItems.removeAt(existingIndex);
      } else {
        _draftItems.add(
          DailyTodoItem(
            id: _uuid.v4(),
            linkedTaskId: taskId,
            createdAt: DateTime.now(),
          ),
        );
      }
    });
  }

  Future<void> _commit() async {
    // Include any pending text typed into the custom field
    final pending = _customController.text.trim();
    if (pending.isNotEmpty) {
      _draftItems.add(
        DailyTodoItem(
          id: _uuid.v4(),
          customTitle: pending,
          createdAt: DateTime.now(),
        ),
      );
    }
    await ref.read(dailyTodoProvider.notifier).commitPlan(_draftItems);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _skip() async {
    if (widget.isMorningPrompt) {
      await ref.read(dailyTodoProvider.notifier).dismissPromptForToday();
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    _initDraft();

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

    final allTasks = ref.watch(allTasksProvider).value ?? const <TaskEntity>[];
    final boards = ref.watch(allBoardsProvider).value ?? const <BoardEntity>[];
    final boardsMap = {for (final b in boards) b.id: b};
    final tasksMap = {for (final t in allTasks) t.id: t};

    final selectedTaskIds = _draftItems
        .where((i) => i.isLinkedTask)
        .map((i) => i.linkedTaskId!)
        .toSet();

    // Show active (non-done) tasks plus any already-selected tasks
    final availableTasks = allTasks.where((t) {
      final isSelected = selectedTaskIds.contains(t.id);
      if (t.status == 'done' && !isSelected) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final boardTitle = (boardsMap[t.boardId]?.title ?? 'Inbox').toLowerCase();
        return t.title.toLowerCase().contains(q) || boardTitle.contains(q);
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final aSel = selectedTaskIds.contains(a.id) ? 0 : 1;
        final bSel = selectedTaskIds.contains(b.id) ? 0 : 1;
        if (aSel != bSel) return aSel.compareTo(bSel);
        final pCmp = b.priority.compareTo(a.priority);
        if (pCmp != 0) return pCmp;
        if (a.dueDate != null && b.dueDate != null) {
          return a.dueDate!.compareTo(b.dueDate!);
        }
        if (a.dueDate != null) return -1;
        if (b.dueDate != null) return 1;
        return b.modifiedAt.compareTo(a.modifiedAt);
      });

    final borderRadius = widget.isDialog
        ? BorderRadius.circular(20)
        : const BorderRadius.vertical(top: Radius.circular(22));

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: borderRadius,
        border: Border.all(color: borderClr),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.isDialog)
            Container(
              margin: const EdgeInsets.only(top: 10),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: borderClr,
                borderRadius: BorderRadius.circular(2),
              ),
            ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(Icons.wb_sunny_outlined, color: accent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isMorningPrompt
                            ? "What do you want to finish today?"
                            : "Edit Today's Todo",
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Rule of 3: Pick 3–6 priorities first to build momentum and cut decision fatigue.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: textSecondary, size: 20),
                  onPressed: _skip,
                  tooltip: 'Close',
                ),
              ],
            ),
          ),

          // Add custom item input
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addCustom(),
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Add a quick item for today...',
                      hintStyle: TextStyle(color: textTertiary, fontSize: 13.5),
                      prefixIcon: Icon(Icons.edit_note_rounded, color: textTertiary, size: 20),
                      filled: true,
                      fillColor: sunkenBg,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderClr),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: borderClr),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: accent, width: 1.4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 42,
                  child: FilledButton(
                    onPressed: _addCustom,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Icon(Icons.add_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),

          // Selected preview chips
          if (_draftItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        "TODAY'S LINEUP (${_draftItems.length})",
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: textTertiary,
                          letterSpacing: 0.6,
                        ),
                      ),
                      if (_draftItems.length > 6) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tip: 3–6 items build stronger momentum',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.amber.shade700,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _draftItems.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final item = _draftItems[index];
                        final label = item.isLinkedTask
                            ? (tasksMap[item.linkedTaskId]?.title ?? 'Linked task')
                            : (item.customTitle ?? '');
                        final isTop3 = index < 3;

                        return Container(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          decoration: BoxDecoration(
                            color: isTop3
                                ? accent.withValues(alpha: isDark ? 0.2 : 0.1)
                                : sunkenBg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isTop3
                                  ? accent.withValues(alpha: 0.4)
                                  : borderClr,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${index + 1}.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isTop3 ? accent : textTertiary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 150),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              InkWell(
                                onTap: () {
                                  setState(() => _draftItems.removeAt(index));
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          Divider(height: 1, color: borderClr),

          // Connect existing tasks header + search
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Row(
              children: [
                Icon(Icons.link_rounded, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  'Connect Existing Tasks',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${selectedTaskIds.length} linked',
                  style: TextStyle(fontSize: 11.5, color: textTertiary),
                ),
              ],
            ),
          ),

          if (allTasks.length > 5)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v.trim()),
                style: TextStyle(fontSize: 13, color: textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search tasks or boards...',
                  hintStyle: TextStyle(color: textTertiary, fontSize: 12.5),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: textTertiary),
                  filled: true,
                  fillColor: sunkenBg,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: borderClr),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: borderClr),
                  ),
                ),
              ),
            ),

          // Task multi-select list
          Flexible(
            child: availableTasks.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.task_alt_rounded, size: 32, color: textTertiary),
                        const SizedBox(height: 8),
                        Text(
                          _searchQuery.isNotEmpty
                              ? 'No tasks match "$_searchQuery".'
                              : 'No active tasks to connect right now.\nAdd a quick item above instead!',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: textSecondary),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    itemCount: availableTasks.length,
                    itemBuilder: (context, index) {
                      final task = availableTasks[index];
                      final isSelected = selectedTaskIds.contains(task.id);
                      final boardTitle = boardsMap[task.boardId]?.title ?? 'Inbox';
                      final decoded = TaskSubitem.decodeNotes(task.notes);
                      final subDone = decoded.subitems.where((s) => s.isDone).length;
                      final subTotal = decoded.subitems.length;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? accent.withValues(alpha: isDark ? 0.16 : 0.08)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? accent.withValues(alpha: 0.45) : borderClr,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _toggleTaskConnection(task.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  color: isSelected ? accent : textTertiary,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        task.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          _MiniTag(
                                            label: boardTitle,
                                            color: textSecondary,
                                            bg: sunkenBg,
                                          ),
                                          if (subTotal > 0)
                                            _MiniTag(
                                              label: '$subDone/$subTotal subtasks',
                                              color: accent,
                                              bg: accent.withValues(alpha: 0.1),
                                            ),
                                          if (task.priority >= 2)
                                            _MiniTag(
                                              label: 'High',
                                              color: EpicordiaColors.errorLight,
                                              bg: EpicordiaColors.errorLight.withValues(alpha: 0.1),
                                            )
                                          else if (task.priority == 1)
                                            _MiniTag(
                                              label: 'Med',
                                              color: const Color(0xFFF59E0B),
                                              bg: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                                            ),
                                          if (task.dueDate != null)
                                            _MiniTag(
                                              label: TaskDateFormatter.formatDueDate(task.dueDate),
                                              color: textTertiary,
                                              bg: sunkenBg,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Footer actions
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: borderClr)),
            ),
            child: Row(
              children: [
                TextButton(
                  onPressed: _skip,
                  child: Text(
                    widget.isMorningPrompt ? 'Skip for now' : 'Cancel',
                    style: TextStyle(color: textSecondary, fontWeight: FontWeight.w600),
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _draftItems.isEmpty && _customController.text.trim().isEmpty
                      ? null
                      : _commit,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    _draftItems.isEmpty
                        ? 'Commit to Today'
                        : 'Commit (${_draftItems.length})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String label;
  final Color color;
  final Color bg;

  const _MiniTag({
    required this.label,
    required this.color,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
