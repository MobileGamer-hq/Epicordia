import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme.dart';
import '../../../domain/state/note_workspace_provider.dart';
import 'note_tab_bar.dart';
import 'single_note_editor.dart';

class NoteSplitContainer extends ConsumerWidget {
  final bool isWideScreen;
  final bool canSplit;

  const NoteSplitContainer({
    super.key,
    required this.isWideScreen,
    required this.canSplit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspaceState = ref.watch(noteWorkspaceProvider);
    final notifier = ref.read(noteWorkspaceProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderClr =
        isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;

    final grid = workspaceState.grid;
    if (grid.isEmpty || grid.first.isEmpty) {
      return const Center(child: Text('No active note'));
    }

    // On mobile / narrow screens, render only the active pane without split grid
    if (!isWideScreen || !canSplit) {
      final activePane = workspaceState.activePane ?? grid.first.first;
      final activeTab = activePane.activeTab;
      if (activeTab == null) {
        return const Center(child: Text('No active note'));
      }

      return Column(
        children: [
          if (isWideScreen)
            NoteTabBar(
              paneId: activePane.id,
              tabs: activePane.tabs,
              activeIndex: activePane.activeTabIndex,
              isPaneFocused: true,
              onTabSelected: (idx) => notifier.switchTabByPaneId(activePane.id, idx),
              onTabClosed: (idx) => notifier.closeTabByPaneId(activePane.id, idx),
              onAddTab: () => notifier.openNewNote(targetPaneId: activePane.id),
            ),
          Expanded(
            child: SingleNoteEditor(
              key: ValueKey(activeTab.id),
              noteId: activeTab.id,
              isNewNote: activeTab.isNew,
              initialFolder: activeTab.initialFolder,
              onTitleChanged: (title) => notifier.updateTabTitle(activeTab.id, title),
              onNotePersisted: (newId, title) =>
                  notifier.updateTabId(activeTab.id, newId, title: title),
              onDelete: () =>
                  notifier.closeTabByPaneId(activePane.id, activePane.activeTabIndex),
            ),
          ),
        ],
      );
    }

    // Wide-screen VS Code-style 2D Split Grid (up to 3 columns x 2 rows = 6 panes)
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int colIdx = 0; colIdx < grid.length; colIdx++) ...[
          if (colIdx > 0)
            Container(
              width: 1.5,
              color: borderClr,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int rowIdx = 0; rowIdx < grid[colIdx].length; rowIdx++) ...[
                  if (rowIdx > 0)
                    Container(
                      height: 1.5,
                      color: borderClr,
                    ),
                  Expanded(
                    child: _SplitPaneCell(
                      key: ValueKey(grid[colIdx][rowIdx].id),
                      pane: grid[colIdx][rowIdx],
                      colIndex: colIdx,
                      isFocused: workspaceState.activePaneId == grid[colIdx][rowIdx].id,
                      canSplitHorizontally: workspaceState.canSplitHorizontally,
                      canSplitVertically: workspaceState.canSplitVerticallyInColumn(colIdx),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SplitPaneCell extends ConsumerStatefulWidget {
  final NotePane pane;
  final int colIndex;
  final bool isFocused;
  final bool canSplitHorizontally;
  final bool canSplitVertically;

  const _SplitPaneCell({
    super.key,
    required this.pane,
    required this.colIndex,
    required this.isFocused,
    required this.canSplitHorizontally,
    required this.canSplitVertically,
  });

  @override
  ConsumerState<_SplitPaneCell> createState() => _SplitPaneCellState();
}

class _SplitPaneCellState extends ConsumerState<_SplitPaneCell> {
  final GlobalKey _bodyKey = GlobalKey();
  SplitDropZone? _hoveredZone;

  SplitDropZone? _resolveZone(Offset globalOffset, NoteTabDragData data) {
    final renderBox = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return SplitDropZone.center;

    final local = renderBox.globalToLocal(globalOffset);
    final size = renderBox.size;
    if (size.width <= 0 || size.height <= 0) return SplitDropZone.center;

    final rx = (local.dx / size.width).clamp(0.0, 1.0);
    final ry = (local.dy / size.height).clamp(0.0, 1.0);

    final isSamePaneSingleTab =
        data.sourcePaneId == widget.pane.id && widget.pane.tabs.length <= 1;
    if (isSamePaneSingleTab) return null;

    // Edge threshold (26% of width/height) like VS Code editor drop zones
    const edge = 0.26;

    // Prioritize whichever edge the pointer is closest to
    final distLeft = rx;
    final distRight = 1.0 - rx;
    final distTop = ry;
    final distBottom = 1.0 - ry;

    final minEdge = [distLeft, distRight, distTop, distBottom].reduce((a, b) => a < b ? a : b);

    if (minEdge < edge) {
      if (minEdge == distLeft && widget.canSplitHorizontally) {
        return SplitDropZone.left;
      }
      if (minEdge == distRight && widget.canSplitHorizontally) {
        return SplitDropZone.right;
      }
      if (minEdge == distTop && widget.canSplitVertically) {
        return SplitDropZone.top;
      }
      if (minEdge == distBottom && widget.canSplitVertically) {
        return SplitDropZone.bottom;
      }
    }

    // Center drop only meaningful if dragging from a different pane
    if (data.sourcePaneId != widget.pane.id) {
      return SplitDropZone.center;
    }

    // Fallback when dragging a tab within a multi-tab pane near the middle
    if (widget.canSplitHorizontally) return SplitDropZone.right;
    if (widget.canSplitVertically) return SplitDropZone.bottom;
    return null;
  }

  String _zoneLabel(SplitDropZone zone) {
    switch (zone) {
      case SplitDropZone.left:
        return 'Split Left';
      case SplitDropZone.right:
        return 'Split Right';
      case SplitDropZone.top:
        return 'Split Up';
      case SplitDropZone.bottom:
        return 'Split Down';
      case SplitDropZone.center:
        return 'Move Here';
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(noteWorkspaceProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;
    final activeTab = widget.pane.activeTab;

    return Listener(
      onPointerDown: (_) => notifier.setActivePane(widget.pane.id),
      child: Column(
        children: [
          NoteTabBar(
            paneId: widget.pane.id,
            tabs: widget.pane.tabs,
            activeIndex: widget.pane.activeTabIndex,
            isPaneFocused: widget.isFocused,
            onTabSelected: (idx) => notifier.switchTabByPaneId(widget.pane.id, idx),
            onTabClosed: (idx) => notifier.closeTabByPaneId(widget.pane.id, idx),
            onAddTab: () => notifier.openNewNote(targetPaneId: widget.pane.id),
            onTabDroppedOnBar: (data) {
              notifier.dropTabOnPane(
                sourcePaneId: data.sourcePaneId,
                tabIndex: data.tabIndex,
                targetPaneId: widget.pane.id,
                zone: SplitDropZone.center,
              );
            },
          ),
          Expanded(
            child: DragTarget<NoteTabDragData>(
              key: _bodyKey,
              onWillAcceptWithDetails: (details) {
                final zone = _resolveZone(details.offset, details.data);
                if (zone != _hoveredZone) {
                  setState(() => _hoveredZone = zone);
                }
                return zone != null;
              },
              onMove: (details) {
                final zone = _resolveZone(details.offset, details.data);
                if (zone != _hoveredZone) {
                  setState(() => _hoveredZone = zone);
                }
              },
              onLeave: (_) {
                if (_hoveredZone != null) {
                  setState(() => _hoveredZone = null);
                }
              },
              onAcceptWithDetails: (details) {
                final zone = _resolveZone(details.offset, details.data) ?? _hoveredZone;
                setState(() => _hoveredZone = null);
                if (zone != null) {
                  notifier.dropTabOnPane(
                    sourcePaneId: details.data.sourcePaneId,
                    tabIndex: details.data.tabIndex,
                    targetPaneId: widget.pane.id,
                    zone: zone,
                  );
                }
              },
              builder: (context, candidateData, _) {
                final showOverlay = candidateData.isNotEmpty && _hoveredZone != null;
                return Stack(
                  children: [
                    if (activeTab != null)
                      SingleNoteEditor(
                        key: ValueKey(activeTab.id),
                        noteId: activeTab.id,
                        isNewNote: activeTab.isNew,
                        initialFolder: activeTab.initialFolder,
                        onTitleChanged: (title) => notifier.updateTabTitle(activeTab.id, title),
                        onNotePersisted: (newId, title) =>
                            notifier.updateTabId(activeTab.id, newId, title: title),
                        onDelete: () => notifier.closeTabByPaneId(
                          widget.pane.id,
                          widget.pane.activeTabIndex,
                        ),
                      )
                    else
                      const SizedBox.shrink(),

                    // VS Code-style Drop Zone Preview Overlay
                    if (showOverlay)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final zone = _hoveredZone!;
                              double left = 0;
                              double top = 0;
                              double width = box.maxWidth;
                              double height = box.maxHeight;

                              if (zone == SplitDropZone.left) {
                                width = box.maxWidth * 0.5;
                              } else if (zone == SplitDropZone.right) {
                                left = box.maxWidth * 0.5;
                                width = box.maxWidth * 0.5;
                              } else if (zone == SplitDropZone.top) {
                                height = box.maxHeight * 0.5;
                              } else if (zone == SplitDropZone.bottom) {
                                top = box.maxHeight * 0.5;
                                height = box.maxHeight * 0.5;
                              }

                              return Stack(
                                children: [
                                  AnimatedPositioned(
                                    duration: const Duration(milliseconds: 120),
                                    curve: Curves.easeOutCubic,
                                    left: left + 6,
                                    top: top + 6,
                                    width: (width - 12).clamp(24.0, box.maxWidth),
                                    height: (height - 12).clamp(24.0, box.maxHeight),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: activeBlue.withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: activeBlue,
                                          width: 2,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: activeBlue,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          _zoneLabel(zone),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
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
