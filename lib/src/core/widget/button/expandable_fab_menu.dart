import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:my_halaqoh/src/core/theme/app_colors.dart';

/// Data model for an action item in [ExpandableFabMenu].
class ExpandableFabItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const ExpandableFabItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// An expandable floating action button menu rendered as a self-contained
/// overlay inside a screen's `Scaffold.body` [Stack].
///
/// Unlike `flutter_expandable_fab`'s `Scaffold.floatingActionButton` slot
/// integration, this widget never relies on `ScaffoldPrelayoutGeometry` (so it
/// is always visible from frame 1) and never expands `Scaffold`'s FAB slot to
/// full screen height (so `SnackBarBehavior.floating` always positions
/// cleanly without throwing `Floating SnackBar presented off screen`).
class ExpandableFabMenu extends StatefulWidget {
  final List<ExpandableFabItem> items;
  final EdgeInsets? margin;

  const ExpandableFabMenu({
    super.key,
    required this.items,
    this.margin,
  });

  @override
  State<ExpandableFabMenu> createState() => ExpandableFabMenuState();
}

class ExpandableFabMenuState extends State<ExpandableFabMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _expandAnimation;

  bool get isOpen => _controller.value > 0.5;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 240),
      vsync: this,
    )..addListener(() {
        if (mounted) setState(() {});
      });
    _expandAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.fastOutSlowIn,
      reverseCurve: Curves.easeOutQuad,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void toggle() {
    if (_controller.isAnimating) return;
    if (_controller.value == 0.0) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  void close() {
    if (_controller.value > 0.0) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final rightOffset =
        widget.margin != null ? 16.0 + widget.margin!.right : 20.w;
    final bottomOffset =
        (widget.margin != null ? 16.0 + widget.margin!.bottom : 20.h) +
            bottomPadding;

    final showOverlay = _controller.value > 0.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Backdrop blur + scrim only mounted while expanded/animating
        if (showOverlay)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: close,
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: 2.0 * _expandAnimation.value,
                  sigmaY: 2.0 * _expandAnimation.value,
                ),
                child: Container(
                  color: Colors.black.withValues(
                    alpha: 0.35 * _expandAnimation.value,
                  ),
                ),
              ),
            ),
          ),

        // Expanding action buttons
        if (showOverlay)
          ...List.generate(widget.items.length, (index) {
            final item = widget.items[index];
            final distance = 60.h * (index + 1) * _expandAnimation.value;
            return Positioned(
              right: rightOffset + 8.0,
              bottom: bottomOffset + 8.0 + distance,
              child: Opacity(
                opacity: _expandAnimation.value.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.75 + (0.25 * _expandAnimation.value),
                  alignment: Alignment.centerRight,
                  child: _buildActionButton(context, colors, item),
                ),
              ),
            );
          }),

        // Main toggle FAB — always visible and unobstructed
        Positioned(
          right: rightOffset,
          bottom: bottomOffset,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (showOverlay)
                  Opacity(
                    opacity: _expandAnimation.value.clamp(0.0, 1.0),
                    child: FloatingActionButton(
                      heroTag: null,
                      onPressed: toggle,
                      backgroundColor: colors.surface,
                      foregroundColor: colors.textPrimary,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        side: BorderSide(
                          color: colors.border.withValues(alpha: 0.8),
                          width: 1.2,
                        ),
                      ),
                      child: Icon(Icons.close_rounded, color: colors.textPrimary),
                    ),
                  ),
                if (!isOpen)
                  Opacity(
                    opacity: (1.0 - _expandAnimation.value).clamp(0.0, 1.0),
                    child: Transform.rotate(
                      angle: _expandAnimation.value * 0.8,
                      child: FloatingActionButton(
                        heroTag: null,
                        onPressed: toggle,
                        backgroundColor: colors.primary,
                        foregroundColor: colors.textOnButton,
                        elevation: 4,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.r),
                        ),
                        child: Icon(
                          Icons.grid_view_rounded,
                          color: colors.textOnButton,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton(
    BuildContext context,
    AppColorSet colors,
    ExpandableFabItem item,
  ) {
    void handleTap() {
      close();
      item.onTap();
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: handleTap,
            borderRadius: BorderRadius.circular(8.r),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(8.r),
                border: Border.all(
                  color: colors.border.withValues(alpha: 0.6),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                item.label,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                  fontFamily: 'Poppins',
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 10.w),
        FloatingActionButton.small(
          heroTag: null,
          backgroundColor: colors.surface,
          foregroundColor: colors.primary,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12.r),
            side: BorderSide(
              color: colors.border.withValues(alpha: 0.6),
              width: 0.8,
            ),
          ),
          onPressed: handleTap,
          child: Icon(item.icon, size: 18.sp, color: colors.primary),
        ),
      ],
    );
  }
}
