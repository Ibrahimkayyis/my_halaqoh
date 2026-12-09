part of 'badal_session_cubit.dart';

@freezed
abstract class BadalSessionState with _$BadalSessionState {
  /// Badal teacher has not yet selected a teacher to substitute.
  const factory BadalSessionState.idle() = _Idle;

  /// Badal teacher is actively substituting for [targetGuru].
  const factory BadalSessionState.active({
    required GuruModel targetGuru,
    required HalaqohModel? targetHalaqoh,
  }) = _Active;
}
