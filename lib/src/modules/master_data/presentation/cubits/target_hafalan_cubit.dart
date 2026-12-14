import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/target_hafalan_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/target_hafalan_repository.dart';
import 'target_hafalan_state.dart';

class TargetHafalanCubit extends Cubit<TargetHafalanState> {
  final TargetHafalanRepository _repository;
  StreamSubscription<List<TargetHafalanModel>>? _subscription;

  TargetHafalanCubit(this._repository)
      : super(const TargetHafalanState.initial());

  /// Start watching all target hafalan via Firestore realtime stream.
  /// Idempotent: skips re-subscribing if already active (unless [force] is true
  /// or the previous stream ended in an error state).
  void watchAll({bool force = false}) {
    final hasError = state.maybeWhen(error: (_) => true, orElse: () => false);
    if (!force && _subscription != null && !hasError) return;

    emit(const TargetHafalanState.loading());
    _subscription?.cancel();
    _subscription = _repository.watchAll().listen(
      (list) => emit(TargetHafalanState.loaded(list)),
      onError: (e) async {
        final result = await _repository.getAll();
        result.fold(
          (error) => emit(TargetHafalanState.error(e.toString())),
          (list) => emit(TargetHafalanState.loaded(list)),
        );
      },
    );
  }

  /// Cancel active Firestore stream and reset state (call on logout).
  void stop() {
    _subscription?.cancel();
    _subscription = null;
    if (!isClosed) emit(const TargetHafalanState.initial());
  }

  /// One-time fetch of all target hafalan (preferred on startup since curriculum
  /// targets only change 1–2× per semester; avoids holding a permanent live listener).
  /// Idempotent: skips refetching if already loading or loaded unless [force] is true.
  Future<void> loadAll({bool force = false}) async {
    final alreadyReady = state.maybeWhen(
      loading: () => true,
      loaded: (_) => true,
      orElse: () => false,
    );
    if (!force && alreadyReady) return;

    emit(const TargetHafalanState.loading());
    final result = await _repository.getAll();
    if (isClosed) return;
    result.fold(
      (error) => emit(TargetHafalanState.error(error)),
      (list) => emit(TargetHafalanState.loaded(list)),
    );
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
