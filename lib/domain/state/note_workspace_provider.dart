import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Drop zones when dragging a note tab onto a pane (VS Code style).
enum SplitDropZone {
  center,
  left,
  right,
  top,
  bottom,
}

class NoteTabItem {
  final String id;
  final String title;
  final bool isNew;
  final String? initialFolder;

  const NoteTabItem({
    required this.id,
    required this.title,
    this.isNew = false,
    this.initialFolder,
  });

  NoteTabItem copyWith({
    String? id,
    String? title,
    bool? isNew,
    String? initialFolder,
  }) {
    return NoteTabItem(
      id: id ?? this.id,
      title: title ?? this.title,
      isNew: isNew ?? this.isNew,
      initialFolder: initialFolder ?? this.initialFolder,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NoteTabItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          isNew == other.isNew &&
          initialFolder == other.initialFolder;

  @override
  int get hashCode =>
      id.hashCode ^ title.hashCode ^ isNew.hashCode ^ initialFolder.hashCode;
}

class NotePane {
  final String id;
  final List<NoteTabItem> tabs;
  final int activeTabIndex;

  const NotePane({
    required this.id,
    required this.tabs,
    this.activeTabIndex = 0,
  });

  NoteTabItem? get activeTab {
    if (tabs.isEmpty) return null;
    final clamped = activeTabIndex.clamp(0, tabs.length - 1);
    return tabs[clamped];
  }

  NotePane copyWith({
    String? id,
    List<NoteTabItem>? tabs,
    int? activeTabIndex,
  }) {
    return NotePane(
      id: id ?? this.id,
      tabs: tabs ?? this.tabs,
      activeTabIndex: activeTabIndex ?? this.activeTabIndex,
    );
  }
}

class NoteWorkspaceState {
  static const int maxColumns = 3; // Max 3 horizontal splits
  static const int maxRowsPerColumn = 2; // Max 2 vertical splits per column (3x2 = 6 max)

  final bool isSidebarOpen;
  /// 2D grid of panes: `grid[col][row]`.
  /// Columns: 1..3 (horizontal splits). Rows per column: 1..2 (vertical splits).
  final List<List<NotePane>> grid;
  final String activePaneId;

  const NoteWorkspaceState({
    required this.isSidebarOpen,
    required this.grid,
    required this.activePaneId,
  });

  int get totalPaneCount => grid.fold(0, (sum, col) => sum + col.length);

  bool get isSplit => totalPaneCount > 1;

  bool get canSplitHorizontally => grid.length < maxColumns;

  bool canSplitVerticallyInColumn(int colIndex) {
    if (colIndex < 0 || colIndex >= grid.length) return false;
    return grid[colIndex].length < maxRowsPerColumn;
  }

  List<NotePane> get flatPanes => [
        for (final col in grid) ...col,
      ];

  /// Legacy compatibility getters
  List<List<NoteTabItem>> get panes => flatPanes.map((p) => p.tabs).toList();

  List<int> get activeTabIndices => flatPanes.map((p) => p.activeTabIndex).toList();

  int get activePaneIndex {
    final flat = flatPanes;
    final idx = flat.indexWhere((p) => p.id == activePaneId);
    return idx >= 0 ? idx : 0;
  }

  NotePane? get activePane {
    for (final col in grid) {
      for (final pane in col) {
        if (pane.id == activePaneId) return pane;
      }
    }
    return flatPanes.isNotEmpty ? flatPanes.first : null;
  }

  NoteTabItem? get activeTabInActivePane => activePane?.activeTab;

  NoteWorkspaceState copyWith({
    bool? isSidebarOpen,
    List<List<NotePane>>? grid,
    String? activePaneId,
  }) {
    return NoteWorkspaceState(
      isSidebarOpen: isSidebarOpen ?? this.isSidebarOpen,
      grid: grid ?? this.grid,
      activePaneId: activePaneId ?? this.activePaneId,
    );
  }
}

final noteWorkspaceProvider =
    NotifierProvider<NoteWorkspaceNotifier, NoteWorkspaceState>(() {
  return NoteWorkspaceNotifier();
});

class NoteWorkspaceNotifier extends Notifier<NoteWorkspaceState> {
  int _paneCounter = 1;

  String _nextPaneId() => 'pane_${_paneCounter++}_${DateTime.now().microsecondsSinceEpoch}';

  @override
  NoteWorkspaceState build() {
    return const NoteWorkspaceState(
      isSidebarOpen: true,
      grid: [
        [NotePane(id: 'pane_0', tabs: <NoteTabItem>[], activeTabIndex: 0)],
      ],
      activePaneId: 'pane_0',
    );
  }

  /// Initializes the workspace with an optional initial note ID, title, or folder.
  void initialize({
    String? initialNoteId,
    String? initialTitle,
    String? initialFolder,
    bool isWideScreen = true,
  }) {
    final firstTab = initialNoteId != null && initialNoteId.isNotEmpty
        ? NoteTabItem(id: initialNoteId, title: initialTitle ?? 'Untitled Note')
        : NoteTabItem(
            id: 'new_${DateTime.now().millisecondsSinceEpoch}',
            title: 'Untitled Note',
            isNew: true,
            initialFolder: initialFolder,
          );

    state = NoteWorkspaceState(
      isSidebarOpen: isWideScreen,
      grid: [
        [NotePane(id: 'pane_0', tabs: [firstTab], activeTabIndex: 0)],
      ],
      activePaneId: 'pane_0',
    );
  }

  (int col, int row)? _findPaneCoords(String paneId) {
    for (int c = 0; c < state.grid.length; c++) {
      for (int r = 0; r < state.grid[c].length; r++) {
        if (state.grid[c][r].id == paneId) return (c, r);
      }
    }
    return null;
  }

  List<List<NotePane>> _cloneGrid() => [
        for (final col in state.grid)
          [for (final p in col) p.copyWith(tabs: List<NoteTabItem>.from(p.tabs))],
      ];

  void setActivePane(String paneId) {
    if (state.activePaneId == paneId) return;
    if (_findPaneCoords(paneId) != null) {
      state = state.copyWith(activePaneId: paneId);
    }
  }

  /// Open an existing note in the active pane (or specified [targetPaneId]).
  void openNote(String noteId, {String? title, String? targetPaneId}) {
    final paneId = targetPaneId ?? state.activePaneId;
    final coords = _findPaneCoords(paneId) ?? (0, 0);
    final grid = _cloneGrid();
    final pane = grid[coords.$1][coords.$2];

    final existingIdx = pane.tabs.indexWhere((t) => t.id == noteId);
    if (existingIdx != -1) {
      grid[coords.$1][coords.$2] = pane.copyWith(activeTabIndex: existingIdx);
      state = state.copyWith(grid: grid, activePaneId: pane.id);
      return;
    }

    final updatedTabs = List<NoteTabItem>.from(pane.tabs)
      ..add(NoteTabItem(id: noteId, title: title ?? 'Untitled Note'));
    grid[coords.$1][coords.$2] = pane.copyWith(
      tabs: updatedTabs,
      activeTabIndex: updatedTabs.length - 1,
    );
    state = state.copyWith(grid: grid, activePaneId: pane.id);
  }

  /// Open a new blank note tab in the active pane (or [targetPaneId]).
  void openNewNote({String? targetPaneId, String? folder}) {
    final paneId = targetPaneId ?? state.activePaneId;
    final coords = _findPaneCoords(paneId) ?? (0, 0);
    final grid = _cloneGrid();
    final pane = grid[coords.$1][coords.$2];

    final newTab = NoteTabItem(
      id: 'new_${DateTime.now().millisecondsSinceEpoch}_${_paneCounter++}',
      title: 'Untitled Note',
      isNew: true,
      initialFolder: folder,
    );
    final updatedTabs = List<NoteTabItem>.from(pane.tabs)..add(newTab);
    grid[coords.$1][coords.$2] = pane.copyWith(
      tabs: updatedTabs,
      activeTabIndex: updatedTabs.length - 1,
    );
    state = state.copyWith(grid: grid, activePaneId: pane.id);
  }

  void switchTabByPaneId(String paneId, int tabIndex) {
    final coords = _findPaneCoords(paneId);
    if (coords == null) return;
    final grid = _cloneGrid();
    final pane = grid[coords.$1][coords.$2];
    if (tabIndex < 0 || tabIndex >= pane.tabs.length) return;
    grid[coords.$1][coords.$2] = pane.copyWith(activeTabIndex: tabIndex);
    state = state.copyWith(grid: grid, activePaneId: paneId);
  }

  /// Legacy index-based switchTab wrapper
  void switchTab(int paneIndex, int tabIndex) {
    final flat = state.flatPanes;
    if (paneIndex < 0 || paneIndex >= flat.length) return;
    switchTabByPaneId(flat[paneIndex].id, tabIndex);
  }

  void updateTabTitle(String noteId, String newTitle) {
    bool changed = false;
    final grid = _cloneGrid();
    final displayTitle = newTitle.isEmpty ? 'Untitled Note' : newTitle;

    for (int c = 0; c < grid.length; c++) {
      for (int r = 0; r < grid[c].length; r++) {
        final pane = grid[c][r];
        final updatedTabs = pane.tabs.map((tab) {
          if (tab.id == noteId && tab.title != displayTitle) {
            changed = true;
            return tab.copyWith(title: displayTitle);
          }
          return tab;
        }).toList();
        if (changed) {
          grid[c][r] = pane.copyWith(tabs: updatedTabs);
        }
      }
    }

    if (changed) {
      state = state.copyWith(grid: grid);
    }
  }

  void updateTabId(String oldId, String realId, {String? title}) {
    bool changed = false;
    final grid = _cloneGrid();

    for (int c = 0; c < grid.length; c++) {
      for (int r = 0; r < grid[c].length; r++) {
        final pane = grid[c][r];
        final updatedTabs = pane.tabs.map((tab) {
          if (tab.id == oldId) {
            changed = true;
            return tab.copyWith(
              id: realId,
              title: title ?? tab.title,
              isNew: false,
            );
          }
          return tab;
        }).toList();
        if (changed) {
          grid[c][r] = pane.copyWith(tabs: updatedTabs);
        }
      }
    }

    if (changed) {
      state = state.copyWith(grid: grid);
    }
  }

  void closeTabByPaneId(String paneId, int tabIndex) {
    final coords = _findPaneCoords(paneId);
    if (coords == null) return;
    final grid = _cloneGrid();
    final pane = grid[coords.$1][coords.$2];
    if (tabIndex < 0 || tabIndex >= pane.tabs.length) return;

    final updatedTabs = List<NoteTabItem>.from(pane.tabs)..removeAt(tabIndex);

    if (updatedTabs.isNotEmpty) {
      final nextActive = pane.activeTabIndex >= updatedTabs.length
          ? updatedTabs.length - 1
          : pane.activeTabIndex;
      grid[coords.$1][coords.$2] = pane.copyWith(
        tabs: updatedTabs,
        activeTabIndex: nextActive,
      );
      state = state.copyWith(grid: grid);
      return;
    }

    // Pane is now empty!
    if (state.totalPaneCount > 1) {
      grid[coords.$1].removeAt(coords.$2);
      if (grid[coords.$1].isEmpty) {
        grid.removeAt(coords.$1);
      }
      final nextActivePaneId =
          grid.isNotEmpty && grid.first.isNotEmpty ? grid.first.first.id : 'pane_0';
      state = state.copyWith(
        grid: grid,
        activePaneId: state.activePaneId == paneId ? nextActivePaneId : state.activePaneId,
      );
      return;
    }

    // Only 1 pane left and its only tab was closed -> spawn a fresh blank tab
    final freshTab = NoteTabItem(
      id: 'new_${DateTime.now().millisecondsSinceEpoch}_${_paneCounter++}',
      title: 'Untitled Note',
      isNew: true,
    );
    grid[0][0] = pane.copyWith(tabs: [freshTab], activeTabIndex: 0);
    state = state.copyWith(grid: grid, activePaneId: pane.id);
  }

  /// Legacy index-based closeTab wrapper
  void closeTab(int paneIndex, int tabIndex) {
    final flat = state.flatPanes;
    if (paneIndex < 0 || paneIndex >= flat.length) return;
    closeTabByPaneId(flat[paneIndex].id, tabIndex);
  }

  /// VS Code style drag-to-split: drops a tab from [sourcePaneId] onto [targetPaneId]
  /// at [zone] (`center`, `left`, `right`, `top`, `bottom`), respecting the 3x2 max grid.
  bool dropTabOnPane({
    required String sourcePaneId,
    required int tabIndex,
    required String targetPaneId,
    required SplitDropZone zone,
  }) {
    final srcCoords = _findPaneCoords(sourcePaneId);
    final dstCoords = _findPaneCoords(targetPaneId);
    if (srcCoords == null || dstCoords == null) return false;

    final srcPane = state.grid[srcCoords.$1][srcCoords.$2];
    if (tabIndex < 0 || tabIndex >= srcPane.tabs.length) return false;

    // Prevent no-op dropping a single-tab pane onto itself
    if (sourcePaneId == targetPaneId && srcPane.tabs.length <= 1) {
      return false;
    }

    // Enforce grid limits (max 3 horizontal columns, max 2 vertical rows per column)
    if (zone == SplitDropZone.left || zone == SplitDropZone.right) {
      final sourceWillCollapseColumn =
          srcPane.tabs.length == 1 && state.grid[srcCoords.$1].length == 1;
      if (state.grid.length >= NoteWorkspaceState.maxColumns && !sourceWillCollapseColumn) {
        return false;
      }
    } else if (zone == SplitDropZone.top || zone == SplitDropZone.bottom) {
      final sameColumnAndCollapsing =
          srcCoords.$1 == dstCoords.$1 && srcPane.tabs.length == 1;
      if (state.grid[dstCoords.$1].length >= NoteWorkspaceState.maxRowsPerColumn &&
          !sameColumnAndCollapsing) {
        return false;
      }
    }

    final grid = _cloneGrid();
    final mutableSrcPane = grid[srcCoords.$1][srcCoords.$2];
    final movedTab = mutableSrcPane.tabs.removeAt(tabIndex);

    // Fix source pane active index or mark for removal
    final removeSourcePane = mutableSrcPane.tabs.isEmpty;
    if (!removeSourcePane) {
      final newSrcActive = mutableSrcPane.activeTabIndex >= mutableSrcPane.tabs.length
          ? mutableSrcPane.tabs.length - 1
          : mutableSrcPane.activeTabIndex;
      grid[srcCoords.$1][srcCoords.$2] =
          mutableSrcPane.copyWith(activeTabIndex: newSrcActive);
    }

    String focusedPaneId;

    if (zone == SplitDropZone.center) {
      final targetPane = grid[dstCoords.$1][dstCoords.$2];
      final existingIdx = targetPane.tabs.indexWhere((t) => t.id == movedTab.id);
      if (existingIdx != -1) {
        grid[dstCoords.$1][dstCoords.$2] =
            targetPane.copyWith(activeTabIndex: existingIdx);
      } else {
        targetPane.tabs.add(movedTab);
        grid[dstCoords.$1][dstCoords.$2] =
            targetPane.copyWith(activeTabIndex: targetPane.tabs.length - 1);
      }
      focusedPaneId = targetPane.id;
    } else {
      final newPane = NotePane(
        id: _nextPaneId(),
        tabs: [movedTab],
        activeTabIndex: 0,
      );
      focusedPaneId = newPane.id;

      if (zone == SplitDropZone.left) {
        grid.insert(dstCoords.$1, [newPane]);
      } else if (zone == SplitDropZone.right) {
        grid.insert(dstCoords.$1 + 1, [newPane]);
      } else if (zone == SplitDropZone.top) {
        grid[dstCoords.$1].insert(dstCoords.$2, newPane);
      } else if (zone == SplitDropZone.bottom) {
        grid[dstCoords.$1].insert(dstCoords.$2 + 1, newPane);
      }
    }

    // Clean up empty source pane if needed
    if (removeSourcePane) {
      for (int c = 0; c < grid.length; c++) {
        grid[c].removeWhere((p) => p.id == sourcePaneId && p.tabs.isEmpty);
      }
      grid.removeWhere((col) => col.isEmpty);
    }

    state = state.copyWith(grid: grid, activePaneId: focusedPaneId);
    return true;
  }

  /// Legacy programmatic split helper (used in unit tests)
  void splitPane() {
    if (!state.canSplitHorizontally) return;
    final pane0 = state.grid[0][0];
    if (pane0.tabs.length > 1) {
      dropTabOnPane(
        sourcePaneId: pane0.id,
        tabIndex: pane0.activeTabIndex,
        targetPaneId: pane0.id,
        zone: SplitDropZone.right,
      );
    } else {
      final grid = _cloneGrid();
      final newPane = NotePane(
        id: _nextPaneId(),
        tabs: [
          NoteTabItem(
            id: 'new_${DateTime.now().millisecondsSinceEpoch}_${_paneCounter++}',
            title: 'Untitled Note',
            isNew: true,
          ),
        ],
        activeTabIndex: 0,
      );
      grid.add([newPane]);
      state = state.copyWith(grid: grid, activePaneId: newPane.id);
    }
  }

  /// Legacy merge-all-splits helper
  void closeSplit({int paneToKeep = 0}) {
    if (!state.isSplit) return;
    final allTabs = <NoteTabItem>[];
    for (final pane in state.flatPanes) {
      for (final tab in pane.tabs) {
        if (!allTabs.any((t) => t.id == tab.id)) {
          allTabs.add(tab);
        }
      }
    }
    final activeTab = state.activeTabInActivePane ?? (allTabs.isNotEmpty ? allTabs.first : null);
    final activeIdx = activeTab != null ? allTabs.indexWhere((t) => t.id == activeTab.id) : 0;

    state = state.copyWith(
      grid: [
        [
          NotePane(
            id: 'pane_0',
            tabs: allTabs,
            activeTabIndex: activeIdx >= 0 ? activeIdx : 0,
          ),
        ],
      ],
      activePaneId: 'pane_0',
    );
  }

  /// Legacy moveTabToOtherPane helper
  void moveTabToOtherPane(int fromPane, int tabIndex) {
    final flat = state.flatPanes;
    if (flat.length < 2) return;
    if (fromPane < 0 || fromPane >= flat.length) return;
    final toPane = fromPane == 0 ? 1 : 0;
    dropTabOnPane(
      sourcePaneId: flat[fromPane].id,
      tabIndex: tabIndex,
      targetPaneId: flat[toPane].id,
      zone: SplitDropZone.center,
    );
  }

  void toggleSidebar({bool? force}) {
    state = state.copyWith(
      isSidebarOpen: force ?? !state.isSidebarOpen,
    );
  }
}
