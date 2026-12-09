import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/service_locator/service_locator.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';
import 'package:my_halaqoh/src/core/helpers/active_session_helper.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_model.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/domain/models/absensi_record_entry.dart';
import 'package:my_halaqoh/src/modules/guru_absensi/presentation/cubits/absensi_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/santri_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_state.dart';

/// Detail Absensi Hari Ini.
///
/// Receives [scannedNisList] from [BarcodeScannerScreen].
/// Santri whose NIS is in the list start with status "hadir".
/// Santri not yet scanned start with status "belum" and can be changed
/// via dropdown.
@RoutePage()
class DetailAbsensiHariIniScreen extends StatefulWidget {
  final List<String> scannedNisList;
  final DateTime selectedDate;
  final String selectedSesi;

  const DetailAbsensiHariIniScreen({
    super.key,
    this.scannedNisList = const [],
    required this.selectedDate,
    required this.selectedSesi,
  });

  @override
  State<DetailAbsensiHariIniScreen> createState() =>
      _DetailAbsensiHariIniScreenState();
}

class _DetailAbsensiHariIniScreenState extends State<DetailAbsensiHariIniScreen>
    with SingleTickerProviderStateMixin {
  Map<int, String> _santriStatuses = {};
  List<SantriModel> _mySantriList = [];
  HalaqohModel? _myHalaqoh;
  String _guruId = '';
  late AbsensiCubit _absensiCubit;

  bool _isLoading = true;
  bool _isEditing = false;
  AbsensiModel? _existingSession;
  late TabController _tabController;
  late String _currentSesi;
  List<String> _sessionKeys = [];
  List<String> _sessionLabels = [];

  @override
  void initState() {
    super.initState();
    _absensiCubit = sl<AbsensiCubit>();
    _currentSesi = widget.selectedSesi;

    _guruId = ActiveSessionHelper.getActiveLinkedDocId(context) ?? '';
    final halaqohState = context.read<HalaqohCubit>().state;

    halaqohState.maybeWhen(
      loaded: (list) {
        try {
          _myHalaqoh = list.firstWhere((h) => h.guruId == _guruId);
        } catch (_) {}
      },
      orElse: () {},
    );

    if (_myHalaqoh?.program == 'T') {
      _sessionKeys = ['shubuh', 'dhuha', 'siang', 'ashar', 'maghrib'];
      _sessionLabels = t.detailAbsensiHariIni.sessionsTakhassus;
    } else {
      _sessionKeys = ['shubuh', 'maghrib'];
      _sessionLabels = t.detailAbsensiHariIni.sessionsReguler;
    }

    int initialIndex = _sessionKeys.indexOf(_currentSesi);
    if (initialIndex == -1) initialIndex = 0;

    _tabController = TabController(
      length: _sessionKeys.length,
      initialIndex: initialIndex,
      vsync: this,
    );

    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        final newSesi = _sessionKeys[_tabController.index];
        if (newSesi != _currentSesi) {
          _currentSesi = newSesi;
          _fetchSessionData();
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _fetchSessionData() async {
    setState(() => _isLoading = true);

    if (_myHalaqoh == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    _existingSession = await _absensiCubit.findExisting(
      _myHalaqoh!.id,
      widget.selectedDate,
      _currentSesi,
    );

    _isEditing = _existingSession != null;

    if (_isEditing) {
      final existingMap = {
        for (var r in _existingSession!.records) r.nis: r.status,
      };
      _santriStatuses = {
        for (int i = 0; i < _mySantriList.length; i++)
          i:
              widget.selectedSesi == _currentSesi &&
                  widget.scannedNisList.contains(_mySantriList[i].nis)
              ? 'hadir'
              : existingMap[_mySantriList[i].nis] ?? 'belum',
      };
    } else {
      _santriStatuses = {
        for (int i = 0; i < _mySantriList.length; i++)
          i:
              widget.selectedSesi == _currentSesi &&
                  widget.scannedNisList.contains(_mySantriList[i].nis)
              ? 'hadir'
              : 'belum',
      };
    }

    if (mounted) setState(() => _isLoading = false);
  }

  void _loadData() async {
    final santriState = context.read<SantriCubit>().state;
    if (_myHalaqoh != null) {
      santriState.maybeWhen(
        loaded: (sList) {
          _mySantriList = sList
              .where((s) => _myHalaqoh!.santriIds.contains(s.id))
              .toList();
        },
        orElse: () {},
      );
      _absensiCubit.watchByHalaqoh(_myHalaqoh!.id);
    }

    await _fetchSessionData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _absensiCubit.close();
    super.dispose();
  }

  // ── Stats ──────────────────────────────────────────────────────────────────
  Map<String, int> get _stats {
    int hadir = 0, sakit = 0, izin = 0, alfa = 0, belum = 0;
    for (final status in _santriStatuses.values) {
      switch (status) {
        case 'hadir':
        case 'hadir_barcode':
        case 'hadir_manual':
        case 'terlambat':
          hadir++;
          break;
        case 'sakit':
          sakit++;
          break;
        case 'izin':
          izin++;
          break;
        case 'alfa':
          alfa++;
          break;
        default:
          belum++;
          break;
      }
    }
    return {
      'hadir': hadir,
      'sakit': sakit,
      'izin': izin,
      'alfa': alfa,
      'belum': belum,
    };
  }

  String _getSessionLabel(String sesi) {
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

  // ── Hadir Semua handler ───────────────────────────────────────────────────
  void _handleHadirSemua() {
    setState(() {
      for (int i = 0; i < _mySantriList.length; i++) {
        _santriStatuses[i] = 'hadir';
      }
    });
  }

  // ── Save handler ──────────────────────────────────────────────────────────
  Future<void> _onSave() async {
    if (_myHalaqoh == null) return;

    // ── STEP 0: Periksa apakah ada santri yang masih 'belum' diabsen ──
    final belumCount = _stats['belum'] ?? 0;
    if (belumCount > 0 && mounted) {
      final proceed = await _showBelumWarning(belumCount);
      if (!proceed) return;
    }

    bool confirmed = false;

    final existing = await _absensiCubit.findExisting(
      _myHalaqoh!.id,
      widget.selectedDate,
      _currentSesi,
    );

    if (existing != null && mounted) {
      final shouldOverwrite = await _showDuplicateWarning();
      if (!shouldOverwrite) return;
      _existingSession = existing;
      _isEditing = true;
      confirmed = true;
    } else {
      if (mounted) {
        confirmed = await ConfirmSaveDialog.show(context);
      }
    }

    if (!confirmed || !mounted) return;

    final records = <AbsensiRecordEntry>[];
    for (int i = 0; i < _mySantriList.length; i++) {
      final santri = _mySantriList[i];
      final status = _santriStatuses[i] ?? 'belum';
      if (status == 'belum') continue;
      records.add(
        AbsensiRecordEntry(
          santriId: santri.id,
          nis: santri.nis,
          nama: santri.nama,
          status: status,
        ),
      );
    }

    final now = DateTime.now();
    final dateOnly = DateTime(
      widget.selectedDate.year,
      widget.selectedDate.month,
      widget.selectedDate.day,
    );

    // ID deterministik: halaqohId + tanggal + sesi → stabil online/offline.
    // Tidak berubah saat sync, tidak perlu replace local_ ID seperti sebelumnya.
    final docId = _isEditing
        ? _existingSession!.id
        : '${_myHalaqoh!.id}_${dateOnly.millisecondsSinceEpoch}_$_currentSesi';

    final isBadalSession = ActiveSessionHelper.isBadalActive(context);
    final actualUser = ActiveSessionHelper.getActualBadalUser(context);

    final isBadal = isBadalSession || (_isEditing && _existingSession!.isBadal);
    final badalGuruId = isBadalSession
        ? actualUser?.linkedDocId
        : (_isEditing ? _existingSession!.badalGuruId : null);
    final badalGuruNama = isBadalSession
        ? actualUser?.displayName
        : (_isEditing ? _existingSession!.badalGuruNama : null);

    final model = AbsensiModel(
      id: docId,
      halaqohId: _myHalaqoh!.id,
      guruId: _guruId,
      isBadal: isBadal,
      badalGuruId: badalGuruId,
      badalGuruNama: badalGuruNama,
      tanggal: dateOnly,
      sesi: _currentSesi,
      records: records,
      isSynced: false,
      createdAt: _isEditing ? _existingSession!.createdAt : now,
      updatedAt: now,
    );

    final success = await _absensiCubit.saveSession(model);

    if (mounted) {
      if (success) {
        AppSnackBar.showSuccess(
          context,
          message: t.detailAbsensiHariIni.saveSuccess,
        );
        context.router.maybePop();
      } else {
        AppSnackBar.showError(
          context,
          message: t.detailAbsensiHariIni.saveFailed,
        );
      }
    }
  }

  // ── Warning: masih ada santri 'belum' diabsen ──────────────────────────────
  // Mengembalikan true  = guru tetap ingin simpan (santri 'belum' dilewati)
  //              false = guru ingin kembali dan melengkapi terlebih dahulu
  Future<bool> _showBelumWarning(int belumCount) async {
    final colors = AppColors.of(context);
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24.r),
            ),
            title: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: colors.yellow,
                  size: 26.sp,
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    t.detailAbsensiHariIni.warningBelumTitle,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              t.detailAbsensiHariIni.warningBelumBody(count: belumCount.toString()),
              style: TextStyle(
                fontSize: 13.sp,
                color: colors.textSecondary,
                fontFamily: 'Poppins',
                height: 1.5,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  t.detailAbsensiHariIni.keepSaving,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontFamily: 'Poppins',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  t.detailAbsensiHariIni.completeFirst,
                  style: TextStyle(
                    color: colors.textOnButton,
                    fontFamily: 'Poppins',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _showDuplicateWarning() async {
    final colors = AppColors.of(context);
    final dateStr = DateFormat('d MMMM yyyy', 'id').format(widget.selectedDate);
    final sessionLabel = _getSessionLabel(_currentSesi);

    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24.r),
            ),
            title: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: colors.yellow,
                  size: 24.sp,
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    t.detailAbsensiHariIni.warningDuplicateTitle,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              t.detailAbsensiHariIni.warningDuplicateBody(session: sessionLabel, date: dateStr),
              style: TextStyle(
                fontSize: 13.sp,
                color: colors.textSecondary,
                fontFamily: 'Poppins',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  t.detailAbsensiHariIni.cancel,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontFamily: 'Poppins',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  t.detailAbsensiHariIni.overwrite,
                  style: TextStyle(
                    color: colors.red,
                    fontFamily: 'Poppins',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final stats = _stats;
    final dayName = DateFormat('EEEE', 'id').format(widget.selectedDate);
    final dateStr = DateFormat('d MMMM yyyy', 'id').format(widget.selectedDate);

    return Scaffold(
      backgroundColor:
          colors.background, // Background utama abu-abu untuk daftar santri
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _onSave,
        backgroundColor: colors.primary,
        icon: Icon(Icons.save, color: colors.textOnButton),
        label: Text(
          t.absensi.simpan,
          style: TextStyle(
            color: colors.textOnButton,
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          // --- HEADER SECTION (SURFACE CONTAINER DENGAN BOTTOM RADIUS) ---
          SliverToBoxAdapter(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(24.r),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Back button
                    Padding(
                      padding: EdgeInsets.only(left: 8.w, top: 8.h),
                      child: IconButton(
                        icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),

                    if (!_isLoading) ...[
                      // Header card info
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(16.w),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(12.r),
                            border: Border.all(
                              color: colors.border.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.detailAbsensiHariIni.title,
                                style: TextStyle(
                                  fontSize: 18.sp,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                  fontFamily: 'Poppins',
                                ),
                              ),
                              SizedBox(height: 6.h),
                              Row(
                                children: [
                                  Icon(
                                    Icons.calendar_today,
                                    size: 14.sp,
                                    color: colors.textSecondary,
                                  ),
                                  SizedBox(width: 6.w),
                                  Text(
                                    '$dayName, $dateStr',
                                    style: TextStyle(
                                      fontSize: 13.sp,
                                      color: colors.textSecondary,
                                      fontFamily: 'Poppins',
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 14.h),
                              Column(
                                children: [
                                  // Row 1: Hadir - full width
                                  _buildGridStatCard(
                                    label: t.detailAbsensiHariIni.hadir,
                                    value: '${stats['hadir']}',
                                    bgColor: colors.primary.withValues(alpha: 0.08),
                                    textColor: colors.primary,
                                    isLarge: true,
                                  ),
                                  SizedBox(height: 10.h),
                                  // Row 2: Sakit, Izin, Alfa, Belum Absen - 4 columns
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _buildGridStatCard(
                                          label: t.detailAbsensiHariIni.sakit,
                                          value: '${stats['sakit']}',
                                          bgColor: colors.yellow.withValues(alpha: 0.08),
                                          textColor: colors.yellow,
                                          isSmall: true,
                                          height: 84.h,
                                        ),
                                      ),
                                      SizedBox(width: 8.w),
                                      Expanded(
                                        child: _buildGridStatCard(
                                          label: t.detailAbsensiHariIni.izin,
                                          value: '${stats['izin']}',
                                          bgColor: colors.blue.withValues(alpha: 0.08),
                                          textColor: colors.blue,
                                          isSmall: true,
                                          height: 84.h,
                                        ),
                                      ),
                                      SizedBox(width: 8.w),
                                      Expanded(
                                        child: _buildGridStatCard(
                                          label: t.detailAbsensiHariIni.alfa,
                                          value: '${stats['alfa']}',
                                          bgColor: colors.red.withValues(alpha: 0.08),
                                          textColor: colors.red,
                                          isSmall: true,
                                          height: 84.h,
                                        ),
                                      ),
                                      SizedBox(width: 8.w),
                                      Expanded(
                                        child: _buildGridStatCard(
                                          label: t.detailAbsensiHariIni.belumAbsen,
                                          value: '${stats['belum']}',
                                          bgColor: colors.textSecondary.withValues(alpha: 0.08),
                                          textColor: colors.textSecondary,
                                          isSmall: true,
                                          height: 84.h,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: 16.h),

                      // Tab Selector
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: _myHalaqoh?.program == 'T'
                            ? _buildTakhassusSelector(colors)
                            : AppTabSelector(
                                controller: _tabController,
                                tabs: _sessionLabels,
                              ),
                      ),
                      SizedBox(height: 24.h),

                      // List header "Daftar Kehadiran Santri"
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Row(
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
                              t.detailAbsensiHariIni.daftarKehadiranSantri,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 12.h),

                      // Quick Action Strip (Option 3)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14.w,
                            vertical: 10.h,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(
                              color: colors.primary.withValues(alpha: 0.18),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.checklist_rounded,
                                    size: 18.sp,
                                    color: colors.primary,
                                  ),
                                  SizedBox(width: 8.w),
                                  Text(
                                    'Aksi Cepat',
                                    style: TextStyle(
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                      fontFamily: 'Poppins',
                                    ),
                                  ),
                                ],
                              ),
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: _handleHadirSemua,
                                  borderRadius: BorderRadius.circular(8.r),
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12.w,
                                      vertical: 6.h,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(8.r),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.done_all_rounded,
                                          size: 15.sp,
                                          color: colors.textOnButton,
                                        ),
                                        SizedBox(width: 6.w),
                                        Text(
                                          t.detailAbsensiHariIni.hadirSemua,
                                          style: TextStyle(
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textOnButton,
                                            fontFamily: 'Poppins',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: 16.h),
                    ] else ...[
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: const ShimmerDetailAbsensiHeader(),
                      ),
                      SizedBox(height: 16.h),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: const ShimmerTabSelector(),
                      ),
                      SizedBox(height: 24.h),
                      // List header "Daftar Kehadiran Santri"
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Row(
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
                              t.detailAbsensiHariIni.daftarKehadiranSantri,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                                fontFamily: 'Poppins',
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 16.h),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // --- SCROLLABLE LIST SECTION ATAU LOADING SECTION ---
          if (_isLoading)
            SliverPadding(
              padding: EdgeInsets.only(
                top: 16.h,
                left: 20.w,
                right: 20.w,
                bottom: 100.h,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  return const ShimmerDetailAbsensiSantriItem();
                }, childCount: 4),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.only(
                top: 16.h,
                left: 20.w,
                right: 20.w,
                bottom: 100.h,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final santri = _mySantriList[index];
                  final wasScanned = widget.scannedNisList.contains(santri.nis);
                  return _buildSantriCard(
                    index,
                    santri.nama,
                    santri.nis,
                    wasScanned,
                    colors,
                  );
                }, childCount: _mySantriList.length),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTakhassusSelector(AppColorSet colors) {
    if (_sessionLabels.length < 5) return const SizedBox();
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _buildCustomTab(0, _sessionLabels[0], colors)),
            SizedBox(width: 8.w),
            Expanded(child: _buildCustomTab(1, _sessionLabels[1], colors)),
          ],
        ),
        SizedBox(height: 8.h),
        Row(
          children: [
            Expanded(child: _buildCustomTab(2, _sessionLabels[2], colors)),
            SizedBox(width: 8.w),
            Expanded(child: _buildCustomTab(3, _sessionLabels[3], colors)),
          ],
        ),
        SizedBox(height: 8.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 160.w,
              child: _buildCustomTab(4, _sessionLabels[4], colors),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCustomTab(int index, String label, AppColorSet colors) {
    return AnimatedBuilder(
      animation: _tabController,
      builder: (context, child) {
        final isSelected = _tabController.index == index;
        return GestureDetector(
          onTap: () {
            if (!isSelected) {
              _tabController.animateTo(index);
            }
          },
          child: Container(
            height: 42.h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected
                  ? colors.primary.withValues(alpha: 0.1)
                  : colors.background,
              borderRadius: BorderRadius.circular(8.r),
              border: isSelected
                  ? Border.all(color: colors.primary.withValues(alpha: 0.5))
                  : Border.all(color: colors.border.withValues(alpha: 0.4)),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textSecondary,
                fontFamily: 'Poppins',
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Grid Stat Card ────────────────────────────────────────────────────────
  Widget _buildGridStatCard({
    required String label,
    required String value,
    required Color bgColor,
    required Color textColor,
    bool isLarge = false,
    bool isSmall = false,
    double? height,
  }) {
    final borderRadius = BorderRadius.circular(isSmall ? 8.r : 12.r);
    final padding = isLarge
        ? EdgeInsets.symmetric(vertical: 18.h, horizontal: 16.w)
        : isSmall
            ? EdgeInsets.symmetric(vertical: 8.h, horizontal: 4.w)
            : EdgeInsets.symmetric(vertical: 12.h, horizontal: 8.w);

    return Container(
      width: double.infinity,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: borderRadius,
        border: Border.all(
          color: textColor.withValues(alpha: 0.15),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: isSmall
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            textAlign: isSmall ? TextAlign.center : TextAlign.start,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isLarge
                  ? 14.sp
                  : isSmall
                      ? 9.sp
                      : 12.sp,
              fontWeight: FontWeight.w600,
              color: textColor,
              fontFamily: 'Poppins',
              height: 1.2,
            ),
          ),
          SizedBox(height: isLarge ? 8.h : isSmall ? 2.h : 4.h),
          Text(
            value,
            textAlign: isSmall ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: isLarge
                  ? 28.sp
                  : isSmall
                      ? 20.sp
                      : 24.sp,
              fontWeight: FontWeight.w800,
              color: textColor,
              fontFamily: 'Poppins',
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  // ── Santri card ────────────────────────────────────────────────────────────
  Widget _buildSantriCard(
    int index,
    String name,
    String nis,
    bool wasScanned,
    AppColorSet colors,
  ) {
    final currentStatus = _santriStatuses[index] ?? 'belum';
    final isLocked = wasScanned && currentStatus == 'hadir';
    final showScannedStyle = wasScanned;

    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12.r),
        border: showScannedStyle
            ? Border.all(
                color: colors.primary.withValues(alpha: 0.3),
                width: 1.5,
              )
            : Border.all(color: colors.border.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Bagian Atas: Nama dan NIS ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Nama dan NIS
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w600,
                        color: showScannedStyle
                            ? colors.primary
                            : colors.textPrimary,
                        fontFamily: 'Poppins',
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 3.h),
                    Text(
                      nis.startsWith('NIS') ? nis : 'NIS: $nis',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w400,
                        color: colors.textSecondary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ],
                ),
              ),
              if (showScannedStyle) ...[
                SizedBox(width: 8.w),
                Padding(
                  padding: EdgeInsets.only(top: 2.h),
                  child: Icon(
                    Icons.qr_code_rounded,
                    size: 18.sp,
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),

          // ── Bagian Bawah: Segmented Status Chips atau Locked Badge ──
          SizedBox(height: 12.h),
          isLocked
              ? _buildLockedStatusBadge(colors)
              : _buildStatusChips(index, currentStatus, colors),
        ],
      ),
    );
  }

  // ── Locked Status Badge ───────────────────────────────────────────────────
  Widget _buildLockedStatusBadge(AppColorSet colors) {
    final barcodeColor = colors.primary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: barcodeColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(
          color: barcodeColor.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                size: 16.sp,
                color: barcodeColor,
              ),
              SizedBox(width: 8.w),
              Text(
                t.detailAbsensiHariIni.hadir,
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Poppins',
                  color: barcodeColor,
                ),
              ),
            ],
          ),
          Icon(
            Icons.lock_outline,
            size: 16.sp,
            color: barcodeColor.withValues(alpha: 0.6),
          ),
        ],
      ),
    );
  }

  // ── 1-Tap Status Chips ─────────────────────────────────────────────────────
  Widget _buildStatusChips(
    int index,
    String currentStatus,
    AppColorSet colors,
  ) {
    final statusItems = [
      ('hadir', t.detailAbsensiHariIni.hadir, colors.primary),
      ('sakit', t.detailAbsensiHariIni.sakit, colors.yellow),
      ('izin', t.detailAbsensiHariIni.izin, colors.blue),
      ('alfa', t.detailAbsensiHariIni.alfa, colors.red),
    ];

    return Row(
      children: statusItems.map((item) {
        final (statusKey, label, activeColor) = item;
        final isSelected = currentStatus == statusKey ||
            (statusKey == 'hadir' &&
                (currentStatus == 'hadir_barcode' ||
                    currentStatus == 'hadir_manual' ||
                    currentStatus == 'terlambat'));

        return Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.w),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  setState(() {
                    if (isSelected) {
                      _santriStatuses[index] = 'belum';
                    } else {
                      _santriStatuses[index] = statusKey;
                    }
                  });
                },
                borderRadius: BorderRadius.circular(8.r),
                child: Container(
                  height: 36.h,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? activeColor.withValues(alpha: 0.12)
                        : colors.background,
                    borderRadius: BorderRadius.circular(8.r),
                    border: Border.all(
                      color: isSelected
                          ? activeColor
                          : colors.border.withValues(alpha: 0.7),
                      width: isSelected ? 1.2 : 0.8,
                    ),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? activeColor : colors.textSecondary,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
