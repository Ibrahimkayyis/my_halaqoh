import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/halaqoh_repository.dart';
import 'halaqoh_state.dart';

class HalaqohCubit extends Cubit<HalaqohState> {
  final HalaqohRepository _repository;
  StreamSubscription<List<HalaqohModel>>? _subscription;
  String? _activeScopeKey;

  HalaqohCubit(this._repository) : super(const HalaqohState.initial());

  /// Start watching all halaqoh via Firestore realtime stream (used by Guru Badal picker).
  void watchAll({bool force = false}) {
    _subscribe(scopeKey: 'all', streamFactory: _repository.watchAll, force: force);
  }

  /// Start watching only the halaqoh(s) assigned to [guruId] (~1 doc read).
  void watchByGuruId(String guruId, {bool force = false}) {
    if (guruId.isEmpty) {
      watchAll(force: force);
      return;
    }
    _subscribe(
      scopeKey: 'guru:$guruId',
      streamFactory: () => _repository.watchByGuruId(guruId),
      force: force,
    );
  }

  /// Start watching only the halaqoh(s) containing [santriId] (~1 doc read).
  void watchBySantriId(String santriId, {bool force = false}) {
    if (santriId.isEmpty) {
      watchAll(force: force);
      return;
    }
    _subscribe(
      scopeKey: 'santri:$santriId',
      streamFactory: () => _repository.watchBySantriId(santriId),
      force: force,
    );
  }

  void _subscribe({
    required String scopeKey,
    required Stream<List<HalaqohModel>> Function() streamFactory,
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
    emit(const HalaqohState.loading());
    _subscription?.cancel();
    _subscription = streamFactory().listen(
      (list) => emit(HalaqohState.loaded(list)),
      onError: (e) => emit(HalaqohState.error(e.toString())),
    );
  }

  /// Cancel active Firestore stream and reset state (call on logout).
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _activeScopeKey = null;
    if (!isClosed) emit(const HalaqohState.initial());
  }

  /// One-time fetch of all halaqoh.
  Future<void> loadAll() async {
    emit(const HalaqohState.loading());
    final result = await _repository.getAll();
    result.fold(
      (error) => emit(HalaqohState.error(error)),
      (list) => emit(HalaqohState.loaded(list)),
    );
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
