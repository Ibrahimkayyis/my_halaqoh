import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/guru_repository.dart';
import 'guru_state.dart';

class GuruCubit extends Cubit<GuruState> {
  final GuruRepository _repository;
  StreamSubscription<List<GuruModel>>? _subscription;
  String? _activeScopeKey;

  GuruCubit(this._repository) : super(const GuruState.initial());

  /// Start watching all guru via Firestore realtime stream (used by Guru Badal picker).
  /// Idempotent: skips re-subscribing if already active for the same scope
  /// (unless [force] is true or the previous stream ended in an error state).
  void watchAll({bool force = false}) {
    _subscribe(scopeKey: 'all', streamFactory: _repository.watchAll, force: force);
  }

  /// Start watching a single guru document (1 doc read for non-badal guru).
  void watchById(String guruId, {bool force = false}) {
    if (guruId.isEmpty) {
      watchAll(force: force);
      return;
    }
    _subscribe(
      scopeKey: 'id:$guruId',
      streamFactory: () => _repository.watchById(guruId),
      force: force,
    );
  }

  void _subscribe({
    required String scopeKey,
    required Stream<List<GuruModel>> Function() streamFactory,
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
    emit(const GuruState.loading());
    _subscription?.cancel();
    _subscription = streamFactory().listen(
      (list) => emit(GuruState.loaded(list)),
      onError: (e) => emit(GuruState.error(e.toString())),
    );
  }

  /// Cancel active Firestore stream and reset state (call on logout).
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _activeScopeKey = null;
    if (!isClosed) emit(const GuruState.initial());
  }

  /// One-time fetch of all guru.
  Future<void> loadAll() async {
    emit(const GuruState.loading());
    final result = await _repository.getAll();
    result.fold(
      (error) => emit(GuruState.error(error)),
      (list) => emit(GuruState.loaded(list)),
    );
  }

  /// Update an existing guru (used for self-profile updates).
  Future<bool> updateGuru(GuruModel model) async {
    final result = await _repository.update(model);
    return result.isRight();
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
