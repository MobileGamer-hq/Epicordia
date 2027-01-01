import 'package:drift/drift.dart';
import '../database/database.dart';
import '../database/schema.dart';

part 'pin_dao.g.dart';

@DriftAccessor(tables: [Pins])
class PinDao extends DatabaseAccessor<AppDatabase> with _$PinDaoMixin {
  PinDao(AppDatabase db) : super(db);

  Stream<List<PinEntity>> watchPinsForBoard(String boardId) {
    return (select(pins)..where((t) => t.boardId.equals(boardId))).watch();
  }

  Stream<List<PinEntity>> watchPinsForFrame(String frameId) {
    return (select(pins)..where((t) => t.parentFrameId.equals(frameId))).watch();
  }

  Stream<List<PinEntity>> watchAllNotes() {
    return (select(pins)
          ..where((t) =>
              t.type.equals('note') | t.type.equals('budget_journal')))
        .watch();
  }

  Future<List<PinEntity>> getAllNotes() {
    return (select(pins)
          ..where((t) =>
              t.type.equals('note') | t.type.equals('budget_journal')))
        .get();
  }

  Stream<List<PinEntity>> watchUnsortedNotes() {
    return (select(pins)
          ..where((t) =>
              t.boardId.isNull() &
              (t.type.equals('note') | t.type.equals('budget_journal'))))
        .watch();
  }

  Future<List<PinEntity>> getUnsortedNotes() {
    return (select(pins)
          ..where((t) =>
              t.boardId.isNull() &
              (t.type.equals('note') | t.type.equals('budget_journal'))))
        .get();
  }

  Future<PinEntity?> getPin(String id) {
    return (select(pins)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<PinEntity?> watchPin(String id) {
    return (select(pins)..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Future<int> insertPin(Insertable<PinEntity> pin) => into(pins).insert(pin);

  Future<int> insertPinOrIgnore(Insertable<PinEntity> pin) =>
      into(pins).insert(pin, mode: InsertMode.insertOrIgnore);

  Future<bool> updatePin(Insertable<PinEntity> pin) {
    return update(pins).replace(pin);
  }

  Future<int> deletePin(String id) {
    return (delete(pins)..where((t) => t.id.equals(id))).go();
  }

  Future<void> updateFolderForPin(String pinId, String? folder) {
    return (update(pins)..where((t) => t.id.equals(pinId))).write(
      PinsCompanion(folder: Value(folder), modifiedAt: Value(DateTime.now())),
    );
  }

  Future<void> renameFolder(String oldFolder, String newFolder) async {
    await (update(pins)..where((t) => t.folder.equals(oldFolder))).write(
      PinsCompanion(folder: Value(newFolder), modifiedAt: Value(DateTime.now())),
    );
    final subfolderPins = await (select(pins)..where((t) => t.folder.like('$oldFolder/%'))).get();
    for (final pin in subfolderPins) {
      if (pin.folder != null && pin.folder!.startsWith('$oldFolder/')) {
        final updated = pin.folder!.replaceFirst('$oldFolder/', '$newFolder/');
        await (update(pins)..where((t) => t.id.equals(pin.id))).write(
          PinsCompanion(folder: Value(updated), modifiedAt: Value(DateTime.now())),
        );
      }
    }
  }

  Future<void> clearFolder(String folderName) async {
    await (update(pins)..where((t) => t.folder.equals(folderName) | t.folder.like('$folderName/%'))).write(
      PinsCompanion(folder: const Value(null), modifiedAt: Value(DateTime.now())),
    );
  }
}
