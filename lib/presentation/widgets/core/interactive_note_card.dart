import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme.dart';
import '../../../core/feedback_service.dart';
import '../../../core/app_lock_provider.dart';
import '../../../domain/state/journaling_provider.dart';
import '../../../core/utils/markdown_formatter.dart';
import '../../../domain/models/note_model.dart';
import '../../../domain/budget/budget_constants.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/pin_repository.dart';
import '../../screens/pin_lock_screen.dart';
import '../features/pen_drawing_overlay.dart';
import 'epicordia_card.dart';
import 'item_interaction_dialogs.dart';
import 'link_preview_dialog.dart';

class InteractiveNoteCard extends ConsumerWidget {
  final PinEntity note;
  final String boardTitle;
  final String? timeFormatted;
  final bool isExpanded;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;

  const InteractiveNoteCard({
    super.key,
    required this.note,
    required this.boardTitle,
    this.timeFormatted,
    this.isExpanded = false,
    this.onTap,
    this.onLongPress,
    this.onDoubleTap,
  });

  String _formatModified(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);
    if (difference.inMinutes < 60) {
      return 'Modified ${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return 'Modified ${difference.inHours}h ago';
    } else if (difference.inDays == 1) {
      return 'Modified Yesterday';
    } else {
      return 'Modified ${date.month}/${date.day}';
    }
  }

  Future<void> _handleTap(BuildContext context, WidgetRef ref) async {
    final lockAll = ref.read(lockAllJournalsProvider);
    final noteTags = (note.tags ?? note.colorTag ?? '').toLowerCase();
    final isJournal = noteTags.contains('journal');
    final isLocked = note.isLocked || (lockAll && isJournal);

    if (isLocked) {
      final appLock = ref.read(appLockProvider);
      bool? verified;
      if (!appLock.hasPin) {
        verified = await PinLockScreen.showCreate(context, enableAppLock: false);
      } else {
        verified = await PinLockScreen.showVerify(context);
      }
      if (verified == true && context.mounted) {
        ref.read(unlockedNoteIdsProvider.notifier).markUnlocked(note.id);
        if (onTap != null) {
          onTap!();
        } else if (note.type == BudgetConstants.pinType) {
          context.push('/budget-journal/${note.id}');
        } else {
          context.push('/note/${note.id}');
        }
      }
    } else {
      if (onTap != null) {
        onTap!();
      } else if (note.type == BudgetConstants.pinType) {
        context.push('/budget-journal/${note.id}');
      } else {
        context.push('/note/${note.id}');
      }
    }
  }

  Future<void> _toggleIndividualLock(BuildContext context, WidgetRef ref) async {
    final appLock = ref.read(appLockProvider);
    if (!note.isLocked) {
      // Locking this specific note: ensure a PIN exists (without forcing full app lock)
      if (!appLock.hasPin) {
        final created = await PinLockScreen.showCreate(context, enableAppLock: false);
        if (created != true) return;
      }
      await ref.read(pinRepositoryProvider).updatePin(
            note.copyWith(isLocked: true, modifiedAt: DateTime.now()),
          );
      ref.read(unlockedNoteIdsProvider.notifier).lockNote(note.id);
      if (context.mounted) {
        FeedbackService.showSuccess('Note locked', context: context);
      }
    } else {
      // Unlocking this specific note: verify PIN first
      if (appLock.hasPin) {
        final verified = await PinLockScreen.showVerify(context);
        if (verified != true) return;
      }
      await ref.read(pinRepositoryProvider).updatePin(
            note.copyWith(isLocked: false, modifiedAt: DateTime.now()),
          );
      if (context.mounted) {
        FeedbackService.showSuccess('Note unlocked', context: context);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lockAll = ref.watch(lockAllJournalsProvider);
    final noteTags = note.tags ?? note.colorTag ?? 'Journal';
    final isJournal = noteTags.toLowerCase().contains('journal');
    final isLocked = note.isLocked || (lockAll && isJournal);

    final rawContent = note.content ?? '';
    final payload = NoteDocument.decode(rawContent);
    final blocks = payload.blocks;
    final drawing = payload.drawing;

    String rawTitle = 'Untitled Note';
    List<NoteBlock> bodyBlocks = blocks;

    if (blocks.isNotEmpty) {
      if (blocks.first.type == BlockType.heading) {
        rawTitle = blocks.first.text.isNotEmpty ? blocks.first.text : 'Untitled Note';
        bodyBlocks = blocks.sublist(1);
      } else {
        rawTitle = blocks.first.text.isNotEmpty ? blocks.first.text : 'Untitled Note';
      }
    }

    final title = isLocked ? 'Locked Note' : rawTitle;
    final isPinned = note.boardId != null;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

    final formattedTime = timeFormatted ?? _formatModified(note.modifiedAt);

    final exportText = NoteDocument.exportToMarkdown(blocks);

    return GestureDetector(
      onTap: () => _handleTap(context, ref),
      onLongPress: isLocked
          ? null
          : (onLongPress ??
              () => ItemInteractionDialogs.showNoteDetailDialog(
                    context: context,
                    ref: ref,
                    note: note,
                    boardTitle: boardTitle,
                  )),
      onDoubleTap: isLocked
          ? null
          : (onDoubleTap ??
              () => ItemInteractionDialogs.showDoubleTapMenu(
                    context: context,
                    title: title,
                    subtitle: 'Note in $boardTitle',
                    items: [
                      DoubleTapMenuItem(
                        icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        label: isPinned ? 'Change Board / Unpin' : 'Pin to Board',
                        color: activeBlue,
                        onTap: () {
                          ItemInteractionDialogs.showPinToBoardModal(
                            context: context,
                            ref: ref,
                            note: note,
                          );
                        },
                      ),
                      DoubleTapMenuItem(
                        icon: Icons.copy_rounded,
                        label: 'Copy Note',
                        onTap: () {
                          ItemInteractionDialogs.copyToClipboard(
                            context,
                            exportText,
                          );
                        },
                      ),
                      DoubleTapMenuItem(
                        icon: Icons.share_outlined,
                        label: 'Share Note',
                        onTap: () {
                          ItemInteractionDialogs.shareContent(
                            context,
                            exportText,
                          );
                        },
                      ),
                      DoubleTapMenuItem(
                        icon: Icons.edit_note_rounded,
                        label: 'Edit Note',
                        onTap: () => context.push('/note/${note.id}'),
                      ),
                      DoubleTapMenuItem(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete Note',
                        color: EpicordiaColors.errorLight,
                        onTap: () async {
                          await ref.read(pinRepositoryProvider).deletePin(note.id);
                          if (context.mounted) {
                            FeedbackService.showSuccess('Note deleted');
                          }
                        },
                      ),
                    ],
                  )),
      child: EpicordiaCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    MarkdownFormatter.formatToTextSpan(
                      title,
                      baseStyle: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                      activeBlue: activeBlue,
                      isTitle: true,
                      onLinkTap: (label, url) => LinkPreviewDialog.show(context, label, url),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isLocked) ...[
                  Icon(Icons.lock, size: 16, color: EpicordiaColors.blue600),
                  const SizedBox(width: 6),
                ],
                if (drawing.isNotEmpty) ...[
                  Icon(Icons.gesture, size: 14, color: activeBlue),
                  const SizedBox(width: 4),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? EpicordiaColors.blue900 : EpicordiaColors.blue100,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    noteTags,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: isPinned ? 'Pinned to $boardTitle — Tap to move or unpin' : 'Pin note to board',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      ItemInteractionDialogs.showPinToBoardModal(
                        context: context,
                        ref: ref,
                        note: note,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(3.0),
                      child: Icon(
                        isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        size: 18,
                        color: isPinned ? activeBlue : textTertiary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (isLocked)
              Text(
                'Protected content. Tap to verify PIN and unlock.',
                style: TextStyle(
                  fontSize: 13,
                  color: textTertiary,
                  fontStyle: FontStyle.italic,
                  height: 1.45,
                ),
              )
            else
              Stack(
                children: [
                  if (bodyBlocks.isEmpty || bodyBlocks.every((b) => b.text.trim().isEmpty))
                    Text(
                      'No additional content',
                      style: TextStyle(
                        fontSize: 13,
                        color: textTertiary,
                        fontStyle: FontStyle.italic,
                        height: 1.45,
                      ),
                    )
                  else
                    Text.rich(
                      MarkdownFormatter.formatBlocksToTextSpan(
                        bodyBlocks,
                        baseStyle: TextStyle(
                          fontSize: 13,
                          color: textSecondary,
                          height: 1.45,
                        ),
                        activeBlue: activeBlue,
                        onLinkTap: (label, url) => LinkPreviewDialog.show(context, label, url),
                      ),
                      maxLines: isExpanded ? null : 3,
                      overflow: isExpanded ? TextOverflow.clip : TextOverflow.ellipsis,
                    ),
                  if (drawing.isNotEmpty)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: PenDrawingCanvasPainter(
                          strokes: drawing.strokes,
                          currentPoints: const [],
                          currentColor: '#16181C',
                          currentWidth: 3.0,
                          currentTool: PenTool.pen,
                          isDark: isDark,
                        ),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.access_time, size: 12, color: textTertiary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    formattedTime,
                    style: TextStyle(
                      fontSize: 11,
                      color: textTertiary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  iconSize: 16,
                  tooltip: 'Note Actions',
                  icon: Icon(
                    Icons.more_horiz,
                    size: 16,
                    color: textTertiary,
                  ),
                  onSelected: (value) async {
                    if (value == 'lock') {
                      await _toggleIndividualLock(context, ref);
                    } else if (value == 'pin') {
                      ItemInteractionDialogs.showPinToBoardModal(
                        context: context,
                        ref: ref,
                        note: note,
                      );
                    } else if (value == 'delete') {
                      await ref.read(pinRepositoryProvider).deletePin(note.id);
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'lock',
                      child: Row(
                        children: [
                          Icon(
                            note.isLocked ? Icons.lock_open_outlined : Icons.lock_outline,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            note.isLocked ? 'Unlock Note' : 'Lock Note',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'pin',
                      child: Row(
                        children: [
                          Icon(Icons.push_pin_outlined, size: 16),
                          SizedBox(width: 8),
                          Text('Pin to Board', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, size: 16, color: EpicordiaColors.errorLight),
                          const SizedBox(width: 8),
                          Text(
                            'Delete',
                            style: TextStyle(fontSize: 13, color: EpicordiaColors.errorLight),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
