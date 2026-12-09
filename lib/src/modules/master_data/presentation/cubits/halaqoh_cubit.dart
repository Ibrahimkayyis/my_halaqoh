import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/repositories/halaqoh_repository.dart';
import 'halaqoh_state.dart';

class HalaqohCubit extends Cubit<HalaqohState> {
  final HalaqohRepository _repository;
  StreamSubscription<List<HalaqohModel>>? _subscription;

  HalaqohCubit(this._repository) : super(const HalaqohState.initial());

  /// Start watching all halaqoh via Firestore realtime stream.
  void watchAll() {
    emit(const HalaqohState.loading());
    _subscription?.cancel();
    _subscription = _repository.watchAll().listen(
      (list) => emit(HalaqohState.loaded(list)),
      onError: (e) => emit(HalaqohState.error(e.toString())),
    );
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
