import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:drift/drift.dart' show Value;
import '../../../core/router.dart';
import '../../../core/theme.dart';
import '../../../core/feedback_service.dart';
import '../../../core/utils/markdown_formatter.dart';
import '../../../domain/models/note_model.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/task_repository.dart';
import '../../../data/repository/pin_repository.dart';
import '../../../data/repository/board_repository.dart';
import '../../../data/providers.dart';
import '../../../domain/models/task_subitem.dart';
import '../../../domain/services/notification_service.dart';
import '../edit_timetable_slot_dialog.dart';
import 'link_preview_dialog.dart';
import 'custom_circular_checkbox.dart';
import '../../../domain/epi/epi_models.dart';

class ItemInteractionDialogs {
  /// Displays a floating detail popup for a Note over a blurred background.
  static void showNoteDetailDialog({
    required BuildContext context,
    required WidgetRef ref,
    required PinEntity note,
    required String boardTitle,
  }) {
    final rawContent = note.content ?? '';
    final blocks = NoteDocument.decodeBlocks(rawContent);

    String title = 'Untitled Note';
    List<NoteBlock> bodyBlocks = blocks;

    if (blocks.isNotEmpty) {
      if (blocks.first.type == BlockType.heading) {
        title = blocks.first.text.isNotEmpty ? blocks.first.text : 'Untitled Note';
        bodyBlocks = blocks.sublist(1);
      } else {
        title = blocks.first.text.isNotEmpty ? blocks.first.text : 'Untitled Note';
      }
    }

    final exportText = NoteDocument.exportToMarkdown(blocks);

    showGeneralDialog(
      context: rootNavigatorKey.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Note Details',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) {
        return const SizedBox.shrink();
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: FadeTransition(
            opacity: anim1,
            child: ScaleTransition(
              scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
              child: Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderClr, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Badge & Close
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: activeBlue.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.sticky_note_2_outlined, size: 14, color: activeBlue),
                                const SizedBox(width: 6),
                                Text(
                                  'NOTE PREVIEW',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: activeBlue,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              context.push('/epi', extra: {
                                if (boardTitle.isNotEmpty) 'boardTitle': boardTitle,
                                'prompt': 'Help me organize and build on my notes: "$title"',
                              });
                            },
                            icon: Icon(Icons.auto_awesome, size: 14, color: activeBlue),
                            label: Text(
                              'Ask Epi',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: activeBlue,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(Icons.close, size: 20, color: textTertiary),
                            onPressed: () => Navigator.of(ctx).pop(),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Title
                      Text.rich(
                        MarkdownFormatter.formatToTextSpan(
                          title,
                          baseStyle: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                            letterSpacing: -0.3,
                          ),
                          activeBlue: activeBlue,
                          isTitle: true,
                          onLinkTap: (label, url) => LinkPreviewDialog.show(context, label, url),
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Board & Modified Metadata
                      Row(
                        children: [
                          Icon(Icons.dashboard_outlined, size: 13, color: textTertiary),
                          const SizedBox(width: 4),
                          Text(
                            boardTitle,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: activeBlue,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(Icons.schedule, size: 13, color: textTertiary),
                          const SizedBox(width: 4),
                          Text(
                            _formatDate(note.modifiedAt),
                            style: TextStyle(fontSize: 12, color: textTertiary),
                          ),
                        ],
                      ),
                      const Divider(height: 24),

                      // Scrollable Note Content
                      Flexible(
                        child: SingleChildScrollView(
                          child: SelectionArea(
                            child: Text.rich(
                              MarkdownFormatter.formatBlocksToTextSpan(
                                bodyBlocks.isEmpty
                                    ? [NoteBlock(type: BlockType.paragraph, text: 'No additional content.')]
                                    : bodyBlocks,
                                baseStyle: TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  color: textSecondary,
                                ),
                                activeBlue: activeBlue,
                                onLinkTap: (label, url) => LinkPreviewDialog.show(context, label, url),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Quick Action Toolbar
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                        decoration: BoxDecoration(
                          color: isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceSunkenLight,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderClr),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ActionButton(
                              icon: note.boardId != null ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                              label: note.boardId != null ? 'Pinned' : 'Pin',
                              color: note.boardId != null ? activeBlue : null,
                               onTap: () {
                                Navigator.of(ctx).pop();
                                showPinToBoardModal(context: rootNavigatorKey.currentContext ?? context, ref: ref, note: note);
                              },
                            ),
                            _ActionButton(
                              icon: Icons.copy_rounded,
                              label: 'Copy',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                copyToClipboard(context, exportText);
                              },
                            ),
                            _ActionButton(
                              icon: Icons.share_outlined,
                              label: 'Share',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                shareContent(context, exportText);
                              },
                            ),
                            _ActionButton(
                              icon: Icons.edit_note_rounded,
                              label: 'Edit',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                ref.read(routerProvider).push('/note/${note.id}');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete',
                              color: EpicordiaColors.errorLight,
                              onTap: () async {
                                Navigator.of(ctx).pop();
                                final confirm = await _showDeleteConfirmDialog(rootNavigatorKey.currentContext ?? context, 'Note');
                                if (confirm == true) {
                                  await ref.read(pinRepositoryProvider).deletePin(note.id);
                                  FeedbackService.showSuccess('Note deleted');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Displays a floating detail popup for a Task over a blurred background.
  static void showTaskDetailDialog({
    required BuildContext context,
    required WidgetRef ref,
    required TaskEntity task,
    required String boardTitle,
    required Color boardColor,
  }) {
    final isCompleted = task.status == 'done';
    final isInProgress = task.status == 'in_progress';

    showGeneralDialog(
      context: rootNavigatorKey.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Task Details',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;
        final successClr = isDark ? EpicordiaColors.successDark : EpicordiaColors.successLight;
        final inProgressClr = const Color(0xFFF59E0B);

        final statusLabel = isCompleted
            ? 'COMPLETED'
            : isInProgress
                ? 'IN PROGRESS'
                : 'TO DO';

        final statusColor = isCompleted
            ? successClr
            : isInProgress
                ? inProgressClr
                : textTertiary;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: FadeTransition(
            opacity: anim1,
            child: ScaleTransition(
              scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
              child: Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderClr, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Badge & Close
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: statusColor.withValues(alpha: 0.4), width: 1),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isCompleted
                                      ? Icons.check_circle_outline
                                      : isInProgress
                                          ? Icons.pending_outlined
                                          : Icons.radio_button_unchecked,
                                  size: 13,
                                  color: statusColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: statusColor,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              final attached = EpiAttachedItem(
                                id: task.id,
                                type: EpiAttachedItemType.task,
                                title: task.title,
                                preview: task.notes,
                              );
                              context.push('/epi', extra: {
                                if (boardTitle.isNotEmpty) 'boardTitle': boardTitle,
                                'attachedItems': [attached],
                              });
                            },
                            icon: Icon(Icons.auto_awesome, size: 14, color: activeBlue),
                            label: Text(
                              'Ask Epi',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: activeBlue,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(Icons.close, size: 20, color: textTertiary),
                            onPressed: () => Navigator.of(ctx).pop(),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Title
                      Text(
                        task.title,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                          decoration: isCompleted ? TextDecoration.lineThrough : null,
                          decorationColor: textTertiary,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Metadata Rows
                      Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.dashboard_outlined, size: 14, color: boardColor),
                              const SizedBox(width: 4),
                              Text(
                                boardTitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: boardColor,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.event_outlined, size: 14, color: textTertiary),
                              const SizedBox(width: 4),
                              Text(
                                task.dueDate != null
                                    ? 'Due: ${_formatFullDateTime(task.dueDate!)}'
                                    : 'No due date',
                                style: TextStyle(fontSize: 12, color: textTertiary, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                          if (task.recurrenceRule != null && task.recurrenceRule!.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.repeat_rounded, size: 14, color: activeBlue),
                                const SizedBox(width: 4),
                                Text(
                                  'Recurring: ${task.recurrenceRule}',
                                  style: TextStyle(fontSize: 12, color: activeBlue),
                                ),
                              ],
                            ),
                        ],
                      ),
                      const Divider(height: 24),

                      // Notes & Subtask Checklist
                      Flexible(
                        child: SingleChildScrollView(
                          child: Builder(
                            builder: (ctx) {
                              final notesPayload = TaskSubitem.decodeNotes(task.notes);
                              final hasNotes = notesPayload.userNotes != null && notesPayload.userNotes!.trim().isNotEmpty;
                              final hasSubitems = notesPayload.hasSubitems;

                              if (!hasNotes && !hasSubitems) {
                                return Text(
                                  'No additional notes or subtasks provided.',
                                  style: TextStyle(fontSize: 14, color: textTertiary, fontStyle: FontStyle.italic),
                                );
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (hasNotes) ...[
                                    Text(
                                      'DESCRIPTION / NOTES',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: textTertiary,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SelectionArea(
                                      child: Text(
                                        notesPayload.userNotes!,
                                        style: TextStyle(
                                          fontSize: 14,
                                          height: 1.5,
                                          color: textSecondary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  if (hasSubitems) ...[
                                    Row(
                                      children: [
                                        Text(
                                          'SUBTASKS (${notesPayload.completedCount}/${notesPayload.totalCount})',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: textTertiary,
                                            letterSpacing: 0.8,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(4),
                                            child: LinearProgressIndicator(
                                              value: notesPayload.progress,
                                              minHeight: 5,
                                              backgroundColor: borderClr,
                                              valueColor: AlwaysStoppedAnimation<Color>(
                                                notesPayload.allCompleted ? successClr : activeBlue,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    ...notesPayload.subitems.asMap().entries.map((entry) {
                                      final idx = entry.key;
                                      final sub = entry.value;
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 3),
                                        child: InkWell(
                                          onTap: () {
                                            final subitems = List<TaskSubitem>.from(notesPayload.subitems);
                                            subitems[idx] = sub.copyWith(isDone: !sub.isDone);
                                            final sorted = TaskSubitem.sortSubtasks(subitems);
                                            final enc = TaskSubitem.encodeNotes(
                                              userNotes: notesPayload.userNotes,
                                              subitems: sorted,
                                            );
                                            final allDone = sorted.isNotEmpty && sorted.every((s) => s.isDone);
                                            final anyDone = sorted.any((s) => s.isDone);
                                            final newStatus = allDone
                                                ? 'done'
                                                : (anyDone ? 'in_progress' : (task.status == 'done' ? 'todo' : task.status));
                                            ref.read(taskRepositoryProvider).updateTask(
                                              task.copyWith(
                                                notes: enc.isNotEmpty ? Value(enc) : const Value.absent(),
                                                status: newStatus,
                                              ),
                                            );
                                          },
                                          borderRadius: BorderRadius.circular(6),
                                          child: Row(
                                            children: [
                                              CustomCircularCheckbox(
                                                isChecked: sub.isDone,
                                                size: 18,
                                                activeColor: successClr,
                                                borderColor: textTertiary,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  sub.title,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: sub.isDone ? textTertiary : textPrimary,
                                                    decoration: sub.isDone ? TextDecoration.lineThrough : null,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Toolbar
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                        decoration: BoxDecoration(
                          color: isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceSunkenLight,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderClr),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ActionButton(
                              icon: Icons.center_focus_strong_rounded,
                              label: 'Focus',
                              color: activeBlue,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                ref.read(routerProvider).push('/task/${task.id}/focus');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.copy_rounded,
                              label: 'Copy',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                final decoded = TaskSubitem.decodeNotes(task.notes);
                                final subStr = decoded.hasSubitems
                                    ? '\nSubtasks:\n${decoded.subitems.map((s) => '${s.isDone ? "[x]" : "[ ]"} ${s.title}').join('\n')}'
                                    : '';
                                final notesStr = decoded.userNotes != null ? '\nNotes: ${decoded.userNotes}' : '';
                                copyToClipboard(context, 'Task: ${task.title}\nStatus: $statusLabel$notesStr$subStr');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.share_outlined,
                              label: 'Share',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                final decoded = TaskSubitem.decodeNotes(task.notes);
                                final subStr = decoded.hasSubitems
                                    ? '\nSubtasks:\n${decoded.subitems.map((s) => '${s.isDone ? "[x]" : "[ ]"} ${s.title}').join('\n')}'
                                    : '';
                                final notesStr = decoded.userNotes != null ? '\nNotes: ${decoded.userNotes}' : '';
                                shareContent(context, 'Task: ${task.title}\nStatus: $statusLabel$notesStr$subStr');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.edit_outlined,
                              label: 'Edit',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                ref.read(routerProvider).push('/task/${task.id}');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete',
                              color: EpicordiaColors.errorLight,
                              onTap: () async {
                                Navigator.of(ctx).pop();
                                final confirm = await _showDeleteConfirmDialog(rootNavigatorKey.currentContext ?? context, 'Task');
                                if (confirm == true) {
                                  await ref.read(taskRepositoryProvider).deleteTask(task.id);
                                  FeedbackService.showSuccess('Task deleted');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Displays a floating detail popup for a Schedule Slot over a blurred background.
  static void showScheduleDetailDialog({
    required BuildContext context,
    required WidgetRef ref,
    required TimetableSlotEntity slot,
  }) {
    const dayNames = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
    ];
    final dayName = (slot.dayOfWeek >= 1 && slot.dayOfWeek <= 7)
        ? dayNames[slot.dayOfWeek - 1]
        : 'Day ${slot.dayOfWeek}';

    Color accentColor = EpicordiaColors.blue600;
    if (slot.colorTag != null && slot.colorTag!.isNotEmpty) {
      try {
        accentColor = Color(int.parse(slot.colorTag!.replaceFirst('#', '0xff')));
      } catch (_) {}
    }

    showGeneralDialog(
      context: rootNavigatorKey.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Schedule Details',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: FadeTransition(
            opacity: anim1,
            child: ScaleTransition(
              scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
              child: Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderClr, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Badge & Close
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: accentColor.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: accentColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  dayName.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: accentColor,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              ref.read(routerProvider).push('/epi', extra: {
                                'prompt': 'Help me prepare for my schedule session: "${slot.title}" ($dayName ${slot.startTime}-${slot.endTime})',
                              });
                            },
                            icon: Icon(Icons.auto_awesome, size: 14, color: activeBlue),
                            label: Text(
                              'Ask Epi',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: activeBlue,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(Icons.close, size: 20, color: textTertiary),
                            onPressed: () => Navigator.of(ctx).pop(),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Title
                      Text(
                        slot.title,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Time range & location
                      Row(
                        children: [
                          Icon(Icons.access_time_filled, size: 14, color: accentColor),
                          const SizedBox(width: 6),
                          Text(
                            '${slot.startTime} - ${slot.endTime}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: accentColor,
                            ),
                          ),
                        ],
                      ),
                      if (slot.location != null && slot.location!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(Icons.location_on, size: 14, color: textTertiary),
                            const SizedBox(width: 6),
                            Text(
                              slot.location!,
                              style: TextStyle(fontSize: 13, color: textSecondary),
                            ),
                          ],
                        ),
                      ],
                      const Divider(height: 24),

                      // Notes / description
                      Flexible(
                        child: SingleChildScrollView(
                          child: SelectionArea(
                            child: Text(
                              (slot.notes != null && slot.notes!.trim().isNotEmpty)
                                  ? slot.notes!
                                  : 'No additional details for this schedule event.',
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Toolbar
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                        decoration: BoxDecoration(
                          color: isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceSunkenLight,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderClr),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ActionButton(
                              icon: Icons.copy_rounded,
                              label: 'Copy',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                copyToClipboard(context, '${slot.title}\nDay: $dayName\nTime: ${slot.startTime} - ${slot.endTime}\nLocation: ${slot.location ?? ''}');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.share_outlined,
                              label: 'Share',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                shareContent(context, '${slot.title}\nDay: $dayName\nTime: ${slot.startTime} - ${slot.endTime}\nLocation: ${slot.location ?? ''}');
                              },
                            ),
                            _ActionButton(
                              icon: Icons.edit_calendar_rounded,
                              label: 'Edit',
                              onTap: () {
                                Navigator.of(ctx).pop();
                                EditTimetableSlotDialog.show(rootNavigatorKey.currentContext ?? context, slot: slot);
                              },
                            ),
                            _ActionButton(
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete',
                              color: EpicordiaColors.errorLight,
                              onTap: () async {
                                Navigator.of(ctx).pop();
                                final confirm = await _showDeleteConfirmDialog(rootNavigatorKey.currentContext ?? context, 'Schedule event');
                                if (confirm == true) {
                                  await ref.read(timetableDaoProvider).deleteSlot(slot.id);
                                  await NotificationService().cancelTimetableSlotNotification(
                                    slot.id,
                                    title: slot.title,
                                  );
                                  FeedbackService.showSuccess('Schedule event deleted');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Displays a floating detail popup for a Board over a blurred background.
  static void showBoardDetailDialog({
    required BuildContext context,
    required WidgetRef ref,
    required BoardEntity board,
    Color? boardColor,
  }) {
    showGeneralDialog(
      context: rootNavigatorKey.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Board Details',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;
        final clr = boardColor ?? activeBlue;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: FadeTransition(
            opacity: anim1,
            child: ScaleTransition(
              scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
              child: Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderClr, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: StreamBuilder<List<PinEntity>>(
                    stream: ref.watch(pinRepositoryProvider).watchPinsForBoard(board.id),
                    builder: (context, pinSnapshot) {
                      final pins = pinSnapshot.data ?? const <PinEntity>[];

                      return StreamBuilder<List<TaskEntity>>(
                        stream: ref.watch(taskRepositoryProvider).watchTasksForBoard(board.id),
                        builder: (context, taskSnapshot) {
                          final tasks = taskSnapshot.data ?? const <TaskEntity>[];
                          final pinIds = pins.map((p) => p.id).toSet();
                          final standaloneTasks = tasks.where((t) => t.pinId == null || !pinIds.contains(t.pinId)).toList();

                          final noteCount = pins.where((p) => p.type == 'note').length;
                          final taskCount = pins.where((p) => p.type == 'task' || p.type == 'tasklist' || p.type == 'checklist').length + standaloneTasks.length;
                          final frameCount = pins.where((p) => p.type == 'frame').length;
                          final totalCount = pins.length + standaloneTasks.length;

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Header Badge & Close
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: clr.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: clr.withValues(alpha: 0.3)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.dashboard_outlined, size: 14, color: clr),
                                        const SizedBox(width: 5),
                                        Text(
                                          'BOARD',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.5,
                                            color: clr,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 20),
                                    color: textTertiary,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    onPressed: () => Navigator.of(ctx).pop(),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Board Title
                              Text(
                                board.title,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),

                              // Stats Summary
                              Text(
                                '$totalCount items • $noteCount notes • $taskCount tasks • $frameCount frames',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textSecondary,
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Preview Box
                              Expanded(
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceSunkenLight,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: borderClr),
                                  ),
                                  child: pins.isEmpty && standaloneTasks.isEmpty
                                      ? Center(
                                          child: Text(
                                            'No items on this board canvas yet.',
                                            style: TextStyle(fontSize: 12, color: textTertiary),
                                          ),
                                        )
                                      : ListView(
                                          children: [
                                            ...pins.take(5).map((pin) {
                                              return Padding(
                                                padding: const EdgeInsets.symmetric(vertical: 4),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      pin.type == 'note'
                                                          ? Icons.sticky_note_2_outlined
                                                          : pin.type == 'frame'
                                                              ? Icons.view_column_outlined
                                                              : Icons.check_circle_outline,
                                                      size: 15,
                                                      color: clr,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        pin.content?.split('\n').first ?? 'Untitled item',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(fontSize: 12, color: textPrimary),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }),
                                            ...standaloneTasks.take(3).map((t) {
                                              return Padding(
                                                padding: const EdgeInsets.symmetric(vertical: 4),
                                                child: Row(
                                                  children: [
                                                    Icon(Icons.check_circle_outline, size: 15, color: clr),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        t.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(fontSize: 12, color: textPrimary),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Quick Action Toolbar
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                                decoration: BoxDecoration(
                                  color: isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceSunkenLight,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderClr),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  children: [
                                    _ActionButton(
                                      icon: Icons.launch_rounded,
                                      label: 'Open',
                                      color: activeBlue,
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        ref.read(routerProvider).push('/board/${board.id}');
                                      },
                                    ),
                                    _ActionButton(
                                      icon: Icons.edit_rounded,
                                      label: 'Rename',
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        showRenameBoardDialog(context: rootNavigatorKey.currentContext ?? context, ref: ref, board: board);
                                      },
                                    ),
                                    _ActionButton(
                                      icon: Icons.copy_rounded,
                                      label: 'Copy Info',
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        copyToClipboard(context, 'Board: ${board.title} ($totalCount items)');
                                      },
                                    ),
                                    _ActionButton(
                                      icon: Icons.delete_outline_rounded,
                                      label: 'Delete',
                                      color: EpicordiaColors.errorLight,
                                      onTap: () async {
                                        Navigator.of(ctx).pop();
                                        final confirm = await _showDeleteConfirmDialog(rootNavigatorKey.currentContext ?? context, 'Board');
                                        if (confirm == true) {
                                          await ref.read(boardRepositoryProvider).deleteBoard(board.id);
                                          FeedbackService.showSuccess('Board "${board.title}" deleted');
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Displays a dialog to edit/rename a board's title.
  static Future<void> showRenameBoardDialog({
    required BuildContext context,
    required WidgetRef ref,
    required BoardEntity board,
  }) async {
    final controller = TextEditingController(text: board.title);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

    final newTitle = await showDialog<String>(
      context: rootNavigatorKey.currentContext ?? context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Rename Board', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            hintText: 'Board name...',
            isDense: true,
          ),
          onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: activeBlue, foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newTitle != null && newTitle.isNotEmpty && newTitle != board.title) {
      await ref.read(boardRepositoryProvider).updateBoard(
        board.copyWith(
          title: newTitle,
          modifiedAt: DateTime.now(),
        ),
      );
      FeedbackService.showSuccess('Board renamed to "$newTitle"');
    }
  }

  /// Displays a double-tap action menu modal sheet over a blurred background.
  static void showDoubleTapMenu({
    required BuildContext context,
    required String title,
    required String subtitle,
    required List<DoubleTapMenuItem> items,
  }) {
    showGeneralDialog(
      context: rootNavigatorKey.currentContext ?? context,
      barrierDismissible: true,
      barrierLabel: 'Action Menu',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: FadeTransition(
            opacity: anim1,
            child: ScaleTransition(
              scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutBack),
              child: Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 380),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderClr, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => Navigator.of(ctx).pop(),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      if (subtitle.isNotEmpty) ...[
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const Divider(height: 20),
                      Column(
                        children: items.map((item) {
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: (item.color ?? textPrimary).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                item.icon,
                                size: 18,
                                color: item.color ?? textPrimary,
                              ),
                            ),
                            title: Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: item.color ?? textPrimary,
                              ),
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              item.onTap();
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Clipboard & Share helpers ──────────────────────────────
  static void copyToClipboard(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    FeedbackService.showSuccess('Copied to clipboard!');
  }

  static void shareContent(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    FeedbackService.showInfo('Content ready to share (copied to clipboard)!');
  }

  static Future<bool?> showDeleteConfirmDialog(BuildContext context, String itemType) {
    return showDialog<bool>(
      context: rootNavigatorKey.currentContext ?? context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $itemType'),
        content: Text('Are you sure you want to delete this $itemType? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: EpicordiaColors.errorLight),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  static Future<bool?> _showDeleteConfirmDialog(BuildContext context, String itemType) =>
      showDeleteConfirmDialog(context, itemType);

  /// Displays a modal sheet to pin a note/item to a board or move it to Inbox (Unpinned).
  static void showPinToBoardModal({
    required BuildContext context,
    required WidgetRef ref,
    required PinEntity note,
  }) {
    showModalBottomSheet(
      context: rootNavigatorKey.currentContext ?? context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

        final boardsAsync = ref.watch(allBoardsProvider);
        final boards = boardsAsync.value ?? [];

        return Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: borderClr, width: 1.5),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderClr,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.push_pin_rounded, color: activeBlue, size: 22),
                  const SizedBox(width: 10),
                  Text(
                    'Pin Note to Board',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Select a board to pin this note for quick access on your workspace canvas.',
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              const SizedBox(height: 16),
              // Option 1: Inbox (Unpinned)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                tileColor: note.boardId == null ? activeBlue.withValues(alpha: 0.12) : null,
                leading: Icon(
                  Icons.inbox_rounded,
                  color: note.boardId == null ? activeBlue : textSecondary,
                ),
                title: Text(
                  'Inbox (Unpinned)',
                  style: TextStyle(
                    fontWeight: note.boardId == null ? FontWeight.bold : FontWeight.normal,
                    color: note.boardId == null ? activeBlue : textPrimary,
                  ),
                ),
                trailing: note.boardId == null
                    ? Icon(Icons.check_circle, color: activeBlue, size: 20)
                    : null,
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final updated = note.copyWith(boardId: const Value(null));
                  await ref.read(pinRepositoryProvider).updatePin(updated);
                  if (context.mounted) {
                    FeedbackService.showSuccess('Note unpinned (moved to Inbox)');
                  }
                },
              ),
              const Divider(height: 16),
              if (boards.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('No boards created yet.', style: TextStyle(color: textSecondary, fontSize: 13)),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: boards.length,
                    itemBuilder: (context, index) {
                      final board = boards[index];
                      final isSelected = note.boardId == board.id;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        tileColor: isSelected ? activeBlue.withValues(alpha: 0.12) : null,
                        leading: Icon(
                          Icons.dashboard_customize_outlined,
                          color: isSelected ? activeBlue : textSecondary,
                        ),
                        title: Text(
                          board.title,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? activeBlue : textPrimary,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(Icons.check_circle, color: activeBlue, size: 20)
                            : null,
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          final updated = note.copyWith(boardId: Value(board.id));
                          await ref.read(pinRepositoryProvider).updatePin(updated);
                          if (context.mounted) {
                            FeedbackService.showSuccess('Pinned to "${board.title}"');
                          }
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _formatDate(DateTime date) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  static String _formatFullDateTime(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final ampm = date.hour >= 12 ? 'PM' : 'AM';
    final minute = date.minute.toString().padLeft(2, '0');
    return '${_formatDate(date)} at $hour:$minute $ampm';
  }
}

class DoubleTapMenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  DoubleTapMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultClr = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final clr = color ?? defaultClr;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: clr),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: clr),
            ),
          ],
        ),
      ),
    );
  }
}
