import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cloud_sync_provider.dart';
import '../../core/feedback_service.dart';
import '../../core/theme.dart';
import '../../data/database/database.dart';
import '../../data/providers.dart';
import '../../domain/models/note_model.dart';
import '../../domain/services/sync/sync_selection.dart';

/// Modal sheet letting the user choose exactly which Notes, Boards, Tasks, and
/// sections are backed up & synced to Google Drive. Everything unselected stays
/// strictly local/offline on this device.
class ManageSyncedItemsSheet extends ConsumerStatefulWidget {
  const ManageSyncedItemsSheet({super.key});

  @override
  ConsumerState<ManageSyncedItemsSheet> createState() =>
      _ManageSyncedItemsSheetState();
}

class _ManageSyncedItemsSheetState extends ConsumerState<ManageSyncedItemsSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _loading = true;
  List<PinEntity> _notes = const [];
  List<BoardEntity> _boards = const [];
  List<TaskEntity> _tasks = const [];

  late Set<String> _selectedNotes;
  late Set<String> _selectedBoards;
  late Set<String> _selectedTasks;
  late bool _syncTimetable;
  late bool _syncEpiChats;
  late bool _syncPreferences;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    final current = ref.read(cloudSyncProvider).selection;
    _selectedNotes = Set<String>.from(current.noteIds);
    _selectedBoards = Set<String>.from(current.boardIds);
    _selectedTasks = Set<String>.from(current.taskIds);
    _syncTimetable = current.syncTimetable;
    _syncEpiChats = current.syncEpiChats;
    _syncPreferences = current.syncPreferences;
    _loadLocalItems();
  }

  Future<void> _loadLocalItems() async {
    final db = ref.read(databaseProvider);
    final notes = await db.pinDao.getAllNotes();
    final boards = await db.boardDao.getAllBoards();
    final tasks = await db.taskDao.getAllTasks();
    if (!mounted) return;
    setState(() {
      _notes = notes;
      _boards = boards;
      _tasks = tasks;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  int get _totalSelected =>
      _selectedNotes.length +
      _selectedBoards.length +
      _selectedTasks.length +
      (_syncTimetable ? 1 : 0) +
      (_syncEpiChats ? 1 : 0) +
      (_syncPreferences ? 1 : 0);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark
        ? EpicordiaColors.textPrimaryDark
        : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark
        ? EpicordiaColors.textSecondaryDark
        : EpicordiaColors.textSecondaryLight;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: Column(
          children: [
            // Handle
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choose Items to Sync',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Unchecked items stay 100% offline on this device.',
                          style: TextStyle(fontSize: 12.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Tabs
            TabBar(
              controller: _tabController,
              isScrollable: false,
              tabs: [
                Tab(text: 'Notes (${_selectedNotes.length})'),
                Tab(text: 'Boards (${_selectedBoards.length})'),
                Tab(text: 'Tasks (${_selectedTasks.length})'),
                const Tab(text: 'Other'),
              ],
            ),

            // Content
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildNotesTab(textPrimary, textSecondary),
                        _buildBoardsTab(textPrimary, textSecondary),
                        _buildTasksTab(textPrimary, textSecondary),
                        _buildOtherTab(textPrimary, textSecondary),
                      ],
                    ),
            ),

            // Footer Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: Row(
                children: [
                  Text(
                    '$_totalSelected selected',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: textSecondary,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () async {
                      final updated = SyncSelection(
                        mode: SyncScopeMode.selectedOnly,
                        noteIds: _selectedNotes,
                        boardIds: _selectedBoards,
                        taskIds: _selectedTasks,
                        syncTimetable: _syncTimetable,
                        syncEpiChats: _syncEpiChats,
                        syncPreferences: _syncPreferences,
                      );
                      final notifier = ref.read(cloudSyncProvider.notifier);
                      await notifier.updateSelection(updated);
                      if (context.mounted) Navigator.of(context).pop();

                      final res = await notifier.syncNow(silent: false);
                      if (res != null) {
                        FeedbackService.showSuccess(
                          'Synced selected items to Google Drive!',
                        );
                      }
                    },
                    icon: const Icon(Icons.cloud_done_outlined, size: 17),
                    label: const Text('Save & Sync'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesTab(Color textPrimary, Color textSecondary) {
    if (_notes.isEmpty) {
      return Center(
        child: Text(
          'No notes yet.',
          style: TextStyle(color: textSecondary),
        ),
      );
    }
    return Column(
      children: [
        _buildSelectAllBar(
          allSelected: _selectedNotes.length == _notes.length,
          onToggleAll: () {
            setState(() {
              if (_selectedNotes.length == _notes.length) {
                _selectedNotes.clear();
              } else {
                _selectedNotes = _notes.map((n) => n.id).toSet();
              }
            });
          },
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _notes.length,
            itemBuilder: (context, index) {
              final note = _notes[index];
              final title = NoteDocument.extractTitle(note.content ?? '');
              final checked = _selectedNotes.contains(note.id);
              return CheckboxListTile(
                value: checked,
                title: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  note.folder != null && note.folder!.isNotEmpty
                      ? 'Folder: ${note.folder}'
                      : (checked ? 'Synced to Google Drive' : 'Offline only'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Icon(
                  checked ? Icons.cloud_done_outlined : Icons.description_outlined,
                  size: 18,
                  color: checked ? Colors.green.shade600 : textSecondary,
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedNotes.add(note.id);
                    } else {
                      _selectedNotes.remove(note.id);
                    }
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBoardsTab(Color textPrimary, Color textSecondary) {
    if (_boards.isEmpty) {
      return Center(
        child: Text(
          'No boards yet.',
          style: TextStyle(color: textSecondary),
        ),
      );
    }
    return Column(
      children: [
        _buildSelectAllBar(
          allSelected: _selectedBoards.length == _boards.length,
          onToggleAll: () {
            setState(() {
              if (_selectedBoards.length == _boards.length) {
                _selectedBoards.clear();
              } else {
                _selectedBoards = _boards.map((b) => b.id).toSet();
              }
            });
          },
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _boards.length,
            itemBuilder: (context, index) {
              final board = _boards[index];
              final checked = _selectedBoards.contains(board.id);
              return CheckboxListTile(
                value: checked,
                title: Text(
                  board.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  checked
                      ? 'Board + its pins & connectors synced'
                      : 'Offline only',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Icon(
                  checked ? Icons.cloud_done_outlined : Icons.dashboard_outlined,
                  size: 18,
                  color: checked ? Colors.green.shade600 : textSecondary,
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedBoards.add(board.id);
                    } else {
                      _selectedBoards.remove(board.id);
                    }
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTasksTab(Color textPrimary, Color textSecondary) {
    if (_tasks.isEmpty) {
      return Center(
        child: Text(
          'No tasks yet.',
          style: TextStyle(color: textSecondary),
        ),
      );
    }
    return Column(
      children: [
        _buildSelectAllBar(
          allSelected: _selectedTasks.length == _tasks.length,
          onToggleAll: () {
            setState(() {
              if (_selectedTasks.length == _tasks.length) {
                _selectedTasks.clear();
              } else {
                _selectedTasks = _tasks.map((t) => t.id).toSet();
              }
            });
          },
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _tasks.length,
            itemBuilder: (context, index) {
              final task = _tasks[index];
              final checked = _selectedTasks.contains(task.id);
              return CheckboxListTile(
                value: checked,
                title: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  checked ? 'Synced to Google Drive' : 'Offline only',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Icon(
                  checked ? Icons.cloud_done_outlined : Icons.check_circle_outline,
                  size: 18,
                  color: checked ? Colors.green.shade600 : textSecondary,
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedTasks.add(task.id);
                    } else {
                      _selectedTasks.remove(task.id);
                    }
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOtherTab(Color textPrimary, Color textSecondary) {
    return ListView(
      children: [
        SwitchListTile.adaptive(
          title: Text(
            'Weekly Timetable',
            style: TextStyle(fontSize: 14, color: textPrimary),
          ),
          subtitle: Text(
            'Sync your weekly timetable slots across devices',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          value: _syncTimetable,
          onChanged: (val) => setState(() => _syncTimetable = val),
        ),
        SwitchListTile.adaptive(
          title: Text(
            'Epi AI Conversations',
            style: TextStyle(fontSize: 14, color: textPrimary),
          ),
          subtitle: Text(
            'Sync your chat history with Epi',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          value: _syncEpiChats,
          onChanged: (val) => setState(() => _syncEpiChats = val),
        ),
        SwitchListTile.adaptive(
          title: Text(
            'App Preferences',
            style: TextStyle(fontSize: 14, color: textPrimary),
          ),
          subtitle: Text(
            'Sync display name, theme, and board/task preferences (App Lock stays device-local)',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          value: _syncPreferences,
          onChanged: (val) => setState(() => _syncPreferences = val),
        ),
      ],
    );
  }

  Widget _buildSelectAllBar({
    required bool allSelected,
    required VoidCallback onToggleAll,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: onToggleAll,
            child: Text(allSelected ? 'Clear All' : 'Select All'),
          ),
        ],
      ),
    );
  }
}
