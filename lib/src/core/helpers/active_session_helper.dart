import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:my_halaqoh/src/modules/auth/domain/models/user_model.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_state.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';

/// Utility helpers for resolving the "effective" user identity.
///
/// When a teacher with `isBadal: true` is substituting for another teacher,
/// these helpers return the target teacher's ID and program so all guru screens
/// seamlessly operate on the substituted halaqoh.
///
/// For all other roles, they fall back to [AuthCubit]'s [UserModel] directly.
///
/// Usage:
/// ```dart
/// final guruId = ActiveSessionHelper.getActiveLinkedDocId(context);
/// ```
class ActiveSessionHelper {
  const ActiveSessionHelper._();

  /// Returns the effective `linkedDocId`:
  /// - If guru is badal → returns the target substituted guru's ID
  /// - Otherwise → returns the authenticated user's `linkedDocId`
  static String? getActiveLinkedDocId(BuildContext context) {
    final authState = context.read<AuthCubit>().state;
    return authState.maybeWhen(
      authenticated: (user) {
        if (user.role == 'guru' && user.isBadal) {
          final badalSession = context.read<BadalSessionCubit>().state;
          return badalSession.maybeWhen(
            active: (targetGuru, _) => targetGuru.id,
            orElse: () => null,
          );
        }
        return user.linkedDocId;
      },
      orElse: () => null,
    );
  }

  /// Returns the effective `programType`:
  /// - If guru is badal → returns the target substituted guru's program
  /// - Otherwise → returns the authenticated user's `programType`
  static String? getActiveProgramType(BuildContext context) {
    final authState = context.read<AuthCubit>().state;
    return authState.maybeWhen(
      authenticated: (user) {
        if (user.role == 'guru' && user.isBadal) {
          final badalSession = context.read<BadalSessionCubit>().state;
          return badalSession.maybeWhen(
            active: (targetGuru, _) => targetGuru.program,
            orElse: () => null,
          );
        }
        return user.programType;
      },
      orElse: () => null,
    );
  }

  /// Returns the effective active role string (`'guru'` or `'santri'`).
  static String? getActiveRole(BuildContext context) {
    final authState = context.read<AuthCubit>().state;
    return authState.maybeWhen(
      authenticated: (user) => user.role,
      orElse: () => null,
    );
  }

  /// Returns `true` if the current user is a substitute teacher (Guru Badal)
  /// actively substituting for another teacher.
  static bool isBadalActive(BuildContext context) {
    final authState = context.read<AuthCubit>().state;
    final isBadalUser = authState.maybeWhen(
      authenticated: (user) => user.role == 'guru' && user.isBadal,
      orElse: () => false,
    );
    if (!isBadalUser) return false;

    final badalSession = context.read<BadalSessionCubit>().state;
    return badalSession.maybeWhen(
      active: (_, _) => true,
      orElse: () => false,
    );
  }

  /// Returns the actual logged-in user if they are a substitute teacher (Guru Badal).
  static UserModel? getActualBadalUser(BuildContext context) {
    final authState = context.read<AuthCubit>().state;
    return authState.maybeWhen(
      authenticated: (user) => (user.role == 'guru' && user.isBadal) ? user : null,
      orElse: () => null,
    );
  }

  /// Returns the target [GuruModel] currently being substituted, or `null`.
  static GuruModel? getTargetGuru(BuildContext context) {
    final badalSession = context.read<BadalSessionCubit>().state;
    return badalSession.maybeWhen(
      active: (targetGuru, _) => targetGuru,
      orElse: () => null,
    );
  }

  /// Returns the target [HalaqohModel] currently being substituted, or `null`.
  static HalaqohModel? getTargetHalaqoh(BuildContext context) {
    final badalSession = context.read<BadalSessionCubit>().state;
    return badalSession.maybeWhen(
      active: (_, targetHalaqoh) => targetHalaqoh,
      orElse: () => null,
    );
  }
}
