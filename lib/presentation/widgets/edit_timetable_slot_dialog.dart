import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' as drift;
import '../../data/database/database.dart';
import '../../data/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/schedule_shade_palette.dart';
import '../../domain/services/notification_service.dart';

class EditTimetableSlotDialog extends ConsumerStatefulWidget {
  final TimetableSlotEntity? slot;
  final int? defaultDayOfWeek;
  final TimeOfDay? defaultStartTime;

  const EditTimetableSlotDialog({
    super.key,
    this.slot,
    this.defaultDayOfWeek,
    this.defaultStartTime,
  });

  static Future<void> show(
    BuildContext context, {
    TimetableSlotEntity? slot,
    int? defaultDayOfWeek,
    TimeOfDay? defaultStartTime,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditTimetableSlotDialog(
        slot: slot,
        defaultDayOfWeek: defaultDayOfWeek,
        defaultStartTime: defaultStartTime,
      ),
    );
  }

  @override
  ConsumerState<EditTimetableSlotDialog> createState() => _EditTimetableSlotDialogState();
}

class _EditTimetableSlotDialogState extends ConsumerState<EditTimetableSlotDialog> {
  final _titleController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();
  final _notificationService = NotificationService();

  late Set<int> _selectedDays;
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 10, minute: 0);
  String? _selectedColorTag;

  @override
  void initState() {
    super.initState();
    if (widget.slot != null) {
      _titleController.text = widget.slot!.title;
      _locationController.text = widget.slot!.location ?? '';
      _notesController.text = widget.slot!.notes ?? '';
      _selectedDays = {widget.slot!.dayOfWeek};
      _selectedColorTag = widget.slot!.colorTag;
      _startTime = _parseTimeOfDay(widget.slot!.startTime);
      _endTime = _parseTimeOfDay(widget.slot!.endTime);
    } else {
      _selectedDays = {widget.defaultDayOfWeek ?? 1};
      _selectedColorTag = ScheduleShadePalette.shadeKeys[2];
      if (widget.defaultStartTime != null) {
        _startTime = widget.defaultStartTime!;
        final endHour = (_startTime.hour + 1).clamp(0, 23);
        _endTime = TimeOfDay(hour: endHour, minute: _startTime.minute);
      }
    }
  }

  TimeOfDay _parseTimeOfDay(String timeStr) {
    try {
      final parts = timeStr.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    } catch (_) {
      return const TimeOfDay(hour: 9, minute: 0);
    }
  }

  String _formatTimeOfDay(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _selectedDays.isEmpty) return;

    final dao = ref.read(timetableDaoProvider);
    final startTimeStr = _formatTimeOfDay(_startTime);
    final endTimeStr = _formatTimeOfDay(_endTime);
    final locText = _locationController.text.trim().isEmpty ? null : _locationController.text.trim();
    final notesText = _notesController.text.trim().isEmpty ? null : _notesController.text.trim();

    if (widget.slot != null) {
      final primaryDay = _selectedDays.first;
      await dao.updateSlot(
        widget.slot!.copyWith(
          title: title,
          location: drift.Value(locText),
          dayOfWeek: primaryDay,
          startTime: startTimeStr,
          endTime: endTimeStr,
          colorTag: drift.Value(_selectedColorTag),
          notes: drift.Value(notesText),
        ),
      );
      await _notificationService.scheduleTimetableSlotNotification(
        slotId: widget.slot!.id,
        title: title,
        dayOfWeek: primaryDay,
        startTime: startTimeStr,
        location: locText,
      );

      final otherDays = _selectedDays.where((d) => d != primaryDay);
      for (final dayNum in otherDays) {
        final slotId = const Uuid().v4();
        await dao.insertSlot(
          TimetableSlotsCompanion.insert(
            id: slotId,
            title: title,
            dayOfWeek: dayNum,
            startTime: startTimeStr,
            endTime: endTimeStr,
            location: drift.Value(locText),
            colorTag: drift.Value(_selectedColorTag),
            notes: drift.Value(notesText),
          ),
        );
        await _notificationService.scheduleTimetableSlotNotification(
          slotId: slotId,
          title: title,
          dayOfWeek: dayNum,
          startTime: startTimeStr,
          location: locText,
        );
      }
    } else {
      for (final dayNum in _selectedDays) {
        final slotId = const Uuid().v4();
        await dao.insertSlot(
          TimetableSlotsCompanion.insert(
            id: slotId,
            title: title,
            dayOfWeek: dayNum,
            startTime: startTimeStr,
            endTime: endTimeStr,
            location: drift.Value(locText),
            colorTag: drift.Value(_selectedColorTag),
            notes: drift.Value(notesText),
          ),
        );
        await _notificationService.scheduleTimetableSlotNotification(
          slotId: slotId,
          title: title,
          dayOfWeek: dayNum,
          startTime: startTimeStr,
          location: locText,
        );
      }
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    if (widget.slot != null) {
      await ref.read(timetableDaoProvider).deleteSlot(widget.slot!.id);
      await _notificationService.cancelTimetableSlotNotification(
        widget.slot!.id,
        title: widget.slot!.title,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark ? EpicordiaColors.surfaceCardDark : EpicordiaColors.surfaceCardLight;
    final textPrimary = isDark ? EpicordiaColors.textPrimaryDark : EpicordiaColors.textPrimaryLight;
    final textSecondary = isDark ? EpicordiaColors.textSecondaryDark : EpicordiaColors.textSecondaryLight;
    final borderClr = isDark ? EpicordiaColors.borderStrongDark : EpicordiaColors.borderSubtleLight;
    final isEditing = widget.slot != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isEditing ? 'Edit Schedule Event' : 'Add Schedule Event',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textPrimary,
                  ),
                ),
                if (isEditing)
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: isDark ? EpicordiaColors.errorDark : EpicordiaColors.errorLight),
                    onPressed: _delete,
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Title Input
            TextField(
              controller: _titleController,
              style: TextStyle(color: textPrimary),
              decoration: InputDecoration(
                labelText: 'Event Title (e.g. Math 101, Gym)',
                labelStyle: TextStyle(color: textSecondary),
              ),
            ),
            const SizedBox(height: 16),

            // Multi-Day Selector
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Days of Week (Select one or more):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(7, (index) {
                      final dayNum = index + 1;
                      final dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][index];
                      final isSelected = _selectedDays.contains(dayNum);

                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: isSelected,
                          label: Text(
                            dayShort,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              color: isSelected ? Colors.white : textPrimary,
                            ),
                          ),
                          selectedColor: isDark ? EpicordiaColors.blue600 : EpicordiaColors.blue700,
                          backgroundColor: isDark ? const Color(0xFF2B2E34) : const Color(0xFFF3F4F6),
                          showCheckmark: false,
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _selectedDays.add(dayNum);
                              } else {
                                if (_selectedDays.length > 1) {
                                  _selectedDays.remove(dayNum);
                                }
                              }
                            });
                          },
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Start & End Time Pickers
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: textPrimary,
                      side: BorderSide(color: borderClr),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(Icons.access_time, color: textSecondary),
                    label: Text('Start: ${_startTime.format(context)}', style: TextStyle(color: textPrimary, fontSize: 12)),
                    onPressed: () async {
                      final time = await showTimePicker(
                        context: context,
                        initialTime: _startTime,
                      );
                      if (time != null) setState(() => _startTime = time);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      foregroundColor: textPrimary,
                      side: BorderSide(color: borderClr),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(Icons.access_time_filled, color: textSecondary),
                    label: Text('End: ${_endTime.format(context)}', style: TextStyle(color: textPrimary, fontSize: 12)),
                    onPressed: () async {
                      final time = await showTimePicker(
                        context: context,
                        initialTime: _endTime,
                      );
                      if (time != null) setState(() => _endTime = time);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Location Input
            TextField(
              controller: _locationController,
              style: TextStyle(color: textPrimary),
              decoration: InputDecoration(
                labelText: 'Location / Room (Optional)',
                labelStyle: TextStyle(color: textSecondary),
              ),
            ),
            const SizedBox(height: 16),

            // Color Tag Selector (6 curated multi-color categories)
            Text('Event Color', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textSecondary)),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final shades = ScheduleShadePalette.shades(isDark: isDark);
                final resolvedCurrent = ScheduleShadePalette.resolve(
                  _selectedColorTag,
                  isDark: isDark,
                );
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: shades.map((shade) {
                    final isSelected = _selectedColorTag == shade.key ||
                        (_selectedColorTag != null && resolvedCurrent.key == shade.key);
                    return GestureDetector(
                      onTap: () => setState(() => _selectedColorTag = shade.key),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isSelected ? shade.bodyBg : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected ? shade.accentBar : borderClr,
                            width: isSelected ? 1.6 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: shade.swatch,
                                shape: BoxShape.circle,
                              ),
                              child: isSelected
                                  ? const Icon(Icons.check, size: 10, color: Colors.white)
                                  : null,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              shade.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected ? shade.titleColor : textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 16),

            // Notes Input
            TextField(
              controller: _notesController,
              maxLines: 2,
              style: TextStyle(color: textPrimary),
              decoration: InputDecoration(
                labelText: 'Notes (Optional)',
                labelStyle: TextStyle(color: textSecondary),
              ),
            ),
            const SizedBox(height: 24),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textPrimary,
                      side: BorderSide(color: borderClr),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Cancel', style: TextStyle(color: textPrimary)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: EpicordiaColors.blue600,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: _save,
                    child: Text(
                      isEditing ? 'Save' : 'Create',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
