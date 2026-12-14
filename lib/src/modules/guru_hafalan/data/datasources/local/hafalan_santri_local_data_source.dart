import 'dart:async';
import 'package:hive_flutter/hive_flutter.dart';
import '../../../../master_data/data/datasources/local/master_data_local_datasource.dart';
import '../../../domain/models/hafalan_santri_model.dart';

class HafalanSantriLocalDataSource {
  /// Returns the open box synchronously if available, or `null` when closed.
  Box<HafalanSantriModel>? get _boxOrNull {
    if (Hive.isBoxOpen(MasterDataBoxNames.hafalanSantri)) {
      final box = Hive.box<HafalanSantriModel>(MasterDataBoxNames.hafalanSantri);
      if (box.isOpen) return box;
    }
    return null;
  }

  /// Ensures the hafalan Hive box is open (auto-reopening after
  /// [Hive.deleteFromDisk] on logout/account switch or hot restart).
  Future<Box<HafalanSantriModel>> _openBoxSafely() async {
    const name = MasterDataBoxNames.hafalanSantri;
    if (Hive.isBoxOpen(name)) {
      final box = Hive.box<HafalanSantriModel>(name);
      if (box.isOpen) return box;
    }
    try {
      return await Hive.openBox<HafalanSantriModel>(name);
    } catch (_) {
      try {
        await Hive.deleteBoxFromDisk(name);
      } catch (_) {}
      return await Hive.openBox<HafalanSantriModel>(name);
    }
  }

  /// Put a single record
  Future<void> put(HafalanSantriModel model) async {
    final box = await _openBoxSafely();
    await box.put(model.id, model);
  }

  /// Put multiple records in batch
  Future<void> putAll(List<HafalanSantriModel> list) async {
    if (list.isEmpty) return;
    final box = await _openBoxSafely();
    final map = {for (final item in list) item.id: item};
    await box.putAll(map);
  }

  /// Put only records that are new or meaningfully different from the cached
  /// version in Hive. Ignores server-only `notifiedAt`-only updates when the
  /// cached record is already synced and otherwise identical, preventing
  /// redundant Hive writes and UI watcher cascades.
  /// Returns `true` if at least one record was written.
  Future<bool> putAllIfChanged(List<HafalanSantriModel> list) async {
    if (list.isEmpty) return false;
    final box = await _openBoxSafely();
    final toWrite = <String, HafalanSantriModel>{};
    for (final item in list) {
      final existing = box.get(item.id);
      if (existing == null || !_isSameContent(existing, item)) {
        toWrite[item.id] = item;
      }
    }
    if (toWrite.isEmpty) return false;
    await box.putAll(toWrite);
    return true;
  }

  bool _isSameContent(HafalanSantriModel a, HafalanSantriModel b) {
    return a.id == b.id &&
        a.santriId == b.santriId &&
        a.guruId == b.guruId &&
        a.halaqohId == b.halaqohId &&
        a.tanggalSetoran == b.tanggalSetoran &&
        a.jenis == b.jenis &&
        a.surahId == b.surahId &&
        a.surahName == b.surahName &&
        a.ayatMulai == b.ayatMulai &&
        a.ayatSelesai == b.ayatSelesai &&
        a.juz == b.juz &&
        a.nilaiKelancaran == b.nilaiKelancaran &&
        a.nilaiTajwid == b.nilaiTajwid &&
        a.createdAt == b.createdAt &&
        a.isSynced == b.isSynced &&
        a.isBadal == b.isBadal &&
        a.badalGuruId == b.badalGuruId &&
        a.badalGuruNama == b.badalGuruNama;
  }

  /// Helper for list equality to prevent redundant stream emissions
  bool _isHafalanListEqual(List<HafalanSantriModel> a, List<HafalanSantriModel> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Watch all records for a specific santri, month, and year.
  /// Emits current data immediately, then debounces and filters Hive mutations
  /// to strictly those affecting this specific santri and month/year.
  Stream<List<HafalanSantriModel>> watchHafalanBySantriId(
      String santriId, int month, int year) {
    late StreamController<List<HafalanSantriModel>> controller;
    StreamSubscription? subscription;
    Timer? debounceTimer;
    List<HafalanSantriModel>? lastEmitted;

    void attachBox(Box<HafalanSantriModel> box) {
      if (!box.isOpen || controller.isClosed) return;

      void emitCurrent() {
        if (!box.isOpen || controller.isClosed) return;
        final current = _getFilteredHafalan(santriId, month, year);
        if (lastEmitted == null || !_isHafalanListEqual(lastEmitted!, current)) {
          lastEmitted = current;
          controller.add(current);
        }
      }

      void scheduleEmit() {
        debounceTimer?.cancel();
        debounceTimer = Timer(const Duration(milliseconds: 50), () {
          emitCurrent();
        });
      }

      emitCurrent();
      try {
        subscription = box.watch().listen(
          (event) {
            if (!box.isOpen) return;
            // Granular filter: ignore mutations for other santri / other months
            if (event.value is HafalanSantriModel) {
              final model = event.value as HafalanSantriModel;
              if (model.santriId != santriId) return;
              if (model.tanggalSetoran.month != month ||
                  model.tanggalSetoran.year != year) {
                return;
              }
            }
            scheduleEmit();
          },
          onError: (_) {},
        );
      } on HiveError catch (_) {}
    }

    controller = StreamController<List<HafalanSantriModel>>.broadcast(
      onListen: () {
        final box = _boxOrNull;
        if (box != null) {
          attachBox(box);
        } else {
          _openBoxSafely().then(attachBox).catchError((_) {});
        }
      },
      onCancel: () {
        debounceTimer?.cancel();
        subscription?.cancel();
      },
    );

    return controller.stream;
  }

  /// Helper to get filtered list
  List<HafalanSantriModel> _getFilteredHafalan(String santriId, int month, int year) {
    final box = _boxOrNull;
    if (box == null) return [];
    return box.values.where((item) {
      return item.santriId == santriId &&
             item.tanggalSetoran.month == month &&
             item.tanggalSetoran.year == year;
    }).toList()
      ..sort((a, b) => b.tanggalSetoran.compareTo(a.tanggalSetoran)); // Descending order
  }

  /// Gets the initial list (before any stream events)
  List<HafalanSantriModel> getHafalanBySantriId(String santriId, int month, int year) {
    return _getFilteredHafalan(santriId, month, year);
  }

  /// Get ALL records for a specific santri.
  List<HafalanSantriModel> getAllHafalanBySantriId(String santriId) {
    final box = _boxOrNull;
    if (box == null) return [];
    return box.values.where((item) => item.santriId == santriId).toList()
      ..sort((a, b) => b.tanggalSetoran.compareTo(a.tanggalSetoran));
  }

  /// Watch all Ziyadah records for progress calculation.
  /// 
  /// Multi-tier performance optimizations:
  /// 1. Granular filter: ignores mutations belonging to other santri ($O(1)$).
  /// 2. Debounce (50ms): collapses rapid batch writes (e.g. 72 records) into 1 single emit.
  /// 3. Deep equality check: only emits when the santri's Ziyadah records actually changed.
  Stream<List<HafalanSantriModel>> watchAllZiyadahBySantriId(String santriId) {
    late StreamController<List<HafalanSantriModel>> controller;
    StreamSubscription? subscription;
    Timer? debounceTimer;
    List<HafalanSantriModel>? lastEmitted;

    void attachBox(Box<HafalanSantriModel> box) {
      if (!box.isOpen || controller.isClosed) return;

      void emitCurrent() {
        if (!box.isOpen || controller.isClosed) return;
        final current = _getAllZiyadah(santriId);
        if (lastEmitted == null || !_isHafalanListEqual(lastEmitted!, current)) {
          lastEmitted = current;
          controller.add(current);
        }
      }

      void scheduleEmit() {
        debounceTimer?.cancel();
        debounceTimer = Timer(const Duration(milliseconds: 50), () {
          emitCurrent();
        });
      }

      emitCurrent();
      try {
        subscription = box.watch().listen(
          (event) {
            if (!box.isOpen) return;
            // Granular filter: ignore mutations that belong to other santri
            if (event.value is HafalanSantriModel) {
              final model = event.value as HafalanSantriModel;
              if (model.santriId != santriId) return;
            }
            scheduleEmit();
          },
          onError: (_) {},
        );
      } on HiveError catch (_) {}
    }

    controller = StreamController<List<HafalanSantriModel>>.broadcast(
      onListen: () {
        final box = _boxOrNull;
        if (box != null) {
          attachBox(box);
        } else {
          _openBoxSafely().then(attachBox).catchError((_) {});
        }
      },
      onCancel: () {
        debounceTimer?.cancel();
        subscription?.cancel();
      },
    );

    return controller.stream;
  }

  List<HafalanSantriModel> _getAllZiyadah(String santriId) {
    final box = _boxOrNull;
    if (box == null) return [];
    return box.values.where((item) {
      return item.santriId == santriId && item.jenis == 'Ziyadah';
    }).toList();
  }

  List<HafalanSantriModel> getAllZiyadahBySantriId(String santriId) {
    return _getAllZiyadah(santriId);
  }

  /// Get all pending records that need to be synced to Firestore
  List<HafalanSantriModel> getPendingSync() {
    final box = _boxOrNull;
    if (box == null) return [];
    return box.values.where((item) => !item.isSynced).toList();
  }

  /// Mark a record as synced
  Future<void> markAsSynced(String id) async {
    final box = await _openBoxSafely();
    final item = box.get(id);
    if (item != null) {
      await box.put(id, item.copyWith(isSynced: true));
    }
  }

  /// Mark multiple records as synced
  Future<void> markAllAsSynced(List<String> ids) async {
    final box = await _openBoxSafely();
    final mapToUpdate = <String, HafalanSantriModel>{};
    for (final id in ids) {
      final item = box.get(id);
      if (item != null) {
        mapToUpdate[id] = item.copyWith(isSynced: true);
      }
    }
    if (mapToUpdate.isNotEmpty) {
      await box.putAll(mapToUpdate);
    }
  }

  /// Get all hafalan records for students in a halaqoh on a specific date.
  /// Used by the dashboard to calculate today's setoran percentage.
  List<HafalanSantriModel> getHafalanByHalaqohAndDate(
      List<String> santriIds, DateTime date) {
    final box = _boxOrNull;
    if (box == null || santriIds.isEmpty) return [];
    final santriIdSet = santriIds.toSet();
    final targetDate = date.toLocal();
    return box.values.where((item) {
      final itemDate = item.tanggalSetoran.toLocal();
      return santriIdSet.contains(item.santriId) &&
             itemDate.year == targetDate.year &&
             itemDate.month == targetDate.month &&
             itemDate.day == targetDate.day;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Get the N most recent hafalan records for a list of santri.
  /// Used by the dashboard for the "Setoran Terakhir" section.
  List<HafalanSantriModel> getRecentHafalanBySantriIds(
      List<String> santriIds, {int limit = 3}) {
    final box = _boxOrNull;
    if (box == null || santriIds.isEmpty) return [];
    final santriIdSet = santriIds.toSet();
    final records = box.values.where((item) {
      return santriIdSet.contains(item.santriId);
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return records.take(limit).toList();
  }

  /// Stream that emits whenever any record in the hafalan box changes.
  /// Used by the dashboard cubit to reactively recompute setoran data.
  /// Debounces rapid batch mutations (100ms) to avoid CPU spikes.
  Stream<void> watchAnyChanges() {
    late StreamController<void> controller;
    StreamSubscription? subscription;
    Timer? debounceTimer;

    void attachBox(Box<HafalanSantriModel> box) {
      if (!box.isOpen || controller.isClosed) return;
      // Emit initial event so listeners can compute initial state immediately
      controller.add(null);
      try {
        subscription = box.watch().listen(
          (_) {
            debounceTimer?.cancel();
            debounceTimer = Timer(const Duration(milliseconds: 100), () {
              if (!controller.isClosed) {
                controller.add(null);
              }
            });
          },
          onError: (_) {},
        );
      } on HiveError catch (_) {}
    }

    controller = StreamController<void>.broadcast(
      onListen: () {
        final box = _boxOrNull;
        if (box != null) {
          attachBox(box);
        } else {
          _openBoxSafely().then(attachBox).catchError((_) {});
        }
      },
      onCancel: () {
        debounceTimer?.cancel();
        subscription?.cancel();
      },
    );

    return controller.stream;
  }

  /// Returns `true` if at least one cached hafalan record exists in Hive for [halaqohId].
  Future<bool> hasAnyRecordsForHalaqoh(String halaqohId) async {
    final box = await _openBoxSafely();
    return box.values.any((h) => h.halaqohId == halaqohId);
  }

  /// Delete a single record from Hive
  Future<void> delete(String id) async {
    final box = await _openBoxSafely();
    await box.delete(id);
  }

  /// Delete multiple records from Hive in a single batch operation.
  Future<void> deleteAll(List<String> ids) async {
    if (ids.isEmpty) return;
    final box = await _openBoxSafely();
    final existingIds = ids.where(box.containsKey).toList();
    if (existingIds.isEmpty) return;
    await box.deleteAll(existingIds);
  }
}

