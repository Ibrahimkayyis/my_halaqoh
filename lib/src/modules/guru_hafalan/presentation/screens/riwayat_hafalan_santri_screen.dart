import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/router/app_router.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/domain/models/hafalan_santri_model.dart';
import 'package:my_halaqoh/src/modules/guru_hafalan/presentation/cubits/riwayat_hafalan_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_state.dart';
import 'package:my_halaqoh/src/core/helpers/active_session_helper.dart';
import 'package:my_halaqoh/src/modules/guru_laporan/presentation/widgets/laporan_konfigurasi_hafalan_sheet.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Helper class: groups multiple HafalanSantriModel records that belong to the
// same submission (same date + type + scores) into one logical unit.
// ─────────────────────────────────────────────────────────────────────────────
class _SubmissionGroup {
  final DateTime tanggalSetoran;
  final String jenis;
  final int nilaiKelancaran;
  final int nilaiTajwid;
  final List<HafalanSantriModel> records;

  _SubmissionGroup({
    required this.tanggalSetoran,
    required this.jenis,
    required this.nilaiKelancaran,
    required this.nilaiTajwid,
    required this.records,
  });

  int get avgScore => ((nilaiKelancaran + nilaiTajwid) / 2).round();

  bool get isBadal => records.any((r) => r.isBadal);

  String? get badalGuruNama {
    for (final r in records) {
      if (r.isBadal && (r.badalGuruNama?.trim().isNotEmpty ?? false)) {
        return r.badalGuruNama!.trim();
      }
    }
    return null;
  }

  /// Returns a display string for the surah range.
  /// Single surah: "Al-Mulk (Ayat 1-30)"
  /// Multiple surahs: "Al-Mulk — An-Nas"
  String get surahDisplay {
    if (records.length == 1) {
      return records.first.surahName;
    }
    // Sort by surahId to show range correctly
    final sorted = List<HafalanSantriModel>.from(records)
      ..sort((a, b) => a.surahId.compareTo(b.surahId));
    return '${sorted.first.surahName} — ${sorted.last.surahName}';
  }

  /// Returns a subtitle with ayat details
  String get ayatDisplay {
    if (records.length == 1) {
      final r = records.first;
      return t.riwayatHafalanSantri.ayatRange(start: r.ayatMulai, end: r.ayatSelesai);
    }
    return t.riwayatHafalanSantri.suratCount(count: records.length);
  }

  /// Returns detailed per-surah lines for expanded view
  List<String> get detailLines {
    final sorted = List<HafalanSantriModel>.from(records)
      ..sort((a, b) => a.surahId.compareTo(b.surahId));
    return sorted
        .map((r) => '${r.surahName} (${r.ayatMulai}-${r.ayatSelesai})')
        .toList();
  }
}

/// Groups a flat list of records into submission groups.
/// Records are considered part of the same submission if they share
/// the same tanggalSetoran, jenis, nilaiKelancaran, and nilaiTajwid.
List<_SubmissionGroup> _groupIntoSubmissions(List<HafalanSantriModel> records) {
  final Map<String, List<HafalanSantriModel>> grouped = {};

  for (final record in records) {
    // Build a composite key from shared submission attributes
    final key =
        '${record.tanggalSetoran.toIso8601String()}_${record.jenis}_${record.nilaiKelancaran}_${record.nilaiTajwid}';
    grouped.putIfAbsent(key, () => []).add(record);
  }

  final groups = grouped.entries.map((entry) {
    final list = entry.value;
    return _SubmissionGroup(
      tanggalSetoran: list.first.tanggalSetoran,
      jenis: list.first.jenis,
      nilaiKelancaran: list.first.nilaiKelancaran,
      nilaiTajwid: list.first.nilaiTajwid,
      records: list,
    );
  }).toList();

  // Sort by date descending (newest first)
  groups.sort((a, b) => b.tanggalSetoran.compareTo(a.tanggalSetoran));
  return groups;
}

/// Riwayat Hafalan Santri — individual student memorization history
@RoutePage()
class RiwayatHafalanSantriScreen extends StatefulWidget
    implements AutoRouteWrapper {
  final String santriId;
  final String name;
  final String nis;

  const RiwayatHafalanSantriScreen({
    super.key,
    required this.santriId,
    required this.name,
    required this.nis,
  });

  @override
  Widget wrappedRoute(BuildContext context) {
    return BlocProvider(
      create: (context) => sl<RiwayatHafalanCubit>(),
      child: this,
    );
  }

  @override
  State<RiwayatHafalanSantriScreen> createState() =>
      _RiwayatHafalanSantriScreenState();
}

class _RiwayatHafalanSantriScreenState
    extends State<RiwayatHafalanSantriScreen> {
  late int _currentMonth;
  late int _currentYear;

  List<String> get _dayNames => t.mutabaahSantri.dayNames;

  int? _expandedIndex;

  List<String> get _filterOptions => [
    t.riwayatHafalanSantri.filterSemuaTipe,
    t.riwayatHafalanSantri.filterHafalanBaru,
    t.riwayatHafalanSantri.filterMurajaah,
  ];
  int _selectedFilterIndex = 0;
  bool _isStatsExpanded = false;

  String get _filterKey {
    if (_selectedFilterIndex == 1) return 'Ziyadah';
    if (_selectedFilterIndex == 2) return 'Murajaah';
    return 'semua';
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _currentMonth = now.month;
    _currentYear = now.year;
    _loadData();
  }

  void _loadData() {
    context.read<RiwayatHafalanCubit>().watchRiwayat(
      widget.santriId,
      _currentMonth,
      _currentYear,
    );
  }

  void _prevMonth() {
    setState(() {
      _currentMonth--;
      if (_currentMonth < 1) {
        _currentMonth = 12;
        _currentYear--;
      }
    });
    _loadData();
  }

  void _nextMonth() {
    setState(() {
      _currentMonth++;
      if (_currentMonth > 12) {
        _currentMonth = 1;
        _currentYear++;
      }
    });
    _loadData();
  }

  String _getDayName(DateTime date) {
    return _dayNames[date.weekday % 7];
  }

  /// Filter the loaded data based on filter selection
  List<HafalanSantriModel> _applyFilter(List<HafalanSantriModel> data) {
    if (_filterKey == 'semua') return data;
    return data.where((r) => r.jenis == _filterKey).toList();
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

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
          children: [
            // ── AppBar ──
            Padding(
              padding: EdgeInsets.only(left: 8.w, top: 8.h, right: 24.w),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  SizedBox(width: 4.w),
                  Text(
                    t.riwayatHafalanSantri.title,
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 8.h),

            // ── Content ──
            Expanded(
              child: BlocBuilder<RiwayatHafalanCubit, RiwayatHafalanState>(
                builder: (context, state) {
                  return state.when(
                    initial: () => const SizedBox.shrink(),
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (msg) => Center(
                      child: Text(
                        msg,
                        style: TextStyle(
                          color: colors.red,
                          fontFamily: 'Poppins',
                          fontSize: 14.sp,
                        ),
                      ),
                    ),
                    loaded: (allRecords) {
                      final filtered = _applyFilter(allRecords);
                      final groups = _groupIntoSubmissions(filtered);

                      // Count submissions (groups), not individual records
                      final allGroups = _groupIntoSubmissions(allRecords);
                      final totalBaru = allGroups
                          .where((g) => g.jenis == 'Ziyadah')
                          .length;
                      final totalMurajaah = allGroups
                          .where((g) => g.jenis == 'Murajaah')
                          .length;

                      return SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(height: 16.h),

                            // Profile Context Header
                            SantriContextHeader(
                              name: santri?.nama ?? widget.name,
                              nis: santri?.nis ?? widget.nis,
                              subtitle: santri != null && santri!.kelas.isNotEmpty
                                  ? 'Kelas ${santri!.kelas}${santri!.program}'
                                  : null,
                              profilePictureUrl: santri?.profilePicture,
                            ),
                            SizedBox(height: 22.h),

                            // ── Month navigator ──
                            Row(
                              children: [
                                Expanded(
                                  child: AppMonthSelector(
                                    month: _currentMonth,
                                    year: _currentYear,
                                    onPrev: _prevMonth,
                                    onNext: _nextMonth,
                                  ),
                                ),
                                SizedBox(width: 10.w),
                                AppCalendarPickerButton(
                                  currentMonth: _currentMonth,
                                  currentYear: _currentYear,
                                  onSelected: (month, year) {
                                    setState(() {
                                      _currentMonth = month;
                                      _currentYear = year;
                                    });
                                    _loadData();
                                  },
                                ),
                              ],
                            ),
                            SizedBox(height: 16.h),

                            // Stats cards — IntrinsicHeight memastikan kedua card
                            // sama tingginya meski label berbeda panjang.
                            _buildCombinedStatCard(
                              totalBaru,
                              totalMurajaah,
                              colors,
                            ),
                            SizedBox(height: 20.h),

                            // ── Section Header: Setoran Terbaru ──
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
                                  'Setoran Terbaru',
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                    fontFamily: 'Poppins',
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 12.h),

                            // ── Filter Segmented Chips ──
                            Row(
                              children: [
                                _buildFilterChip(
                                  0,
                                  _filterOptions[0],
                                  colors,
                                ),
                                SizedBox(width: 8.w),
                                _buildFilterChip(
                                  1,
                                  _filterOptions[1],
                                  colors,
                                ),
                                SizedBox(width: 8.w),
                                _buildFilterChip(
                                  2,
                                  _filterOptions[2],
                                  colors,
                                ),
                              ],
                            ),
                            SizedBox(height: 14.h),

                            // Records list (grouped by submission)
                            if (groups.isEmpty)
                              Padding(
                                padding: EdgeInsets.symmetric(vertical: 40.h),
                                child: Center(
                                  child: Text(
                                    t.riwayatHafalanSantri.belumAdaDataBulanIni,
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      color: colors.textSecondary,
                                      fontFamily: 'Poppins',
                                    ),
                                  ),
                                ),
                              )
                            else ...[
                              ...groups
                                  .take(5)
                                  .toList()
                                  .asMap()
                                  .entries
                                  .map(
                                    (e) => _buildGroupCard(
                                        e.value, e.key, colors),
                                  ),
                              if (groups.length > 5) ...[
                                SizedBox(height: 10.h),
                                SizedBox(
                                  width: double.infinity,
                                  height: 44.h,
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      context.pushRoute(
                                        MutabaahSantriRoute(
                                          santriId: widget.santriId,
                                          name: widget.name,
                                          nis: widget.nis,
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      Icons.menu_book_outlined,
                                      size: 16.sp,
                                      color: colors.primary,
                                    ),
                                    label: Text(
                                      t.riwayatHafalanSantri.lihatSemuaSetoran(
                                        count: groups.length,
                                      ),
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w600,
                                        color: colors.primary,
                                        fontFamily: 'Poppins',
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(
                                        color: colors.primary
                                            .withValues(alpha: 0.3),
                                        width: 1.2,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(8.r),
                                      ),
                                      backgroundColor: colors.primary
                                          .withValues(alpha: 0.04),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                            SizedBox(height: 80.h),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      ExpandableFabMenu(
        items: [
          ExpandableFabItem(
            icon: Icons.analytics_outlined,
            label: 'Lihat Progress',
            onTap: () {
              context.router.push(
                ProgressHafalanPerJuzRoute(
                  santriId: widget.santriId,
                  name: widget.name,
                  nis: widget.nis,
                ),
              );
            },
          ),
          ExpandableFabItem(
            icon: Icons.menu_book_outlined,
            label: 'Buka Mutaba\'ah',
            onTap: () {
              context.router.push(
                MutabaahSantriRoute(
                  santriId: widget.santriId,
                  name: widget.name,
                  nis: widget.nis,
                ),
              );
            },
          ),
          ExpandableFabItem(
            icon: Icons.download_rounded,
            label: 'Unduh Laporan',
            onTap: () {
              HalaqohModel? myHalaqoh;
              final linkedDocId =
                  ActiveSessionHelper.getActiveLinkedDocId(context) ?? '';
              context.read<HalaqohCubit>().state.maybeWhen(
                loaded: (list) {
                  try {
                    myHalaqoh =
                        list.firstWhere((h) => h.guruId == linkedDocId);
                  } catch (_) {}
                },
                orElse: () {},
              );
              LaporanKonfigurasiHafalanSheet.show(
                context,
                santriId: widget.santriId,
                santriName: widget.name,
                santriNis: widget.nis,
                halaqoh: myHalaqoh,
                initialMonth: _currentMonth,
                initialYear: _currentYear,
              );
            },
          ),
        ],
      ),
        ],
      ),
    );
  }


  Widget _buildFilterChip(int index, String label, AppColorSet colors) {
    final isSelected = _selectedFilterIndex == index;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedFilterIndex = index;
              _expandedIndex = null;
            });
          },
          borderRadius: BorderRadius.circular(8.r),
          child: Container(
            height: 34.h,
            decoration: BoxDecoration(
              color: isSelected
                  ? colors.primary.withValues(alpha: 0.1)
                  : colors.surface,
              borderRadius: BorderRadius.circular(8.r),
              border: Border.all(
                color: isSelected
                    ? colors.primary
                    : colors.border.withValues(alpha: 0.7),
                width: isSelected ? 1.2 : 0.8,
              ),
            ),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? colors.primary : colors.textSecondary,
                  fontFamily: 'Poppins',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCombinedStatCard(
    int totalBaru,
    int totalMurajaah,
    AppColorSet colors,
  ) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _isStatsExpanded = !_isStatsExpanded;
        });
      },
      child: AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: 20.h, horizontal: 16.w),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: colors.border.withValues(alpha: 0.5),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Chip
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 16.w,
                  vertical: 6.h,
                ),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20.r),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.analytics_outlined,
                      size: 16.sp,
                      color: colors.primary,
                    ),
                    SizedBox(width: 6.w),
                    Text(
                      t.riwayatHafalanSantri.totalTatapMuka,
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                        fontFamily: 'Poppins',
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 20.h),
              if (!_isStatsExpanded) ...[
                // Collapsed View (Single Total)
                Text(
                  '${totalBaru + totalMurajaah}',
                  style: TextStyle(
                    fontSize: 28.sp,
                    fontWeight: FontWeight.w800,
                    color: colors.primary,
                    fontFamily: 'Poppins',
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  t.riwayatHafalanSantri.tatapMukaLabel,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                    fontFamily: 'Poppins',
                  ),
                ),
                SizedBox(height: 12.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      t.riwayatHafalanSantri.tapForDetails,
                      style: TextStyle(
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary.withValues(alpha: 0.7),
                        fontFamily: 'Poppins',
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 14.sp,
                      color: colors.textSecondary.withValues(alpha: 0.7),
                    ),
                  ],
                ),
              ] else ...[
                // Expanded View (Breakdown)
                Row(
                  children: [
                    // Hafalan Baru
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            '$totalBaru',
                            style: TextStyle(
                              fontSize: 28.sp,
                              fontWeight: FontWeight.w800,
                              color: colors.primary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            t.riwayatHafalanSantri.hafalanBaru,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w500,
                              color: colors.textSecondary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Divider
                    Container(
                      height: 36.h,
                      width: 1,
                      color: colors.border.withValues(alpha: 0.5),
                    ),
                    // Muraja'ah
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            '$totalMurajaah',
                            style: TextStyle(
                              fontSize: 28.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFFF3722C), // Orange
                              fontFamily: 'Poppins',
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            t.riwayatHafalanSantri.murajaah,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w500,
                              color: colors.textSecondary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      t.riwayatHafalanSantri.tapToClose,
                      style: TextStyle(
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary.withValues(alpha: 0.7),
                        fontFamily: 'Poppins',
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 14.sp,
                      color: colors.textSecondary.withValues(alpha: 0.7),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupCard(
    _SubmissionGroup group,
    int index,
    AppColorSet colors,
  ) {
    const monthAbbr = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dayName = _getDayName(group.tanggalSetoran);
    final formattedDate = '$dayName, ${group.tanggalSetoran.day} ${monthAbbr[group.tanggalSetoran.month - 1]}';
    final isZiyadah = group.jenis == 'Ziyadah';
    final isExpanded = _expandedIndex == index;
    final hasMultiple = group.records.length > 1;

    return GestureDetector(
      onTap: hasMultiple
          ? () {
              setState(() {
                _expandedIndex = isExpanded ? null : index;
              });
            }
          : null,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        child: Container(
          margin: EdgeInsets.only(bottom: 8.h),
          padding: EdgeInsets.symmetric(
            horizontal: 16.w,
            vertical: 14.h,
          ),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: isDark
                  ? colors.border
                  : colors.border.withValues(alpha: 0.6),
              width: 0.8,
            ),
            boxShadow: isDark
                ? []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Surah info & tags
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Row 1: Type label (Hafalan Baru / Muraja'ah) + Multiple surah chip + Date
                        Wrap(
                          spacing: 6.w,
                          runSpacing: 4.h,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6.w,
                                vertical: 2.h,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primary.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(4.r),
                              ),
                              child: Text(
                                isZiyadah
                                    ? t.riwayatHafalanSantri.hafalanBaru
                                    : t.riwayatHafalanSantri.murajaah,
                                style: textTheme.labelSmall?.copyWith(
                                      fontSize: 9.5.sp,
                                      fontWeight: FontWeight.w600,
                                      color: colors.primary,
                                    ) ??
                                    TextStyle(
                                      fontSize: 9.5.sp,
                                      fontWeight: FontWeight.w600,
                                      color: colors.primary,
                                      fontFamily: 'Poppins',
                                    ),
                              ),
                            ),
                            if (hasMultiple)
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6.w,
                                  vertical: 2.h,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(4.r),
                                ),
                                child: Text(
                                  t.riwayatHafalanSantri.suratCount(count: group.records.length),
                                  style: textTheme.labelSmall?.copyWith(
                                        fontSize: 9.5.sp,
                                        fontWeight: FontWeight.w600,
                                        color: colors.primary,
                                      ) ??
                                      TextStyle(
                                        fontSize: 9.5.sp,
                                        fontWeight: FontWeight.w600,
                                        color: colors.primary,
                                        fontFamily: 'Poppins',
                                      ),
                                ),
                              ),
                            Text(
                              formattedDate,
                              style: textTheme.labelSmall?.copyWith(
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textSecondary,
                                  ) ??
                                  TextStyle(
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textSecondary,
                                    fontFamily: 'Poppins',
                                  ),
                            ),
                          ],
                        ),
                        SizedBox(height: 4.h),

                        // Row 2: Surah Name (Prominent bold text)
                        Text(
                          group.surahDisplay,
                          style: textTheme.titleMedium?.copyWith(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                height: 1.25,
                              ) ??
                              TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                fontFamily: 'Poppins',
                                height: 1.25,
                              ),
                          softWrap: true,
                        ),
                        SizedBox(height: 3.h),

                        // Row 3: Ayat details
                        Text(
                          group.ayatDisplay,
                          style: textTheme.bodySmall?.copyWith(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w400,
                                color: colors.textSecondary,
                              ) ??
                              TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w400,
                                color: colors.textSecondary,
                                fontFamily: 'Poppins',
                              ),
                          softWrap: true,
                        ),
                        if (group.isBadal) ...[
                          SizedBox(height: 6.h),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 8.w,
                              vertical: 4.h,
                            ),
                            decoration: BoxDecoration(
                              color: colors.warning.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6.r),
                              border: Border.all(
                                color: colors.warning.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 13.sp,
                                  color: colors.textPrimary,
                                ),
                                SizedBox(width: 4.w),
                                Flexible(
                                  child: Text(
                                    'Dibadalkan: ${group.badalGuruNama ?? 'Guru Badal'}',
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 10.5.sp,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                      fontFamily: 'Poppins',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 12.w),

                  // Numeric Score Pill
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 4.h,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(8.r),
                      border: Border.all(
                        color: colors.border,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      '${group.avgScore}',
                      style: textTheme.titleSmall?.copyWith(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ) ??
                          TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                            fontFamily: 'Poppins',
                          ),
                    ),
                  ),

                  // Expand icon if has multiple surahs
                  if (hasMultiple) ...[
                    SizedBox(width: 4.w),
                    AnimatedRotation(
                      turns: isExpanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20.sp,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                  SizedBox(width: 4.w),

                  // ── Action Menu (Ubah & Hapus) ──
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert,
                      size: 20.sp,
                      color: colors.textSecondary,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    color: colors.surface,
                    elevation: 3,
                    onSelected: (value) async {
                      if (value == 'edit') {
                        final first = group.records.first;
                        context.pushRoute(
                          InputHafalanRoute(
                            santriId: widget.santriId,
                            name: widget.name,
                            nis: widget.nis,
                            halaqohId: first.halaqohId,
                            guruId: first.guruId,
                            editRecords: group.records,
                          ),
                        );
                      } else if (value == 'delete') {
                        final confirmed = await ConfirmDeleteDialog.show(
                          context,
                          title: t.riwayatHafalanSantri.hapusSetoranTitle,
                          message: t.riwayatHafalanSantri.hapusSetoranMessage(
                            surah: group.surahDisplay,
                            tanggal: formattedDate,
                          ),
                        );
                        if (confirmed && mounted) {
                          final messenger = ScaffoldMessenger.of(context);
                          final cubit = context.read<RiwayatHafalanCubit>();

                          final success =
                              await cubit.deleteSubmissionGroup(group.records);

                          if (mounted) {
                            if (success) {
                              AppSnackBar.showSuccess(
                                context,
                                messenger: messenger,
                                message: t.riwayatHafalanSantri.deleteSuccess,
                              );
                            } else {
                              AppSnackBar.showError(
                                context,
                                messenger: messenger,
                                message: t.riwayatHafalanSantri.deleteFailed,
                              );
                            }
                          }
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'edit',
                        height: 40.h,
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_outlined,
                              size: 18.sp,
                              color: colors.textPrimary,
                            ),
                            SizedBox(width: 10.w),
                            Text(
                              t.riwayatHafalanSantri.ubahSetoran,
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
                      PopupMenuItem(
                        value: 'delete',
                        height: 40.h,
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              size: 18.sp,
                              color: colors.red,
                            ),
                            SizedBox(width: 10.w),
                            Text(
                              t.riwayatHafalanSantri.hapusSetoran,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w500,
                                color: colors.red,
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              // ── Expanded detail: show each surah in the group ──
              if (isExpanded && hasMultiple) ...[
                SizedBox(height: 10.h),
                Divider(
                  color: colors.border.withValues(alpha: 0.6),
                  height: 1,
                ),
                SizedBox(height: 8.h),
                ...group.detailLines.map(
                  (line) => Padding(
                    padding: EdgeInsets.symmetric(vertical: 2.5.h, horizontal: 2.w),
                    child: Row(
                      children: [
                        Container(
                          width: 4.5.w,
                          height: 4.5.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.primary.withValues(alpha: 0.7),
                          ),
                        ),
                        SizedBox(width: 8.w),
                        Expanded(
                          child: Text(
                            line,
                            style: textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5.sp,
                                  color: colors.textSecondary,
                                ) ??
                                TextStyle(
                                  fontSize: 11.5.sp,
                                  color: colors.textSecondary,
                                  fontFamily: 'Poppins',
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
