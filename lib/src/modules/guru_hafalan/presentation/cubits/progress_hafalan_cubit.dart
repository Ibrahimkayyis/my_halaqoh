import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import '../../../../core/quran/hafalan_progress.dart';
import '../../../../core/quran/quran_service.dart';
import '../../domain/repositories/hafalan_santri_repository.dart';

part 'progress_hafalan_state.dart';
part 'progress_hafalan_cubit.freezed.dart';

class ProgressHafalanCubit extends Cubit<ProgressHafalanState> {
  final HafalanSantriRepository _repository;
  StreamSubscription? _subscription;

  ProgressHafalanCubit(this._repository) : super(const ProgressHafalanState.initial());

  void watchProgress(String santriId, {bool forceRefresh = false}) {
    emit(const ProgressHafalanState.loading());
    _subscription?.cancel();
    
    _subscription = _repository.watchAllZiyadahBySantriId(santriId).listen(
      (ziyadahList) async {
        // Convert HafalanSantriModel Ziyadah list to list of segments
        final segments = ziyadahList.map((item) {
          return {
            'surah_id': item.surahId,
            'ayat_start': item.ayatMulai,
            'ayat_end': item.ayatSelesai,
          };
        }).toList();

        // QuranService natively merges overlapping segments with cache & async isolate optimization
        final progress = await QuranService.instance.calculateProgressAsync(segments);
        if (!isClosed) {
          emit(ProgressHafalanState.loaded(progress));
        }
      },
      onError: (e) {
        if (!isClosed) {
          emit(ProgressHafalanState.error(e.toString()));
        }
      },
    );

    if (forceRefresh) {
      _repository.forceRefreshFromRemote(santriId);
    } else {
      // Non-blocking seed: only fetch from remote if Hive has zero records for this santri.
      _repository.seedFromRemoteIfEmpty(santriId);
    }
  }

  Future<void> refresh(String santriId) async {
    await _repository.forceRefreshFromRemote(santriId);
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
