import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:my_halaqoh/src/core/router/app_router.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';
import 'package:my_halaqoh/src/core/widget/shimmer/shimmer_box.dart';
import 'package:my_halaqoh/src/modules/auth/presentation/cubits/auth_cubit.dart';
import 'package:my_halaqoh/src/modules/guru_badal/presentation/cubits/badal_session_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/guru_model.dart';
import 'package:my_halaqoh/src/modules/master_data/domain/models/halaqoh_model.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/guru_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_cubit.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/halaqoh_state.dart';
import 'package:my_halaqoh/src/modules/master_data/presentation/cubits/santri_cubit.dart';

/// Screen displayed immediately when a substitute teacher (Guru Badal) logs in.
///
/// Prompts the badal to pick which halaqoh teacher they are substituting today.
@RoutePage()
class BadalGuruPickerScreen extends StatefulWidget {
  const BadalGuruPickerScreen({super.key});

  @override
  State<BadalGuruPickerScreen> createState() => _BadalGuruPickerScreenState();
}

class _BadalGuruPickerScreenState extends State<BadalGuruPickerScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedProgram = 'all'; // 'all' | 'R' | 'T'

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectGuru(BuildContext context, GuruModel guru, HalaqohModel? halaqoh) {
    context.read<BadalSessionCubit>().selectTargetGuru(guru, halaqoh);
    // Load only the substituted halaqoh's santri (~11 docs instead of all 227).
    if (halaqoh != null) {
      context.read<SantriCubit>().watchByHalaqohMembers(
        santriIds: halaqoh.santriIds,
        halaqohId: halaqoh.id,
      );
    } else {
      context.read<SantriCubit>().setEmpty();
    }
    final isTakhassus = guru.program == 'T' || halaqoh?.program == 'T';
    final programStr = isTakhassus ? 'takhassus' : 'reguler';
    context.router.replace(
      GuruDashboardWrapperRoute(programType: programStr),
    );
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedProgram = 'all';
    });
  }

  void _confirmLogout(BuildContext context) {
    final colors = AppColors.of(context);

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.surface,
        surfaceTintColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: BorderSide(color: colors.border),
        ),
        icon: Container(
          width: 52.w,
          height: 52.w,
          decoration: BoxDecoration(
            color: colors.error.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.logout_rounded,
            color: colors.error,
            size: 26.sp,
          ),
        ),
        title: Text(
          'Keluar dari Akun',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
            fontFamily: 'Poppins',
          ),
        ),
        content: Text(
          'Apakah Anda yakin ingin keluar dari akun Guru Badal?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5.sp,
            color: colors.textSecondary,
            fontFamily: 'Poppins',
            height: 1.45,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 20.h),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.textPrimary,
                    side: BorderSide(color: colors.border),
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                  ),
                  child: Text(
                    'Batal',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    context.read<BadalSessionCubit>().clearSession();
                    context.read<AuthCubit>().logout();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.textOnButton,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                  ),
                  child: Text(
                    'Keluar',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  HalaqohModel? _findHalaqohForGuru(
    GuruModel guru,
    List<HalaqohModel> halaqohList,
  ) {
    for (final h in halaqohList) {
      if (h.guruId == guru.id) return h;
    }
    return null;
  }

  void _retryFetch(BuildContext context) {
    context.read<GuruCubit>().watchAll(force: true);
    context.read<HalaqohCubit>().watchAll(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final guruState = context.watch<GuruCubit>().state;
    final halaqohState = context.watch<HalaqohCubit>().state;

    final isInitialOrLoading = guruState.maybeWhen(
          initial: () => true,
          loading: () => true,
          orElse: () => false,
        ) ||
        halaqohState.maybeWhen(
          initial: () => true,
          loading: () => true,
          orElse: () => false,
        );

    final halaqohList = halaqohState.maybeWhen(
      loaded: (list) => list,
      orElse: () => <HalaqohModel>[],
    );

    final halaqohError = halaqohState.maybeWhen(
      error: (msg) => msg,
      orElse: () => null,
    );

    final guruError = guruState.maybeWhen(
      error: (msg) => msg,
      orElse: () => null,
    );

    final allGurus = guruState.maybeWhen(
      loaded: (list) => list,
      orElse: () => <GuruModel>[],
    );

    final activeEntries = <({GuruModel guru, HalaqohModel halaqoh})>[];
    if (!isInitialOrLoading && halaqohError == null && guruError == null) {
      for (final g in allGurus) {
        if (g.isBadal) continue;
        final halaqoh = _findHalaqohForGuru(g, halaqohList);
        if (halaqoh != null) {
          activeEntries.add((guru: g, halaqoh: halaqoh));
        }
      }
      activeEntries.sort(
        (a, b) => a.guru.nama.toLowerCase().compareTo(b.guru.nama.toLowerCase()),
      );
    }

    final q = _searchQuery.toLowerCase().trim();
    final filtered = activeEntries.where((entry) {
      final isTakhassus =
          entry.guru.program == 'T' || entry.halaqoh.program == 'T';
      if (_selectedProgram == 'T' && !isTakhassus) return false;
      if (_selectedProgram == 'R' && isTakhassus) return false;

      if (q.isEmpty) return true;
      return entry.guru.nama.toLowerCase().contains(q) ||
          entry.guru.nip.toLowerCase().contains(q) ||
          entry.halaqoh.nama.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: colors.background,
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          // ── Header ────────────────────────────────────────────────────────
          SliverToBoxAdapter(
            child: _PickerHeader(
              colors: colors,
              isDark: isDark,
              searchController: _searchController,
              searchQuery: _searchQuery,
              onSearchChanged: (v) => setState(() => _searchQuery = v),
              onClearSearch: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
              onLogoutTap: () => _confirmLogout(context),
            ),
          ),

          // ── State Content ─────────────────────────────────────────────────
          if (isInitialOrLoading)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 28.h),
              sliver: SliverList.separated(
                itemCount: 4,
                separatorBuilder: (_, _) => SizedBox(height: 12.h),
                itemBuilder: (_, _) => _ShimmerPickerCard(colors: colors),
              ),
            )
          else if (halaqohError != null || guruError != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _PickerErrorState(
                colors: colors,
                message: halaqohError ?? guruError ?? 'Terjadi kesalahan',
                onRetry: () => _retryFetch(context),
              ),
            )
          else ...[
            // Filter Chips + Result Count
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20.w, 14.h, 20.w, 8.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8.w,
                      runSpacing: 8.h,
                      children: [
                        _ProgramFilterChip(
                          label: 'Semua',
                          selected: _selectedProgram == 'all',
                          colors: colors,
                          onTap: () => setState(() => _selectedProgram = 'all'),
                        ),
                        _ProgramFilterChip(
                          label: 'Reguler',
                          selected: _selectedProgram == 'R',
                          colors: colors,
                          onTap: () => setState(() => _selectedProgram = 'R'),
                        ),
                        _ProgramFilterChip(
                          label: 'Takhassus',
                          selected: _selectedProgram == 'T',
                          colors: colors,
                          onTap: () => setState(() => _selectedProgram = 'T'),
                        ),
                      ],
                    ),
                    SizedBox(height: 10.h),
                    Text(
                      'Menampilkan ${filtered.length} guru halaqoh',
                      softWrap: true,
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
            ),

            if (filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _PickerEmptyState(
                  colors: colors,
                  hasActiveFilter:
                      _searchQuery.isNotEmpty || _selectedProgram != 'all',
                  onReset: _resetFilters,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 28.h),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => SizedBox(height: 12.h),
                  itemBuilder: (_, i) {
                    final entry = filtered[i];
                    return _GuruPickerCard(
                      guru: entry.guru,
                      halaqoh: entry.halaqoh,
                      colors: colors,
                      isDark: isDark,
                      onTap: () => _selectGuru(
                        context,
                        entry.guru,
                        entry.halaqoh,
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PickerHeader extends StatelessWidget {
  final AppColorSet colors;
  final bool isDark;
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onLogoutTap;

  const _PickerHeader({
    required this.colors,
    required this.isDark,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onLogoutTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: colors.primaryGradient,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28.r),
          bottomRight: Radius.circular(28.r),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title + Subtitle + Logout Button
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pilih Guru Halaqoh',
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w700,
                            color: colors.textOnButton,
                            fontFamily: 'Poppins',
                            height: 1.25,
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Text(
                          'Pilih ustadz yang halaqohnya akan Anda badali hari ini.',
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: colors.textOnButton.withValues(alpha: 0.85),
                            fontFamily: 'Poppins',
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: onLogoutTap,
                      borderRadius: BorderRadius.circular(12.r),
                      child: Tooltip(
                        message: 'Keluar',
                        child: Container(
                          width: 44.w,
                          height: 44.w,
                          decoration: BoxDecoration(
                            color: colors.textOnButton.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12.r),
                            border: Border.all(
                              color: colors.textOnButton.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Icon(
                            Icons.logout_rounded,
                            color: colors.textOnButton,
                            size: 20.sp,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16.h),

              // High-contrast surface search bar
              Container(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(color: colors.border),
                  boxShadow: [
                    BoxShadow(
                      color: colors.textPrimary.withValues(alpha: isDark ? 0.22 : 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: TextField(
                  controller: searchController,
                  onChanged: onSearchChanged,
                  cursorColor: colors.primary,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    color: colors.textPrimary,
                    fontFamily: 'Poppins',
                  ),
                  decoration: InputDecoration(
                    hintText: 'Cari nama guru, halaqoh, atau NIP...',
                    hintStyle: TextStyle(
                      fontSize: 13.sp,
                      color: colors.textSecondary,
                      fontFamily: 'Poppins',
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: colors.textSecondary,
                      size: 20.sp,
                    ),
                    suffixIcon: searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Hapus pencarian',
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.textSecondary,
                              size: 18.sp,
                            ),
                            onPressed: onClearSearch,
                          )
                        : null,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      vertical: 13.h,
                      horizontal: 14.w,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgramFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final AppColorSet colors;
  final VoidCallback onTap;

  const _ProgramFilterChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20.r),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
          decoration: BoxDecoration(
            color: selected ? colors.primary : colors.surface,
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
            ),
          ),
          child: Text(
            label,
            softWrap: true,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: selected ? colors.textOnButton : colors.textSecondary,
              fontFamily: 'Poppins',
            ),
          ),
        ),
      ),
    );
  }
}

class _GuruPickerCard extends StatelessWidget {
  final GuruModel guru;
  final HalaqohModel halaqoh;
  final AppColorSet colors;
  final bool isDark;
  final VoidCallback onTap;

  const _GuruPickerCard({
    required this.guru,
    required this.halaqoh,
    required this.colors,
    required this.isDark,
    required this.onTap,
  });

  String _extractInitials(String fullName) {
    final cleaned = fullName
        .trim()
        .replaceFirst(RegExp(r'^(USTADZAH|USTADZ|UST\.?)\s+', caseSensitive: false), '')
        .trim();
    if (cleaned.isEmpty) return 'U';
    final parts = cleaned.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isTakhassus = guru.program == 'T' || halaqoh.program == 'T';
    final programLabel = isTakhassus ? 'Takhassus' : 'Reguler';
    final accentColor = isTakhassus ? colors.primary : colors.blue;
    final santriCount = halaqoh.santriIds.isNotEmpty
        ? halaqoh.santriIds.length
        : halaqoh.jumlahSantri;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: colors.textPrimary.withValues(alpha: isDark ? 0.16 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16.r),
          child: Padding(
            padding: EdgeInsets.all(16.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Avatar + Teacher & Halaqoh Identity + Chevron
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44.w,
                      height: 44.w,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        _extractInitials(guru.nama),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                          fontFamily: 'Poppins',
                        ),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            guru.nama.toUpperCase(),
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              fontFamily: 'Poppins',
                              height: 1.3,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            halaqoh.nama,
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w600,
                              color: colors.primary,
                              fontFamily: 'Poppins',
                              height: 1.35,
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Text(
                            'NIP: ${guru.nip}',
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: colors.textSecondary,
                              fontFamily: 'Poppins',
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Padding(
                      padding: EdgeInsets.only(top: 10.h),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.textSecondary.withValues(alpha: 0.65),
                        size: 22.sp,
                      ),
                    ),
                  ],
                ),

                SizedBox(height: 12.h),
                Divider(height: 1, thickness: 1, color: colors.borderLight),
                SizedBox(height: 10.h),

                // Bottom Metadata: Wrap prevents any horizontal overflow at any font scale
                Wrap(
                  spacing: 8.w,
                  runSpacing: 6.h,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetaPill(
                      label: programLabel,
                      backgroundColor:
                          accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
                      borderColor: accentColor.withValues(alpha: 0.28),
                      textColor: accentColor,
                    ),
                    if (halaqoh.kelas.trim().isNotEmpty)
                      _MetaPill(
                        label: 'Kelas ${halaqoh.kelas}',
                        backgroundColor: colors.secondary,
                        borderColor: colors.border,
                        textColor: colors.textPrimary,
                      ),
                    _MetaPill(
                      icon: Icons.groups_outlined,
                      label: '$santriCount Santri',
                      backgroundColor: colors.secondary,
                      borderColor: colors.border,
                      textColor: colors.textSecondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;

  const _MetaPill({
    this.icon,
    required this.label,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14.sp, color: textColor),
            SizedBox(width: 5.w),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w600,
                color: textColor,
                fontFamily: 'Poppins',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShimmerPickerCard extends StatelessWidget {
  final AppColorSet colors;

  const _ShimmerPickerCard({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerBox(width: 44.w, height: 44.w, radius: 12.r),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ShimmerBox(width: 180.w, height: 15.h, radius: 4.r),
                    SizedBox(height: 6.h),
                    ShimmerBox(width: 220.w, height: 13.h, radius: 4.r),
                    SizedBox(height: 6.h),
                    ShimmerBox(width: 120.w, height: 11.h, radius: 4.r),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Divider(height: 1, thickness: 1, color: colors.borderLight),
          SizedBox(height: 10.h),
          Wrap(
            spacing: 8.w,
            runSpacing: 6.h,
            children: [
              ShimmerBox(width: 72.w, height: 24.h, radius: 8.r),
              ShimmerBox(width: 64.w, height: 24.h, radius: 8.r),
              ShimmerBox(width: 82.w, height: 24.h, radius: 8.r),
            ],
          ),
        ],
      ),
    );
  }
}

class _PickerEmptyState extends StatelessWidget {
  final AppColorSet colors;
  final bool hasActiveFilter;
  final VoidCallback onReset;

  const _PickerEmptyState({
    required this.colors,
    required this.hasActiveFilter,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64.w,
              height: 64.w,
              decoration: BoxDecoration(
                color: colors.secondary,
                shape: BoxShape.circle,
                border: Border.all(color: colors.border),
              ),
              child: Icon(
                Icons.search_off_rounded,
                size: 30.sp,
                color: colors.textSecondary,
              ),
            ),
            SizedBox(height: 14.h),
            Text(
              hasActiveFilter
                  ? 'Tidak ada guru atau halaqoh yang sesuai'
                  : 'Belum ada guru halaqoh yang terdaftar',
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
                fontFamily: 'Poppins',
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              hasActiveFilter
                  ? 'Coba ubah kata kunci pencarian atau pilih filter program lainnya.'
                  : 'Data guru dan kelompok halaqoh akan muncul di sini setelah tersedia.',
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                fontSize: 12.5.sp,
                color: colors.textSecondary,
                fontFamily: 'Poppins',
                height: 1.45,
              ),
            ),
            if (hasActiveFilter) ...[
              SizedBox(height: 14.h),
              OutlinedButton(
                onPressed: onReset,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.primary,
                  side: BorderSide(color: colors.primary),
                  padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 10.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                ),
                child: Text(
                  'Reset Filter',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Poppins',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PickerErrorState extends StatelessWidget {
  final AppColorSet colors;
  final String message;
  final VoidCallback onRetry;

  const _PickerErrorState({
    required this.colors,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60.w,
              height: 60.w,
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 30.sp,
                color: colors.error,
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              'Gagal memuat daftar guru halaqoh',
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
                fontFamily: 'Poppins',
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              message,
              textAlign: TextAlign.center,
              softWrap: true,
              style: TextStyle(
                fontSize: 12.5.sp,
                color: colors.textSecondary,
                fontFamily: 'Poppins',
              ),
            ),
            SizedBox(height: 16.h),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.textOnButton,
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.r),
                ),
              ),
              child: Text(
                'Muat Ulang',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Poppins',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
