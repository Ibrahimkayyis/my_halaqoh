import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:my_halaqoh/gen/i18n/translations.g.dart';
import 'package:my_halaqoh/src/core/helpers/prayer_time_helper.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/widgets.dart';

/// Dialog for starting an attendance session — date picker + session chips + action buttons.
/// Adapts session chips based on [programType]: 'reguler' (2) or 'takhassus' (5).
class MulaiAbsensiDialog extends StatefulWidget {
  final String programType;
  final void Function(DateTime date, String sesi) onScanBarcode;
  final void Function(DateTime date, String sesi)? onAbsensiManual;
  final void Function(DateTime date, String sesi)? onTandaiSemuaHadir;

  const MulaiAbsensiDialog({
    super.key,
    required this.onScanBarcode,
    this.onAbsensiManual,
    this.onTandaiSemuaHadir,
    this.programType = 'reguler',
  });

  @override
  State<MulaiAbsensiDialog> createState() => _MulaiAbsensiDialogState();
}

class _MulaiAbsensiDialogState extends State<MulaiAbsensiDialog> {
  DateTime _selectedDate = DateTime.now();
  late String _selectedSesi;

  bool get _isTakhassus => widget.programType.toLowerCase() == 'takhassus';

  @override
  void initState() {
    super.initState();
    _selectedSesi = PrayerTimeHelper.getCurrentSession(
      programType: widget.programType,
      now: DateTime.now(),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(now) ? now : _selectedDate,
      firstDate: DateTime(now.year - 1, 1, 1),
      lastDate: DateTime(now.year, now.month, now.day),
      cancelText: t.absensi.batal,
      confirmText: 'PILIH',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: isDark
                ? ColorScheme.dark(
                    primary: colors.primary,
                    onPrimary: Colors.white,
                    surface: colors.surface,
                    onSurface: colors.textPrimary,
                  )
                : ColorScheme.light(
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

    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  /// Session definitions per program type
  List<_SessionDef> get _sessionDefs {
    if (widget.programType == 'takhassus') {
      return [
        _SessionDef('shubuh', t.absensi.mulaiAbsensi.shubuh, Icons.wb_twilight),
        _SessionDef('dhuha', t.absensi.mulaiAbsensi.dhuha, Icons.wb_sunny_outlined),
        _SessionDef('siang', t.absensi.mulaiAbsensi.siang, Icons.wb_sunny),
        _SessionDef('ashar', t.absensi.mulaiAbsensi.soreAshar, Icons.wb_sunny),
        _SessionDef('maghrib', t.absensi.mulaiAbsensi.maghrib, Icons.nights_stay_outlined),
      ];
    }
    return [
      _SessionDef('shubuh', t.absensi.mulaiAbsensi.shubuh, Icons.wb_twilight),
      _SessionDef('maghrib', t.absensi.mulaiAbsensi.maghrib, Icons.nights_stay_outlined),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final locale = LocaleSettings.currentLocale.languageCode;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.r)),
      backgroundColor: colors.surface,
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Title row ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      t.absensi.dialogTitle,
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(
                      Icons.close,
                      size: 22.sp,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 20.h),

              // ── Tanggal Halaqoh ──
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      t.absensi.tanggalHalaqoh,
                      style: TextStyle(
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                        letterSpacing: 0.5,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ),
                  if (_isTakhassus) ...[
                    SizedBox(width: 8.w),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8.w,
                        vertical: 2.h,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6.r),
                      ),
                      child: Text(
                        'Takhassus',
                        style: TextStyle(
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                          fontFamily: 'Poppins',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: 8.h),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _isTakhassus ? () => _pickDate(context) : null,
                  borderRadius: BorderRadius.circular(10.r),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 12.h,
                    ),
                    decoration: BoxDecoration(
                      color: _isTakhassus ? colors.surface : colors.background,
                      borderRadius: BorderRadius.circular(10.r),
                      border: Border.all(
                        color: _isTakhassus
                            ? colors.primary.withValues(alpha: 0.4)
                            : colors.border.withValues(alpha: 0.3),
                        width: _isTakhassus ? 1.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            DateFormat('EEEE, dd/MM/yyyy', locale)
                                .format(_selectedDate),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: _isTakhassus
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _isTakhassus
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                              fontFamily: 'Poppins',
                            ),
                          ),
                        ),
                        Icon(
                          _isTakhassus
                              ? Icons.edit_calendar_rounded
                              : Icons.lock_outline_rounded,
                          size: 18.sp,
                          color: _isTakhassus
                              ? colors.primary
                              : colors.textSecondary.withValues(alpha: 0.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: 6.h),
              Row(
                children: [
                  Icon(
                    _isTakhassus
                        ? Icons.touch_app_outlined
                        : Icons.info_outline_rounded,
                    size: 12.sp,
                    color: _isTakhassus
                        ? colors.primary.withValues(alpha: 0.8)
                        : colors.textSecondary.withValues(alpha: 0.7),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: Text(
                      _isTakhassus
                          ? t.absensi.mulaiAbsensi.pilihTanggalHint
                          : t.absensi.mulaiAbsensi.tanggalTerkunciReguler,
                      style: TextStyle(
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w500,
                        color: _isTakhassus
                            ? colors.primary.withValues(alpha: 0.9)
                            : colors.textSecondary.withValues(alpha: 0.7),
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 18.h),

              // ── Pilih Sesi ──
              Text(
                t.absensi.pilihSesi,
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                  letterSpacing: 0.5,
                  fontFamily: 'Poppins',
                ),
              ),
              SizedBox(height: 8.h),
              _buildSessionGrid(colors),
              SizedBox(height: 24.h),

              // ── Scan Barcode button ──
              PrimaryButton(
                width: double.infinity,
                height: 48.h,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onScanBarcode(_selectedDate, _selectedSesi);
                },
                icon: Icons.qr_code_scanner,
                label: t.absensi.scanBarcode,
              ),
              SizedBox(height: 10.h),

              // ── Absensi Manual button ──
              CustomOutlinedButton(
                width: double.infinity,
                height: 48.h,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onAbsensiManual?.call(
                    _selectedDate,
                    _selectedSesi,
                  );
                },
                icon: Icons.edit_note_rounded,
                label: t.absensi.mulaiAbsensi.manualAttendance,
              ),
              SizedBox(height: 10.h),

              // ── Tandai Semua Hadir button ──
              CustomOutlinedButton(
                width: double.infinity,
                height: 48.h,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onTandaiSemuaHadir?.call(
                    _selectedDate,
                    _selectedSesi,
                  );
                },
                icon: Icons.checklist,
                label: t.absensi.mulaiAbsensi.markAllPresent,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build session chips — Row for reguler, Grid for takhassus
  Widget _buildSessionGrid(AppColorSet colors) {
    final defs = _sessionDefs;

    if (widget.programType == 'takhassus') {
      // 2-column grid: first 4 in pairs, last one centered
      return Column(
        children: [
          // Row 1: Shubuh, Dhuha
          Row(
            children: [
              Expanded(child: _buildSessionChip(defs[0], colors)),
              SizedBox(width: 10.w),
              Expanded(child: _buildSessionChip(defs[1], colors)),
            ],
          ),
          SizedBox(height: 10.h),
          // Row 2: Siang, Sore/Ashar
          Row(
            children: [
              Expanded(child: _buildSessionChip(defs[2], colors)),
              SizedBox(width: 10.w),
              Expanded(child: _buildSessionChip(defs[3], colors)),
            ],
          ),
          SizedBox(height: 10.h),
          // Row 3: Maghrib (full width)
          _buildSessionChip(defs[4], colors),
        ],
      );
    }

    // Reguler: single row
    return Row(
      children: [
        Expanded(child: _buildSessionChip(defs[0], colors)),
        SizedBox(width: 10.w),
        Expanded(child: _buildSessionChip(defs[1], colors)),
      ],
    );
  }

  Widget _buildSessionChip(_SessionDef def, AppColorSet colors) {
    final isSelected = _selectedSesi == def.value;

    return GestureDetector(
      onTap: () => setState(() => _selectedSesi = def.value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : colors.surface,
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: isSelected ? colors.primary : colors.border,
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              def.icon,
              size: 20.sp,
              color: isSelected ? colors.textOnButton : colors.textSecondary,
            ),
            SizedBox(height: 4.h),
            Text(
              def.label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: isSelected ? colors.textOnButton : colors.textPrimary,
                fontFamily: 'Poppins',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionDef {
  final String value;
  final String label;
  final IconData icon;

  const _SessionDef(this.value, this.label, this.icon);
}
