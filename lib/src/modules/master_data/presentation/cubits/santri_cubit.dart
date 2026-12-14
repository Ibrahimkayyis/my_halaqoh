import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/santri_repository.dart';
import 'santri_state.dart';

class SantriCubit extends Cubit<SantriState> {
  final SantriRepository _repository;
  StreamSubscription<List<SantriModel>>? _subscription;
  String? _activeScopeKey;

  SantriCubit(this._repository) : super(const SantriState.initial());

  /// Start watching all santri via Firestore realtime stream.
  void watchAll({bool force = false}) {
    _subscribe(scopeKey: 'all', streamFactory: _repository.watchAll, force: force);
  }

  /// Start watching a single santri document (1 doc read for Wali Santri).
  void watchById(String santriId, {bool force = false}) {
    if (santriId.isEmpty) {
      setEmpty();
      return;
    }
    _subscribe(
      scopeKey: 'id:$santriId',
      streamFactory: () => _repository.watchById(santriId),
      force: force,
    );
  }

  /// Start watching only the santri belonging to a specific halaqoh.
  /// Prefers [santriIds] (chunked `FieldPath.documentId` `whereIn` query) so
  /// all members listed on `halaqoh.santriIds` are always returned even if a
  /// legacy santri doc has an unsynced `halaqohId` field; falls back to
  /// `where('halaqohId', ==)` when [santriIds] is empty.
  void watchByHalaqohMembers({
    required List<String> santriIds,
    required String halaqohId,
    bool force = false,
  }) {
    final sortedIds = santriIds.where((id) => id.isNotEmpty).toSet().toList()
      ..sort();
    if (sortedIds.isNotEmpty) {
      _subscribe(
        scopeKey: 'ids:${sortedIds.join(',')}',
        streamFactory: () => _repository.watchByIds(sortedIds),
        force: force,
      );
    } else if (halaqohId.isNotEmpty) {
      _subscribe(
        scopeKey: 'halaqoh:$halaqohId',
        streamFactory: () => _repository.watchByHalaqohId(halaqohId),
        force: force,
      );
    } else {
      setEmpty();
    }
  }

  /// Emits an empty loaded list (used when a guru has no halaqoh assigned yet
  /// so UI screens exit shimmer/loading cleanly with 0 Firestore reads).
  void setEmpty() {
    _subscription?.cancel();
    _subscription = null;
    _activeScopeKey = 'empty';
    if (!isClosed) emit(const SantriState.loaded([]));
  }

  void _subscribe({
    required String scopeKey,
    required Stream<List<SantriModel>> Function() streamFactory,
    bool force = false,
  }) {
    final hasError = state.maybeWhen(error: (_) => true, orElse: () => false);
    if (!force &&
        _subscription != null &&
        _activeScopeKey == scopeKey &&
        !hasError) {
      return;
    }

    _activeScopeKey = scopeKey;
    emit(const SantriState.loading());
    _subscription?.cancel();
    _subscription = streamFactory().listen(
      (list) => emit(SantriState.loaded(list)),
      onError: (e) => emit(SantriState.error(e.toString())),
    );
  }

  /// Cancel active Firestore stream and reset state (call on logout).
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _activeScopeKey = null;
    if (!isClosed) emit(const SantriState.initial());
  }

  /// One-time fetch of all santri.
  Future<void> loadAll() async {
    emit(const SantriState.loading());
    final result = await _repository.getAll();
    result.fold(
      (error) => emit(SantriState.error(error)),
      (list) => emit(SantriState.loaded(list)),
    );
  }

  /// Update an existing santri (used for self-profile updates).
  Future<void> updateSantri(SantriModel model) async {
    final result = await _repository.update(model);
    result.fold(
      (error) => throw Exception(error),
      (_) {},
    );
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
