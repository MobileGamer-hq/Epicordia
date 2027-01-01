import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../../domain/state/note_workspace_provider.dart';

/// Drag payload when a user drags a note tab to move or split panes (VS Code style).
class NoteTabDragData {
  final String sourcePaneId;
  final int tabIndex;
  final NoteTabItem tab;

  const NoteTabDragData({
    required this.sourcePaneId,
    required this.tabIndex,
    required this.tab,
  });
}

class NoteTabBar extends StatelessWidget {
  final String paneId;
  final List<NoteTabItem> tabs;
  final int activeIndex;
  final bool isPaneFocused;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<int> onTabClosed;
  final VoidCallback onAddTab;
  final void Function(NoteTabDragData data)? onTabDroppedOnBar;

  const NoteTabBar({
    super.key,
    required this.paneId,
    required this.tabs,
    required this.activeIndex,
    this.isPaneFocused = true,
    required this.onTabSelected,
    required this.onTabClosed,
    required this.onAddTab,
    this.onTabDroppedOnBar,
  });

  bool get _useImmediateDrag {
    if (kIsWeb) return true;
    final platform = defaultTargetPlatform;
    return platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux;
  }

  Widget _wrapDraggableTab({
    required NoteTabDragData data,
    required Color activeBlue,
    required Widget child,
  }) {
    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: activeBlue,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.description_rounded, size: 14, color: Colors.white),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                data.tab.title.isEmpty ? 'Untitled Note' : data.tab.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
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
      return Draggable<NoteTabDragData>(
        data: data,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: feedback,
        childWhenDragging: childWhenDragging,
        child: child,
      );
    }

    return LongPressDraggable<NoteTabDragData>(
      data: data,
      delay: const Duration(milliseconds: 160),
      hapticFeedbackOnStart: true,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: feedback,
      childWhenDragging: childWhenDragging,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgBar = isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight;
    final activeTabBg = isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    return DragTarget<NoteTabDragData>(
      onWillAcceptWithDetails: (details) => details.data.sourcePaneId != paneId,
      onAcceptWithDetails: (details) => onTabDroppedOnBar?.call(details.data),
      builder: (context, candidateData, _) {
        final isDropHover = candidateData.isNotEmpty;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 38,
          padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
          decoration: BoxDecoration(
            color: isDropHover ? activeBlue.withValues(alpha: 0.14) : bgBar,
            border: Border(
              bottom: BorderSide(
                color: isDropHover ? activeBlue : borderClr.withValues(alpha: 0.7),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: tabs.length,
                  itemBuilder: (context, index) {
                    final tab = tabs[index];
                    final isActive = index == activeIndex;

                    final tabWidget = Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: GestureDetector(
                        onTap: () => onTabSelected(index),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 130),
                          constraints: const BoxConstraints(minWidth: 105, maxWidth: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: isActive ? activeTabBg : Colors.transparent,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                            border: isActive
                                ? Border(
                                    top: BorderSide(
                                      color: isPaneFocused
                                          ? activeBlue
                                          : borderClr.withValues(alpha: 0.8),
                                      width: isPaneFocused ? 2.0 : 1.0,
                                    ),
                                    left: BorderSide(color: borderClr.withValues(alpha: 0.8)),
                                    right: BorderSide(color: borderClr.withValues(alpha: 0.8)),
                                  )
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.description_outlined,
                                size: 13.5,
                                color: isActive ? activeBlue : textTertiary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  tab.title.isEmpty ? 'Untitled Note' : tab.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                                    color: isActive ? textPrimary : textTertiary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => onTabClosed(index),
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color: isActive
                                        ? textTertiary
                                        : textTertiary.withValues(alpha: 0.55),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );

                    return _wrapDraggableTab(
                      data: NoteTabDragData(
                        sourcePaneId: paneId,
                        tabIndex: index,
                        tab: tab,
                      ),
                      activeBlue: activeBlue,
                      child: tabWidget,
                    );
                  },
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                icon: Icon(Icons.add_rounded, size: 17, color: textTertiary),
                tooltip: 'New Tab (drag any tab to edges to split)',
                onPressed: onAddTab,
              ),
            ],
          ),
        );
      },
    );
  }
}
