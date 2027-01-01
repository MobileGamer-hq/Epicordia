import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the list of available note tags (default + user-created custom tags).
class NoteTagsNotifier extends Notifier<List<String>> {
  static const _storageKey = 'epicordia_custom_note_tags';
  static const List<String> defaultTags = [
    'Journal',
    'Idea',
    'Task',
    'Personal',
    'Work',
  ];

  @override
  List<String> build() {
    _loadFromPrefs();
    return List<String>.from(defaultTags);
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = List<String>.from(jsonDecode(raw) as List);
        final merged = <String>[...defaultTags];
        for (final tag in decoded) {
          final clean = tag.trim();
          if (clean.isNotEmpty &&
              !merged.any((t) => t.toLowerCase() == clean.toLowerCase())) {
            merged.add(clean);
          }
        }
        state = merged;
      } catch (_) {}
    }
  }

  Future<void> _saveToPrefs(List<String> tags) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(tags));
  }

  Future<String?> addTag(String rawTag) async {
    final clean = rawTag.trim().replaceAll(',', '');
    if (clean.isEmpty) return null;
    final existing = state.where((t) => t.toLowerCase() == clean.toLowerCase()).firstOrNull;
    if (existing != null) return existing;

    final updated = [...state, clean];
    state = updated;
    await _saveToPrefs(updated);
    return clean;
  }

  Future<void> removeCustomTag(String tag) async {
    if (defaultTags.contains(tag)) return;
    final updated = state.where((t) => t != tag).toList();
    state = updated;
    await _saveToPrefs(updated);
  }
}

final noteTagsProvider =
    NotifierProvider<NoteTagsNotifier, List<String>>(NoteTagsNotifier.new);
