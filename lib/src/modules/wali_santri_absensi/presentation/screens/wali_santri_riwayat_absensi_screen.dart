import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/router/app_router.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_state.dart';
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

/// Riwayat Absensi screen — individual student attendance history
@RoutePage()
class WaliSantriRiwayatAbsensiScreen extends StatefulWidget {
  final String name;
  final String nis;
  final String programType;

  const WaliSantriRiwayatAbsensiScreen({
    super.key,
    @PathParam('name') required this.name,
    @PathParam('nis') required this.nis,
    @PathParam('programType') this.programType = 'reguler',
  });

  @override
  State<WaliSantriRiwayatAbsensiScreen> createState() =>
      _WaliSantriRiwayatAbsensiScreenState();
}

class _WaliSantriRiwayatAbsensiScreenState
    extends State<WaliSantriRiwayatAbsensiScreen>
    with AutomaticKeepAliveClientMixin {
  int _currentMonth = DateTime.now().month;
  int _currentYear = DateTime.now().year;

  @override
  bool get wantKeepAlive => true;

  List<String> get _dayNames => [
    t.kalenderAbsensi.aha,
    t.kalenderAbsensi.sen,
    t.kalenderAbsensi.sel,
    t.kalenderAbsensi.rab,
    t.kalenderAbsensi.kam,
    t.kalenderAbsensi.jum,
    t.kalenderAbsensi.sab,
  ];

  late AbsensiCubit _absensiCubit;
  late final ScrollController _dayListScrollCtrl;
  String? _watchedHalaqohId;

  List<String> get _sessionKeys {
    if (widget.programType == 'takhassus') {
      return ['shubuh', 'dhuha', 'siang', 'ashar', 'maghrib'];
    }
    return ['shubuh', 'maghrib'];
  }

  List<String> get _sessionLabels {
    if (widget.programType == 'takhassus') {
      return t.riwayatAbsensi.abbrTakhassus;
    }
    return t.riwayatAbsensi.abbrReguler;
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
        final cardWidth = (widget.programType == 'takhassus' ? 80.w : 72.w) + 10.w;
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

  @override
  void dispose() {
    _absensiCubit.close();
    _dayListScrollCtrl.dispose();
    super.dispose();
  }

  void _loadData() {
    if (!mounted) return;
    final linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context) ?? '';
    final halaqohState = context.read<HalaqohCubit>().state;

    HalaqohModel? myHalaqoh;
    halaqohState.maybeWhen(
      loaded: (list) {
        try {
          myHalaqoh = list.firstWhere((h) => h.santriIds.contains(linkedDocId));
        } catch (_) {}
      },
      orElse: () {},
    );

    if (myHalaqoh != null && _watchedHalaqohId != myHalaqoh!.id) {
      _watchedHalaqohId = myHalaqoh!.id;
      // watchByHalaqohFromRemote: stream dari Firestore langsung.
      // Wali santri berada di device berbeda dari guru — Hive lokal tidak
      // diupdate oleh guru, sehingga harus stream dari Firestore agar realtime.
      _absensiCubit.watchByHalaqohFromRemote(myHalaqoh!.id);
    }
  }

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
    super.build(context);
    final colors = AppColors.of(context);

    final linkedDocId = ActiveSessionHelper.getActiveLinkedDocId(context) ?? '';
    final santriState = context.watch<SantriCubit>().state;
    final halaqohState = context.watch<HalaqohCubit>().state;

    SantriModel? mySantri;
    santriState.maybeWhen(
      loaded: (list) {
        try {
          mySantri = list.firstWhere((s) => s.id == linkedDocId);
        } catch (_) {
          try {
            mySantri = list.firstWhere((s) => s.nis == widget.nis);
          } catch (_) {}
        }
      },
      orElse: () {},
    );

    final displayName = mySantri?.nama ?? widget.name;
    final displayNis = mySantri?.nis ?? widget.nis;

    HalaqohModel? myHalaqoh;
    halaqohState.maybeWhen(
      loaded: (list) {
        try {
          myHalaqoh = list.firstWhere((h) => h.santriIds.contains(linkedDocId));
        } catch (_) {}
      },
      orElse: () {},
    );

    return MultiBlocListener(
      listeners: [
        BlocListener<AuthCubit, AuthState>(
          listener: (context, state) => _loadData(),
        ),
        BlocListener<HalaqohCubit, HalaqohState>(
          listener: (context, state) => _loadData(),
        ),
      ],
      child: BlocProvider.value(
        value: _absensiCubit,
        child: BlocBuilder<AbsensiCubit, AbsensiState>(
          builder: (context, absensiState) {
            List<AbsensiModel> allRecords = [];
            absensiState.maybeWhen(
              loaded: (data) => allRecords = data,
              orElse: () {},
            );

            final attendanceData = _buildAttendanceData(allRecords);
            final stats = _computeStats(attendanceData);

            // FIX: always show all days in month, empty map if no data
            final totalDays = DateUtils.getDaysInMonth(
              _currentYear,
              _currentMonth,
            );
            final allDays = List.generate(totalDays, (i) => i + 1);

            return Scaffold(
              backgroundColor: colors.background,
              body: SafeArea(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: 16.h),

                      // Santri Profile Context Header
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: SantriContextHeader(
                          name: displayName,
                          nis: displayNis,
                          subtitle: myHalaqoh != null
                              ? t.riwayatAbsensi.halaqohKelas(
                                  halaqoh: myHalaqoh!.nama,
                                  kelas: (mySantri != null && mySantri!.kelas.isNotEmpty)
                                      ? mySantri!.kelas
                                      : (myHalaqoh!.kelas.contains(',')
                                          ? myHalaqoh!.kelas.split(',').first.trim()
                                          : myHalaqoh!.kelas),
                                )
                              : t.riwayatAbsensi.belumTerdaftarHalaqoh,
                          profilePictureUrl: mySantri?.profilePicture,
                        ),
                      ),
                      SizedBox(height: 22.h),

                      // Month navigator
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
                          SizedBox(width: 8.w),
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

                    // Day cards — ALL days in month, empty data shown as '-'
                    SizedBox(
                      height: widget.programType == 'takhassus' ? 315.h : 180.h,
                      child: ListView.builder(
                        controller: _dayListScrollCtrl,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: 24.w),
                        itemCount: allDays.length,
                        itemBuilder: (context, index) {
                          final day = allDays[index];
                          // If no data for this day, pass empty map
                          final data =
                              attendanceData[day] ?? <String, String>{};
                          return _buildDayCard(
                            day,
                            _getDayName(day),
                            data,
                            colors,
                          );
                        },
                      ),
                    ),
                    SizedBox(height: 8.h),

                    // Swipe hint
                    Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24.w),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chevron_left,
                              size: 16.sp,
                              color: colors.textSecondary.withValues(
                                alpha: 0.5,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                t.riwayatAbsensi.geserHint,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w400,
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
                              color: colors.textSecondary.withValues(
                                alpha: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: 16.h),

                    // ── Action button (Lihat Kalender) ──
                    AttendanceActionRow(
                      margin: EdgeInsets.symmetric(horizontal: 20.w),
                      onViewCalendar: () {
                        context.router.push(
                          WaliSantriKalenderAbsensiRoute(
                            name: widget.name,
                            nis: widget.nis,
                            programType: widget.programType,
                          ),
                        );
                      },
                    ),
                    SizedBox(height: 16.h),

                    // ── Keterangan Card ──
                    AttendanceLegendCard(
                      programType: widget.programType,
                      margin: EdgeInsets.symmetric(horizontal: 20.w),
                    ),
                    SizedBox(height: 100.h),
                  ],
                ),
              ),
            ),
          );
        },
        ),
      ),
    );
  }

  Widget _buildDayCard(
    int day,
    String dayName,
    Map<String, String> data,
    AppColorSet colors,
  ) {
    final keys = _sessionKeys;
    final labels = _sessionLabels;

    return Container(
      width: widget.programType == 'takhassus' ? 80.w : 72.w,
      margin: EdgeInsets.only(right: 10.w),
      padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 6.w),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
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
          // Show all session badges; '-' if no data for that session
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

