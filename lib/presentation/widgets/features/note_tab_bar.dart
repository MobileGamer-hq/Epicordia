import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../../domain/state/note_workspace_provider.dart';

class NoteTabBar extends StatelessWidget {
  final List<NoteTabItem> tabs;
  final int activeIndex;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<int> onTabClosed;
  final VoidCallback onAddTab;
  final VoidCallback? onToggleSplit;
  final bool isSplit;
  final bool canSplit;
  final void Function(int tabIndex)? onMoveToOtherPane;

  const NoteTabBar({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.onTabSelected,
    required this.onTabClosed,
    required this.onAddTab,
    this.onToggleSplit,
    this.isSplit = false,
    this.canSplit = true,
    this.onMoveToOtherPane,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgBar = isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight;
    final activeTabBg = isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    return Container(
      height: 38,
      padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
      decoration: BoxDecoration(
        color: bgBar,
        border: Border(
          bottom: BorderSide(color: borderClr.withValues(alpha: 0.7)),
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

                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: GestureDetector(
                    onTap: () => onTabSelected(index),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 130),
                      constraints: const BoxConstraints(minWidth: 112, maxWidth: 210),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: isActive ? activeTabBg : Colors.transparent,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                        border: isActive
                            ? Border(
                                top: BorderSide(color: borderClr.withValues(alpha: 0.8)),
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
                          if (isSplit && onMoveToOtherPane != null)
                            PopupMenuButton<String>(
                              tooltip: 'Tab Options',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              iconSize: 13,
                              icon: Icon(Icons.more_vert, size: 13, color: textTertiary),
                              onSelected: (val) {
                                if (val == 'move') {
                                  onMoveToOtherPane!(index);
                                } else if (val == 'close') {
                                  onTabClosed(index);
                                }
                              },
                              itemBuilder: (ctx) => const [
                                PopupMenuItem(
                                  value: 'move',
                                  child: Text('Move to other pane', style: TextStyle(fontSize: 12)),
                                ),
                                PopupMenuItem(
                                  value: 'close',
                                  child: Text('Close tab', style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            )
                          else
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
              },
            ),
          ),

          IconButton(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(),
            icon: Icon(Icons.add_rounded, size: 17, color: textTertiary),
            tooltip: 'New Tab',
            onPressed: onAddTab,
          ),

          if (canSplit && onToggleSplit != null) ...[
            const SizedBox(width: 4),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(),
              icon: Icon(
                isSplit ? Icons.vertical_split_rounded : Icons.vertical_split_outlined,
                size: 17,
                color: isSplit ? activeBlue : textTertiary,
              ),
              tooltip: isSplit ? 'Close Split' : 'Split Right',
              onPressed: onToggleSplit,
            ),
          ],
        ],
      ),
    );
  }
}
