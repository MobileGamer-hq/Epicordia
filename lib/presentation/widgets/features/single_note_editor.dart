import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' as drift;
import '../../../core/app_lock_provider.dart';
import '../../../core/feedback_service.dart';
import '../../../data/database/database.dart';
import '../../../data/repository/pin_repository.dart';
import '../../../data/repository/board_repository.dart';
import '../../../domain/models/note_model.dart';
import '../../../domain/state/note_folders_provider.dart';
import '../../../domain/state/note_tags_provider.dart';
import '../../../core/theme.dart';
import '../../../core/utils/markdown_text_editing_controller.dart';
import '../../../data/providers.dart';
import '../../screens/pin_lock_screen.dart';
import 'pen_drawing_overlay.dart';

class SingleNoteEditor extends ConsumerStatefulWidget {
  final String noteId;
  final bool isNewNote;
  final String? initialFolder;
  final ValueChanged<String>? onTitleChanged;
  final void Function(String newId, String title)? onNotePersisted;
  final VoidCallback? onDelete;
  final bool showAppBarControls;

  const SingleNoteEditor({
    super.key,
    required this.noteId,
    this.isNewNote = false,
    this.initialFolder,
    this.onTitleChanged,
    this.onNotePersisted,
    this.onDelete,
    this.showAppBarControls = true,
  });

  @override
  ConsumerState<SingleNoteEditor> createState() => _SingleNoteEditorState();
}

class _SingleNoteEditorState extends ConsumerState<SingleNoteEditor> {
  final _titleController = TextEditingController();
  final _bodyController = MarkdownTextEditingController();
  final _bodyFocusNode = FocusNode();

  NoteDrawingData _drawingData = const NoteDrawingData();
  bool _isPenModeActive = false;
  bool _isStylusOnlyMode = false;

  PenTool _selectedPenTool = PenTool.pen;
  String _selectedPenColor = '#16181C';
  double _selectedPenWidth = 3.0;
  final List<List<PenStroke>> _penUndoStack = [];
  final List<List<PenStroke>> _penRedoStack = [];

  PinEntity? _existingNote;
  late String _currentNoteId;
  Timer? _debounceTimer;
  String _saveStatus = 'Saved';
  bool _isLoadingNote = false;
  int _wordCount = 0;

  DateTime _entryDate = DateTime.now();
  List<String> _selectedTags = ['Journal'];
  String? _selectedFolder;
  bool _isLocked = false;
  String? _selectedBoardId;
  String? _selectedBoardTitle;

  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String _formatReadableDate(DateTime dt) {
    return '${_monthNames[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  List<String> _parseTagsString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return ['Journal'];
    final parts = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return parts.isEmpty ? ['Journal'] : parts;
  }

  String get _serializedTags => _selectedTags.join(', ');

  bool get _isJournalNote =>
      _selectedTags.any((t) => t.toLowerCase() == 'journal');

  @override
  void initState() {
    super.initState();
    _currentNoteId = widget.noteId;
    _selectedFolder = widget.initialFolder;

    if (!widget.isNewNote && !widget.noteId.startsWith('new_')) {
      _isLoadingNote = true;
      _loadExistingNote();
    } else {
      // Automatically insert today's date heading for brand-new Journal notes
      if (_isJournalNote) {
        final dateHeader = '### ${_formatReadableDate(DateTime.now())}\n\n';
        _bodyController.text = dateHeader;
        _bodyController.selection = TextSelection.collapsed(offset: dateHeader.length);
        _wordCount = _computeWordCount(dateHeader);
      }
      _titleController.addListener(_onTitleChanged);
      _bodyController.addListener(_onBodyChanged);
    }
  }

  @override
  void didUpdateWidget(covariant SingleNoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteId != widget.noteId) {
      _debounceTimer?.cancel();
      _currentNoteId = widget.noteId;
      _titleController.removeListener(_onTitleChanged);
      _bodyController.removeListener(_onBodyChanged);

      if (!widget.isNewNote && !widget.noteId.startsWith('new_')) {
        _isLoadingNote = true;
        _loadExistingNote();
      } else {
        _titleController.clear();
        _bodyController.clear();
        _drawingData = const NoteDrawingData();
        _existingNote = null;
        _selectedBoardId = null;
        _selectedBoardTitle = null;
        _selectedFolder = widget.initialFolder;
        _selectedTags = ['Journal'];
        _isLocked = false;
        _saveStatus = 'Saved';
        _isLoadingNote = false;

        final dateHeader = '### ${_formatReadableDate(DateTime.now())}\n\n';
        _bodyController.text = dateHeader;
        _bodyController.selection = TextSelection.collapsed(offset: dateHeader.length);
        _wordCount = _computeWordCount(dateHeader);

        _titleController.addListener(_onTitleChanged);
        _bodyController.addListener(_onBodyChanged);
      }
    }
  }

  int _computeWordCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).length;
  }

  void _onTitleChanged() {
    widget.onTitleChanged?.call(_titleController.text.trim());
    _triggerAutoSave();
  }

  void _onBodyChanged() {
    final count = _computeWordCount(_bodyController.text);
    if (count != _wordCount && mounted) {
      setState(() => _wordCount = count);
    }
    _triggerAutoSave();
  }

  /// Wraps the current text selection with [prefix] and [suffix] (e.g. `**`, `==`, `<u>`/`</u>`).
  void _wrapSelection(String prefix, String suffix, {String placeholder = 'text'}) {
    final text = _bodyController.text;
    final sel = _bodyController.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;

    final selected = start < end ? text.substring(start, end) : '';
    final inner = selected.isNotEmpty ? selected : placeholder;

    // If already wrapped with the same tokens, unwrap cleanly
    if (selected.startsWith(prefix) &&
        selected.endsWith(suffix) &&
        selected.length >= prefix.length + suffix.length) {
      final unwrapped =
          selected.substring(prefix.length, selected.length - suffix.length);
      final nextText = text.replaceRange(start, end, unwrapped);
      _bodyController.value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + unwrapped.length,
        ),
      );
      _bodyFocusNode.requestFocus();
      return;
    }

    final replacement = '$prefix$inner$suffix';
    final nextText = text.replaceRange(start, end, replacement);
    _bodyController.value = TextEditingValue(
      text: nextText,
      selection: selected.isNotEmpty
          ? TextSelection.collapsed(offset: start + replacement.length)
          : TextSelection(
              baseOffset: start + prefix.length,
              extentOffset: start + prefix.length + inner.length,
            ),
    );
    _bodyFocusNode.requestFocus();
  }

  /// Prepends a line-level markdown prefix (`# `, `- `, `[ ] `) to the current line.
  void _insertLinePrefix(String prefix) {
    final text = _bodyController.text;
    final sel = _bodyController.selection;
    final cursor = sel.isValid ? sel.start : text.length;

    final lineStart = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
    final nextText = text.replaceRange(lineStart, lineStart, prefix);
    _bodyController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: cursor + prefix.length),
    );
    _bodyFocusNode.requestFocus();
  }

  /// Inserts the current formatted date at the cursor position.
  void _insertCurrentDate() {
    final text = _bodyController.text;
    final sel = _bodyController.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;

    final dateText = _formatReadableDate(DateTime.now());
    final nextText = text.replaceRange(start, end, dateText);
    _bodyController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + dateText.length),
    );
    _bodyFocusNode.requestFocus();
  }

  void _onPenStrokesChanged(List<PenStroke> newStrokes) {
    _penUndoStack.add(List.from(_drawingData.strokes));
    if (_penUndoStack.length > 30) _penUndoStack.removeAt(0);
    _penRedoStack.clear();

    setState(() {
      _drawingData = NoteDrawingData(strokes: newStrokes);
    });
    _triggerAutoSave();
  }

  void _undoPenStroke() {
    if (_drawingData.strokes.isEmpty) return;
    setState(() {
      _penRedoStack.add(List.from(_drawingData.strokes));
      final prev = _penUndoStack.isNotEmpty ? _penUndoStack.removeLast() : <PenStroke>[];
      _drawingData = NoteDrawingData(strokes: prev);
    });
    _triggerAutoSave();
  }

  void _redoPenStroke() {
    if (_penRedoStack.isEmpty) return;
    setState(() {
      _penUndoStack.add(List.from(_drawingData.strokes));
      final next = _penRedoStack.removeLast();
      _drawingData = NoteDrawingData(strokes: next);
    });
    _triggerAutoSave();
  }

  void _clearPenStrokes() {
    if (_drawingData.strokes.isEmpty) return;
    setState(() {
      _penUndoStack.add(List.from(_drawingData.strokes));
      _penRedoStack.clear();
      _drawingData = const NoteDrawingData();
    });
    _triggerAutoSave();
  }

  void _triggerAutoSave() {
    if (_isLoadingNote) return;
    if (mounted && _saveStatus != 'Saving...') {
      setState(() {
        _saveStatus = 'Saving...';
      });
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), _autoSave);
  }

  Future<void> _loadExistingNote() async {
    _isLoadingNote = true;
    final note = await ref.read(pinDaoProvider).getPin(_currentNoteId);
    if (note != null && mounted) {
      final rawContent = note.content ?? '';
      final payload = NoteDocument.decode(rawContent);

      String title = '';
      List<NoteBlock> loadedBlocks = payload.blocks;

      if (loadedBlocks.isNotEmpty && loadedBlocks.first.type == BlockType.heading) {
        title = loadedBlocks.first.text;
        loadedBlocks = loadedBlocks.sublist(1);
      }

      final bodyText = NoteDocument.exportToMarkdown(loadedBlocks);

      String? boardTitle;
      if (note.boardId != null) {
        final board = await ref.read(boardDaoProvider).getBoard(note.boardId!);
        boardTitle = board?.title;
      }

      _titleController.removeListener(_onTitleChanged);
      _titleController.text = title;
      _titleController.addListener(_onTitleChanged);
      widget.onTitleChanged?.call(title.trim().isNotEmpty ? title.trim() : 'Untitled Note');

      _bodyController.removeListener(_onBodyChanged);
      _bodyController.text = bodyText;
      _bodyController.addListener(_onBodyChanged);

      setState(() {
        _existingNote = note;
        _drawingData = payload.drawing;
        _selectedTags = _parseTagsString(note.tags);
        _selectedFolder = note.folder;
        _isLocked = note.isLocked;
        _entryDate = note.entryDate ?? note.createdAt;
        _selectedBoardId = note.boardId;
        _selectedBoardTitle = boardTitle;
        _wordCount = _computeWordCount(bodyText);
        _saveStatus = 'Saved';
        _isLoadingNote = false;
      });
    } else if (mounted) {
      setState(() {
        _isLoadingNote = false;
      });
    }
  }

  Future<void> _handleToggleLock() async {
    final appLock = ref.read(appLockProvider);
    if (!_isLocked) {
      if (!appLock.hasPin) {
        final created = await PinLockScreen.showCreate(context, enableAppLock: false);
        if (created != true || !mounted) return;
      }
      setState(() {
        _isLocked = true;
        _saveStatus = 'Saving...';
      });
      await _autoSave();
      ref.read(unlockedNoteIdsProvider.notifier).markUnlocked(_currentNoteId);
      if (mounted) {
        FeedbackService.showSuccess('Note locked with PIN', context: context);
      }
    } else {
      if (appLock.hasPin) {
        final verified = await PinLockScreen.showVerify(context);
        if (verified != true || !mounted) return;
      }
      setState(() {
        _isLocked = false;
        _saveStatus = 'Saving...';
      });
      await _autoSave();
      if (mounted) {
        FeedbackService.showSuccess('Note unlocked', context: context);
      }
    }
  }

  Future<void> _unlockForSession() async {
    final appLock = ref.read(appLockProvider);
    bool? verified;
    if (!appLock.hasPin) {
      verified = await PinLockScreen.showCreate(context, enableAppLock: false);
    } else {
      verified = await PinLockScreen.showVerify(context);
    }
    if (verified == true && mounted) {
      ref.read(unlockedNoteIdsProvider.notifier).markUnlocked(_currentNoteId);
    }
  }

  void _showTagsPickerModal() {
    final newTagController = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
            final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
            final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
            final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
            final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

            final allTags = ref.watch(noteTagsProvider);

            void toggleTag(String tag) {
              final next = List<String>.from(_selectedTags);
              if (next.contains(tag)) {
                if (next.length > 1) {
                  next.remove(tag);
                }
              } else {
                next.add(tag);
              }
              setState(() {
                _selectedTags = next;
                _saveStatus = 'Saving...';
              });
              setModalState(() {});
              // If user just tagged a brand-new empty note as Journal, auto-insert today's date
              if (tag.toLowerCase() == 'journal' &&
                  _bodyController.text.trim().isEmpty) {
                final dateHeader = '### ${_formatReadableDate(DateTime.now())}\n\n';
                _bodyController.text = dateHeader;
                _bodyController.selection =
                    TextSelection.collapsed(offset: dateHeader.length);
              }
              _triggerAutoSave();
            }

            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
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
                        Icon(Icons.tag_rounded, color: activeBlue, size: 22),
                        const SizedBox(width: 10),
                        Text(
                          'Manage Tags',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textPrimary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Select one or more tags for this note, or create new custom tags.',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: allTags.map((tag) {
                        final selected = _selectedTags.contains(tag);
                        final isCustom = !NoteTagsNotifier.defaultTags.contains(tag);
                        return FilterChip(
                          label: Text(tag),
                          selected: selected,
                          selectedColor: activeBlue.withValues(alpha: 0.18),
                          checkmarkColor: activeBlue,
                          side: BorderSide(color: selected ? activeBlue : borderClr),
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? activeBlue : textPrimary,
                          ),
                          deleteIcon: isCustom
                              ? Icon(Icons.close, size: 14, color: textSecondary)
                              : null,
                          onDeleted: isCustom
                              ? () async {
                                  await ref.read(noteTagsProvider.notifier).removeCustomTag(tag);
                                  if (_selectedTags.contains(tag) && _selectedTags.length > 1) {
                                    setState(() => _selectedTags.remove(tag));
                                    _triggerAutoSave();
                                  }
                                  setModalState(() {});
                                }
                              : null,
                          onSelected: (_) => toggleTag(tag),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 40,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? EpicordiaColors.surfaceSunkenDark
                                  : EpicordiaColors.surfaceSunkenLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderClr),
                            ),
                            child: TextField(
                              controller: newTagController,
                              style: TextStyle(fontSize: 13, color: textPrimary),
                              decoration: InputDecoration(
                                hintText: 'New tag name (e.g. Study, Health)...',
                                hintStyle: TextStyle(fontSize: 12, color: textSecondary),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                isDense: true,
                              ),
                              onSubmitted: (val) async {
                                final added = await ref.read(noteTagsProvider.notifier).addTag(val);
                                if (added != null) {
                                  newTagController.clear();
                                  if (!_selectedTags.contains(added)) {
                                    toggleTag(added);
                                  } else {
                                    setModalState(() {});
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: activeBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Add'),
                          onPressed: () async {
                            final added = await ref
                                .read(noteTagsProvider.notifier)
                                .addTag(newTagController.text);
                            if (added != null) {
                              newTagController.clear();
                              if (!_selectedTags.contains(added)) {
                                toggleTag(added);
                              } else {
                                setModalState(() {});
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showBoardPickerModal() {
    showModalBottomSheet(
      context: context,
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
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                tileColor: _selectedBoardId == null ? activeBlue.withValues(alpha: 0.12) : null,
                leading: Icon(
                  Icons.inbox_rounded,
                  color: _selectedBoardId == null ? activeBlue : textSecondary,
                ),
                title: Text(
                  'Inbox (Unpinned)',
                  style: TextStyle(
                    fontWeight: _selectedBoardId == null ? FontWeight.bold : FontWeight.normal,
                    color: _selectedBoardId == null ? activeBlue : textPrimary,
                  ),
                ),
                trailing: _selectedBoardId == null
                    ? Icon(Icons.check_circle, color: activeBlue, size: 20)
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _selectedBoardId = null;
                    _selectedBoardTitle = null;
                    _saveStatus = 'Saving...';
                  });
                  _triggerAutoSave();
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
                      final isSelected = _selectedBoardId == board.id;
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
                        onTap: () {
                          Navigator.of(ctx).pop();
                          setState(() {
                            _selectedBoardId = board.id;
                            _selectedBoardTitle = board.title;
                            _saveStatus = 'Saving...';
                          });
                          _triggerAutoSave();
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

  void _showFolderPickerModal() {
    final folderController = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
        final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
        final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
        final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
        final activeBlue = isDark ? EpicordiaColors.blue300 : EpicordiaColors.blue600;

        final foldersState = ref.watch(noteFoldersProvider);
        final folders = foldersState.customFolders;

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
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
                    Icon(Icons.folder_outlined, color: activeBlue, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      'Move to Folder',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Select a folder to organize this note in the explorer sidebar.',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  tileColor: _selectedFolder == null ? activeBlue.withValues(alpha: 0.12) : null,
                  leading: Icon(
                    Icons.folder_off_outlined,
                    color: _selectedFolder == null ? activeBlue : textSecondary,
                  ),
                  title: Text(
                    'No Folder (Unfiled)',
                    style: TextStyle(
                      fontWeight: _selectedFolder == null ? FontWeight.bold : FontWeight.normal,
                      color: _selectedFolder == null ? activeBlue : textPrimary,
                    ),
                  ),
                  trailing: _selectedFolder == null
                      ? Icon(Icons.check_circle, color: activeBlue, size: 20)
                      : null,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _selectedFolder = null;
                      _saveStatus = 'Saving...';
                    });
                    _triggerAutoSave();
                  },
                ),
                const Divider(height: 16),
                if (folders.isNotEmpty)
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: folders.length,
                      itemBuilder: (context, index) {
                        final folder = folders[index];
                        final isSelected = _selectedFolder == folder;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          tileColor: isSelected ? activeBlue.withValues(alpha: 0.12) : null,
                          leading: Icon(
                            Icons.folder_outlined,
                            color: isSelected ? activeBlue : textSecondary,
                          ),
                          title: Text(
                            folder,
                            style: TextStyle(
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              color: isSelected ? activeBlue : textPrimary,
                            ),
                          ),
                          trailing: isSelected
                              ? Icon(Icons.check_circle, color: activeBlue, size: 20)
                              : null,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            setState(() {
                              _selectedFolder = folder;
                              _saveStatus = 'Saving...';
                            });
                            _triggerAutoSave();
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: borderClr),
                        ),
                        child: TextField(
                          controller: folderController,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                          decoration: InputDecoration(
                            hintText: 'New folder name...',
                            hintStyle: TextStyle(fontSize: 12, color: textSecondary),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add'),
                      onPressed: () async {
                        final name = folderController.text.trim();
                        if (name.isNotEmpty) {
                          await ref.read(noteFoldersProvider.notifier).createFolder(name);
                          if (ctx.mounted) {
                            Navigator.of(ctx).pop();
                          }
                          setState(() {
                            _selectedFolder = name;
                            _saveStatus = 'Saving...';
                          });
                          _triggerAutoSave();
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _autoSave() async {
    if (_isLoadingNote) return;
    final title = _titleController.text.trim();
    final body = _bodyController.text;
    if (title.isEmpty && body.trim().isEmpty && _drawingData.isEmpty && !_isLocked) return;

    final allBlocks = <NoteBlock>[];
    if (title.isNotEmpty) {
      allBlocks.add(NoteBlock(type: BlockType.heading, text: title));
    }
    if (body.isNotEmpty) {
      allBlocks.addAll(NoteDocument.parseLegacyMarkdown(body));
    }

    final payload = NoteDocumentPayload(
      blocks: allBlocks,
      drawing: _drawingData,
    );
    final contentJson = NoteDocument.encode(payload);

    if (!_currentNoteId.startsWith('new_')) {
      _existingNote ??= await ref.read(pinDaoProvider).getPin(_currentNoteId);
      if (_existingNote != null) {
        final updatedPin = _existingNote!.copyWith(
          content: drift.Value(contentJson),
          tags: drift.Value(_serializedTags),
          folder: drift.Value(_selectedFolder),
          isLocked: _isLocked,
          entryDate: drift.Value(_entryDate),
          boardId: drift.Value(_selectedBoardId),
          modifiedAt: DateTime.now(),
        );
        await ref.read(pinRepositoryProvider).updatePin(updatedPin);
        _existingNote = updatedPin;
      }
    } else {
      final newId = DateTime.now().millisecondsSinceEpoch.toString();
      _currentNoteId = newId;

      final companion = PinsCompanion.insert(
        id: newId,
        boardId: drift.Value(_selectedBoardId),
        type: 'note',
        content: drift.Value(contentJson),
        tags: drift.Value(_serializedTags),
        folder: drift.Value(_selectedFolder),
        isLocked: drift.Value(_isLocked),
        entryDate: drift.Value(_entryDate),
      );
      await ref.read(pinRepositoryProvider).createPin(companion);
      _existingNote = await ref.read(pinDaoProvider).getPin(newId);

      widget.onNotePersisted?.call(newId, title.isEmpty ? 'Untitled Note' : title);
    }

    if (mounted) {
      setState(() {
        _saveStatus = 'Saved';
      });
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Note'),
        content: const Text('Are you sure you want to delete this note?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(color: EpicordiaColors.errorLight),
            ),
          ),
        ],
      ),
    );
    if (confirm == true) {
      if (!_currentNoteId.startsWith('new_')) {
        await ref.read(pinRepositoryProvider).deletePin(_currentNoteId);
      }
      widget.onDelete?.call();
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _titleController.dispose();
    _bodyController.dispose();
    _bodyFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgApp = isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceAppLight;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    final unlockedIds = ref.watch(unlockedNoteIdsProvider);
    final isContentHiddenByLock = _isLocked && !unlockedIds.contains(_currentNoteId);

    if (_isLoadingNote) {
      return const Center(child: CircularProgressIndicator());
    }

    if (isContentHiddenByLock) {
      return Container(
        color: bgApp,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(32),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderClr),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: activeBlue.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.lock_rounded, size: 28, color: activeBlue),
              ),
              const SizedBox(height: 16),
              Text(
                'This note is locked',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Verify your PIN to view and edit this note.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: textSecondary, height: 1.4),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _unlockForSession,
                style: FilledButton.styleFrom(
                  backgroundColor: activeBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.lock_open_rounded, size: 17),
                label: const Text('Unlock Note', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      );
    }

    final displayTitle = _titleController.text.trim().isEmpty
        ? 'Untitled Note'
        : _titleController.text.trim();
    final formattedDate =
        '${_entryDate.year}-${_entryDate.month.toString().padLeft(2, '0')}-${_entryDate.day.toString().padLeft(2, '0')}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWidePane = constraints.maxWidth >= 560;
        final horizontalPad = isWidePane ? 34.0 : 18.0;

        return Container(
          color: bgApp,
          child: Column(
            children: [
              // 1. Unified Metadata & Live Formatting Toolbar
              if (widget.showAppBarControls)
                Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: borderClr.withValues(alpha: 0.55)),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Left: Folder, Multi-Tags, Date, Formatting tools
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _SubtleMetaPill(
                                icon: _selectedFolder != null
                                    ? Icons.folder_rounded
                                    : Icons.folder_outlined,
                                label: _selectedFolder ?? 'Folder',
                                isActive: _selectedFolder != null,
                                activeColor: activeBlue,
                                textColor: textSecondary,
                                onTap: _showFolderPickerModal,
                              ),
                              const SizedBox(width: 4),
                              // Tags pills (tap to add/manage multiple custom tags)
                              ..._selectedTags.map(
                                (tag) => Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: _SubtleMetaPill(
                                    icon: Icons.tag_rounded,
                                    label: tag,
                                    isActive: true,
                                    activeColor: activeBlue,
                                    textColor: textSecondary,
                                    onTap: _showTagsPickerModal,
                                  ),
                                ),
                              ),
                              _SubtleMetaPill(
                                icon: Icons.add_rounded,
                                label: 'Tag',
                                isActive: false,
                                activeColor: activeBlue,
                                textColor: textTertiary,
                                onTap: _showTagsPickerModal,
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 1,
                                height: 16,
                                color: borderClr.withValues(alpha: 0.8),
                              ),
                              const SizedBox(width: 6),
                              // Compact Inline Formatting Buttons (Bold, Italic, Underline, Highlight, Insert Date)
                              _FormatIconButton(
                                icon: Icons.format_bold_rounded,
                                tooltip: 'Bold (**text**)',
                                color: textSecondary,
                                onTap: () => _wrapSelection('**', '**', placeholder: 'bold'),
                              ),
                              _FormatIconButton(
                                icon: Icons.format_italic_rounded,
                                tooltip: 'Italic (*text*)',
                                color: textSecondary,
                                onTap: () => _wrapSelection('*', '*', placeholder: 'italic'),
                              ),
                              _FormatIconButton(
                                icon: Icons.format_underlined_rounded,
                                tooltip: 'Underline (<u>text</u>)',
                                color: textSecondary,
                                onTap: () => _wrapSelection('<u>', '</u>', placeholder: 'underlined'),
                              ),
                              _FormatIconButton(
                                icon: Icons.border_color_rounded,
                                tooltip: 'Highlight (==text==)',
                                color: isDark ? const Color(0xFFFACC15) : const Color(0xFFCA8A04),
                                onTap: () => _wrapSelection('==', '==', placeholder: 'highlight'),
                              ),
                              _FormatIconButton(
                                icon: Icons.title_rounded,
                                tooltip: 'Heading (# )',
                                color: textSecondary,
                                onTap: () => _insertLinePrefix('## '),
                              ),
                              _FormatIconButton(
                                icon: Icons.format_list_bulleted_rounded,
                                tooltip: 'Bullet List (- )',
                                color: textSecondary,
                                onTap: () => _insertLinePrefix('- '),
                              ),
                              _FormatIconButton(
                                icon: Icons.checklist_rounded,
                                tooltip: 'Checklist ([ ] )',
                                color: textSecondary,
                                onTap: () => _insertLinePrefix('[ ] '),
                              ),
                              const SizedBox(width: 4),
                              _SubtleMetaPill(
                                icon: Icons.today_rounded,
                                label: 'Insert Date',
                                isActive: false,
                                activeColor: activeBlue,
                                textColor: textSecondary,
                                onTap: _insertCurrentDate,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Right: Pen mode, Lock, Overflow (...)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          _isPenModeActive ? Icons.edit_note : Icons.gesture_outlined,
                          color: _isPenModeActive ? activeBlue : textTertiary,
                          size: 18,
                        ),
                        tooltip: _isPenModeActive ? 'Exit Pen Mode' : 'Pen Drawing Mode',
                        onPressed: () {
                          setState(() {
                            _isPenModeActive = !_isPenModeActive;
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          _isLocked ? Icons.lock_rounded : Icons.lock_open_outlined,
                          color: _isLocked ? activeBlue : textTertiary,
                          size: 17,
                        ),
                        tooltip: _isLocked ? 'Unlock Note' : 'Lock Note with PIN',
                        onPressed: _handleToggleLock,
                      ),
                      const SizedBox(width: 2),
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        iconSize: 18,
                        tooltip: 'More Note Options',
                        icon: Icon(Icons.more_horiz, size: 18, color: textTertiary),
                        onSelected: (val) async {
                          if (val == 'pin') {
                            _showBoardPickerModal();
                          } else if (val == 'folder') {
                            _showFolderPickerModal();
                          } else if (val == 'tags') {
                            _showTagsPickerModal();
                          } else if (val == 'entry_date') {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _entryDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setState(() {
                                _entryDate = picked;
                                _saveStatus = 'Saving...';
                              });
                              _autoSave();
                            }
                          } else if (val == 'lock') {
                            await _handleToggleLock();
                          } else if (val == 'lock_now') {
                            ref.read(unlockedNoteIdsProvider.notifier).lockNote(_currentNoteId);
                          } else if (val == 'delete') {
                            await _delete();
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'entry_date',
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today_outlined, size: 16),
                                const SizedBox(width: 10),
                                Text('Entry Date ($formattedDate)', style: const TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'tags',
                            child: const Row(
                              children: [
                                Icon(Icons.tag_rounded, size: 16),
                                SizedBox(width: 10),
                                Text('Manage Tags', style: TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'pin',
                            child: Row(
                              children: [
                                Icon(
                                  _selectedBoardId != null
                                      ? Icons.push_pin_rounded
                                      : Icons.push_pin_outlined,
                                  size: 16,
                                  color: _selectedBoardId != null ? activeBlue : null,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _selectedBoardTitle != null
                                      ? 'Pinned: $_selectedBoardTitle'
                                      : 'Pin to Board',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'folder',
                            child: Row(
                              children: [
                                const Icon(Icons.drive_file_move_outlined, size: 16),
                                const SizedBox(width: 10),
                                Text(
                                  _selectedFolder != null
                                      ? 'Folder: $_selectedFolder'
                                      : 'Move to Folder',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'lock',
                            child: Row(
                              children: [
                                Icon(
                                  _isLocked ? Icons.lock_open_outlined : Icons.lock_outline,
                                  size: 16,
                                  color: _isLocked ? activeBlue : null,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _isLocked ? 'Remove Lock' : 'Lock This Note',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          if (_isLocked)
                            const PopupMenuItem(
                              value: 'lock_now',
                              child: Row(
                                children: [
                                  Icon(Icons.visibility_off_outlined, size: 16),
                                  SizedBox(width: 10),
                                  Text('Hide & Lock Now', style: TextStyle(fontSize: 13)),
                                ],
                              ),
                            ),
                          if (!_currentNoteId.startsWith('new_')) ...[
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(Icons.delete_outline, size: 16, color: EpicordiaColors.errorLight),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Delete Note',
                                    style: TextStyle(fontSize: 13, color: EpicordiaColors.errorLight),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

              // 2. Centered, Airy Live-Formatted Writing Canvas
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Generous Title
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            isWidePane ? 24 : 14,
                            horizontalPad,
                            8,
                          ),
                          child: TextField(
                            controller: _titleController,
                            style: TextStyle(
                              fontSize: isWidePane ? 28 : 23,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                              letterSpacing: -0.5,
                              height: 1.2,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Untitled Note',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              hintStyle: TextStyle(
                                fontSize: isWidePane ? 28 : 23,
                                fontWeight: FontWeight.w800,
                                color: textTertiary.withValues(alpha: 0.6),
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                        ),

                        // Live-Formatted Body Editor & Pen Drawing Overlay
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: TextField(
                                  controller: _bodyController,
                                  focusNode: _bodyFocusNode,
                                  maxLines: null,
                                  expands: true,
                                  textAlignVertical: TextAlignVertical.top,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: textPrimary,
                                    height: 1.7,
                                  ),
                                  decoration: InputDecoration(
                                    hintText:
                                        'Start writing... (supports **bold**, *italic*, ==highlight==, <u>underline</u>, # heading)',
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: EdgeInsets.fromLTRB(
                                      horizontalPad,
                                      6,
                                      horizontalPad,
                                      40,
                                    ),
                                    hintStyle: TextStyle(
                                      fontSize: 15,
                                      color: textTertiary.withValues(alpha: 0.6),
                                      height: 1.7,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: PenDrawingOverlay(
                                  strokes: _drawingData.strokes,
                                  isPenActive: _isPenModeActive,
                                  isStylusOnlyMode: _isStylusOnlyMode,
                                  selectedTool: _selectedPenTool,
                                  selectedColor: _selectedPenColor,
                                  selectedWidth: _selectedPenWidth,
                                  onChanged: _onPenStrokesChanged,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 3. Pen Mode Toolbar (when active)
              if (_isPenModeActive)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: PenControlToolbar(
                    activeTool: _selectedPenTool,
                    activeColor: _selectedPenColor,
                    activeWidth: _selectedPenWidth,
                    isStylusOnlyMode: _isStylusOnlyMode,
                    canUndo: _drawingData.strokes.isNotEmpty,
                    canRedo: _penRedoStack.isNotEmpty,
                    onToolSelected: (tool) {
                      setState(() {
                        _selectedPenTool = tool;
                        if (tool == PenTool.highlighter && _selectedPenWidth < 12.0) {
                          _selectedPenWidth = 14.0;
                        } else if (tool == PenTool.pen && _selectedPenWidth > 10.0) {
                          _selectedPenWidth = 3.0;
                        }
                      });
                    },
                    onColorSelected: (color) {
                      setState(() {
                        _selectedPenColor = color;
                        if (_selectedPenTool == PenTool.eraser) {
                          _selectedPenTool = PenTool.pen;
                        }
                      });
                    },
                    onWidthSelected: (width) {
                      setState(() => _selectedPenWidth = width);
                    },
                    onStylusOnlyToggle: (val) {
                      setState(() => _isStylusOnlyMode = val);
                    },
                    onUndo: _undoPenStroke,
                    onRedo: _redoPenStroke,
                    onClear: _clearPenStrokes,
                    onClosePenMode: () {
                      setState(() => _isPenModeActive = false);
                    },
                  ),
                ),

              // 4. Minimal Bottom Breadcrumb & Status Bar
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: borderClr.withValues(alpha: 0.45)),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            _selectedFolder ?? 'All Notes',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: textTertiary,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Icon(Icons.chevron_right, size: 13, color: textTertiary),
                          ),
                          Expanded(
                            child: Text(
                              displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '$_wordCount ${_wordCount == 1 ? 'word' : 'words'}',
                      style: TextStyle(fontSize: 11, color: textTertiary),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _saveStatus == 'Saving...'
                            ? activeBlue
                            : (isDark ? EpicordiaColors.successDark : EpicordiaColors.successLight),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _saveStatus,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: _saveStatus == 'Saving...' ? activeBlue : textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FormatIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _FormatIconButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }
}

class _SubtleMetaPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final Color textColor;
  final VoidCallback? onTap;

  const _SubtleMetaPill({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.textColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        color: isActive ? activeColor.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 12.5,
            color: isActive ? activeColor : textColor.withValues(alpha: 0.8),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              color: isActive ? activeColor : textColor,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: content,
    );
  }
}
