import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:epicordia/core/theme.dart';
import 'package:epicordia/data/database/database.dart';
import 'package:epicordia/data/providers.dart';
import 'package:epicordia/domain/models/daily_todo_model.dart';
import 'package:epicordia/domain/models/task_subitem.dart';
import 'package:epicordia/presentation/notifiers/daily_todo_provider.dart';
import 'package:epicordia/presentation/widgets/today_todo_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('DailyTodoItem & date key', () {
    test('encodes and decodes list roundtrip', () {
      final now = DateTime(2026, 12, 24, 9, 30);
      final items = [
        DailyTodoItem(id: '1', linkedTaskId: 'task-a', createdAt: now),
        DailyTodoItem(
          id: '2',
          customTitle: 'Read 10 pages',
          isCustomDone: true,
          createdAt: now,
        ),
      ];

      final decoded = DailyTodoItem.decodeList(DailyTodoItem.encodeList(items));
      expect(decoded.length, 2);
      expect(decoded[0].isLinkedTask, isTrue);
      expect(decoded[0].linkedTaskId, 'task-a');
      expect(decoded[1].isLinkedTask, isFalse);
      expect(decoded[1].customTitle, 'Read 10 pages');
      expect(decoded[1].isCustomDone, isTrue);
    });

    test('dailyTodoDateKey pads month and day', () {
      expect(dailyTodoDateKey(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });

  group('DailyTodoNotifier', () {
    test('prompts on fresh day, commits plan, increments streak, and deduplicates links', () async {
      final yesterdayKey = dailyTodoDateKey(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      SharedPreferences.setMockInitialValues({
        'daily_todo_last_committed_date': yesterdayKey,
        'daily_todo_planning_streak': 2,
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Allow async _load to complete
      await container.read(dailyTodoProvider.notifier).refreshForToday();
      var state = container.read(dailyTodoProvider);
      expect(state.hasLoaded, isTrue);
      expect(state.shouldPromptToday, isTrue);
      expect(state.planningStreak, 2);

      // Commit today's plan
      await container.read(dailyTodoProvider.notifier).commitPlan([
        DailyTodoItem(
          id: 'c1',
          customTitle: 'Deep work block',
          createdAt: DateTime.now(),
        ),
      ]);
      state = container.read(dailyTodoProvider);
      expect(state.hasCommittedToday, isTrue);
      expect(state.shouldPromptToday, isFalse);
      expect(state.planningStreak, 3);

      // Connect multiple tasks with duplicates ignored
      await container.read(dailyTodoProvider.notifier).connectTasks([
        'task-1',
        'task-2',
        'task-1',
      ]);
      state = container.read(dailyTodoProvider);
      expect(state.items.length, 3);
      expect(state.items[1].linkedTaskId, 'task-1');
      expect(state.items[2].linkedTaskId, 'task-2');

      // Toggle custom item
      await container.read(dailyTodoProvider.notifier).toggleCustomItem('c1');
      expect(container.read(dailyTodoProvider).items.first.isCustomDone, isTrue);

      // Remove item
      await container.read(dailyTodoProvider.notifier).removeItem('c1');
      expect(container.read(dailyTodoProvider).items.length, 2);
    });

    test('dismissing prompt hides automatic prompt for today', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(dailyTodoProvider.notifier).refreshForToday();
      expect(container.read(dailyTodoProvider).shouldPromptToday, isTrue);

      await container.read(dailyTodoProvider.notifier).dismissPromptForToday();
      expect(container.read(dailyTodoProvider).shouldPromptToday, isFalse);
    });
  });

  group('TodayTodoSection widget', () {
    testWidgets('shows linked task with expandable subtasks and custom item', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final testDb = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await testDb.close();
      });

      final encodedNotes = TaskSubitem.encodeNotes(
        userNotes: 'Finish draft',
        subitems: const [
          TaskSubitem(id: 's1', title: 'Write outline', isDone: true),
          TaskSubitem(id: 's2', title: 'Add examples', isDone: false),
        ],
      );

      await testDb.taskDao.insertTask(
        TasksCompanion.insert(
          id: 'task-42',
          title: 'Ship habit feature',
          notes: drift.Value(encodedNotes),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(testDb),
        ],
      );
      addTearDown(container.dispose);

      await container.read(dailyTodoProvider.notifier).refreshForToday();
      await container.read(dailyTodoProvider.notifier).commitPlan([
        DailyTodoItem(
          id: 'item-1',
          linkedTaskId: 'task-42',
          createdAt: DateTime.now(),
        ),
        DailyTodoItem(
          id: 'item-2',
          customTitle: 'Drink water',
          createdAt: DateTime.now(),
        ),
      ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: EpicordiaTheme.lightTheme(AppPrimaryColor.blue),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: TodayTodoSection(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Today's Todo"), findsOneWidget);
      expect(find.text('Ship habit feature'), findsOneWidget);
      expect(find.text('Drink water'), findsOneWidget);
      expect(find.text('1/2 subtasks'), findsOneWidget);
      expect(find.text('0/2'), findsOneWidget);

      // Expand inline subtasks
      await tester.tap(find.text('1/2 subtasks'));
      await tester.pumpAndSettle();

      expect(find.text('Write outline'), findsOneWidget);
      expect(find.text('Add examples'), findsOneWidget);

      // Tear down cleanly to drain Drift stream timers
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pumpAndSettle();
    });
  });
}
