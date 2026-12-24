import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../data/database/database.dart';
import '../../data/providers.dart';
import '../../data/repository/task_repository.dart';
import '../../core/theme.dart';
import '../../core/theme_provider.dart';
import '../../core/feedback_service.dart';
import '../../core/utils/schedule_shade_palette.dart';
import '../../domain/services/notification_service.dart';
import 'edit_timetable_slot_dialog.dart';

enum _TimetableViewMode { day, week }

class TimetableKanbanView extends ConsumerStatefulWidget {
  const TimetableKanbanView({super.key});

  @override
  ConsumerState<TimetableKanbanView> createState() => _TimetableKanbanViewState();
}

class _TimetableKanbanViewState extends ConsumerState<TimetableKanbanView>
    with SingleTickerProviderStateMixin {
  static const double _hourHeight = 76.0;
  static const double _timeAxisWidth = 64.0;
  static const int _startHour = 0;
  static const int _endHour = 24;

  static const List<String> _shortDayNames = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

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

  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();
  late final AnimationController _pulseController;
  _TimetableViewMode? _userSelectedMode;
  int _selectedDayOfWeek = DateTime.now().weekday; // 1=Mon .. 7=Sun
  String? _activeColorFilterKey; // null = show all colors
  bool _showTasks = true;
  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  bool _hasAutoScrolled = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToInitialHour();
    });
  }

  void _scrollToInitialHour({bool animate = false}) {
    if (!_verticalController.hasClients) return;
    final targetHour = math.max(0.0, math.min(7.5, _now.hour - 1.5));
    final offset = (targetHour * _hourHeight).clamp(
      0.0,
      _verticalController.position.maxScrollExtent,
    );
    if (animate) {
      _verticalController.animateTo(
        offset,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    } else if (!_hasAutoScrolled) {
      _hasAutoScrolled = true;
      _verticalController.jumpTo(offset);
    }
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _now = now;
      _selectedDayOfWeek = now.weekday;
    });
    if (_verticalController.hasClients) {
      final target = math.max(0.0, (now.hour - 1.5) * _hourHeight).clamp(
        0.0,
        _verticalController.position.maxScrollExtent,
      );
      _verticalController.animateTo(
        target,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pulseController.dispose();
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  int _parseMinutes(String timeStr) {
    try {
      final parts = timeStr.split(':');
      final h = int.parse(parts[0]).clamp(0, 23);
      final m = int.parse(parts[1]).clamp(0, 59);
      return h * 60 + m;
    } catch (_) {
      return 9 * 60;
    }
  }

  String _formatHourLabel(int hour) {
    if (hour == 0) return '12 AM';
    if (hour < 12) return '$hour AM';
    if (hour == 12) return '12 PM';
    return '${hour - 12} PM';
  }

  String _formatShortTime(String time24) {
    try {
      final parts = time24.split(':');
      final h = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      final period = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      if (m == 0) return '$h12 $period';
      return '$h12:${m.toString().padLeft(2, '0')} $period';
    } catch (_) {
      return time24;
    }
  }

  String _formatCompactRange(String start, String end) {
    try {
      final sParts = start.split(':');
      final eParts = end.split(':');
      final sh = int.parse(sParts[0]);
      final sm = int.parse(sParts[1]);
      final eh = int.parse(eParts[0]);
      final em = int.parse(eParts[1]);
      final sPeriod = sh >= 12 ? 'PM' : 'AM';
      final ePeriod = eh >= 12 ? 'PM' : 'AM';
      final sh12 = sh % 12 == 0 ? 12 : sh % 12;
      final eh12 = eh % 12 == 0 ? 12 : eh % 12;
      final sStr = sm == 0 ? '$sh12' : '$sh12:${sm.toString().padLeft(2, '0')}';
      final eStr = em == 0 ? '$eh12' : '$eh12:${em.toString().padLeft(2, '0')}';
      if (sPeriod == ePeriod) {
        return '$sStr – $eStr $ePeriod';
      }
      return '$sStr $sPeriod – $eStr $ePeriod';
    } catch (_) {
      return '$start – $end';
    }
  }

  String _formatTotalHours(List<TimetableSlotEntity> slots) {
    int totalMinutes = 0;
    for (final s in slots) {
      final start = _parseMinutes(s.startTime);
      final end = _parseMinutes(s.endTime);
      totalMinutes += end > start ? (end - start) : 45;
    }
    if (totalMinutes == 0) return 'No events';
    final hours = totalMinutes / 60.0;
    final formatted = hours == hours.roundToDouble()
        ? '${hours.toInt()}h'
        : '${hours.toStringAsFixed(1)}h';
    return '$formatted / wk';
  }

  Future<void> _moveSlotToDay(TimetableSlotEntity slot, int targetDayNumber) async {
    if (slot.dayOfWeek == targetDayNumber) return;
    final dao = ref.read(timetableDaoProvider);
    await dao.updateSlot(slot.copyWith(dayOfWeek: targetDayNumber));

    await NotificationService().scheduleTimetableSlotNotification(
      slotId: slot.id,
      title: slot.title,
      dayOfWeek: targetDayNumber,
      startTime: slot.startTime,
      location: slot.location,
    );
  }

  Future<void> _deleteSlot(TimetableSlotEntity slot) async {
    await ref.read(timetableDaoProvider).deleteSlot(slot.id);
    await NotificationService().cancelTimetableSlotNotification(
      slot.id,
      title: slot.title,
    );
    if (mounted) {
      FeedbackService.showSuccess('Schedule event removed');
    }
  }

  Future<void> _toggleTaskDone(TaskEntity task) async {
    final isDone = task.status.toLowerCase() == 'done';
    final nextStatus = isDone ? 'todo' : 'done';
    await ref.read(taskRepositoryProvider).updateTask(
          task.copyWith(status: nextStatus),
        );
    if (mounted) {
      FeedbackService.showSuccess(
        nextStatus == 'done' ? 'Task completed' : 'Task reopened',
      );
    }
  }

  Future<void> _deleteTask(TaskEntity task) async {
    await ref.read(taskRepositoryProvider).deleteTask(task.id);
    if (mounted) {
      FeedbackService.showSuccess('Task deleted');
    }
  }

  List<_PositionedSlot> _layoutDaySlots(List<TimetableSlotEntity> slots) {
    if (slots.isEmpty) return const [];
    final sorted = List<TimetableSlotEntity>.from(slots)
      ..sort((a, b) => _parseMinutes(a.startTime).compareTo(_parseMinutes(b.startTime)));

    final results = <_PositionedSlot>[];
    final activeGroup = <TimetableSlotEntity>[];
    int groupMaxEnd = -1;

    void flushGroup() {
      if (activeGroup.isEmpty) return;
      final columns = <List<TimetableSlotEntity>>[];
      for (final slot in activeGroup) {
        final sStart = _parseMinutes(slot.startTime);
        int placedCol = -1;
        for (int c = 0; c < columns.length; c++) {
          final lastEnd = _parseMinutes(columns[c].last.endTime);
          if (lastEnd <= sStart) {
            placedCol = c;
            columns[c].add(slot);
            break;
          }
        }
        if (placedCol == -1) {
          columns.add([slot]);
        }
      }

      final totalCols = columns.length;
      for (int c = 0; c < columns.length; c++) {
        for (final slot in columns[c]) {
          final startMin = _parseMinutes(slot.startTime);
          final rawEndMin = _parseMinutes(slot.endTime);
          final endMin = rawEndMin > startMin ? rawEndMin : startMin + 45;
          results.add(
            _PositionedSlot(
              slot: slot,
              startMinutes: startMin,
              endMinutes: endMin,
              columnIndex: c,
              totalColumns: totalCols,
            ),
          );
        }
      }
      activeGroup.clear();
      groupMaxEnd = -1;
    }

    for (final slot in sorted) {
      final startMin = _parseMinutes(slot.startTime);
      final rawEndMin = _parseMinutes(slot.endTime);
      final endMin = rawEndMin > startMin ? rawEndMin : startMin + 45;

      if (activeGroup.isNotEmpty && startMin >= groupMaxEnd) {
        flushGroup();
      }
      activeGroup.add(slot);
      if (endMin > groupMaxEnd) groupMaxEnd = endMin;
    }
    flushGroup();
    return results;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appPrimaryColorProvider);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgSurface = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
    final bgSunken = isDark ? EpicordiaColors.surfaceSunkenDark : EpicordiaColors.surfaceSunkenLight;
    final borderClr = isDark ? EpicordiaColors.borderSubtleDark : EpicordiaColors.borderSubtleLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final textTertiary = isDark ? EpicordiaColors.textTertiaryDark : EpicordiaColors.textTertiaryLight;
    final activePrimary = isDark ? EpicordiaColors.blue400 : EpicordiaColors.blue600;
    final paletteShades = ScheduleShadePalette.shades(isDark: isDark);

    final slotsAsync = ref.watch(allTimetableSlotsProvider);
    final tasksAsync = ref.watch(allTasksProvider);
    final allTasksList = tasksAsync.value ?? const <TaskEntity>[];

    final startOfWeek = DateTime(_now.year, _now.month, _now.day - (_now.weekday - 1));
    final endOfWeekExclusive = startOfWeek.add(const Duration(days: 7));
    final monthYearLabel = '${_monthNames[_now.month - 1]} ${_now.year}';

    // Partition this week's tasks into all-day vs timed tasks per weekday (1..7)
    final allDayTasksByDay = <int, List<TaskEntity>>{
      for (int d = 1; d <= 7; d++) d: [],
    };
    final timedTasksByDay = <int, List<TaskEntity>>{
      for (int d = 1; d <= 7; d++) d: [],
    };
    int weekTaskCount = 0;

    for (final task in allTasksList) {
      final effectiveDate = task.scheduledDate ?? task.dueDate;
      if (effectiveDate == null) continue;
      final isThisWeek =
          !effectiveDate.isBefore(startOfWeek) && effectiveDate.isBefore(endOfWeekExclusive);
      if (!isThisWeek) continue;

      weekTaskCount++;
      final dayNum = effectiveDate.weekday;
      if (effectiveDate.hour == 0 && effectiveDate.minute == 0) {
        allDayTasksByDay[dayNum]?.add(task);
      } else {
        timedTasksByDay[dayNum]?.add(task);
      }
    }

    return slotsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, stack) => Center(child: Text('Error loading schedule: $err')),
      data: (rawSlots) {
        // Optional tag color filter
        final allSlots = _activeColorFilterKey == null
            ? rawSlots
            : rawSlots.where((s) {
                final resolved = ScheduleShadePalette.resolve(
                  s.colorTag,
                  isDark: isDark,
                  fallbackSeed: s.id,
                );
                return resolved.key == _activeColorFilterKey;
              }).toList();

        final slotsByDay = <int, List<TimetableSlotEntity>>{
          for (int d = 1; d <= 7; d++) d: [],
        };
        for (final slot in allSlots) {
          slotsByDay[slot.dayOfWeek]?.add(slot);
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 700;
            final mode = _userSelectedMode ?? (isWide ? _TimetableViewMode.week : _TimetableViewMode.day);

            final visibleDays = mode == _TimetableViewMode.day
                ? <int>[_selectedDayOfWeek]
                : <int>[1, 2, 3, 4, 5, 6, 7];

            return Padding(
              padding: EdgeInsets.fromLTRB(isWide ? 16 : 10, 4, isWide ? 16 : 10, 12),
              child: Container(
                decoration: BoxDecoration(
                  color: bgSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderClr),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.04),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    // ── 1. Refined Calendar Toolbar ───────────────────────────
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isWide ? 20 : 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: bgSurface,
                        border: Border(bottom: BorderSide(color: borderClr)),
                      ),
                      child: Row(
                        children: [
                          Text(
                            monthYearLabel,
                            style: TextStyle(
                              fontSize: isWide ? 18 : 15,
                              fontWeight: FontWeight.w800,
                              color: textPrimary,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(width: 10),
                          _ToolbarPillButton(
                            label: 'Today',
                            bgColor: bgSunken,
                            borderColor: borderClr,
                            textColor: textPrimary,
                            onTap: _jumpToToday,
                          ),
                          if (isWide) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: activePrimary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.timelapse_rounded, size: 13, color: activePrimary),
                                  const SizedBox(width: 5),
                                  Text(
                                    _formatTotalHours(rawSlots),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: activePrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            // 6-color quick filter dot bar
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: paletteShades.map((shade) {
                                final isFiltered = _activeColorFilterKey == shade.key;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Tooltip(
                                    message: isFiltered
                                        ? 'Show all categories'
                                        : 'Filter: ${shade.label}',
                                    child: GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          _activeColorFilterKey =
                                              isFiltered ? null : shade.key;
                                        });
                                      },
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 180),
                                        curve: Curves.easeOutBack,
                                        width: isFiltered ? 18 : 13,
                                        height: isFiltered ? 18 : 13,
                                        decoration: BoxDecoration(
                                          color: shade.swatch,
                                          shape: BoxShape.circle,
                                          border: isFiltered
                                              ? Border.all(color: textPrimary, width: 2)
                                              : null,
                                          boxShadow: isFiltered
                                              ? [
                                                  BoxShadow(
                                                    color: shade.swatch.withValues(alpha: 0.45),
                                                    blurRadius: 6,
                                                  ),
                                                ]
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          const Spacer(),
                          // Tasks visibility toggle chip
                          InkWell(
                            onTap: () => setState(() => _showTasks = !_showTasks),
                            borderRadius: BorderRadius.circular(9),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                              decoration: BoxDecoration(
                                color: _showTasks
                                    ? activePrimary.withValues(alpha: 0.14)
                                    : bgSunken,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: _showTasks
                                      ? activePrimary.withValues(alpha: 0.45)
                                      : borderClr,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _showTasks
                                        ? Icons.check_circle_rounded
                                        : Icons.check_circle_outline_rounded,
                                    size: 14,
                                    color: _showTasks ? activePrimary : textSecondary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    weekTaskCount > 0 ? 'Tasks ($weekTaskCount)' : 'Tasks',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _showTasks ? FontWeight.w700 : FontWeight.w500,
                                      color: _showTasks ? activePrimary : textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Animated Day / Week Segmented Switcher
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: bgSunken,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderClr),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ModeSegmentButton(
                                  label: 'Day',
                                  selected: mode == _TimetableViewMode.day,
                                  isDark: isDark,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  onTap: () => setState(() => _userSelectedMode = _TimetableViewMode.day),
                                ),
                                _ModeSegmentButton(
                                  label: 'Week',
                                  selected: mode == _TimetableViewMode.week,
                                  isDark: isDark,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                  onTap: () => setState(() => _userSelectedMode = _TimetableViewMode.week),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: () => EditTimetableSlotDialog.show(
                              context,
                              defaultDayOfWeek: _selectedDayOfWeek,
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: activePrimary,
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.symmetric(
                                horizontal: isWide ? 14 : 10,
                                vertical: 9,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: Text(
                              isWide ? 'New Event' : 'Add',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ── 2. Day Strip Selector (Day Mode) ──────────────────────
                    if (mode == _TimetableViewMode.day)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: bgSunken.withValues(alpha: 0.5),
                          border: Border(bottom: BorderSide(color: borderClr)),
                        ),
                        child: Row(
                          children: List.generate(7, (idx) {
                            final dayNum = idx + 1;
                            final date = startOfWeek.add(Duration(days: idx));
                            final isSelected = _selectedDayOfWeek == dayNum;
                            final isToday = _now.weekday == dayNum;
                            final count = slotsByDay[dayNum]?.length ?? 0;

                            return Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() => _selectedDayOfWeek = dayNum),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? activePrimary
                                        : (isToday
                                            ? activePrimary.withValues(alpha: 0.12)
                                            : Colors.transparent),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _shortDayNames[idx],
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.5,
                                          color: isSelected
                                              ? Colors.white.withValues(alpha: 0.9)
                                              : (isToday ? activePrimary : textTertiary),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${date.day}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: isSelected
                                              ? Colors.white
                                              : (isToday ? activePrimary : textPrimary),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        width: count > 0 ? 5 : 0,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isSelected ? Colors.white : activePrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),

                    // ── 3. Animated Calendar Grid ─────────────────────────────
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.015),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey('${mode.name}_${mode == _TimetableViewMode.day ? _selectedDayOfWeek : 0}_$_activeColorFilterKey'),
                          child: LayoutBuilder(
                            builder: (context, gridConstraints) {
                              final minDayColWidth = mode == _TimetableViewMode.week
                                  ? 138.0
                                  : gridConstraints.maxWidth - _timeAxisWidth;
                              final computedColWidth = math.max(
                                minDayColWidth,
                                (gridConstraints.maxWidth - _timeAxisWidth) / visibleDays.length,
                              );
                              final totalGridWidth =
                                  _timeAxisWidth + computedColWidth * visibleDays.length;
                              final needsHorizontalScroll =
                                  totalGridWidth > gridConstraints.maxWidth + 1;

                              Widget calendarContent = SizedBox(
                                width: totalGridWidth,
                                child: Column(
                                  children: [
                                    // Sticky Stacked Day Headers (Week Mode)
                                    if (mode == _TimetableViewMode.week)
                                      Container(
                                        height: 64,
                                        decoration: BoxDecoration(
                                          color: bgSurface,
                                          border: Border(bottom: BorderSide(color: borderClr)),
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: _timeAxisWidth,
                                              child: Center(
                                                child: Text(
                                                  'GMT',
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 0.6,
                                                    color: textTertiary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            ...visibleDays.map((dayNum) {
                                              final date = startOfWeek.add(Duration(days: dayNum - 1));
                                              final isToday = _now.weekday == dayNum;

                                              return DragTarget<TimetableSlotEntity>(
                                                onWillAcceptWithDetails: (d) =>
                                                    d.data.dayOfWeek != dayNum,
                                                onAcceptWithDetails: (d) =>
                                                    _moveSlotToDay(d.data, dayNum),
                                                builder: (context, candidate, _) {
                                                  final isDropHover = candidate.isNotEmpty;
                                                  return AnimatedContainer(
                                                    duration: const Duration(milliseconds: 160),
                                                    width: computedColWidth,
                                                    decoration: BoxDecoration(
                                                      color: isDropHover
                                                          ? activePrimary.withValues(alpha: 0.16)
                                                          : Colors.transparent,
                                                      border: Border(
                                                        left: BorderSide(
                                                          color: borderClr.withValues(alpha: 0.5),
                                                        ),
                                                      ),
                                                    ),
                                                    child: Column(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Text(
                                                          _shortDayNames[dayNum - 1],
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight: FontWeight.w700,
                                                            letterSpacing: 0.7,
                                                            color: isToday
                                                                ? activePrimary
                                                                : textTertiary,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 4),
                                                        AnimatedContainer(
                                                          duration: const Duration(milliseconds: 200),
                                                          width: 30,
                                                          height: 30,
                                                          decoration: BoxDecoration(
                                                            color: isToday
                                                                ? activePrimary
                                                                : Colors.transparent,
                                                            shape: BoxShape.circle,
                                                          ),
                                                          alignment: Alignment.center,
                                                          child: Text(
                                                            '${date.day}',
                                                            style: TextStyle(
                                                              fontSize: 15,
                                                              fontWeight: isToday
                                                                  ? FontWeight.w800
                                                                  : FontWeight.w600,
                                                              color: isToday
                                                                  ? Colors.white
                                                                  : textPrimary,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                },
                                              );
                                            }),
                                          ],
                                        ),
                                      ),

                                    // All-Day Tasks Row (when tasks are visible and any day has date-only tasks)
                                    if (_showTasks &&
                                        visibleDays.any(
                                          (d) => (allDayTasksByDay[d]?.isNotEmpty ?? false),
                                        ))
                                      Container(
                                        decoration: BoxDecoration(
                                          color: bgSunken.withValues(alpha: isDark ? 0.35 : 0.45),
                                          border: Border(bottom: BorderSide(color: borderClr)),
                                        ),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            SizedBox(
                                              width: _timeAxisWidth,
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(
                                                  vertical: 8,
                                                  horizontal: 6,
                                                ),
                                                child: Text(
                                                  'TASKS',
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 0.5,
                                                    color: textTertiary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            ...visibleDays.map((dayNum) {
                                              final dayAllDayTasks =
                                                  allDayTasksByDay[dayNum] ?? const <TaskEntity>[];
                                              return Container(
                                                width: computedColWidth,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 5,
                                                ),
                                                decoration: BoxDecoration(
                                                  border: Border(
                                                    left: BorderSide(
                                                      color: borderClr.withValues(alpha: 0.5),
                                                    ),
                                                  ),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                                  children: dayAllDayTasks.map((task) {
                                                    return Padding(
                                                      padding: const EdgeInsets.only(bottom: 4),
                                                      child: _AllDayTaskChip(
                                                        key: ValueKey('allday_task_${task.id}'),
                                                        task: task,
                                                        isDark: isDark,
                                                        onToggleDone: () => _toggleTaskDone(task),
                                                        onOpen: () => context.push('/task/${task.id}'),
                                                        onDelete: () => _deleteTask(task),
                                                      ),
                                                    );
                                                  }).toList(),
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ),

                                    // Scrollable 24-Hour Time Grid
                                    Expanded(
                                      child: SingleChildScrollView(
                                        controller: _verticalController,
                                        child: SizedBox(
                                          height: (_endHour - _startHour) * _hourHeight,
                                          child: Stack(
                                            children: [
                                              Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  // Left Hour Axis
                                                  SizedBox(
                                                    width: _timeAxisWidth,
                                                    child: Stack(
                                                      children: List.generate(
                                                        _endHour - _startHour,
                                                        (i) {
                                                          final hour = _startHour + i;
                                                          return Positioned(
                                                            top: i * _hourHeight - 7,
                                                            left: 0,
                                                            right: 10,
                                                            child: hour == 0
                                                                ? const SizedBox.shrink()
                                                                : Text(
                                                                    _formatHourLabel(hour),
                                                                    textAlign: TextAlign.right,
                                                                    style: TextStyle(
                                                                      fontSize: 10.5,
                                                                      fontWeight: FontWeight.w500,
                                                                      color: textTertiary,
                                                                    ),
                                                                  ),
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ),

                                                  // Day Columns
                                                  ...visibleDays.map((dayNum) {
                                                    final isToday = _now.weekday == dayNum;
                                                    final positionedSlots = _layoutDaySlots(
                                                      slotsByDay[dayNum] ?? const [],
                                                    );

                                                    return DragTarget<TimetableSlotEntity>(
                                                      onWillAcceptWithDetails: (d) =>
                                                          d.data.dayOfWeek != dayNum,
                                                      onAcceptWithDetails: (d) =>
                                                          _moveSlotToDay(d.data, dayNum),
                                                      builder: (context, candidate, _) {
                                                        final isDropHover = candidate.isNotEmpty;
                                                        return AnimatedContainer(
                                                          duration: const Duration(milliseconds: 160),
                                                          width: computedColWidth,
                                                          decoration: BoxDecoration(
                                                            color: isDropHover
                                                                ? activePrimary.withValues(alpha: 0.08)
                                                                : (isToday
                                                                    ? activePrimary.withValues(
                                                                        alpha: isDark ? 0.045 : 0.028,
                                                                      )
                                                                    : Colors.transparent),
                                                            border: Border(
                                                              left: BorderSide(
                                                                color: borderClr.withValues(alpha: 0.5),
                                                              ),
                                                            ),
                                                          ),
                                                          child: Stack(
                                                            children: [
                                                              // Interactive Hour Cells with half-hour line + hover ghost
                                                              Column(
                                                                children: List.generate(
                                                                  _endHour - _startHour,
                                                                  (i) {
                                                                    final hour = _startHour + i;
                                                                    return _InteractiveHourCell(
                                                                      height: _hourHeight,
                                                                      hourLabel: _formatHourLabel(hour),
                                                                      borderColor: borderClr,
                                                                      accentColor: activePrimary,
                                                                      onTap: () =>
                                                                          EditTimetableSlotDialog.show(
                                                                        context,
                                                                        defaultDayOfWeek: dayNum,
                                                                        defaultStartTime: TimeOfDay(
                                                                          hour: hour,
                                                                          minute: 0,
                                                                        ),
                                                                      ),
                                                                    );
                                                                  },
                                                                ),
                                                              ),

                                                              // Positioned Event Blocks
                                                              ...positionedSlots.map((item) {
                                                                final top =
                                                                    (item.startMinutes / 60.0) *
                                                                            _hourHeight +
                                                                        2;
                                                                final durationMin = math.max(
                                                                  30,
                                                                  item.endMinutes - item.startMinutes,
                                                                );
                                                                final height = math.max(
                                                                  44.0,
                                                                  (durationMin / 60.0) * _hourHeight -
                                                                      4,
                                                                );
                                                                final colW =
                                                                    (computedColWidth - 10) /
                                                                        item.totalColumns;
                                                                final left =
                                                                    5.0 + item.columnIndex * colW;

                                                                final shade =
                                                                    ScheduleShadePalette.resolve(
                                                                  item.slot.colorTag,
                                                                  isDark: isDark,
                                                                  fallbackSeed: item.slot.id,
                                                                );

                                                                return Positioned(
                                                                  key: ValueKey('slot_${item.slot.id}'),
                                                                  top: top,
                                                                  left: left,
                                                                  width: colW - 2,
                                                                  height: height,
                                                                  child: _CalendarEventBlock(
                                                                    slot: item.slot,
                                                                    shade: shade,
                                                                    timeLabel: _formatCompactRange(
                                                                      item.slot.startTime,
                                                                      item.slot.endTime,
                                                                    ),
                                                                    isCompact: height < 58,
                                                                    onTap: () =>
                                                                        EditTimetableSlotDialog.show(
                                                                      context,
                                                                      slot: item.slot,
                                                                    ),
                                                                    onDelete: () =>
                                                                        _deleteSlot(item.slot),
                                                                  ),
                                                                );
                                                              }),

                                                              // Positioned Timed Tasks on this day
                                                              if (_showTasks)
                                                                ...(timedTasksByDay[dayNum] ??
                                                                        const <TaskEntity>[])
                                                                    .map((task) {
                                                                  final dt =
                                                                      task.scheduledDate ??
                                                                          task.dueDate!;
                                                                  final startMin =
                                                                      dt.hour * 60 + dt.minute;
                                                                  final top =
                                                                      (startMin / 60.0) *
                                                                              _hourHeight +
                                                                          2;
                                                                  final timeStr = _formatShortTime(
                                                                    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
                                                                  );

                                                                  return Positioned(
                                                                    key: ValueKey(
                                                                        'timed_task_${task.id}'),
                                                                    top: top,
                                                                    left: 5.0,
                                                                    width: computedColWidth - 10,
                                                                    height: 50,
                                                                    child: _CalendarTaskBlock(
                                                                      task: task,
                                                                      timeLabel: timeStr,
                                                                      isDark: isDark,
                                                                      onToggleDone: () =>
                                                                          _toggleTaskDone(task),
                                                                      onOpen: () => context
                                                                          .push('/task/${task.id}'),
                                                                      onDelete: () =>
                                                                          _deleteTask(task),
                                                                    ),
                                                                  );
                                                                }),

                                                              // Live Pulsing Current-Time Line on Today's Column
                                                              if (isToday)
                                                                Positioned(
                                                                  top: ((_now.hour * 60 +
                                                                                  _now.minute) /
                                                                              60.0) *
                                                                          _hourHeight -
                                                                      6,
                                                                  left: -1,
                                                                  right: 0,
                                                                  child: IgnorePointer(
                                                                    child: AnimatedBuilder(
                                                                      animation: _pulseController,
                                                                      builder: (context, _) {
                                                                        final glow =
                                                                            _pulseController.value;
                                                                        return Row(
                                                                          children: [
                                                                            Container(
                                                                              width: 12,
                                                                              height: 12,
                                                                              alignment:
                                                                                  Alignment.center,
                                                                              decoration:
                                                                                  BoxDecoration(
                                                                                shape:
                                                                                    BoxShape.circle,
                                                                                color: activePrimary
                                                                                    .withValues(
                                                                                  alpha: 0.14 +
                                                                                      0.22 * glow,
                                                                                ),
                                                                              ),
                                                                              child: Container(
                                                                                width: 7,
                                                                                height: 7,
                                                                                decoration:
                                                                                    BoxDecoration(
                                                                                  color:
                                                                                      activePrimary,
                                                                                  shape: BoxShape
                                                                                      .circle,
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            Expanded(
                                                                              child: Container(
                                                                                height: 1.8,
                                                                                color:
                                                                                    activePrimary,
                                                                              ),
                                                                            ),
                                                                          ],
                                                                        );
                                                                      },
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        );
                                                      },
                                                    );
                                                  }),
                                                ],
                                              ),

                                              // Floating Live Time Badge on Axis
                                              if (visibleDays.contains(_now.weekday))
                                                Positioned(
                                                  top: ((_now.hour * 60 + _now.minute) / 60.0) *
                                                          _hourHeight -
                                                      10,
                                                  left: 4,
                                                  width: _timeAxisWidth - 8,
                                                  child: IgnorePointer(
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(
                                                        horizontal: 4,
                                                        vertical: 2.5,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: activePrimary,
                                                        borderRadius: BorderRadius.circular(6),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: activePrimary.withValues(
                                                              alpha: 0.35,
                                                            ),
                                                            blurRadius: 6,
                                                            offset: const Offset(0, 2),
                                                          ),
                                                        ],
                                                      ),
                                                      alignment: Alignment.center,
                                                      child: Text(
                                                        _formatShortTime(
                                                          '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 9,
                                                          fontWeight: FontWeight.w700,
                                                          color: Colors.white,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );

                              if (needsHorizontalScroll) {
                                return SingleChildScrollView(
                                  controller: _horizontalController,
                                  scrollDirection: Axis.horizontal,
                                  child: calendarContent,
                                );
                              }
                              return calendarContent;
                            },
                          ),
                        ),
                      ),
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
}

class _PositionedSlot {
  final TimetableSlotEntity slot;
  final int startMinutes;
  final int endMinutes;
  final int columnIndex;
  final int totalColumns;

  const _PositionedSlot({
    required this.slot,
    required this.startMinutes,
    required this.endMinutes,
    required this.columnIndex,
    required this.totalColumns,
  });
}

class _ToolbarPillButton extends StatelessWidget {
  final String label;
  final Color bgColor;
  final Color borderColor;
  final Color textColor;
  final VoidCallback onTap;

  const _ToolbarPillButton({
    required this.label,
    required this.bgColor,
    required this.borderColor,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

class _ModeSegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isDark;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  const _ModeSegmentButton({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? EpicordiaColors.surfaceCardDark : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? textPrimary : textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Interactive hour slot with crisp hour line, subtle half-hour guide, and a
/// smooth ghost `+` hover cue on desktop/tablet pointers.
class _InteractiveHourCell extends StatefulWidget {
  final double height;
  final String hourLabel;
  final Color borderColor;
  final Color accentColor;
  final VoidCallback onTap;

  const _InteractiveHourCell({
    required this.height,
    required this.hourLabel,
    required this.borderColor,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_InteractiveHourCell> createState() => _InteractiveHourCellState();
}

class _InteractiveHourCellState extends State<_InteractiveHourCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: widget.borderColor.withValues(alpha: 0.55)),
            ),
          ),
          child: Stack(
            children: [
              // Subtle :30 half-hour hairline guide
              Positioned(
                top: widget.height / 2,
                left: 0,
                right: 0,
                child: Container(
                  height: 0.7,
                  color: widget.borderColor.withValues(alpha: 0.22),
                ),
              ),
              // Subtle hover cue
              AnimatedOpacity(
                opacity: _hovered ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 140),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: widget.accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: widget.accentColor.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, size: 12, color: widget.accentColor),
                          const SizedBox(width: 2),
                          Text(
                            widget.hourLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: widget.accentColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modern left-accent translucent calendar event card with spring hover lift,
/// tactile press animation, and smooth drag-to-reschedule feedback.
class _CalendarEventBlock extends StatefulWidget {
  final TimetableSlotEntity slot;
  final ScheduleShade shade;
  final String timeLabel;
  final bool isCompact;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _CalendarEventBlock({
    required this.slot,
    required this.shade,
    required this.timeLabel,
    required this.isCompact,
    required this.onTap,
    required this.onDelete,
  });

  @override
  State<_CalendarEventBlock> createState() => _CalendarEventBlockState();
}

class _CalendarEventBlockState extends State<_CalendarEventBlock> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final shade = widget.shade;
    final scale = _isPressed ? 0.98 : (_isHovered ? 1.015 : 1.0);

    final cardContent = AnimatedScale(
      scale: scale,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: _isHovered ? shade.hoverBg : shade.bodyBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _isHovered ? shade.accentBar.withValues(alpha: 0.70) : shade.borderColor,
            width: _isHovered ? 1.2 : 1.0,
          ),
          boxShadow: _isHovered
              ? [
                  BoxShadow(
                    color: shade.accentBar.withValues(alpha: 0.22),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Crisp 3.5px solid left accent bar
            Container(
              width: 3.5,
              color: shade.accentBar,
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  8,
                  widget.isCompact ? 4 : 6,
                  6,
                  widget.isCompact ? 3 : 6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            widget.slot.title,
                            maxLines: widget.isCompact ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: shade.titleColor,
                              height: 1.2,
                            ),
                          ),
                        ),
                        AnimatedOpacity(
                          opacity: _isHovered ? 1.0 : 0.45,
                          duration: const Duration(milliseconds: 140),
                          child: PopupMenuButton<String>(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            iconSize: 14,
                            tooltip: 'Event options',
                            icon: Icon(
                              Icons.more_horiz,
                              size: 14,
                              color: shade.subtitleColor,
                            ),
                            onSelected: (val) {
                              if (val == 'edit') {
                                widget.onTap();
                              } else if (val == 'delete') {
                                widget.onDelete();
                              }
                            },
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(Icons.edit_outlined, size: 15),
                                    SizedBox(width: 8),
                                    Text('Edit', style: TextStyle(fontSize: 13)),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.delete_outline,
                                      size: 15,
                                      color: EpicordiaColors.errorLight,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Delete',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: EpicordiaColors.errorLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.timeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: shade.subtitleColor,
                      ),
                    ),
                    if (!widget.isCompact &&
                        widget.slot.location != null &&
                        widget.slot.location!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 11,
                            color: shade.subtitleColor,
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              widget.slot.location!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: shade.subtitleColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return LongPressDraggable<TimetableSlotEntity>(
      data: widget.slot,
      delay: const Duration(milliseconds: 200),
      hapticFeedbackOnStart: true,
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 156,
          height: 62,
          child: Opacity(opacity: 0.94, child: cardContent),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.30, child: cardContent),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() {
          _isHovered = false;
          _isPressed = false;
        }),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          onTap: widget.onTap,
          child: cardContent,
        ),
      ),
    );
  }
}

Color _taskPriorityAccent(int priority, bool isDark) {
  if (priority >= 2) {
    return isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48); // High: Rose
  }
  if (priority == 1) {
    return isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706); // Medium: Amber
  }
  return isDark ? const Color(0xFF34D399) : const Color(0xFF059669); // Normal: Emerald
}

/// Compact all-day task pill rendered in the top Tasks strip of the calendar.
class _AllDayTaskChip extends StatefulWidget {
  final TaskEntity task;
  final bool isDark;
  final VoidCallback onToggleDone;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _AllDayTaskChip({
    super.key,
    required this.task,
    required this.isDark,
    required this.onToggleDone,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  State<_AllDayTaskChip> createState() => _AllDayTaskChipState();
}

class _AllDayTaskChipState extends State<_AllDayTaskChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDone = widget.task.status.toLowerCase() == 'done';
    final accent = _taskPriorityAccent(widget.task.priority, widget.isDark);
    final textPrimary =
        widget.isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final bg = widget.isDark
        ? Color.lerp(EpicordiaColors.surfaceCardDark, accent, _hovered ? 0.22 : 0.14)!
        : Color.lerp(Colors.white, accent, _hovered ? 0.18 : 0.10)!;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: accent.withValues(alpha: _hovered ? 0.65 : 0.30),
            ),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: widget.onToggleDone,
                child: Icon(
                  isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  size: 14,
                  color: accent,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  widget.task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDone ? textPrimary.withValues(alpha: 0.5) : textPrimary,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (_hovered)
                GestureDetector(
                  onTap: widget.onDelete,
                  child: Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: textPrimary.withValues(alpha: 0.6),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Timed task card rendered directly on the hourly calendar grid with an
/// interactive checkbox, priority accent, and tap-to-open task details.
class _CalendarTaskBlock extends StatefulWidget {
  final TaskEntity task;
  final String timeLabel;
  final bool isDark;
  final VoidCallback onToggleDone;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  const _CalendarTaskBlock({
    required this.task,
    required this.timeLabel,
    required this.isDark,
    required this.onToggleDone,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  State<_CalendarTaskBlock> createState() => _CalendarTaskBlockState();
}

class _CalendarTaskBlockState extends State<_CalendarTaskBlock> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDone = widget.task.status.toLowerCase() == 'done';
    final accent = _taskPriorityAccent(widget.task.priority, widget.isDark);
    final textPrimary =
        widget.isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary =
        widget.isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final bg = widget.isDark
        ? Color.lerp(EpicordiaColors.surfaceCardDark, accent, _hovered ? 0.24 : 0.15)!
        : Color.lerp(Colors.white, accent, _hovered ? 0.18 : 0.10)!;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onOpen,
        child: AnimatedScale(
          scale: _hovered ? 1.015 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: accent.withValues(alpha: _hovered ? 0.75 : 0.40),
                width: _hovered ? 1.3 : 1.0,
              ),
              boxShadow: _hovered
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                GestureDetector(
                  onTap: widget.onToggleDone,
                  child: Icon(
                    isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDone ? textPrimary.withValues(alpha: 0.5) : textPrimary,
                          decoration: isDone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      Text(
                        'Task • ${widget.timeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  iconSize: 14,
                  icon: Icon(
                    Icons.more_horiz,
                    size: 14,
                    color: textSecondary.withValues(alpha: _hovered ? 0.9 : 0.5),
                  ),
                  onSelected: (val) {
                    if (val == 'open') {
                      widget.onOpen();
                    } else if (val == 'toggle') {
                      widget.onToggleDone();
                    } else if (val == 'delete') {
                      widget.onDelete();
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'open',
                      child: Text('Open Task', style: TextStyle(fontSize: 13)),
                    ),
                    PopupMenuItem(
                      value: 'toggle',
                      child: Text(
                        isDone ? 'Mark Incomplete' : 'Mark Complete',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Delete Task',
                        style: TextStyle(fontSize: 13, color: EpicordiaColors.errorLight),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
