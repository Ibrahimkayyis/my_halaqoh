import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';
import 'package:my_halaqoh/src/core/router/app_router.dart';
import 'package:my_halaqoh/src/core/helpers/active_session_helper.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_model.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/presentation/cubits/absensi_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/presentation/cubits/absensi_state.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_state.dart';
import 'package:my_halaqoh/src/modules/guru_laporan/presentation/widgets/laporan_konfigurasi_sheet.dart';

/// Riwayat Absensi screen — individual student attendance history
@RoutePage()
class RiwayatAbsensiScreen extends StatefulWidget {
  final String name;
  final String nis;

  const RiwayatAbsensiScreen({
    super.key,
    @PathParam('name') required this.name,
    @PathParam('nis') required this.nis,
  });

  @override
  State<RiwayatAbsensiScreen> createState() => _RiwayatAbsensiScreenState();
}

class _RiwayatAbsensiScreenState extends State<RiwayatAbsensiScreen> {
  int _currentMonth = DateTime.now().month;
  int _currentYear = DateTime.now().year;

  List<String> get _dayNames => t.calendar.daysAbbrSundayFirst;

  late AbsensiCubit _absensiCubit;
  late final ScrollController _dayListScrollCtrl;

  // Resolved from the Halaqoh's program field in _loadData(). Defaults to
  // 'reguler' until the Halaqoh is loaded.
  String _effectiveProgramType = 'reguler';

  List<String> get _sessionKeys {
    if (_effectiveProgramType == 'takhassus') {
      return ['shubuh', 'dhuha', 'siang', 'ashar', 'maghrib'];
    }
    return ['shubuh', 'maghrib'];
  }

  List<String> get _sessionLabels {
    if (_effectiveProgramType == 'takhassus') {
      return ['P', 'D', 'S', 'A', 'M'];
    }
    return ['P', 'M'];
  }

  @override
  void initState() {
    super.initState();
    _absensiCubit = sl<AbsensiCubit>();
    _dayListScrollCtrl = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
      _scrollToAppropriateDay();
    });
  }

  void _scrollToAppropriateDay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_dayListScrollCtrl.hasClients) return;
      final now = DateTime.now();
      if (_currentMonth == now.month && _currentYear == now.year) {
        final cardWidth = (_effectiveProgramType == 'takhassus' ? 80.w : 72.w) + 10.w;
        final targetOffset = ((now.day - 1) * cardWidth) - 24.w;
        final maxOffset = _dayListScrollCtrl.position.maxScrollExtent;
        final clampedOffset = targetOffset.clamp(0.0, maxOffset);
        if (_dayListScrollCtrl.offset != clampedOffset) {
          _dayListScrollCtrl.animateTo(
            clampedOffset,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      } else {
        _dayListScrollCtrl.jumpTo(0.0);
      }
    });
  }

  void _loadData() {
    final linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context) ?? '';
    final halaqohState = context.read<HalaqohCubit>().state;

    HalaqohModel? myHalaqoh;
    halaqohState.maybeWhen(
      loaded: (list) {
        try {
          myHalaqoh = list.firstWhere((h) => h.guruId == linkedDocId);
        } catch (_) {}
      },
      orElse: () {},
    );

    if (myHalaqoh != null) {
      _absensiCubit.watchByHalaqoh(myHalaqoh!.id);
      // Resolve and cache the effective program type from the Halaqoh.
      final derived = myHalaqoh!.program == 'T' ? 'takhassus' : 'reguler';
      if (derived != _effectiveProgramType) {
        setState(() => _effectiveProgramType = derived);
      }
    }
  }

  @override
  void dispose() {
    _absensiCubit.close();
    _dayListScrollCtrl.dispose();
    super.dispose();
  }

  /// Build attendance data from real AbsensiModel records for this student + month
  Map<int, Map<String, String>> _buildAttendanceData(
    List<AbsensiModel> allRecords,
  ) {
    final data = <int, Map<String, String>>{};
    final keys = _sessionKeys;

    for (final record in allRecords) {
      if (record.tanggal.month != _currentMonth ||
          record.tanggal.year != _currentYear) {
        continue;
      }
      if (!keys.contains(record.sesi)) continue;

      final day = record.tanggal.day;

      // Find this student's entry in the record
      final entry = record.records.where((r) => r.nis == widget.nis);
      if (entry.isEmpty) continue;

      final status = entry.first.status;
      final statusCode = _statusToCode(status);

      data.putIfAbsent(day, () => {});
      data[day]![record.sesi] = statusCode;
    }

    return data;
  }

  String _statusToCode(String status) {
    switch (status) {
      case 'hadir':
        return 'H';
      case 'sakit':
        return 'S';
      case 'izin':
        return 'I';
      case 'alfa':
        return 'A';
      default:
        return '-';
    }
  }

  List<AbsensiModel> _buildBadalRecords(List<AbsensiModel> allRecords) {
    final keys = _sessionKeys;
    final list = allRecords.where((record) {
      if (!record.isBadal) return false;
      if (record.tanggal.month != _currentMonth ||
          record.tanggal.year != _currentYear) {
        return false;
      }
      if (!keys.contains(record.sesi)) return false;
      return record.records.any((r) => r.nis == widget.nis);
    }).toList();
    list.sort((a, b) => b.tanggal.compareTo(a.tanggal));
    return list;
  }

  String _sesiLabel(String sesi) {
    switch (sesi) {
      case 'shubuh':
        return t.detailAbsensiHariIni.sessions.pagi;
      case 'dhuha':
        return t.detailAbsensiHariIni.sessions.dhuha;
      case 'siang':
        return t.detailAbsensiHariIni.sessions.siang;
      case 'ashar':
        return t.detailAbsensiHariIni.sessions.ashar;
      case 'maghrib':
        return t.detailAbsensiHariIni.sessions.malam;
      default:
        return sesi;
    }
  }

  Map<String, int> _computeStats(Map<int, Map<String, String>> attendanceData) {
    int hadir = 0, sakit = 0, izin = 0, alfa = 0;
    for (final data in attendanceData.values) {
      for (final status in data.values) {
        switch (status) {
          case 'H':
            hadir++;
            break;
          case 'S':
            sakit++;
            break;
          case 'I':
            izin++;
            break;
          case 'A':
            alfa++;
            break;
        }
      }
    }
    return {
      'hadir': hadir,
      'sakit': sakit,
      'izin': izin,
      'alfa': alfa,
    };
  }

  void _prevMonth() {
    setState(() {
      _currentMonth--;
      if (_currentMonth < 1) {
        _currentMonth = 12;
        _currentYear--;
      }
    });
    _scrollToAppropriateDay();
  }

  void _nextMonth() {
    setState(() {
      _currentMonth++;
      if (_currentMonth > 12) {
        _currentMonth = 1;
        _currentYear++;
      }
    });
    _scrollToAppropriateDay();
  }

  String _getDayName(int day) {
    final date = DateTime(_currentYear, _currentMonth, day);
    return _dayNames[date.weekday % 7];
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

    return BlocProvider.value(
      value: _absensiCubit,
      child: BlocBuilder<AbsensiCubit, AbsensiState>(
        builder: (context, absensiState) {
          List<AbsensiModel> allRecords = [];
          String? errorMsg;
          absensiState.maybeWhen(
            loaded: (data) => allRecords = data,
            error: (msg) => errorMsg = msg,
            orElse: () {},
          );

          if (errorMsg != null) {
            return Scaffold(
              appBar: AppBar(title: Text(t.riwayatAbsensi.title)),
              body: Center(
                child: Text(
                  t.riwayatAbsensi.error(message: errorMsg!),
                  style: TextStyle(color: Colors.red),
                ),
              ),
            );
          }

          final attendanceData = _buildAttendanceData(allRecords);
          final stats = _computeStats(attendanceData);
          final badalRecords = _buildBadalRecords(allRecords);
          final badalDays = badalRecords.map((r) => r.tanggal.day).toSet();

          return Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(
              backgroundColor: colors.background,
              elevation: 0,
              leading: IconButton(
                icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                onPressed: () => Navigator.of(context).pop(),
              ),
              title: Text(
                t.riwayatAbsensi.title,
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                  fontFamily: 'Poppins',
                ),
              ),
              centerTitle: false,
            ),
            body: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 16.h),

                  // ── Profile Context Header ──
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20.w),
                    child: SantriContextHeader(
                      name: santri?.nama ?? widget.name,
                      nis: santri?.nis ?? widget.nis,
                      subtitle: santri != null && santri!.kelas.isNotEmpty
                          ? 'Kelas ${santri!.kelas}${santri!.program}'
                          : null,
                      profilePictureUrl: santri?.profilePicture,
                    ),
                  ),
                  SizedBox(height: 22.h),

                  // ── Month navigator ──
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Row(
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
                            _scrollToAppropriateDay();
                          },
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // ── Summary stats ──
                  AttendanceSummaryCard(
                    stats: stats,
                    margin: EdgeInsets.symmetric(horizontal: 20.w),
                  ),
                  SizedBox(height: 20.h),

                  // ── Day cards ──
                  SizedBox(
                    height: _effectiveProgramType == 'takhassus'
                        ? 350.h
                        : 200.h,
                    child: Builder(
                      builder: (context) {
                        final totalDays = DateUtils.getDaysInMonth(
                           _currentYear,
                          _currentMonth,
                        );
                        final daysList = List.generate(
                          totalDays,
                          (index) => index + 1,
                        );

                        return ListView.builder(
                          controller: _dayListScrollCtrl,
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(horizontal: 24.w),
                          itemCount: daysList.length,
                          itemBuilder: (context, index) {
                            final day = daysList[index];
                            final data =
                                attendanceData[day] ?? <String, String>{};
                            return _buildDayCard(
                              day,
                              _getDayName(day),
                              data,
                              colors,
                              isBadalDay: badalDays.contains(day),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  SizedBox(height: 8.h),

                  // ── Swipe hint ──
                  Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24.w),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.chevron_left,
                            size: 16.sp,
                            color: colors.textSecondary.withValues(alpha: 0.5),
                          ),
                          Flexible(
                            child: Text(
                              t.riwayatAbsensi.geserHint,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: colors.textSecondary.withValues(
                                  alpha: 0.5,
                                ),
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 16.sp,
                            color: colors.textSecondary.withValues(alpha: 0.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // ── Action buttons (Kalender & Download) ──
                  AttendanceActionRow(
                    margin: EdgeInsets.symmetric(horizontal: 20.w),
                    onViewCalendar: () {
                      context.router.push(
                        KalenderAbsensiRoute(
                          name: widget.name,
                          nis: widget.nis,
                        ),
                      );
                    },
                    onDownloadReport: () {
                      // Resolve the teacher's halaqoh from the global cubit
                      HalaqohModel? myHalaqoh;
                      final linkedDocId =
                          ActiveSessionHelper.getActiveLinkedDocId(context) ??
                          '';
                      context.read<HalaqohCubit>().state.maybeWhen(
                        loaded: (list) {
                          try {
                            myHalaqoh = list.firstWhere(
                              (h) => h.guruId == linkedDocId,
                            );
                          } catch (_) {}
                        },
                        orElse: () {},
                      );

                      LaporanKonfigurasiSheet.show(
                        context,
                        records: allRecords,
                        santriName: widget.name,
                        santriNis: widget.nis,
                        programType: _effectiveProgramType,
                        halaqoh: myHalaqoh,
                        initialMonth: _currentMonth,
                        initialYear: _currentYear,
                      );
                    },
                  ),
                  SizedBox(height: 16.h),

                  // ── Keterangan Card ──
                  AttendanceLegendCard(
                    programType: _effectiveProgramType,
                    margin: EdgeInsets.symmetric(horizontal: 20.w),
                  ),
                  if (badalRecords.isNotEmpty) ...[
                    SizedBox(height: 16.h),
                    _buildBadalHistoryCard(badalRecords, colors),
                  ],
                  SizedBox(height: 24.h),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDayCard(
    int day,
    String dayName,
    Map<String, String> data,
    AppColorSet colors, {
    bool isBadalDay = false,
  }) {
    final keys = _sessionKeys;
    final labels = _sessionLabels;

    return Container(
      width: _effectiveProgramType == 'takhassus' ? 80.w : 72.w,
      margin: EdgeInsets.only(right: 10.w),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14.r),
        border: isBadalDay
            ? Border.all(color: colors.warning.withValues(alpha: 0.6), width: 1.2)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 6.w),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    dayName,
                    style: TextStyle(
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    day.toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                  SizedBox(height: 8.h),
                  ...List.generate(keys.length, (i) {
                    return Column(
                      children: [
                        Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                            fontFamily: 'Poppins',
                          ),
                        ),
                        SizedBox(height: 2.h),
                        _buildStatusBadge(data[keys[i]] ?? '-', colors),
                        if (i < keys.length - 1) SizedBox(height: 4.h),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ),
          if (isBadalDay)
            Positioned(
              top: 6.h,
              right: 6.w,
              child: Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(
                  color: colors.warning,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBadalHistoryCard(
    List<AbsensiModel> badalRecords,
    AppColorSet colors,
  ) {
    const monthAbbr = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 20.w),
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: colors.border),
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
                  color: colors.warning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Icon(
                  Icons.swap_horiz_rounded,
                  size: 16.sp,
                  color: colors.textPrimary,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'Sesi Dibadalkan Bulan Ini',
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    fontFamily: 'Poppins',
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          ...List.generate(badalRecords.length, (i) {
            final record = badalRecords[i];
            final dateLabel =
                '${record.tanggal.day} ${monthAbbr[record.tanggal.month - 1]} ${record.tanggal.year}';
            final badalName =
                (record.badalGuruNama?.trim().isNotEmpty ?? false)
                    ? record.badalGuruNama!.trim()
                    : 'Guru Badal';

            return Padding(
              padding: EdgeInsets.only(
                bottom: i < badalRecords.length - 1 ? 10.h : 0,
              ),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.all(12.w),
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: BorderRadius.circular(10.r),
                  border: Border.all(color: colors.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$dateLabel • Sesi ${_sesiLabel(record.sesi)}',
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                        fontFamily: 'Poppins',
                      ),
                    ),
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
                            Icons.person_outline_rounded,
                            size: 13.sp,
                            color: colors.textPrimary,
                          ),
                          SizedBox(width: 4.w),
                          Flexible(
                            child: Text(
                              'Dibadalkan: $badalName',
                              softWrap: true,
                              style: TextStyle(
                                fontSize: 11.sp,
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
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status, AppColorSet colors) {
    Color bgColor;
    String label;
    switch (status) {
      case 'H':
        bgColor = colors.primary;
        label = 'H';
        break;
      case 'S':
        bgColor = colors.yellow;
        label = 'S';
        break;
      case 'I':
        bgColor = colors.blue;
        label = 'I';
        break;
      case 'A':
        bgColor = colors.red;
        label = 'A';
        break;
      default:
        bgColor = colors.border;
        label = '-';
    }
    return Container(
      width: 28.w,
      height: 28.w,
      decoration: BoxDecoration(shape: BoxShape.circle, color: bgColor),
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontFamily: 'Poppins',
          ),
        ),
      ),
    );
  }
}

