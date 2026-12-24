import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/app_lock_provider.dart';
import '../../../core/cloud_sync_provider.dart';
import '../../../core/feedback_service.dart';
import '../../../core/theme.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/pin_repository.dart';
import '../../../domain/models/note_model.dart';
import '../../../domain/state/note_folders_provider.dart';
import '../../screens/pin_lock_screen.dart';
import '../core/epicordia_folder_artwork.dart';

enum ExplorerSegment { folders, tags }

/// Typed drag payload supporting both individual notes and folders.
class _ExplorerDragPayload {
  final bool isFolder;
  final String idOrPath;
  final String label;

  const _ExplorerDragPayload.note({
    required String noteId,
    required this.label,
  })  : isFolder = false,
        idOrPath = noteId;

  const _ExplorerDragPayload.folder({
    required String folderPath,
    required this.label,
  })  : isFolder = true,
        idOrPath = folderPath;
}

class _FolderTreeNode {
  final String name;
  final String fullPath;
  final Map<String, _FolderTreeNode> subfolders = {};
  final List<PinEntity> notes = [];

  _FolderTreeNode({required this.name, required this.fullPath});

  int get totalNotesCount {
    int count = notes.length;
    for (final sub in subfolders.values) {
      count += sub.totalNotesCount;
    }
    return count;
  }
}

class TreeGuidePainter extends CustomPainter {
  final bool isLast;
  final List<bool> ancestorIsLast;
  final Color lineColor;

  TreeGuidePainter({
    required this.isLast,
    required this.ancestorIsLast,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const levelWidth = 16.0;

    for (int i = 0; i < ancestorIsLast.length; i++) {
      if (!ancestorIsLast[i]) {
        final x = (i + 0.5) * levelWidth;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
    }

    final currentX = (ancestorIsLast.length + 0.5) * levelWidth;
    final midY = size.height / 2;

    canvas.drawLine(Offset(currentX, 0), Offset(currentX, isLast ? midY : size.height), paint);
    canvas.drawLine(Offset(currentX, midY), Offset(currentX + 8, midY), paint);
  }

  @override
  bool shouldRepaint(covariant TreeGuidePainter oldDelegate) =>
      oldDelegate.isLast != isLast ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.ancestorIsLast != ancestorIsLast;
}

class NoteExplorerSidebar extends ConsumerStatefulWidget {
  final String? activeNoteId;
  final void Function(String id, String title) onNoteSelected;
  final void Function({String? folder}) onNewNote;
  final VoidCallback? onCollapse;
  final double width;

  const NoteExplorerSidebar({
    super.key,
    required this.activeNoteId,
    required this.onNoteSelected,
    required this.onNewNote,
    this.onCollapse,
    this.width = 272,
  });

  @override
  ConsumerState<NoteExplorerSidebar> createState() => _NoteExplorerSidebarState();
}

class _NoteExplorerSidebarState extends ConsumerState<NoteExplorerSidebar> {
  final _searchController = TextEditingController();
  ExplorerSegment _currentSegment = ExplorerSegment.folders;
  bool _isUnfiledExpanded = true;
  bool _isDragging = false;

  bool get _useImmediateDrag {
    if (kIsWeb) return true;
    final platform = defaultTargetPlatform;
    return platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux;
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleSelectNote(PinEntity note, String displayTitle) async {
    if (note.isLocked) {
      final unlockedIds = ref.read(unlockedNoteIdsProvider);
      if (!unlockedIds.contains(note.id)) {
        final appLock = ref.read(appLockProvider);
        bool? verified;
        if (!appLock.hasPin) {
          verified = await PinLockScreen.showCreate(context, enableAppLock: false);
        } else {
          verified = await PinLockScreen.showVerify(context);
        }
        if (verified != true || !mounted) return;
        ref.read(unlockedNoteIdsProvider.notifier).markUnlocked(note.id);
      }
    }
    widget.onNoteSelected(note.id, displayTitle);
  }

  Future<void> _toggleIndividualNoteLock(PinEntity note) async {
    final appLock = ref.read(appLockProvider);
    if (!note.isLocked) {
      if (!appLock.hasPin) {
        final created = await PinLockScreen.showCreate(context, enableAppLock: false);
        if (created != true) return;
      }
      await ref.read(pinRepositoryProvider).updatePin(
            note.copyWith(isLocked: true, modifiedAt: DateTime.now()),
          );
      ref.read(unlockedNoteIdsProvider.notifier).lockNote(note.id);
      if (mounted) {
        FeedbackService.showSuccess('Note locked', context: context);
      }
    } else {
      if (appLock.hasPin) {
        final verified = await PinLockScreen.showVerify(context);
        if (verified != true) return;
      }
      await ref.read(pinRepositoryProvider).updatePin(
            note.copyWith(isLocked: false, modifiedAt: DateTime.now()),
          );
      if (mounted) {
        FeedbackService.showSuccess('Note unlocked', context: context);
      }
    }
  }

  void _showCreateFolderDialog(BuildContext context, {String? parentPath}) {
    final controller = TextEditingController();
    final isSubfolder = parentPath != null && parentPath.isNotEmpty;

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(isSubfolder ? 'New Subfolder in "$parentPath"' : 'New Folder'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Folder name...',
              prefixText: isSubfolder ? '$parentPath/' : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final name = controller.text.trim();
                if (name.isNotEmpty) {
                  ref.read(noteFoldersProvider.notifier).createFolder(
                        name,
                        parentPath: parentPath,
                      );
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );
  }

  void _showRenameFolderDialog(BuildContext context, String currentPath) {
    final currentName = currentPath.split('/').last;
    final controller = TextEditingController(text: currentName);

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Rename "$currentName"'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'New folder name...',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final newName = controller.text.trim();
                if (newName.isNotEmpty && newName != currentName) {
                  ref.read(noteFoldersProvider.notifier).renameFolder(currentPath, newName);
                  Navigator.of(ctx).pop();
                }
              },
              child: const Text('Rename'),
            ),
          ],
        );
      },
    );
  }

  void _showDeleteFolderDialog(BuildContext context, String folderPath) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Delete "$folderPath"?'),
          content: const Text(
            'This folder and all its subfolders will be deleted. Any notes inside will safely become unfiled.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                ref.read(noteFoldersProvider.notifier).deleteFolder(folderPath);
                Navigator.of(ctx).pop();
              },
              child: const Text(
                'Delete',
                style: TextStyle(color: EpicordiaColors.errorLight),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showMoveNoteDialog(BuildContext context, PinEntity note) {
    final foldersState = ref.watch(noteFoldersProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    'Move Note to Folder',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                ListTile(
                  leading: Icon(Icons.folder_off_outlined, color: note.folder == null ? activeBlue : null),
                  title: const Text('No Folder (Unfiled)'),
                  trailing: note.folder == null ? Icon(Icons.check, color: activeBlue) : null,
                  onTap: () {
                    ref.read(noteFoldersProvider.notifier).moveNoteToFolder(note.id, null);
                    Navigator.of(ctx).pop();
                  },
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: foldersState.customFolders.map((f) {
                      final isCurrent = note.folder == f;
                      return ListTile(
                        leading: Icon(Icons.folder_outlined, color: isCurrent ? activeBlue : null),
                        title: Text(f),
                        trailing: isCurrent ? Icon(Icons.check, color: activeBlue) : null,
                        onTap: () {
                          ref.read(noteFoldersProvider.notifier).moveNoteToFolder(note.id, f);
                          Navigator.of(ctx).pop();
                        },
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _wrapDraggable({
    required _ExplorerDragPayload payload,
    required Color activeBlue,
    required Widget child,
  }) {
    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: activeBlue,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              payload.isFolder ? Icons.folder_rounded : Icons.description_rounded,
              size: 14,
              color: Colors.white,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                payload.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final childWhenDragging = Opacity(opacity: 0.35, child: child);

    if (_useImmediateDrag) {
      return Draggable<_ExplorerDragPayload>(
        data: payload,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () => setState(() => _isDragging = true),
        onDragEnd: (_) => setState(() => _isDragging = false),
        onDraggableCanceled: (_, _) => setState(() => _isDragging = false),
        feedback: feedback,
        childWhenDragging: childWhenDragging,
        child: child,
      );
    }

    return LongPressDraggable<_ExplorerDragPayload>(
      data: payload,
      delay: const Duration(milliseconds: 180),
      hapticFeedbackOnStart: true,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => setState(() => _isDragging = true),
      onDragEnd: (_) => setState(() => _isDragging = false),
      onDraggableCanceled: (_, _) => setState(() => _isDragging = false),
      feedback: feedback,
      childWhenDragging: childWhenDragging,
      child: child,
    );
  }

  Widget _buildNoteRow(
    BuildContext context, {
    required PinEntity note,
    required bool isDark,
    required Color activeBlue,
    required Color textPrimary,
    required Color textSecondary,
    required Color textTertiary,
    required Color borderClr,
    required bool isLast,
    required List<bool> ancestorIsLast,
    String? folderBadge,
  }) {
    final isSelected = widget.activeNoteId == note.id;
    final title = NoteDocument.extractTitle(note.content ?? '');
    final displayTitle = title.trim().isEmpty ? 'Untitled Note' : title.trim();

    final rowContent = InkWell(
      onTap: () => _handleSelectNote(note, displayTitle),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? activeBlue.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            if (ancestorIsLast.isNotEmpty)
              CustomPaint(
                size: Size(ancestorIsLast.length * 16.0 + 8.0, 32),
                painter: TreeGuidePainter(
                  isLast: isLast,
                  ancestorIsLast: ancestorIsLast.sublist(0, ancestorIsLast.length - 1),
                  lineColor: borderClr.withValues(alpha: 0.45),
                ),
              ),
            Icon(
              note.isLocked ? Icons.lock_outline : Icons.description_outlined,
              size: 14,
              color: isSelected ? activeBlue : (note.isLocked ? activeBlue.withValues(alpha: 0.8) : textTertiary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected ? activeBlue : textPrimary,
                ),
              ),
            ),
            if (folderBadge != null) ...[
              const SizedBox(width: 4),
              Text(
                folderBadge,
                style: TextStyle(fontSize: 10, color: textTertiary),
              ),
            ],
            PopupMenuButton<String>(
              iconSize: 14,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'Note Options',
              icon: Icon(Icons.more_horiz, size: 14, color: textTertiary.withValues(alpha: 0.55)),
              onSelected: (val) async {
                if (val == 'lock') {
                  await _toggleIndividualNoteLock(note);
                } else if (val == 'move') {
                  if (context.mounted) _showMoveNoteDialog(context, note);
                } else if (val == 'delete') {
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
                        size: 15,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        note.isLocked ? 'Unlock note' : 'Lock note',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'move',
                  child: Row(
                    children: [
                      Icon(Icons.drive_file_move_outlined, size: 15),
                      SizedBox(width: 8),
                      Text('Move to folder...', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, size: 15, color: EpicordiaColors.errorLight),
                      const SizedBox(width: 8),
                      Text('Delete', style: TextStyle(fontSize: 12, color: EpicordiaColors.errorLight)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    return _wrapDraggable(
      payload: _ExplorerDragPayload.note(noteId: note.id, label: displayTitle),
      activeBlue: activeBlue,
      child: rowContent,
    );
  }

  Widget _buildTreeNode(
    BuildContext context, {
    required _FolderTreeNode node,
    required bool isDark,
    required Color activeBlue,
    required Color textPrimary,
    required Color textSecondary,
    required Color textTertiary,
    required Color borderClr,
    required Set<String> expandedFolders,
    required bool isLast,
    required List<bool> ancestorIsLast,
  }) {
    final isExpanded = expandedFolders.contains(node.fullPath);
    final totalCount = node.totalNotesCount;
    final badgeBg = isDark ? const Color(0xFF232733) : const Color(0xFFE6E7ED);

    final syncState = ref.watch(cloudSyncProvider);
    final rootSegment = node.fullPath.split('/').first;
    bool hasAnySyncedNote(_FolderTreeNode n) {
      if (n.notes.any((note) => syncState.selection.noteIds.contains(note.id))) {
        return true;
      }
      for (final sub in n.subfolders.values) {
        if (hasAnySyncedNote(sub)) return true;
      }
      return false;
    }
    final isSyncedFolder = syncState.isConnected &&
        (syncState.syncedDeviceFolders.contains(rootSegment) ||
            (syncState.selection.isAllData && totalCount > 0) ||
            hasAnySyncedNote(node));

    final sortedSubfolders = node.subfolders.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final totalChildren = sortedSubfolders.length + node.notes.length;

    // IMPORTANT: DragTarget wraps ONLY the folder header row (not the nested children)
    // to eliminate nested DragTarget hit-test conflicts and hover flicker!
    final folderHeader = DragTarget<_ExplorerDragPayload>(
      onWillAcceptWithDetails: (details) {
        final payload = details.data;
        if (!payload.isFolder) return payload.idOrPath.isNotEmpty;
        final src = payload.idOrPath;
        if (src == node.fullPath) return false;
        if (node.fullPath.startsWith('$src/')) return false;
        // Already direct child of this folder?
        final parentOfSrc = src.contains('/') ? src.substring(0, src.lastIndexOf('/')) : '';
        if (parentOfSrc == node.fullPath) return false;
        return true;
      },
      onAcceptWithDetails: (details) async {
        final payload = details.data;
        if (payload.isFolder) {
          await ref.read(noteFoldersProvider.notifier).moveFolder(payload.idOrPath, node.fullPath);
        } else {
          await ref.read(noteFoldersProvider.notifier).moveNoteToFolder(payload.idOrPath, node.fullPath);
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isHovered = candidateData.isNotEmpty;

        final headerTile = AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 34,
          decoration: BoxDecoration(
            color: isHovered ? activeBlue.withValues(alpha: 0.20) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: isHovered ? Border.all(color: activeBlue, width: 1.4) : null,
          ),
          child: InkWell(
            onTap: () => ref.read(noteFoldersProvider.notifier).toggleFolder(node.fullPath),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  if (ancestorIsLast.isNotEmpty)
                    CustomPaint(
                      size: Size(ancestorIsLast.length * 16.0 + 8.0, 34),
                      painter: TreeGuidePainter(
                        isLast: isLast,
                        ancestorIsLast: ancestorIsLast.sublist(0, ancestorIsLast.length - 1),
                        lineColor: borderClr.withValues(alpha: 0.45),
                      ),
                    ),
                  Icon(
                    isExpanded || isHovered ? Icons.folder_open_rounded : Icons.folder_rounded,
                    size: 16,
                    color: activeBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  if (isSyncedFolder) ...[
                    const SizedBox(width: 4),
                    const Tooltip(
                      message: 'Synced with Google Drive',
                      child: GoogleDriveMiniIcon(size: 13),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$totalCount',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: textTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  PopupMenuButton<String>(
                    iconSize: 14,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Folder Options',
                    icon: Icon(Icons.more_horiz, size: 14, color: textTertiary.withValues(alpha: 0.55)),
                    onSelected: (val) {
                      if (val == 'new_note') {
                        widget.onNewNote(folder: node.fullPath);
                      } else if (val == 'new_subfolder') {
                        _showCreateFolderDialog(context, parentPath: node.fullPath);
                      } else if (val == 'rename') {
                        _showRenameFolderDialog(context, node.fullPath);
                      } else if (val == 'delete') {
                        _showDeleteFolderDialog(context, node.fullPath);
                      }
                    },
                    itemBuilder: (ctx) => [
                      const PopupMenuItem(
                        value: 'new_note',
                        child: Row(
                          children: [
                            Icon(Icons.note_add_outlined, size: 15),
                            SizedBox(width: 8),
                            Text('New note in folder', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'new_subfolder',
                        child: Row(
                          children: [
                            Icon(Icons.create_new_folder_outlined, size: 15),
                            SizedBox(width: 8),
                            Text('New subfolder inside...', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'rename',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 15),
                            SizedBox(width: 8),
                            Text('Rename folder', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline, size: 15, color: EpicordiaColors.errorLight),
                            const SizedBox(width: 8),
                            Text('Delete folder', style: TextStyle(fontSize: 12, color: EpicordiaColors.errorLight)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

        return _wrapDraggable(
          payload: _ExplorerDragPayload.folder(folderPath: node.fullPath, label: node.name),
          activeBlue: activeBlue,
          child: headerTile,
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        folderHeader,
        if (isExpanded) ...[
          for (int i = 0; i < sortedSubfolders.length; i++)
            _buildTreeNode(
              context,
              node: sortedSubfolders[i],
              isDark: isDark,
              activeBlue: activeBlue,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
              textTertiary: textTertiary,
              borderClr: borderClr,
              expandedFolders: expandedFolders,
              isLast: (i == sortedSubfolders.length - 1) && node.notes.isEmpty,
              ancestorIsLast: [...ancestorIsLast, isLast],
            ),
          for (int j = 0; j < node.notes.length; j++)
            _buildNoteRow(
              context,
              note: node.notes[j],
              isDark: isDark,
              activeBlue: activeBlue,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
              textTertiary: textTertiary,
              borderClr: borderClr,
              isLast: j == node.notes.length - 1,
              ancestorIsLast: [...ancestorIsLast, isLast],
            ),
          if (totalChildren == 0)
            Padding(
              padding: EdgeInsets.only(left: (ancestorIsLast.length + 1) * 16.0 + 12.0, top: 3, bottom: 4),
              child: InkWell(
                onTap: () => widget.onNewNote(folder: node.fullPath),
                child: Text(
                  'Empty • Tap to add note',
                  style: TextStyle(
                    fontSize: 11,
                    fontStyle: FontStyle.italic,
                    color: textTertiary.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final notesAsync = ref.watch(allNotesProvider);
    final foldersState = ref.watch(noteFoldersProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgSidebar = isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight;
    final searchBg = isDark ? const Color(0xFF1A2233) : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        color: bgSidebar,
        border: Border(
          right: BorderSide(color: borderClr.withValues(alpha: 0.8)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header Row
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            child: Row(
              children: [
                Text(
                  'Library',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const Spacer(),
                PopupMenuButton<String>(
                  icon: Icon(Icons.add, color: textSecondary, size: 19),
                  tooltip: 'Create New...',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  iconSize: 19,
                  onSelected: (val) {
                    if (val == 'note') {
                      widget.onNewNote();
                    } else if (val == 'folder') {
                      _showCreateFolderDialog(context);
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'note',
                      child: Row(
                        children: [
                          Icon(Icons.note_add_outlined, size: 16),
                          SizedBox(width: 8),
                          Text('New Note', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'folder',
                      child: Row(
                        children: [
                          Icon(Icons.create_new_folder_outlined, size: 16),
                          SizedBox(width: 8),
                          Text('New Folder', style: TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (widget.onCollapse != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: Icon(Icons.view_sidebar_outlined, color: textSecondary, size: 17),
                    tooltip: 'Collapse Sidebar',
                    onPressed: widget.onCollapse,
                  ),
                ],
              ],
            ),
          ),

          // 2. Search Input
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Container(
              height: 32,
              decoration: BoxDecoration(
                color: searchBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderClr.withValues(alpha: 0.6)),
              ),
              child: TextField(
                controller: _searchController,
                style: TextStyle(fontSize: 12.5, color: textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search...',
                  hintStyle: TextStyle(fontSize: 12, color: textTertiary),
                  prefixIcon: Icon(Icons.search, size: 15, color: textTertiary),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.clear, size: 14, color: textTertiary),
                          onPressed: () => _searchController.clear(),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 7),
                  isDense: true,
                ),
              ),
            ),
          ),

          // 3. Segmented Switcher: [ Folders | Tags ]
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Container(
              height: 32,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: searchBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderClr.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _currentSegment = ExplorerSegment.folders),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: _currentSegment == ExplorerSegment.folders
                              ? (isDark ? const Color(0xFF283349) : Colors.white)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Folders',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: _currentSegment == ExplorerSegment.folders
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _currentSegment == ExplorerSegment.folders
                                ? textPrimary
                                : textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _currentSegment = ExplorerSegment.tags),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: _currentSegment == ExplorerSegment.tags
                              ? (isDark ? const Color(0xFF283349) : Colors.white)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Tags',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: _currentSegment == ExplorerSegment.tags
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _currentSegment == ExplorerSegment.tags
                                ? textPrimary
                                : textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 4. Explorer Tree Body
          Expanded(
            child: notesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              error: (err, stack) => Center(
                child: Text('Error loading notes', style: TextStyle(color: textTertiary, fontSize: 11)),
              ),
              data: (notes) {
                final query = _searchController.text.trim().toLowerCase();

                if (query.isNotEmpty) {
                  final filtered = notes.where((note) {
                    final title = NoteDocument.extractTitle(note.content ?? '').toLowerCase();
                    final body = NoteDocument.extractPlainText(note.content ?? '').toLowerCase();
                    return title.contains(query) || body.contains(query);
                  }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No matching notes',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final note = filtered[index];
                      return _buildNoteRow(
                        context,
                        note: note,
                        isDark: isDark,
                        activeBlue: activeBlue,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        textTertiary: textTertiary,
                        borderClr: borderClr,
                        isLast: index == filtered.length - 1,
                        ancestorIsLast: const [],
                        folderBadge: note.folder,
                      );
                    },
                  );
                }

                if (_currentSegment == ExplorerSegment.tags) {
                  final tagMap = <String, List<PinEntity>>{};
                  for (final n in notes) {
                    final tag = (n.tags != null && n.tags!.trim().isNotEmpty) ? n.tags!.trim() : 'Untagged';
                    tagMap.putIfAbsent(tag, () => []).add(n);
                  }
                  final sortedTags = tagMap.keys.toList()..sort();

                  return ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    children: sortedTags.map((tag) {
                      final tagNotes = tagMap[tag]!;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                            child: Row(
                              children: [
                                Icon(Icons.tag_rounded, size: 14, color: activeBlue),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF232733) : const Color(0xFFE6E7ED),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${tagNotes.length}',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textTertiary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...tagNotes.map((note) => _buildNoteRow(
                                context,
                                note: note,
                                isDark: isDark,
                                activeBlue: activeBlue,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                textTertiary: textTertiary,
                                borderClr: borderClr,
                                isLast: note == tagNotes.last,
                                ancestorIsLast: const [true],
                              )),
                        ],
                      );
                    }).toList(),
                  );
                }

                // Folders Segment Mode
                final rootNodes = <String, _FolderTreeNode>{};
                final allFolderPaths = <String>{...foldersState.customFolders};
                for (final n in notes) {
                  if (n.folder != null && n.folder!.trim().isNotEmpty) {
                    allFolderPaths.add(n.folder!.trim());
                  }
                }

                for (final path in allFolderPaths) {
                  final parts = path.split('/');
                  var currentPath = '';
                  var currentMap = rootNodes;
                  for (int i = 0; i < parts.length; i++) {
                    final segment = parts[i];
                    currentPath = i == 0 ? segment : '$currentPath/$segment';
                    if (!currentMap.containsKey(segment)) {
                      currentMap[segment] = _FolderTreeNode(name: segment, fullPath: currentPath);
                    }
                    currentMap = currentMap[segment]!.subfolders;
                  }
                }

                final unfiledNotes = <PinEntity>[];

                _FolderTreeNode? findNode(Map<String, _FolderTreeNode> map, List<String> segments) {
                  if (segments.isEmpty) return null;
                  final node = map[segments.first];
                  if (node == null) return null;
                  if (segments.length == 1) return node;
                  return findNode(node.subfolders, segments.sublist(1));
                }

                for (final note in notes) {
                  if (note.folder == null || note.folder!.trim().isEmpty) {
                    unfiledNotes.add(note);
                  } else {
                    final node = findNode(rootNodes, note.folder!.trim().split('/'));
                    if (node != null) {
                      node.notes.add(note);
                    } else {
                      unfiledNotes.add(note);
                    }
                  }
                }

                final sortedRootFolders = rootNodes.values.toList()
                  ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        children: [
                          for (int i = 0; i < sortedRootFolders.length; i++)
                            _buildTreeNode(
                              context,
                              node: sortedRootFolders[i],
                              isDark: isDark,
                              activeBlue: activeBlue,
                              textPrimary: textPrimary,
                              textSecondary: textSecondary,
                              textTertiary: textTertiary,
                              borderClr: borderClr,
                              expandedFolders: foldersState.expandedFolders,
                              isLast: (i == sortedRootFolders.length - 1) && unfiledNotes.isEmpty,
                              ancestorIsLast: const [],
                            ),

                          if (unfiledNotes.isNotEmpty || sortedRootFolders.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            if (sortedRootFolders.isNotEmpty)
                              DragTarget<_ExplorerDragPayload>(
                                onWillAcceptWithDetails: (details) => true,
                                onAcceptWithDetails: (details) async {
                                  final payload = details.data;
                                  if (payload.isFolder) {
                                    await ref.read(noteFoldersProvider.notifier).moveFolder(payload.idOrPath, null);
                                  } else {
                                    await ref.read(noteFoldersProvider.notifier).moveNoteToFolder(payload.idOrPath, null);
                                  }
                                },
                                builder: (context, candidateData, _) {
                                  final isHovered = candidateData.isNotEmpty;
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 120),
                                    decoration: BoxDecoration(
                                      color: isHovered
                                          ? activeBlue.withValues(alpha: 0.18)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                      border: isHovered ? Border.all(color: activeBlue, width: 1.3) : null,
                                    ),
                                    child: InkWell(
                                      onTap: () => setState(() => _isUnfiledExpanded = !_isUnfiledExpanded),
                                      borderRadius: BorderRadius.circular(6),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                        child: Row(
                                          children: [
                                            Icon(Icons.inbox_outlined, size: 15, color: textTertiary),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Unfiled Notes',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: textSecondary,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: isDark ? const Color(0xFF232733) : const Color(0xFFE6E7ED),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${unfiledNotes.length}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: textTertiary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            if (_isUnfiledExpanded || sortedRootFolders.isEmpty)
                              for (int k = 0; k < unfiledNotes.length; k++)
                                _buildNoteRow(
                                  context,
                                  note: unfiledNotes[k],
                                  isDark: isDark,
                                  activeBlue: activeBlue,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  textTertiary: textTertiary,
                                  borderClr: borderClr,
                                  isLast: k == unfiledNotes.length - 1,
                                  ancestorIsLast: const [],
                                ),
                          ],
                        ],
                      ),
                    ),

                    // Dedicated Root Drop Bar (appears cleanly while dragging)
                    if (_isDragging)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                        child: DragTarget<_ExplorerDragPayload>(
                          onWillAcceptWithDetails: (details) => true,
                          onAcceptWithDetails: (details) async {
                            final payload = details.data;
                            if (payload.isFolder) {
                              await ref.read(noteFoldersProvider.notifier).moveFolder(payload.idOrPath, null);
                            } else {
                              await ref.read(noteFoldersProvider.notifier).moveNoteToFolder(payload.idOrPath, null);
                            }
                          },
                          builder: (context, candidateData, _) {
                            final isHovered = candidateData.isNotEmpty;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                              decoration: BoxDecoration(
                                color: isHovered
                                    ? activeBlue.withValues(alpha: 0.22)
                                    : activeBlue.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isHovered ? activeBlue : activeBlue.withValues(alpha: 0.4),
                                  width: isHovered ? 1.5 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.drive_file_move_rtl_outlined, size: 15, color: activeBlue),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Drop here to move to root',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: activeBlue,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
