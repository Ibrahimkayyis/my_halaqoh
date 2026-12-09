import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

part 'badal_session_state.dart';
part 'badal_session_cubit.freezed.dart';

/// Cubit to manage the currently active substitute (Badal) session in mobile.
///
/// When a teacher with `isBadal: true` logs in, they select a target teacher
/// to substitute for. This cubit holds the selected teacher and their halaqoh.
class BadalSessionCubit extends Cubit<BadalSessionState> {
  BadalSessionCubit() : super(const BadalSessionState.idle());

  /// Sets the active teacher and halaqoh being substituted.
  void selectTargetGuru(GuruModel guru, HalaqohModel? halaqoh) {
    emit(BadalSessionState.active(targetGuru: guru, targetHalaqoh: halaqoh));
  }

  /// Clears the badal session back to idle (e.g. upon logout).
  void clearSession() {
    emit(const BadalSessionState.idle());
  }
}
