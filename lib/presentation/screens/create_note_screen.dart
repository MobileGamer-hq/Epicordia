import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../domain/models/note_model.dart';
import '../../domain/state/note_workspace_provider.dart';
import '../widgets/features/note_explorer_sidebar.dart';
import '../widgets/features/note_split_container.dart';

class CreateNoteScreen extends ConsumerStatefulWidget {
  final String? noteId;
  const CreateNoteScreen({super.key, this.noteId});

  @override
  ConsumerState<CreateNoteScreen> createState() => _CreateNoteScreenState();
}

class _CreateNoteScreenState extends ConsumerState<CreateNoteScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final width = MediaQuery.of(context).size.width;
      final isWide = width >= 900;
      String? initialTitle;
      if (widget.noteId != null && !widget.noteId!.startsWith('new_')) {
        final note = await ref.read(pinDaoProvider).getPin(widget.noteId!);
        if (note != null) {
          final t = NoteDocument.extractTitle(note.content ?? '');
          if (t.trim().isNotEmpty) initialTitle = t.trim();
        }
      }
      ref.read(noteWorkspaceProvider.notifier).initialize(
            initialNoteId: widget.noteId,
            initialTitle: initialTitle ?? 'Untitled Note',
            isWideScreen: isWide,
          );
    });
  }

  @override
  void didUpdateWidget(covariant CreateNoteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteId != widget.noteId && widget.noteId != null) {
      ref.read(noteWorkspaceProvider.notifier).openNote(widget.noteId!);
    }
  }

  void _onNoteSelectedInSidebar(String selectedId, String title, bool isMobile) {
    ref.read(noteWorkspaceProvider.notifier).openNote(selectedId, title: title);
    if (isMobile && _scaffoldKey.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
    }
  }

  void _onNewNoteInSidebar({String? folder, required bool isMobile}) {
    ref.read(noteWorkspaceProvider.notifier).openNewNote(folder: folder);
    if (isMobile && _scaffoldKey.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
    }
  }

  void _exitWorkspace(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/notes');
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(noteWorkspaceProvider);
    final notifier = ref.read(noteWorkspaceProvider.notifier);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgApp = isDark ? EpicordiaColors.surfaceAppDark : EpicordiaColors.surfaceAppLight;
    final bgChrome = isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final activeBlue = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;

    final activeTab = workspaceState.activeTabInActivePane;
    final activeNoteId = activeTab?.id;

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
        final isMobile = screenWidth < 768;
        final isTablet = screenWidth >= 768 && screenWidth < 1080;
        final canSplit = screenWidth >= 880;

        // Wide-screen layout (Tablet & Desktop): slim integrated workspace chrome instead of heavy AppBar
        if (!isMobile) {
          return Scaffold(
            key: _scaffoldKey,
            backgroundColor: bgApp,
            body: SafeArea(
              child: Column(
                children: [
                  // Slim 40px top workspace bar
                  Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: bgChrome,
                      border: Border(
                        bottom: BorderSide(color: borderClr.withValues(alpha: 0.7)),
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          icon: Icon(Icons.arrow_back_rounded, color: textPrimary, size: 18),
                          tooltip: 'Back to Notes',
                          onPressed: () => _exitWorkspace(context),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          icon: Icon(
                            workspaceState.isSidebarOpen
                                ? Icons.view_sidebar_rounded
                                : Icons.view_sidebar_outlined,
                            color: workspaceState.isSidebarOpen ? activeBlue : textTertiary,
                            size: 18,
                          ),
                          tooltip: workspaceState.isSidebarOpen ? 'Hide Library' : 'Show Library',
                          onPressed: () => notifier.toggleSidebar(),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            activeTab?.title.isNotEmpty == true ? activeTab!.title : 'Notes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        if (canSplit)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(),
                            icon: Icon(
                              workspaceState.isSplit
                                  ? Icons.vertical_split_rounded
                                  : Icons.vertical_split_outlined,
                              color: workspaceState.isSplit ? activeBlue : textTertiary,
                              size: 18,
                            ),
                            tooltip: workspaceState.isSplit ? 'Close Split View' : 'Split Editor Right',
                            onPressed: () {
                              if (workspaceState.isSplit) {
                                notifier.closeSplit();
                              } else {
                                notifier.splitPane();
                              }
                            },
                          ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => _exitWorkspace(context),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            'Done',
                            style: TextStyle(
                              color: activeBlue,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Main workspace body: Sidebar + Split/Tabbed Editor
                  Expanded(
                    child: Row(
                      children: [
                        if (workspaceState.isSidebarOpen)
                          NoteExplorerSidebar(
                            width: isTablet ? 244 : 272,
                            activeNoteId: activeNoteId,
                            onNoteSelected: (id, title) => _onNoteSelectedInSidebar(id, title, false),
                            onNewNote: ({folder}) => _onNewNoteInSidebar(folder: folder, isMobile: false),
                            onCollapse: () => notifier.toggleSidebar(force: false),
                          ),
                        Expanded(
                          child: NoteSplitContainer(
                            isWideScreen: true,
                            canSplit: canSplit,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Mobile layout (< 768px): compact AppBar + slide-out Drawer
        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: bgApp,
          appBar: AppBar(
            backgroundColor: bgApp,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: textPrimary),
              onPressed: () => _exitWorkspace(context),
            ),
            titleSpacing: 0,
            title: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.view_sidebar_outlined, color: textTertiary, size: 20),
                  tooltip: 'Show Library',
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    activeTab?.title.isNotEmpty == true
                        ? activeTab!.title
                        : (widget.noteId != null ? 'Edit Note' : 'Notes'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton(
                  onPressed: () => _exitWorkspace(context),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: Text(
                    'Done',
                    style: TextStyle(
                      color: activeBlue,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: NoteExplorerSidebar(
                width: double.infinity,
                activeNoteId: activeNoteId,
                onNoteSelected: (id, title) => _onNoteSelectedInSidebar(id, title, true),
                onNewNote: ({folder}) => _onNewNoteInSidebar(folder: folder, isMobile: true),
              ),
            ),
          ),
          body: const SafeArea(
            top: false,
            child: NoteSplitContainer(
              isWideScreen: false,
              canSplit: false,
            ),
          ),
        );
      },
    );
  }
}
