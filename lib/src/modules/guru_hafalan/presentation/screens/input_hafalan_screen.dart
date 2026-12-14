import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/helpers/active_session_helper.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';

import 'package:my_halaqoh/src/core/quran/quran_service.dart';
import 'package:my_halaqoh/src/core/quran/surah_model.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/presentation/cubits/input_hafalan_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Selected surah state
class _SelectedSurah {
  final SurahModel surah;
  bool semuaAyat = false;
  final TextEditingController ayatAwalController;
  final TextEditingController ayatAkhirController;
  final FocusNode ayatAwalFocus;
  final FocusNode ayatAkhirFocus;
  final VoidCallback? _onChanged;
  bool _isDisposed = false;

  _SelectedSurah({
    required this.surah,
    int? initialAyatAwal,
    int? initialAyatAkhir,
    VoidCallback? onChanged,
  })  : ayatAwalController = TextEditingController(
          text: (initialAyatAwal ?? 1).toString(),
        ),
        ayatAkhirController = TextEditingController(
          text: (initialAyatAkhir ?? surah.ayatCount).toString(),
        ),
        ayatAwalFocus = FocusNode(),
        ayatAkhirFocus = FocusNode(),
        _onChanged = onChanged {
    if ((initialAyatAwal == null || initialAyatAwal == 1) &&
        (initialAyatAkhir == null || initialAyatAkhir == surah.ayatCount)) {
      semuaAyat = true;
    }
    if (_onChanged != null) {
      ayatAwalController.addListener(_onChanged);
      ayatAkhirController.addListener(_onChanged);
    }
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    if (_onChanged != null) {
      ayatAwalController.removeListener(_onChanged);
      ayatAkhirController.removeListener(_onChanged);
    }
    ayatAwalController.dispose();
    ayatAkhirController.dispose();
    ayatAwalFocus.dispose();
    ayatAkhirFocus.dispose();
  }
}

/// Input Hafalan form screen — Ziyadah/Murajaah tabs, surah picker, ayat fields, scoring
@RoutePage()
class InputHafalanScreen extends StatefulWidget implements AutoRouteWrapper {
  final String santriId;
  final String name;
  final String nis;
  final String halaqohId;
  final String guruId;
  final List<HafalanSantriModel>? editRecords;

  const InputHafalanScreen({
    super.key,
    required this.santriId,
    required this.name,
    required this.nis,
    required this.halaqohId,
    required this.guruId,
    this.editRecords,
  });

  @override
  Widget wrappedRoute(BuildContext context) {
    return BlocProvider(
      create: (context) => sl<InputHafalanCubit>(),
      child: this,
    );
  }

  @override
  State<InputHafalanScreen> createState() => _InputHafalanScreenState();
}

class _InputHafalanScreenState extends State<InputHafalanScreen>
    with SingleTickerProviderStateMixin {
  // ── Tab controller (replaces _selectedTab string) ─────────────────────────
  late TabController _tabController;

  late DateTime _tanggalSetoran;

  final _juzController = TextEditingController();
  final _kelancaranController = TextEditingController();
  final _tajwidController = TextEditingController();

  // ── Inline validation error messages ─────────────────────────────────────
  String? _kelancaranError;
  String? _tajwidError;

  final List<_SelectedSurah> _selectedSurahs = [];

  late final List<SurahModel> _surahList;

  bool get _isEditMode =>
      widget.editRecords != null && widget.editRecords!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _surahList = QuranService.instance.getAllSurahs();

    if (_isEditMode) {
      final first = widget.editRecords!.first;
      _tanggalSetoran = first.tanggalSetoran;
      final tabIndex = first.jenis == 'Murajaah' ? 1 : 0;
      _tabController =
          TabController(length: 2, vsync: this, initialIndex: tabIndex);
      _kelancaranController.text = first.nilaiKelancaran.toString();
      _tajwidController.text = first.nilaiTajwid.toString();

      for (final rec in widget.editRecords!) {
        final surah = _surahList.firstWhere(
          (s) => s.id == rec.surahId,
          orElse: () =>
              QuranService.instance.getSurahById(rec.surahId) ??
              _surahList.first,
        );
        final sel = _SelectedSurah(
          surah: surah,
          initialAyatAwal: rec.ayatMulai,
          initialAyatAkhir: rec.ayatSelesai,
          onChanged: _updateJuzDisplay,
        );
        _selectedSurahs.add(sel);
      }
      _updateJuzDisplay();
    } else {
      _tanggalSetoran = DateTime.now();
      _tabController = TabController(length: 2, vsync: this);
    }

    // Only clear inline errors via setState when an error is actually shown;
    // the rubric badge updates locally via ValueListenableBuilder without
    // rebuilding the entire surah list on every keystroke.
    _kelancaranController.addListener(() {
      if (_kelancaranError != null) {
        setState(() => _kelancaranError = null);
      }
    });
    _tajwidController.addListener(() {
      if (_tajwidError != null) {
        setState(() => _tajwidError = null);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _juzController.dispose();
    _kelancaranController.dispose();
    _tajwidController.dispose();
    for (final s in _selectedSurahs) {
      s.dispose();
    }
    super.dispose();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  void _updateJuzDisplay() {
    if (_selectedSurahs.isEmpty) {
      _juzController.clear();
      return;
    }
    final Set<int> juzSet = {};
    for (final sel in _selectedSurahs) {
      final start = int.tryParse(sel.ayatAwalController.text) ?? 1;
      final end = int.tryParse(sel.ayatAkhirController.text) ?? sel.surah.ayatCount;
      
      final startJuz = sel.surah.juzForAyat(start) ?? sel.surah.juzStart;
      final endJuz = sel.surah.juzForAyat(end) ?? startJuz;
      
      // Determine direction of juz order
      final minJuz = startJuz < endJuz ? startJuz : endJuz;
      final maxJuz = startJuz > endJuz ? startJuz : endJuz;
      for (int i = minJuz; i <= maxJuz; i++) {
        juzSet.add(i);
      }
    }
    final sortedJuz = juzSet.toList()..sort();
    _juzController.text = sortedJuz.join(', ');
  }
  void _showSurahBottomSheet() {
    final initialSelectedIds = <int>{..._selectedSurahs.map((s) => s.surah.id)};

    showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SurahPickerBottomSheet(
        surahList: _surahList,
        initialSelectedIds: initialSelectedIds,
      ),
    ).then((selectedIds) {
      if (!mounted || selectedIds == null) return;
      final removed = <_SelectedSurah>[];
      setState(() {
        _selectedSurahs.removeWhere((sel) {
          if (!selectedIds.contains(sel.surah.id)) {
            removed.add(sel);
            return true;
          }
          return false;
        });
        for (final num in selectedIds) {
          if (!_selectedSurahs.any((s) => s.surah.id == num)) {
            final surah = _surahList.firstWhere((s) => s.id == num);
            _selectedSurahs.add(
              _SelectedSurah(
                surah: surah,
                onChanged: _updateJuzDisplay,
              ),
            );
          }
        }
        _updateJuzDisplay();
      });
      if (removed.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final sel in removed) {
            sel.dispose();
          }
        });
      }
    });
  }



  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    // Look up real santri data by NIS
    final santriState = context.watch<SantriCubit>().state;
    SantriModel? santri;
    santriState.maybeWhen(
      loaded: (list) {
        try {
          santri = list.firstWhere((s) => s.nis == widget.nis);
        } catch (_) {}
      },
      orElse: () {},
    );

    return BlocConsumer<InputHafalanCubit, InputHafalanState>(
      listener: (context, state) {
        state.maybeWhen(
          error: (msg) {
            AppSnackBar.showError(context, message: msg);
          },
          success: () {
            final messenger = ScaffoldMessenger.of(context);
            Navigator.of(context).pop({'success': true});
            AppSnackBar.showSuccess(
              context,
              messenger: messenger,
              message: _isEditMode
                  ? t.inputHafalanForm.updateSuccess
                  : t.hafalan.successSave,
            );
          },
          orElse: () {},
        );
      },
      builder: (context, state) {
        return Stack(
          children: [
            Scaffold(
              resizeToAvoidBottomInset: true,
              backgroundColor: colors.background,
              appBar: AppBar(
                backgroundColor: colors.background,
                elevation: 0,
                leading: IconButton(
                  icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                title: Text(
                  _isEditMode
                      ? t.inputHafalanForm.editTitle
                      : t.inputHafalanForm.title,
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    fontFamily: 'Poppins',
                  ),
                ),
                centerTitle: false,
              ),
              body: Column(
                children: [
          Expanded(
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: 20.w),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: 16.h),

                        // ── Profile Context Header ──
                        SantriContextHeader(
                          name: santri?.nama ?? widget.name,
                          nis: santri?.nis ?? widget.nis,
                          subtitle: santri != null && santri!.kelas.isNotEmpty
                              ? 'Kelas ${santri!.kelas}${santri!.program}'
                              : null,
                          profilePictureUrl: santri?.profilePicture,
                        ),
                        SizedBox(height: 22.h),

                        // ── Ziyadah / Murajaah tab selector ──
                        AppTabSelector(
                          controller: _tabController,
                          tabs: [
                            t.inputHafalanForm.ziyadah,
                            t.inputHafalanForm.murajaah,
                          ],
                          horizontalPadding: 0,
                        ),
                        SizedBox(height: 24.h),

                        Row(
                          children: [
                            Container(
                              width: 3.5.w,
                              height: 16.h,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(2.r),
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Text(
                              t.inputHafalanForm.formulirHafalan,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 14.h),

                        // ── Tanggal Setoran Picker ──
                        GestureDetector(
                          onTap: () async {
                            final now = DateTime.now();
                            final initial = _tanggalSetoran.isAfter(now)
                                ? now
                                : _tanggalSetoran;
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: initial,
                              firstDate: DateTime(now.year - 1, now.month, now.day),
                              lastDate: now,
                              builder: (context, child) {
                                return Theme(
                                  data: Theme.of(context).copyWith(
                                    colorScheme: ColorScheme.light(
                                      primary: colors.primary,
                                      onPrimary: Colors.white,
                                      surface: colors.surface,
                                      onSurface: colors.textPrimary,
                                    ),
                                  ),
                                  child: child!,
                                );
                              },
                            );
                            if (picked != null) {
                              setState(() {
                                _tanggalSetoran = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  _tanggalSetoran.hour,
                                  _tanggalSetoran.minute,
                                  _tanggalSetoran.second,
                                );
                              });
                            }
                          },
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(
                              horizontal: 16.w,
                              vertical: 14.h,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(8.r),
                              border: Border.all(
                                color: colors.border.withValues(alpha: 0.5),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.inputHafalanForm.tanggalSetoran,
                                        style: TextStyle(
                                          fontSize: 11.sp,
                                          fontWeight: FontWeight.w500,
                                          color: colors.textSecondary,
                                          fontFamily: 'Poppins',
                                        ),
                                      ),
                                      SizedBox(height: 2.h),
                                      Text(
                                        DateFormat(
                                          'EEEE, d MMMM yyyy',
                                          'id',
                                        ).format(_tanggalSetoran),
                                        style: TextStyle(
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textPrimary,
                                          fontFamily: 'Poppins',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.calendar_month,
                                  size: 22.sp,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: 12.h),

                        // ── Pilih Daftar Surat button ──
                        GestureDetector(
                          onTap: _showSurahBottomSheet,
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(
                              horizontal: 16.w,
                              vertical: 14.h,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(8.r),
                              border: Border.all(color: colors.border, width: 1),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.inputHafalanForm.tambahSurat,
                                        style: TextStyle(
                                          fontSize: 11.sp,
                                          fontWeight: FontWeight.w500,
                                          color: colors.textSecondary,
                                          fontFamily: 'Poppins',
                                        ),
                                      ),
                                      SizedBox(height: 2.h),
                                      Text(
                                        t.inputHafalanForm.pilihDaftarSurat,
                                        style: TextStyle(
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textPrimary,
                                          fontFamily: 'Poppins',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.add_circle_outline,
                                  size: 22.sp,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: 12.h),
                      ],
                    ),
                  ),
                ),

                // ── Selected surah cards (lazily built via SliverList.builder) ──
                if (_selectedSurahs.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: 20.w),
                    sliver: SliverList.builder(
                      itemCount: _selectedSurahs.length,
                      itemBuilder: (context, index) {
                        final sel = _selectedSurahs[index];
                        return KeyedSubtree(
                          key: ValueKey(sel.surah.id),
                          child: _buildSurahCard(index, sel, colors),
                        );
                      },
                    ),
                  ),

                // ── Juz & Penilaian section ──
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: 20.w),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Juz ──
                        _buildTextField(
                          t.inputHafalanForm.juz,
                          _juzController,
                          colors,
                          keyboardType: TextInputType.text, // Text because it can contain comma-separated values like "29, 30"
                          readOnly: true,
                          helperText: 'Dihitung otomatis dari surat & rentang ayat',
                        ),
                        SizedBox(height: 24.h),

                        // ── Penilaian header ──
                        Row(
                          children: [
                            Container(
                              width: 3.5.w,
                              height: 16.h,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(2.r),
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Text(
                              t.inputHafalanForm.penilaian,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 14.h),

                        // ── Kelancaran ──
                        _buildScoringField(
                          t.inputHafalanForm.kelancaran,
                          t.inputHafalanForm.skalaPenilaian,
                          Icons.speed,
                          _kelancaranController,
                          colors,
                          errorText: _kelancaranError,
                        ),
                        SizedBox(height: 12.h),

                        // ── Tajwid ──
                        _buildScoringField(
                          t.inputHafalanForm.tajwid,
                          t.inputHafalanForm.skalaPenilaian,
                          Icons.record_voice_over_outlined,
                          _tajwidController,
                          colors,
                          errorText: _tajwidError,
                        ),
                        SizedBox(height: 32.h),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Bottom buttons ──
          Container(
            padding: EdgeInsets.fromLTRB(20.w, 10.h, 20.w, 20.h),
            decoration: BoxDecoration(
              color: colors.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: CustomOutlinedButton(
                    height: 42.h,
                    onPressed: () => Navigator.of(context).pop(),
                    label: t.inputHafalanForm.batal,
                    borderRadius: 8.r,
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: PrimaryButton(
                    height: 42.h,
                    onPressed: () async {
                      // ── Validation ──────────────────────────────────────────
                      if (_selectedSurahs.isEmpty) {
                        AppSnackBar.showError(
                          context,
                          message: t.inputHafalanForm.errPilihMinimalSatuSurah,
                        );
                        return;
                      }

                      // Kelancaran: wajib diisi, angka 1–100
                      final kelancaranRaw = _kelancaranController.text.trim();
                      final kelancaranVal = int.tryParse(kelancaranRaw);
                      // Tajwid: wajib diisi, angka 1–100
                      final tajwidRaw = _tajwidController.text.trim();
                      final tajwidVal = int.tryParse(tajwidRaw);

                      // Compute both errors at once so all red borders show together
                      final kelancaranErr = (kelancaranRaw.isEmpty || kelancaranVal == null || kelancaranVal < 1 || kelancaranVal > 100)
                          ? t.inputHafalanForm.errWajibDiisi1Sampai100
                          : null;
                      final tajwidErr = (tajwidRaw.isEmpty || tajwidVal == null || tajwidVal < 1 || tajwidVal > 100)
                          ? t.inputHafalanForm.errWajibDiisi1Sampai100
                          : null;

                      if (kelancaranErr != null || tajwidErr != null) {
                        setState(() {
                          _kelancaranError = kelancaranErr;
                          _tajwidError = tajwidErr;
                        });
                        return;
                      }

                      // ── Confirmation & Save ──────────────────────────────────
                      final confirmed = await ConfirmSaveDialog.show(
                        context,
                        title: _isEditMode
                            ? t.inputHafalanForm.simpanPerubahanTitle
                            : null,
                        message: _isEditMode
                            ? t.inputHafalanForm.simpanPerubahanMessage
                            : null,
                        confirmLabel: _isEditMode
                            ? t.inputHafalanForm.simpanPerubahan
                            : null,
                      );
                      if (confirmed && context.mounted) {
                        final isBadalSession = ActiveSessionHelper.isBadalActive(context);
                        final actualUser = ActiveSessionHelper.getActualBadalUser(context);
                        final typeStr = _tabController.index == 0 ? 'Ziyadah' : 'Murajaah';
                        final submissionCreatedAt = _isEditMode
                            ? widget.editRecords!.first.createdAt
                            : DateTime.now();
                        final batchIdPrefix =
                            DateTime.now().microsecondsSinceEpoch.toString();
                        final isBadal = isBadalSession ||
                            (_isEditMode && (widget.editRecords!.firstOrNull?.isBadal ?? false));
                        final badalGuruId = isBadalSession
                            ? actualUser?.linkedDocId
                            : (_isEditMode ? widget.editRecords!.firstOrNull?.badalGuruId : null);
                        final badalGuruNama = isBadalSession
                            ? actualUser?.displayName
                            : (_isEditMode ? widget.editRecords!.firstOrNull?.badalGuruNama : null);

                        final models = _selectedSurahs.map((sel) {
                          final ayatStart = int.tryParse(sel.ayatAwalController.text) ?? 1;

                          return HafalanSantriModel(
                            id: '${batchIdPrefix}_${sel.surah.id}',
                            santriId: widget.santriId,
                            halaqohId: widget.halaqohId,
                            guruId: widget.guruId,
                            tanggalSetoran: _tanggalSetoran,
                            jenis: typeStr,
                            surahId: sel.surah.id,
                            surahName: sel.surah.name,
                            ayatMulai: ayatStart,
                            ayatSelesai: int.tryParse(sel.ayatAkhirController.text) ?? sel.surah.ayatCount,
                            juz: int.tryParse(_juzController.text) ?? sel.surah.juzForAyat(ayatStart) ?? sel.surah.juzStart,
                            nilaiKelancaran: kelancaranVal!,
                            nilaiTajwid: tajwidVal!,
                            createdAt: submissionCreatedAt,
                            isSynced: false,
                            isBadal: isBadal,
                            badalGuruId: badalGuruId,
                            badalGuruNama: badalGuruNama,
                          );
                        }).toList();
                        if (_isEditMode) {
                          context.read<InputHafalanCubit>().updateSubmissionGroup(
                                oldRecords: widget.editRecords!,
                                newRecords: models,
                              );
                        } else {
                          context.read<InputHafalanCubit>().submitMultipleHafalan(models);
                        }
                      }
                    },
                    label: _isEditMode
                        ? t.inputHafalanForm.simpanPerubahan
                        : t.inputHafalanForm.simpan,
                    borderRadius: 8.r,
                  ),
                ),
              ],
            ),
          ),
              ],
            ),
            ),
            if (state.maybeWhen(loading: () => true, orElse: () => false))
              Container(
                color: Colors.black.withValues(alpha: 0.3),
                child: const Center(child: CircularProgressIndicator()),
              ),
          ],
        );
      },
    );
  }
  // ── Surah card ─────────────────────────────────────────────────────────────
  Widget _buildSurahCard(int index, _SelectedSurah sel, AppColorSet colors) {
    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: colors.border.withValues(alpha: 0.5),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28.w,
                height: 28.w,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                alignment: Alignment.center,
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                    fontFamily: 'Poppins',
                  ),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sel.surah.name,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                    Text(
                      t.inputHafalanForm.juzNumbers(juz: sel.surah.juzNumbers.join(", ")),
                      style: TextStyle(
                        fontSize: 11.sp,
                        color: colors.textSecondary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  final removed = _selectedSurahs[index];
                  setState(() {
                    _selectedSurahs.removeAt(index);
                    _updateJuzDisplay();
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    removed.dispose();
                  });
                },
                child: Padding(
                  padding: EdgeInsets.all(6.w),
                  child: Icon(
                    Icons.delete_outline,
                    size: 20.sp,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          GestureDetector(
            onTap: () {
              setState(() {
                sel.semuaAyat = !sel.semuaAyat;
                if (sel.semuaAyat) {
                  sel.ayatAwalController.text = '1';
                  sel.ayatAkhirController.text = sel.surah.ayatCount.toString();
                }
              });
            },
            child: Row(
              children: [
                Icon(
                  sel.semuaAyat
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 20.sp,
                  color: sel.semuaAyat ? colors.primary : colors.textSecondary,
                ),
                SizedBox(width: 6.w),
                Text(
                  t.inputHafalanForm.semuaAyat,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                    fontFamily: 'Poppins',
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 10.h),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.inputHafalanForm.ayatAwal,
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                    SizedBox(height: 4.h),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (sel.semuaAyat) {
                          setState(() {
                            sel.semuaAyat = false;
                          });
                        }
                        sel.ayatAwalFocus.requestFocus();
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(8.r),
                          border: Border.all(color: colors.border, width: 1),
                        ),
                        child: TextField(
                          controller: sel.ayatAwalController,
                          focusNode: sel.ayatAwalFocus,
                          keyboardType: TextInputType.number,
                          onTap: () {
                            if (sel.semuaAyat) {
                              setState(() {
                                sel.semuaAyat = false;
                              });
                            }
                          },
                          onChanged: (val) {
                            final start = int.tryParse(val) ?? 1;
                            final end = int.tryParse(sel.ayatAkhirController.text) ?? sel.surah.ayatCount;
                            final isAll = (start == 1 && end == sel.surah.ayatCount);
                            if (sel.semuaAyat != isAll) {
                              setState(() {
                                sel.semuaAyat = isAll;
                              });
                            }
                          },
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontFamily: 'Poppins',
                            color: colors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12.w,
                              vertical: 10.h,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.inputHafalanForm.ayatAkhir,
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                    SizedBox(height: 4.h),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (sel.semuaAyat) {
                          setState(() {
                            sel.semuaAyat = false;
                          });
                        }
                        sel.ayatAkhirFocus.requestFocus();
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(8.r),
                          border: Border.all(color: colors.border, width: 1),
                        ),
                        child: TextField(
                          controller: sel.ayatAkhirController,
                          focusNode: sel.ayatAkhirFocus,
                          keyboardType: TextInputType.number,
                          onTap: () {
                            if (sel.semuaAyat) {
                              setState(() {
                                sel.semuaAyat = false;
                              });
                            }
                          },
                          onChanged: (val) {
                            final start = int.tryParse(sel.ayatAwalController.text) ?? 1;
                            final end = int.tryParse(val) ?? sel.surah.ayatCount;
                            final isAll = (start == 1 && end == sel.surah.ayatCount);
                            if (sel.semuaAyat != isAll) {
                              setState(() {
                                sel.semuaAyat = isAll;
                              });
                            }
                          },
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontFamily: 'Poppins',
                            color: colors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12.w,
                              vertical: 10.h,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget? _buildRubricIndicator(String text, AppColorSet colors) {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return null;
    final score = int.tryParse(cleanText);
    if (score == null || score < 1 || score > 100) return null;

    String label;
    Color textColor;
    Color bgColor;

    if (score >= 85) {
      label = t.laporanConfig.pdf.predikat.mumtaz;
      textColor = colors.primary;
      bgColor = colors.primary.withValues(alpha: 0.1);
    } else if (score >= 70) {
      label = t.laporanConfig.pdf.predikat.jayyid;
      textColor = const Color(0xFFF3722C);
      bgColor = const Color(0xFFF3722C).withValues(alpha: 0.1);
    } else {
      label = t.laporanConfig.pdf.predikat.maqbul;
      textColor = colors.red;
      bgColor = colors.red.withValues(alpha: 0.1);
    }

    return Container(
      margin: EdgeInsets.only(right: 8.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w700,
                color: textColor,
                fontFamily: 'Poppins',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Scoring field ──────────────────────────────────────────────────────────
  Widget _buildScoringField(
    String label,
    String scaleLabel,
    IconData icon,
    TextEditingController controller,
    AppColorSet colors, {
    String? errorText,
  }) {
    final hasError = errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: hasError ? colors.red : colors.textPrimary,
                fontFamily: 'Poppins',
              ),
            ),
            Text(
              scaleLabel,
              style: TextStyle(
                fontSize: 11.sp,
                color: colors.textSecondary,
                fontFamily: 'Poppins',
              ),
            ),
          ],
        ),
        SizedBox(height: 6.h),
        Container(
          decoration: BoxDecoration(
            color: hasError ? colors.red.withValues(alpha: 0.05) : colors.surface,
            borderRadius: BorderRadius.circular(8.r),
            border: Border.all(
              color: hasError ? colors.red : colors.border,
              width: hasError ? 1.5 : 1,
            ),
          ),
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            style: TextStyle(
              fontSize: 14.sp,
              fontFamily: 'Poppins',
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              prefixIcon: Icon(
                icon,
                size: 20.sp,
                color: hasError ? colors.red : colors.textSecondary,
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) =>
                    _buildRubricIndicator(value.text, colors) ??
                    const SizedBox.shrink(),
              ),
              suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16.w,
                vertical: 14.h,
              ),
            ),
          ),
        ),
        if (hasError) ...[
          SizedBox(height: 4.h),
          Row(
            children: [
              Icon(Icons.error_outline, size: 13.sp, color: colors.red),
              SizedBox(width: 4.w),
              Text(
                errorText,
                style: TextStyle(
                  fontSize: 11.sp,
                  color: colors.red,
                  fontFamily: 'Poppins',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  // ── Simple text field ──────────────────────────────────────────────────────
  Widget _buildTextField(
    String hint,
    TextEditingController controller,
    AppColorSet colors, {
    TextInputType keyboardType = TextInputType.text,
    bool readOnly = false,
    String? helperText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(8.r),
            border: Border.all(color: colors.border, width: 1),
          ),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            readOnly: readOnly,
            style: TextStyle(
              fontSize: 14.sp,
              fontFamily: 'Poppins',
              color: readOnly ? colors.textSecondary : colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                fontSize: 14.sp,
                fontFamily: 'Poppins',
                color: colors.textSecondary.withValues(alpha: 0.5),
              ),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16.w,
                vertical: 14.h,
              ),
            ),
          ),
        ),
        if (helperText != null) ...[
          SizedBox(height: 4.h),
          Text(
            helperText,
            style: TextStyle(
              fontSize: 11.sp,
              color: colors.textSecondary.withValues(alpha: 0.7),
              fontFamily: 'Poppins',
            ),
          ),
        ],
      ],
    );
  }
}

/// Dedicated StatefulWidget for the Surah & Juz picker bottom sheet so that
/// [_searchController] is strictly disposed in [State.dispose] *after* its
/// [TextField] has completely unmounted (avoiding "TextEditingController was
/// used after being disposed" during sheet dismiss animations or hot restart).
class _SurahPickerBottomSheet extends StatefulWidget {
  final List<SurahModel> surahList;
  final Set<int> initialSelectedIds;

  const _SurahPickerBottomSheet({
    required this.surahList,
    required this.initialSelectedIds,
  });

  @override
  State<_SurahPickerBottomSheet> createState() =>
      _SurahPickerBottomSheetState();
}

class _SurahPickerBottomSheetState extends State<_SurahPickerBottomSheet> {
  late final TextEditingController _searchController;
  late final Set<int> _tempSelected;
  String _searchQuery = '';
  int? _selectedJuz;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _tempSelected = Set<int>.from(widget.initialSelectedIds);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final filtered = widget.surahList.where((s) {
      if (_selectedJuz != null && !s.juzNumbers.contains(_selectedJuz)) {
        return false;
      }
      if (_searchQuery.isEmpty) return true;
      return s.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          s.id.toString().contains(_searchQuery);
    }).toList();

    final totalCount = _tempSelected.length;
    final allFilteredSelected =
        filtered.isNotEmpty && filtered.every((s) => _tempSelected.contains(s.id));

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      child: Column(
        children: [
          SizedBox(height: 20.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.inputHafalanForm.pilihDaftarSurat,
                        style: TextStyle(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          fontFamily: 'Poppins',
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        t.inputHafalanForm.pilihSatuAtauLebihSurat,
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: colors.textSecondary,
                          fontFamily: 'Poppins',
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Icon(
                    Icons.close,
                    size: 22.sp,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 16.h),
          // ── Juz Filter ──
          SizedBox(
            height: 40.h,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              itemCount: 31, // "Semua" + 30 Juz
              itemBuilder: (ctx, index) {
                final isSemua = index == 0;
                final juzNum = index;
                final isSelected =
                    isSemua ? _selectedJuz == null : _selectedJuz == juzNum;
                return Padding(
                  padding: EdgeInsets.only(right: 8.w),
                  child: ChoiceChip(
                    label: Text(
                      isSemua
                          ? t.inputHafalanForm.semua
                          : t.inputHafalanForm.juzLabel(juz: juzNum),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontFamily: 'Poppins',
                        fontWeight: FontWeight.w500,
                        color: isSelected ? Colors.white : colors.textPrimary,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: colors.primary,
                    backgroundColor: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    side: BorderSide(
                      color: isSelected ? colors.primary : colors.border,
                    ),
                    padding:
                        EdgeInsets.symmetric(horizontal: 4.w, vertical: 8.h),
                    onSelected: (_) {
                      setState(() {
                        _selectedJuz = isSemua ? null : juzNum;
                      });
                    },
                  ),
                );
              },
            ),
          ),
          SizedBox(height: 12.h),
          // ── Search Field ──
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w),
            child: Container(
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(8.r),
                border: Border.all(color: colors.border, width: 1),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontFamily: 'Poppins',
                  color: colors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: t.inputHafalanForm.cariNamaSurat,
                  hintStyle: TextStyle(
                    fontSize: 14.sp,
                    fontFamily: 'Poppins',
                    color: colors.textSecondary.withValues(alpha: 0.5),
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: colors.textSecondary,
                    size: 20.sp,
                  ),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 16.w,
                    vertical: 12.h,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 8.h),
          if (_selectedJuz != null && filtered.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 2.h, 20.w, 6.h),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${t.inputHafalanForm.juzLabel(juz: _selectedJuz!)} · ${filtered.length} Surat',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      setState(() {
                        if (allFilteredSelected) {
                          for (final s in filtered) {
                            _tempSelected.remove(s.id);
                          }
                        } else {
                          for (final s in filtered) {
                            _tempSelected.add(s.id);
                          }
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(20.r),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 5.h,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            allFilteredSelected
                                ? Icons.remove_done_rounded
                                : Icons.done_all_rounded,
                            size: 14.sp,
                            color: colors.primary,
                          ),
                          SizedBox(width: 5.w),
                          Text(
                            allFilteredSelected
                                ? 'Batal Pilih Semua'
                                : 'Pilih Semua',
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600,
                              color: colors.primary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.symmetric(horizontal: 20.w),
              itemCount: filtered.length,
              itemBuilder: (_, idx) {
                final surah = filtered[idx];
                final isSelected = _tempSelected.contains(surah.id);
                return InkWell(
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _tempSelected.remove(surah.id);
                      } else {
                        _tempSelected.add(surah.id);
                      }
                    });
                  },
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 14.h),
                    child: Row(
                      children: [
                        Container(
                          width: 36.w,
                          height: 36.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.primary.withValues(alpha: 0.08),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            surah.id.toString(),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                              color: colors.primary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ),
                        SizedBox(width: 14.w),
                        Expanded(
                          child: Text(
                            surah.name,
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w500,
                              color: colors.textPrimary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ),
                        Icon(
                          isSelected
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 24.sp,
                          color: isSelected ? colors.primary : colors.border,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
            child: PrimaryButton(
              width: double.infinity,
              height: 48.h,
              onPressed: totalCount > 0
                  ? () => Navigator.pop(context, Set<int>.from(_tempSelected))
                  : null,
              label: totalCount > 0
                  ? t.inputHafalanForm.konfirmasiPilihanCount(count: totalCount)
                  : t.inputHafalanForm.konfirmasiPilihan,
              borderRadius: 8.r,
            ),
          ),
        ],
      ),
    );
  }
}
