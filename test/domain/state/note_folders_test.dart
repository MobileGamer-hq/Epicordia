import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:epicordia/domain/state/note_folders_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NoteFoldersNotifier Tests', () {
    late ProviderContainer container;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('initializes with default folders', () {
      final state = container.read(noteFoldersProvider);
      expect(state.customFolders.contains('Personal'), true);
      expect(state.customFolders.contains('Work'), true);
      expect(state.customFolders.contains('Work/Projects'), true);
    });

    test('createFolder creates nested subfolder path and ensures parents exist', () async {
      final notifier = container.read(noteFoldersProvider.notifier);
      final fullPath = await notifier.createFolder('Mobile', parentPath: 'Work/Projects');

      expect(fullPath, 'Work/Projects/Mobile');
      final state = container.read(noteFoldersProvider);
      expect(state.customFolders.contains('Work/Projects/Mobile'), true);
      expect(state.expandedFolders.contains('Work/Projects'), true);
      expect(state.expandedFolders.contains('Work/Projects/Mobile'), true);
    });

    test('toggleFolder, collapseAll, and expandAll operate properly', () {
      final notifier = container.read(noteFoldersProvider.notifier);
      expect(container.read(noteFoldersProvider).expandedFolders.contains('Work'), true);

      notifier.toggleFolder('Work');
      expect(container.read(noteFoldersProvider).expandedFolders.contains('Work'), false);

      notifier.collapseAll();
      expect(container.read(noteFoldersProvider).expandedFolders.isEmpty, true);

      notifier.expandAll(['Work', 'Personal']);
      expect(container.read(noteFoldersProvider).expandedFolders.length, 2);
    });

    test('moveFolder prevents moving a folder into itself or its own descendant', () async {
      final notifier = container.read(noteFoldersProvider.notifier);
      expect(await notifier.moveFolder('Work', 'Work'), false);
      expect(await notifier.moveFolder('Work', 'Work/Projects'), false);
    });
  });
}
