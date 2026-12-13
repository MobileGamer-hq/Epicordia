import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/repository/pin_repository.dart';

class NoteFoldersState {
  final List<String> customFolders;
  final Set<String> expandedFolders;

  const NoteFoldersState({
    required this.customFolders,
    required this.expandedFolders,
  });

  NoteFoldersState copyWith({
    List<String>? customFolders,
    Set<String>? expandedFolders,
  }) {
    return NoteFoldersState(
      customFolders: customFolders ?? this.customFolders,
      expandedFolders: expandedFolders ?? this.expandedFolders,
    );
  }
}

final noteFoldersProvider =
    NotifierProvider<NoteFoldersNotifier, NoteFoldersState>(() {
  return NoteFoldersNotifier();
});

class NoteFoldersNotifier extends Notifier<NoteFoldersState> {
  static const _storageKey = 'epicordia_custom_note_folders';

  @override
  NoteFoldersState build() {
    _loadFromPrefs();
    return const NoteFoldersState(
      customFolders: ['Personal', 'Work', 'Work/Projects'],
      expandedFolders: {'Personal', 'Work', 'Work/Projects'},
    );
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = List<String>.from(jsonDecode(raw) as List);
        state = state.copyWith(
          customFolders: decoded,
          expandedFolders: Set<String>.from(decoded),
        );
      } catch (_) {}
    }
  }

  Future<void> _saveToPrefs(List<String> folders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(folders));
  }

  /// Create a folder (optionally nested inside parentPath)
  Future<String> createFolder(String folderName, {String? parentPath}) async {
    var trimmed = folderName.trim().replaceAll('/', '');
    if (trimmed.isEmpty) return '';

    final fullPath = (parentPath != null && parentPath.trim().isNotEmpty)
        ? '${parentPath.trim()}/$trimmed'
        : trimmed;

    final updated = List<String>.from(state.customFolders);

    // Ensure all intermediate parent paths exist
    final segments = fullPath.split('/');
    var currentPath = '';
    for (int i = 0; i < segments.length; i++) {
      currentPath = i == 0 ? segments[0] : '$currentPath/${segments[i]}';
      if (!updated.contains(currentPath)) {
        updated.add(currentPath);
      }
    }

    final updatedExpanded = Set<String>.from(state.expandedFolders);
    if (parentPath != null && parentPath.trim().isNotEmpty) {
      updatedExpanded.add(parentPath.trim());
    }
    updatedExpanded.add(fullPath);

    state = state.copyWith(
      customFolders: updated,
      expandedFolders: updatedExpanded,
    );
    await _saveToPrefs(updated);
    return fullPath;
  }

  /// Rename a folder and update its subfolders and notes
  Future<void> renameFolder(String oldPath, String newName) async {
    final cleanNewName = newName.trim().replaceAll('/', '');
    if (cleanNewName.isEmpty) return;

    final parts = oldPath.split('/');
    parts[parts.length - 1] = cleanNewName;
    final newPath = parts.join('/');
    if (oldPath == newPath) return;

    final updated = state.customFolders.map((f) {
      if (f == oldPath) {
        return newPath;
      } else if (f.startsWith('$oldPath/')) {
        return f.replaceFirst('$oldPath/', '$newPath/');
      }
      return f;
    }).toList();

    final updatedExpanded = state.expandedFolders.map((f) {
      if (f == oldPath) {
        return newPath;
      } else if (f.startsWith('$oldPath/')) {
        return f.replaceFirst('$oldPath/', '$newPath/');
      }
      return f;
    }).toSet();

    state = state.copyWith(
      customFolders: updated,
      expandedFolders: updatedExpanded,
    );
    await _saveToPrefs(updated);

    // Update notes in database
    await ref.read(pinRepositoryProvider).renameFolder(oldPath, newPath);
  }

  /// Move a folder (and all its subfolders & notes) into [targetParentPath] (or root when null).
  Future<bool> moveFolder(String sourcePath, String? targetParentPath) async {
    final cleanSource = sourcePath.trim();
    final cleanTarget = targetParentPath?.trim();
    if (cleanSource.isEmpty) return false;

    final folderName = cleanSource.split('/').last;
    final newPath = (cleanTarget != null && cleanTarget.isNotEmpty)
        ? '$cleanTarget/$folderName'
        : folderName;

    // Prevent no-op or moving a folder into itself / its own descendant
    if (newPath == cleanSource) return false;
    if (cleanTarget != null &&
        (cleanTarget == cleanSource || cleanTarget.startsWith('$cleanSource/'))) {
      return false;
    }

    final updated = <String>[];
    for (final f in state.customFolders) {
      if (f == cleanSource) {
        if (!updated.contains(newPath)) updated.add(newPath);
      } else if (f.startsWith('$cleanSource/')) {
        final mapped = f.replaceFirst('$cleanSource/', '$newPath/');
        if (!updated.contains(mapped)) updated.add(mapped);
      } else {
        if (!updated.contains(f)) updated.add(f);
      }
    }
    if (!updated.contains(newPath)) {
      updated.add(newPath);
    }

    final updatedExpanded = state.expandedFolders.map((f) {
      if (f == cleanSource) return newPath;
      if (f.startsWith('$cleanSource/')) {
        return f.replaceFirst('$cleanSource/', '$newPath/');
      }
      return f;
    }).toSet();
    if (cleanTarget != null && cleanTarget.isNotEmpty) {
      updatedExpanded.add(cleanTarget);
    }

    state = state.copyWith(
      customFolders: updated,
      expandedFolders: updatedExpanded,
    );
    await _saveToPrefs(updated);

    await ref.read(pinRepositoryProvider).renameFolder(cleanSource, newPath);
    return true;
  }

  /// Delete a folder and all its nested subfolders
  Future<void> deleteFolder(String folderPath) async {
    final updated = state.customFolders.where((f) {
      return f != folderPath && !f.startsWith('$folderPath/');
    }).toList();

    final updatedExpanded = state.expandedFolders.where((f) {
      return f != folderPath && !f.startsWith('$folderPath/');
    }).toSet();

    state = state.copyWith(
      customFolders: updated,
      expandedFolders: updatedExpanded,
    );
    await _saveToPrefs(updated);

    // Un-file all notes belonging to this folder and its subfolders
    await ref.read(pinRepositoryProvider).clearFolder(folderPath);
  }

  /// Toggle folder collapse/expand
  void toggleFolder(String folderPath) {
    final updated = Set<String>.from(state.expandedFolders);
    if (updated.contains(folderPath)) {
      updated.remove(folderPath);
    } else {
      updated.add(folderPath);
    }
    state = state.copyWith(expandedFolders: updated);
  }

  /// Collapse all folders
  void collapseAll() {
    state = state.copyWith(expandedFolders: {});
  }

  /// Expand all folders
  void expandAll(Iterable<String> allPaths) {
    state = state.copyWith(expandedFolders: Set<String>.from(allPaths));
  }

  /// Move a note to a folder
  Future<void> moveNoteToFolder(String noteId, String? folderPath) async {
    final trimmed = (folderPath != null && folderPath.trim().isNotEmpty)
        ? folderPath.trim()
        : null;

    if (trimmed != null && !state.customFolders.contains(trimmed)) {
      await createFolder(trimmed);
    }
    await ref.read(pinRepositoryProvider).updateFolderForPin(noteId, trimmed);
  }
}
