import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart' hide Text;

import 'brand.dart';
import 'language.dart';

/// How much backdrop sampling floating Liquid Glass surfaces perform.
///
/// [GlassMode.solid] removes every [BackdropFilter] while keeping the same
/// geometry, rim highlights, and elevation hierarchy for reduced-transparency
/// preferences or constrained hardware.
enum GlassMode { blur, solid }

/// Four-tier Apple-inspired Liquid Glass material hierarchy from
/// `REDESIGN_PROPOSAL.md`:
///
/// * [clear] — Primary floating toolbars, bubbles, search pills, markup bar.
/// * [frosted] — Floating bookmark panel, context menus, library cards/header.
/// * [sheet] — Dialogs, settings sheets, confirmation modals.
/// * [ambient] — Subtle background pills, badges, segmented capsules.
enum GlassTier { clear, frosted, sheet, ambient }

/// App-wide Liquid Glass mode scope.
class GlassScope extends InheritedWidget {
  const GlassScope({super.key, required this.mode, required super.child});

  final GlassMode mode;

  static GlassMode of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>()?.mode ??
      GlassMode.blur;

  @override
  bool updateShouldNotify(GlassScope oldWidget) => oldWidget.mode != mode;
}

/// Shared geometry and motion tokens for the Liquid Glass system.
abstract final class GlassTokens {
  static const double panelRadius = 22;
  static const double radius = panelRadius;
  static const double toolbarRadius = 24;
  static const double controlRadius = 20;
  static const double dialogRadius = 24;
  static const double cardRadius = 18;
  static const double margin = 12;
  static const double blurSigma = 20;
  static const double controlSize = 38;
  static const double compactControlSize = 36;

  /// For fingers.
  static const double touchControlSize = 44;
  static const double bubbleSize = 48;
  static const double touchBubbleSize = 52;
  static const Duration reveal = Duration(milliseconds: 200);
  static const Duration fast = Duration(milliseconds: 140);
}

/// Optical color tokens resolved per [Brightness] and [GlassTier].
class GlassColors {
  const GlassColors({
    required this.fillTop,
    required this.fillBottom,
    required this.rimTop,
    required this.rimBottom,
    required this.specularSheen,
    required this.shadow,
    required this.hover,
    required this.pillFill,
    required this.solid,
    required this.sigma,
  });

  final Color fillTop;
  final Color fillBottom;
  final Color rimTop;
  final Color rimBottom;
  final Color specularSheen;
  final Color shadow;
  final Color hover;
  final Color pillFill;
  final Color solid;
  final double sigma;

  /// The glass in the colors of the chosen theme.
  factory GlassColors.of(
    BuildContext context, {
    GlassTier tier = GlassTier.frosted,
  }) {
    final glass = GlassColors._blue(context, tier: tier);
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final base = dark ? Brand.darkSurface : Brand.lightSurface;
    if (scheme.surface == base) return glass;
    Color tint(Color color, Color to) => to.withValues(alpha: color.a);
    return GlassColors(
      fillTop: tint(glass.fillTop, scheme.surfaceContainerHighest),
      fillBottom: tint(glass.fillBottom, scheme.surface),
      rimTop: glass.rimTop,
      rimBottom: dark ? glass.rimBottom : tint(glass.rimBottom, scheme.outline),
      specularSheen: glass.specularSheen,
      shadow: glass.shadow,
      hover: glass.hover,
      pillFill: glass.pillFill,
      solid: Color.lerp(scheme.surface, scheme.surfaceContainerHighest, .5)!,
      sigma: glass.sigma,
    );
  }

  factory GlassColors._blue(
    BuildContext context, {
    GlassTier tier = GlassTier.frosted,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return switch (tier) {
        GlassTier.clear => const GlassColors(
          fillTop: Color(0xC81A2434),
          fillBottom: Color(0xB80E141F),
          rimTop: Color(0x52FFFFFF),
          rimBottom: Color(0x14FFFFFF),
          specularSheen: Color(0x1EFFFFFF),
          shadow: Color(0x88000000),
          hover: Color(0x22FFFFFF),
          pillFill: Color(0x24FFFFFF),
          solid: Color(0xFF151E2B),
          sigma: 24,
        ),
        GlassTier.frosted => const GlassColors(
          fillTop: Color(0xDE161F2E),
          fillBottom: Color(0xD40E1520),
          rimTop: Color(0x40FFFFFF),
          rimBottom: Color(0x10FFFFFF),
          specularSheen: Color(0x14FFFFFF),
          shadow: Color(0x7A000000),
          hover: Color(0x1FFFFFFF),
          pillFill: Color(0x1FFFFFFF),
          solid: Color(0xFF131B27),
          sigma: 20,
        ),
        GlassTier.sheet => const GlassColors(
          fillTop: Color(0xEC182231),
          fillBottom: Color(0xE8101722),
          rimTop: Color(0x3DFFFFFF),
          rimBottom: Color(0x12FFFFFF),
          specularSheen: Color(0x10FFFFFF),
          shadow: Color(0x96000000),
          hover: Color(0x1EFFFFFF),
          pillFill: Color(0x24FFFFFF),
          solid: Color(0xFF161F2D),
          sigma: 16,
        ),
        GlassTier.ambient => const GlassColors(
          fillTop: Color(0xA81A2434),
          fillBottom: Color(0x98121A26),
          rimTop: Color(0x2EFFFFFF),
          rimBottom: Color(0x0CFFFFFF),
          specularSheen: Color(0x0DFFFFFF),
          shadow: Color(0x4D000000),
          hover: Color(0x1FFFFFFF),
          pillFill: Color(0x1AFFFFFF),
          solid: Color(0xFF192231),
          sigma: 12,
        ),
      };
    }

    return switch (tier) {
      GlassTier.clear => const GlassColors(
        fillTop: Color(0xD8FFFFFF),
        fillBottom: Color(0xC6EDF3FC),
        rimTop: Color(0xF5FFFFFF),
        rimBottom: Color(0x52C7D6EE),
        specularSheen: Color(0x70FFFFFF),
        shadow: Color(0x28101C33),
        hover: Color(0x140E1A30),
        pillFill: Color(0x140F1C33),
        solid: Color(0xFFF9FBFF),
        sigma: 24,
      ),
      GlassTier.frosted => const GlassColors(
        fillTop: Color(0xEBFFFFFF),
        fillBottom: Color(0xDFEEF4FC),
        rimTop: Color(0xEBFFFFFF),
        rimBottom: Color(0x47C5D3E8),
        specularSheen: Color(0x52FFFFFF),
        shadow: Color(0x24101C33),
        hover: Color(0x120E1A30),
        pillFill: Color(0x120F1C33),
        solid: Color(0xFFF7FAFE),
        sigma: 20,
      ),
      GlassTier.sheet => const GlassColors(
        fillTop: Color(0xF5FFFFFF),
        fillBottom: Color(0xF0F1F6FD),
        rimTop: Color(0xF2FFFFFF),
        rimBottom: Color(0x52C9D6EA),
        specularSheen: Color(0x3DFFFFFF),
        shadow: Color(0x33101C33),
        hover: Color(0x120E1A30),
        pillFill: Color(0x120F1C33),
        solid: Color(0xFFFFFFFF),
        sigma: 16,
      ),
      GlassTier.ambient => const GlassColors(
        fillTop: Color(0xB8FFFFFF),
        fillBottom: Color(0xA6EAF0F9),
        rimTop: Color(0xCCFFFFFF),
        rimBottom: Color(0x38C7D6EE),
        specularSheen: Color(0x33FFFFFF),
        shadow: Color(0x17101C33),
        hover: Color(0x120E1A30),
        pillFill: Color(0x120F1C33),
        solid: Color(0xFFF2F6FC),
        sigma: 12,
      ),
    };
  }
}

/// Core Apple Liquid Glass surface container with directional optical rim,
/// subtle upper specular highlight sheen, diffused depth shadow, and single-pass
/// [BackdropFilter] wrapped in a [RepaintBoundary] for 60 fps scrolling.
///
/// Never wraps or filters the PDF viewer canvas; blur applies strictly within
/// this widget's own clipped footprint, and [GlassMode.solid] removes blur.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.tier = GlassTier.frosted,
    this.borderRadius = GlassTokens.panelRadius,
    this.blurSigma,
    this.elevation = 22,
    this.solid = false,
    this.clip = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final GlassTier tier;
  final double borderRadius;
  final double? blurSigma;
  final double elevation;
  final bool solid;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final mode = solid ? GlassMode.solid : GlassScope.of(context);
    final colors = GlassColors.of(context, tier: tier);
    final radius = BorderRadius.circular(borderRadius);
    final sigma = blurSigma ?? colors.sigma;

    Widget content = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: mode == GlassMode.solid ? colors.solid : null,
        gradient: mode == GlassMode.solid
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.fillTop, colors.fillBottom],
              ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // Subtle top optical specular highlight band (Liquid Glass reflection)
          if (mode == GlassMode.blur)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 18,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(borderRadius),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [colors.specularSheen, Colors.transparent],
                    ),
                  ),
                ),
              ),
            ),
          content,
        ],
      ),
    );

    if (mode == GlassMode.blur && sigma > 0) {
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: body,
      );
    }

    final rimmed = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.rimTop, colors.rimBottom],
        ),
      ),
      padding: const EdgeInsets.all(1),
      child: ClipRRect(borderRadius: radius, child: body),
    );

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: elevation <= 0
              ? null
              : [
                  BoxShadow(
                    color: colors.shadow,
                    blurRadius: elevation,
                    spreadRadius: -5,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        child: clip ? ClipRRect(borderRadius: radius, child: rimmed) : rimmed,
      ),
    );
  }
}

/// Jewel-like circular Liquid Glass floating bubble used independently by the
/// collapsed toolbar and collapsed bookmark panel.
class GlassBubble extends StatelessWidget {
  const GlassBubble({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = GlassTokens.bubbleSize,
    this.showIndicatorDot = false,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final bool showIndicatorDot;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tr(tooltip),
      child: Tooltip(
        message: tr(tooltip),
        child: GlassSurface(
          tier: GlassTier.clear,
          borderRadius: 999,
          elevation: 20,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      icon,
                      size: size * 0.44,
                      color: active ? scheme.primary : scheme.onSurface,
                    ),
                    if (showIndicatorDot)
                      Positioned(
                        right: size * 0.20,
                        top: size * 0.20,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.85),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal dialog styled with Tier 3 Liquid Glass sheet optics.
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    this.title,
    required this.content,
    this.actions,
    this.maxWidth = 440,
  });

  final Widget? title;
  final Widget content;
  final List<Widget>? actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: GlassSurface(
          tier: GlassTier.sheet,
          borderRadius: GlassTokens.dialogRadius,
          elevation: 28,
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.titleMedium!.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                    child: title!,
                  ),
                ),
              Flexible(child: content),
              if (actions != null && actions!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      for (var i = 0; i < actions!.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        actions![i],
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon button sized and coloured for floating Liquid Glass chrome.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.selected = false,
    this.size = GlassTokens.controlSize,
    this.iconSize = 19,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = GlassColors.of(context, tier: GlassTier.clear);
    return IconButton(
      onPressed: onPressed,
      tooltip: tr(tooltip),
      iconSize: iconSize,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        minimumSize: Size.square(size),
        maximumSize: Size.square(size + 6),
        fixedSize: Size.square(size),
        padding: EdgeInsets.zero,
        foregroundColor: selected ? scheme.onPrimary : scheme.onSurface,
        backgroundColor: selected ? scheme.primary : Colors.transparent,
        hoverColor: colors.hover,
        shape: const CircleBorder(),
      ),
      icon: Icon(icon),
    );
  }
}

/// Compact glass divider used inside horizontal or vertical floating toolbars.
class GlassSeparator extends StatelessWidget {
  const GlassSeparator({super.key, this.vertical = true});

  /// True for a vertical bar inside a horizontal row; false for a horizontal
  /// hairline inside a vertically docked toolbar.
  final bool vertical;

  @override
  Widget build(BuildContext context) => Container(
    width: vertical ? 1 : 22,
    height: vertical ? 20 : 1,
    margin: vertical
        ? const EdgeInsets.symmetric(horizontal: 4)
        : const EdgeInsets.symmetric(vertical: 4),
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .65),
  );
}

/// Compact frosted capsule pill (page indicator, zoom percentage, font step).
class GlassPageChip extends StatelessWidget {
  const GlassPageChip({
    super.key,
    required this.label,
    this.tooltip = 'Jump to page',
    this.onPressed,
    this.minWidth = 66,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onPressed;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = GlassColors.of(context, tier: GlassTier.clear);
    return Tooltip(
      message: tr(tooltip),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(minWidth, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          foregroundColor: scheme.onSurface,
          backgroundColor: colors.pillFill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
