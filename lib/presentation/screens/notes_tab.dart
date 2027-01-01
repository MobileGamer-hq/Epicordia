import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/repository/pin_repository.dart';
import '../../data/repository/board_repository.dart';
import '../../data/repository/budget_repository.dart';
import '../../data/database/database.dart';
import '../../domain/models/note_model.dart';
import '../../core/cloud_sync_provider.dart';
import '../../domain/state/note_folders_provider.dart';
import '../widgets/core/epicordia_folder_artwork.dart';
import '../widgets/core/interactive_note_card.dart';
import '../../core/theme.dart';

enum NoteViewMode { grid, list, detailed }

class NotesTab extends ConsumerStatefulWidget {
  const NotesTab({super.key});

  @override
  ConsumerState<NotesTab> createState() => _NotesTabState();
}

class _NotesTabState extends ConsumerState<NotesTab> {
  String _selectedFilter = 'All';
  NoteViewMode _viewMode = NoteViewMode.grid;
  String? _currentFolderPath; // null = root
  final _searchController = TextEditingController();

  final List<String> _filters = ['All', 'Journal', 'Ideas', 'Locked', 'Recent', 'Pinned'];

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {});
    });
    Future.microtask(
      () => ref.read(budgetRepositoryProvider).ensureSeeded(),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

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

  void _showCreateFolderDialog(BuildContext context, {String? parentPath}) {
    final controller = TextEditingController();
    final isSub = parentPath != null && parentPath.isNotEmpty;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isSub ? 'New Subfolder in "$parentPath"' : 'New Folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Folder name...',
            prefixText: isSub ? '$parentPath/' : null,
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
      ),
    );
  }

  void _showRenameFolderDialog(BuildContext context, String currentPath) {
    final currentName = currentPath.split('/').last;
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rename "$currentName"'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'New folder name...'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty && name != currentName) {
                ref.read(noteFoldersProvider.notifier).renameFolder(currentPath, name);
                if (_currentFolderPath == currentPath) {
                  final parts = currentPath.split('/');
                  parts[parts.length - 1] = name;
                  setState(() => _currentFolderPath = parts.join('/'));
                }
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  void _showDeleteFolderDialog(BuildContext context, String folderPath) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${folderPath.split('/').last}"?'),
        content: const Text(
          'This folder and any subfolders will be removed. Notes inside will stay safe as unfiled notes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              ref.read(noteFoldersProvider.notifier).deleteFolder(folderPath);
              if (_currentFolderPath == folderPath ||
                  (_currentFolderPath?.startsWith('$folderPath/') ?? false)) {
                setState(() => _currentFolderPath = null);
              }
              Navigator.of(ctx).pop();
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: EpicordiaColors.errorLight),
            ),
          ),
        ],
      ),
    );
  }

  void _createNewNoteInCurrentFolder() {
    if (_currentFolderPath != null && _currentFolderPath!.isNotEmpty) {
      context.push(
        Uri(
          path: '/create/note',
          queryParameters: {'folder': _currentFolderPath!},
        ).toString(),
      );
    } else {
      context.push('/create/note');
    }
  }

  @override
  Widget build(BuildContext context) {
    final notesAsync = ref.watch(allNotesProvider);
    final boardsAsync = ref.watch(allBoardsProvider);
    final foldersState = ref.watch(noteFoldersProvider);
    final syncState = ref.watch(cloudSyncProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgApp = Theme.of(context).scaffoldBackgroundColor;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final borderStrong = isDark ? EpicordiaColors.borderStrongDark : EpicordiaColors.borderStrongLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    final boardsMap = boardsAsync.value?.fold<Map<String, BoardEntity>>(
          {},
          (map, board) {
            map[board.id] = board;
            return map;
          },
        ) ??
        {};

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    if (_currentFolderPath != null) ...[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.arrow_back_rounded, color: textPrimary, size: 20),
                        tooltip: 'Back',
                        onPressed: () {
                          final parts = _currentFolderPath!.split('/');
                          setState(() {
                            _currentFolderPath = parts.length > 1
                                ? parts.sublist(0, parts.length - 1).join('/')
                                : null;
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _currentFolderPath == null
                                ? 'Notes'
                                : _currentFolderPath!.split('/').last,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                              letterSpacing: -0.3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          if (_currentFolderPath != null)
                            _BreadcrumbTrail(
                              folderPath: _currentFolderPath!,
                              textSecondary: textSecondary,
                              activeBlue: activeBlue,
                              onNavigate: (path) => setState(() => _currentFolderPath = path),
                            )
                          else
                            Text(
                              'Organize folders, thoughts, and quick ideas',
                              style: TextStyle(
                                fontSize: 13,
                                color: textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    // New Folder button
                    IconButton(
                      icon: Icon(Icons.create_new_folder_outlined, color: textSecondary, size: 21),
                      tooltip: _currentFolderPath == null ? 'New Folder' : 'New Subfolder',
                      onPressed: () => _showCreateFolderDialog(
                        context,
                        parentPath: _currentFolderPath,
                      ),
                    ),
                    // View Mode Switcher (Grid default -> List -> Detailed)
                    IconButton(
                      icon: Icon(
                        _viewMode == NoteViewMode.grid
                            ? Icons.grid_view_rounded
                            : (_viewMode == NoteViewMode.list
                                ? Icons.view_list_rounded
                                : Icons.view_headline_rounded),
                        color: textPrimary,
                        size: 22,
                      ),
                      tooltip: 'Toggle View Mode',
                      onPressed: () {
                        setState(() {
                          if (_viewMode == NoteViewMode.grid) {
                            _viewMode = NoteViewMode.list;
                          } else if (_viewMode == NoteViewMode.list) {
                            _viewMode = NoteViewMode.detailed;
                          } else {
                            _viewMode = NoteViewMode.grid;
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),
              // Search + filters
              Container(
                color: bgApp,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      style: TextStyle(color: textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Search across all notes...',
                        prefixIcon: Icon(
                          Icons.search,
                          size: 18,
                          color: textTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _filters.map((f) {
                          final selected = _selectedFilter == f;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () => setState(() => _selectedFilter = f),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: selected ? activeBlue : Colors.transparent,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: selected ? activeBlue : borderStrong,
                                  ),
                                ),
                                child: Text(
                                  f,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: selected ? Colors.white : textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
        ...notesAsync.when(
          loading: () => [
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (err, stack) => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('Error: $err')),
            ),
          ],
          data: (notes) {
            final query = _searchController.text.trim().toLowerCase();
            final isSearchingOrFiltering = query.isNotEmpty || _selectedFilter != 'All';

            // Collect all known folder paths
            final allFolderPaths = <String>{...foldersState.customFolders};
            for (final n in notes) {
              if (n.folder != null && n.folder!.trim().isNotEmpty) {
                final parts = n.folder!.trim().split('/');
                var cur = '';
                for (int i = 0; i < parts.length; i++) {
                  cur = i == 0 ? parts[0] : '$cur/${parts[i]}';
                  allFolderPaths.add(cur);
                }
              }
            }

            // Determine direct child folders at _currentFolderPath
            final visibleFolders = <String>[];
            if (!isSearchingOrFiltering) {
              for (final path in allFolderPaths) {
                if (_currentFolderPath == null) {
                  if (!path.contains('/')) visibleFolders.add(path);
                } else {
                  final prefix = '$_currentFolderPath/';
                  if (path.startsWith(prefix)) {
                    final remainder = path.substring(prefix.length);
                    if (!remainder.contains('/')) {
                      visibleFolders.add(path);
                    }
                  }
                }
              }
              visibleFolders.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
            }

            // Filter notes
            var filtered = notes.where((note) {
              if (query.isNotEmpty) {
                final title = NoteDocument.extractTitle(note.content ?? '').toLowerCase();
                final body = NoteDocument.extractPlainText(note.content ?? '').toLowerCase();
                if (!title.contains(query) && !body.contains(query)) return false;
              }
              if (!isSearchingOrFiltering) {
                final noteFolder = note.folder?.trim();
                if (_currentFolderPath == null) {
                  // At root, show unfiled notes (notes inside folders are accessible via folder cards)
                  return noteFolder == null || noteFolder.isEmpty;
                } else {
                  return noteFolder == _currentFolderPath;
                }
              }
              return true;
            }).toList();

            // Apply chip filter
            if (_selectedFilter == 'Recent') {
              filtered.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
            } else if (_selectedFilter == 'Pinned') {
              filtered = filtered.where((n) => n.boardId != null).toList();
            } else if (_selectedFilter == 'Journal') {
              filtered = filtered.where((n) {
                final t = (n.tags ?? n.colorTag ?? '').toLowerCase();
                return t.contains('journal');
              }).toList();
            } else if (_selectedFilter == 'Ideas') {
              filtered = filtered.where((n) {
                final t = (n.tags ?? n.colorTag ?? '').toLowerCase();
                final c = (n.content ?? '').toLowerCase();
                return t.contains('idea') || c.contains('idea') || c.contains('thought');
              }).toList();
            } else if (_selectedFilter == 'Locked') {
              filtered = filtered.where((n) => n.isLocked).toList();
            }

            final screenWidth = MediaQuery.of(context).size.width;
            final folderCrossAxisCount = screenWidth >= 1100
                ? 5
                : (screenWidth >= 800 ? 4 : (screenWidth >= 560 ? 3 : 2));
            final noteCrossAxisCount = screenWidth >= 1000
                ? 4
                : (screenWidth >= 600 ? 3 : 2);

            final slivers = <Widget>[];

            // 1. Folders Grid Section (with CustomPainter Folder Artwork!)
            if (visibleFolders.isNotEmpty) {
              slivers.add(
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: Row(
                      children: [
                        Text(
                          _currentFolderPath == null ? 'Folders' : 'Subfolders',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${visibleFolders.length}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );

              slivers.add(
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: folderCrossAxisCount,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.02,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final folderPath = visibleFolders[index];
                        final folderName = folderPath.split('/').last;

                        // Count notes inside this folder & all descendants
                        final folderNotes = notes.where((n) {
                          final f = n.folder?.trim();
                          return f == folderPath || (f != null && f.startsWith('$folderPath/'));
                        }).toList();
                        final subfolderCount = allFolderPaths
                            .where((p) => p.startsWith('$folderPath/'))
                            .length;
                        final hasLocked = folderNotes.any((n) => n.isLocked);
                        final rootSegment = folderPath.split('/').first;
                        final isSyncedFolder = syncState.isConnected &&
                            (syncState.syncedDeviceFolders.contains(rootSegment) ||
                                (syncState.selection.isAllData && folderNotes.isNotEmpty) ||
                                folderNotes.any(
                                  (n) => syncState.selection.noteIds.contains(n.id),
                                ));

                        return _FolderGridCard(
                          folderName: folderName,
                          folderPath: folderPath,
                          noteCount: folderNotes.length,
                          subfolderCount: subfolderCount,
                          hasLockedNotes: hasLocked,
                          isSynced: isSyncedFolder,
                          onTap: () => setState(() => _currentFolderPath = folderPath),
                          onNoteDropped: (noteId) async {
                            await ref
                                .read(noteFoldersProvider.notifier)
                                .moveNoteToFolder(noteId, folderPath);
                          },
                          onCreateSubfolder: () => _showCreateFolderDialog(
                            context,
                            parentPath: folderPath,
                          ),
                          onRename: () => _showRenameFolderDialog(context, folderPath),
                          onDelete: () => _showDeleteFolderDialog(context, folderPath),
                        );
                      },
                      childCount: visibleFolders.length,
                    ),
                  ),
                ),
              );
            }

            // 2. Notes Section Header
            if (filtered.isNotEmpty || visibleFolders.isNotEmpty) {
              slivers.add(
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                    child: Row(
                      children: [
                        Text(
                          _currentFolderPath == null && !isSearchingOrFiltering
                              ? 'Notes'
                              : 'Notes',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${filtered.length}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            // 3. Notes Grid or List
            if (_viewMode == NoteViewMode.grid) {
              if (filtered.isNotEmpty) {
                slivers.add(
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: noteCrossAxisCount,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.95,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final note = filtered[index];
                          final boardTitle = nBoardTitle(note.boardId, boardsMap);
                          return InteractiveNoteCard(
                            note: note,
                            boardTitle: boardTitle,
                            timeFormatted: _formatModified(note.modifiedAt),
                          );
                        },
                        childCount: filtered.length,
                      ),
                    ),
                  ),
                );
              }
              slivers.add(
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  sliver: SliverToBoxAdapter(
                    child: _CreateNoteButton(
                      label: _currentFolderPath == null
                          ? 'Create New Note'
                          : 'New Note in "${_currentFolderPath!.split('/').last}"',
                      onTap: _createNewNoteInCurrentFolder,
                    ),
                  ),
                ),
              );
            } else {
              slivers.add(
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  sliver: SliverList.separated(
                    itemCount: filtered.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      if (index == filtered.length) {
                        return _CreateNoteButton(
                          label: _currentFolderPath == null
                              ? 'Create New Note'
                              : 'New Note in "${_currentFolderPath!.split('/').last}"',
                          onTap: _createNewNoteInCurrentFolder,
                        );
                      }
                      final note = filtered[index];
                      final boardTitle = nBoardTitle(note.boardId, boardsMap);

                      return InteractiveNoteCard(
                        note: note,
                        boardTitle: boardTitle,
                        timeFormatted: _formatModified(note.modifiedAt),
                        isExpanded: _viewMode == NoteViewMode.detailed,
                      );
                    },
                  ),
                ),
              );
            }

            return slivers;
          },
        ),
      ],
    );
  }

  String nBoardTitle(String? boardId, Map<String, BoardEntity> boardsMap) {
    if (boardId == null) return 'Inbox';
    return boardsMap[boardId]?.title ?? 'Inbox';
  }
}

class _BreadcrumbTrail extends StatelessWidget {
  final String folderPath;
  final Color textSecondary;
  final Color activeBlue;
  final ValueChanged<String?> onNavigate;

  const _BreadcrumbTrail({
    required this.folderPath,
    required this.textSecondary,
    required this.activeBlue,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final segments = folderPath.split('/');
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        GestureDetector(
          onTap: () => onNavigate(null),
          child: Text(
            'All Notes',
            style: TextStyle(fontSize: 12, color: activeBlue, fontWeight: FontWeight.w500),
          ),
        ),
        for (int i = 0; i < segments.length; i++) ...[
          Icon(Icons.chevron_right, size: 14, color: textSecondary),
          GestureDetector(
            onTap: i == segments.length - 1
                ? null
                : () => onNavigate(segments.sublist(0, i + 1).join('/')),
            child: Text(
              segments[i],
              style: TextStyle(
                fontSize: 12,
                color: i == segments.length - 1 ? textSecondary : activeBlue,
                fontWeight: i == segments.length - 1 ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FolderGridCard extends StatefulWidget {
  final String folderName;
  final String folderPath;
  final int noteCount;
  final int subfolderCount;
  final bool hasLockedNotes;
  final bool isSynced;
  final VoidCallback onTap;
  final ValueChanged<String> onNoteDropped;
  final VoidCallback onCreateSubfolder;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const _FolderGridCard({
    required this.folderName,
    required this.folderPath,
    required this.noteCount,
    required this.subfolderCount,
    required this.hasLockedNotes,
    this.isSynced = false,
    required this.onTap,
    required this.onNoteDropped,
    required this.onCreateSubfolder,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<_FolderGridCard> createState() => _FolderGridCardState();
}

class _FolderGridCardState extends State<_FolderGridCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    final subtitle = widget.noteCount == 0 && widget.subfolderCount == 0
        ? 'Empty'
        : widget.subfolderCount > 0
            ? '${widget.noteCount} ${widget.noteCount == 1 ? 'Note' : 'Notes'} • ${widget.subfolderCount} ${widget.subfolderCount == 1 ? 'Folder' : 'Folders'}'
            : '${widget.noteCount} ${widget.noteCount == 1 ? 'Note' : 'Notes'}';

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data.isNotEmpty,
      onAcceptWithDetails: (details) => widget.onNoteDropped(details.data),
      builder: (context, candidateData, rejectedData) {
        final isDropHovered = candidateData.isNotEmpty;
        final isOpen = _isHovered || isDropHovered;

        return MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: isDropHovered
                    ? activeBlue.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: isDropHovered
                    ? Border.all(color: activeBlue, width: 1.5)
                    : null,
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    right: 0,
                    child: PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      tooltip: 'Folder Actions',
                      icon: Icon(
                        Icons.more_horiz,
                        size: 16,
                        color: textTertiary.withValues(alpha: _isHovered ? 0.9 : 0.55),
                      ),
                      onSelected: (val) {
                        if (val == 'subfolder') {
                          widget.onCreateSubfolder();
                        } else if (val == 'rename') {
                          widget.onRename();
                        } else if (val == 'delete') {
                          widget.onDelete();
                        }
                      },
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'subfolder',
                          child: Row(
                            children: [
                              Icon(Icons.create_new_folder_outlined, size: 15),
                              SizedBox(width: 8),
                              Text('New Subfolder', style: TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'rename',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 15),
                              SizedBox(width: 8),
                              Text('Rename', style: TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline, size: 15, color: EpicordiaColors.errorLight),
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
                  ),
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        EpicordiaFolderArtwork(
                          noteCount: widget.noteCount,
                          subfolderCount: widget.subfolderCount,
                          isOpen: isOpen,
                          hasLockedNotes: widget.hasLockedNotes,
                          isSynced: widget.isSynced,
                          width: 120,
                          height: 104,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.folderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                            letterSpacing: -0.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: textTertiary,
                          ),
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
    );
  }
}

class _CreateNoteButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  const _CreateNoteButton({
    required this.onTap,
    this.label = 'Create New Note',
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final borderStrong = isDark ? EpicordiaColors.borderStrongDark : EpicordiaColors.borderStrongLight;

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderStrong,
              style: BorderStyle.solid,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add,
                size: 18,
                color: textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
