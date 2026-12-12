import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/style.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

typedef _Snapshot = ({
  Rect rect,
  Rect visible,
  ui.Image image,
  Offset? textOffset,
});

/// Where to fade the metadata while the thumbnail expands.
enum CardLayout {
  plain,
  video,
  poster,
  videoRow,
  posterRow;

  // Horizontal cards use 5 logical pixels of padding above and below.
  Offset? textOffset(Size size) => switch (this) {
    plain => null,
    video => Offset(0, size.width / Style.aspectRatio),
    poster => Offset(0, size.width / Style.aspectRatio3x4),
    videoRow || posterRow => Offset(
      Style.safeSpace +
          (size.height - 10) *
              (this == videoRow ? Style.aspectRatio : Style.aspectRatio3x4),
      0,
    ),
  };
}

/// The key prevents a recycled cell from becoming another item's return target.
/// Use the builder's context to look up [CardOrigin] before any async work.
class CardSource extends RepaintBoundary {
  CardSource({
    required Object item,
    required WidgetBuilder builder,
    this.layout = CardLayout.plain,
  }) : super(
         key: ObjectKey(item),
         child: Builder(builder: builder),
       );

  final CardLayout layout;

  @override
  RenderCardSource createRenderObject(BuildContext context) =>
      RenderCardSource(layout);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderCardSource renderObject,
  ) {
    renderObject.layoutType = layout;
  }
}

class RenderCardSource extends RenderRepaintBoundary {
  RenderCardSource(this.layoutType);
  CardLayout layoutType;

  // Tall posts can span several screens. Rasterize just the displayed region.
  ui.Image capture(Rect region, double pixelRatio) =>
      (layer! as OffsetLayer).toImageSync(region, pixelRatio: pixelRatio);
}

class CardOrigin {
  CardOrigin._(RenderCardSource card, this._route, this._pixelRatio)
    : _card = WeakReference(card);

  final WeakReference<RenderCardSource> _card;
  final ModalRoute<dynamic> _route;
  final double _pixelRatio;

  static CardOrigin? of(BuildContext context) {
    // Native Cupertino routes install the edge-swipe recognizer themselves.
    if (MediaQuery.disableAnimationsOf(context) ||
        Get.defaultTransition == Transition.noTransition ||
        (Get.defaultTransition == Transition.native &&
            (Platform.isIOS || Platform.isMacOS))) {
      return null;
    }
    final card = context.findAncestorRenderObjectOfType<RenderCardSource>();
    final route = ModalRoute.of(context);
    if (route == null || card == null) return null;
    return CardOrigin._(card, route, MediaQuery.devicePixelRatioOf(context));
  }

  Future<T?> pushNamed<T>(String name, {Object? arguments}) async {
    // InkWell may have invalidated the card in the tap handler.
    await WidgetsBinding.instance.endOfFrame;
    final navigator = _route.navigator;
    if (navigator == null || !_route.isCurrent) return null;

    final page = Get.routeTree.matchRoute(name).route;
    // Let GetX handle redirects and any unknown or non-page routes itself.
    if (page == null ||
        page.name != Uri.parse(name).path ||
        page.middlewares?.isNotEmpty == true) {
      return navigator.pushNamed<T>(name, arguments: arguments);
    }
    final snapshot = _capture(navigator);
    if (snapshot == null) {
      return navigator.pushNamed<T>(name, arguments: arguments);
    }

    // Match the parameter handling of GetX's PageRedirect for direct pushes.
    Get.parameters = page.parameters ?? {};
    return navigator.push<T>(
      _CardPageRoute<T>(
        snapshot,
        settings: RouteSettings(name: name, arguments: arguments),
        page: page.page,
        binding: page.binding,
        bindings: page.bindings,
        parameter: page.parameters,
        maintainState: page.maintainState,
        origin: this,
      ),
    );
  }

  _Snapshot? _capture(NavigatorState navigator) {
    final card = _card.target;
    final overlay = navigator.overlay?.context.findRenderObject();
    if (card == null ||
        !card.attached ||
        !card.hasSize ||
        overlay is! RenderBox ||
        !overlay.hasSize) {
      return null;
    }

    Rect bounds(RenderObject box) =>
        MatrixUtils.transformRect(box.getTransformTo(overlay), box.paintBounds);

    final rect = bounds(card);
    if (!rect.isFinite || rect.isEmpty) return null;
    var visible = rect.intersect(Offset.zero & overlay.size);
    final viewport = RenderAbstractViewport.maybeOf(card);
    if (viewport != null) visible = visible.intersect(bounds(viewport));
    if (visible.isEmpty) return null;

    final crop = rect.height > overlay.size.height;
    final region = crop
        ? MatrixUtils.transformRect(
            overlay.getTransformTo(card),
            visible,
          ).intersect(Offset.zero & card.size)
        : Offset.zero & card.size;
    if (!region.isFinite || region.isEmpty) return null;
    final textOffset = crop ? null : card.layoutType.textOffset(card.size);
    try {
      final image = card.capture(region, math.min(_pixelRatio, 2));
      return (
        rect: crop ? visible : rect,
        visible: visible,
        image: image,
        textOffset: textOffset == null ? null : textOffset / card.size.width,
      );
    } catch (error) {
      debugPrint('Card snapshot unavailable: $error');
      return null;
    }
  }
}

/// Keep GetX's route reports and the player's RouteAware callbacks intact.
class _CardPageRoute<T> extends GetPageRoute<T> {
  _CardPageRoute(
    this._snapshot, {
    required super.settings,
    required super.page,
    super.binding,
    super.bindings,
    super.parameter,
    super.maintainState,
    required this.origin,
  });

  final CardOrigin origin;
  _Snapshot? _snapshot;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 400);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  TickerFuture didPush() {
    // Release the GPU image during playback. An interrupted push keeps it
    // until the reverse animation finishes.
    return super.didPush()..then((_) => _releaseSnapshot());
  }

  @override
  bool didPop(T? result) {
    if (animation!.isCompleted && !willHandlePopInternally) {
      // The underlying route paints again on the first reverse frame. Read
      // its current layout and content before the card starts fading in.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = navigator;
        if (nav != null) _snapshot = origin._capture(nav);
      });
    }
    return super.didPop(result);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final snapshot = _snapshot;
            final t = Curves.easeInOutCubic.transform(animation.value);
            final screen = Offset.zero & size;
            final frame = Rect.lerp(snapshot?.rect ?? screen, screen, t)!;
            final clip = Rect.lerp(snapshot?.visible ?? screen, screen, t)!;
            // Only change paint geometry. The player and the rest of the
            // destination keep their final constraints throughout the flight.
            final scale = size.isEmpty
                ? 1.0
                : math.max(
                    frame.width / size.width,
                    frame.height / size.height,
                  );
            final opacity = snapshot == null
                ? t
                : const Interval(0.08, 0.65).transform(t);
            // Fade the metadata before the two sets of titles overlap.
            final text = snapshot?.textOffset;
            return ClipRRect(
              clipper: _CardClipper(clip, snapshot == null ? 0 : 12 * (1 - t)),
              clipBehavior: t == 1 ? Clip.none : Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (opacity < 1 && snapshot != null)
                    Positioned.fromRect(
                      rect: frame,
                      child: ColoredBox(
                        color: background,
                        child: RawImage(
                          image: snapshot.image,
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                        ),
                      ),
                    ),
                  if (text != null && opacity < 1)
                    Positioned.fromRect(
                      rect: Rect.fromPoints(
                        frame.topLeft + text * frame.width,
                        frame.bottomRight,
                      ),
                      child: ColoredBox(
                        color: background.withValues(
                          alpha: const Interval(0, 0.18).transform(t),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: frame.topCenter - Offset(size.width / 2, 0),
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.topCenter,
                      child: Opacity(opacity: opacity, child: child),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _releaseSnapshot() {
    _snapshot?.image.dispose();
    _snapshot = null;
  }

  @override
  void dispose() {
    _releaseSnapshot();
    super.dispose();
  }
}

class _CardClipper extends CustomClipper<RRect> {
  const _CardClipper(this.frame, this.radius);

  final Rect frame;
  final double radius;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(frame, Radius.circular(radius));

  @override
  bool shouldReclip(_CardClipper oldClipper) =>
      oldClipper.frame != frame || oldClipper.radius != radius;
}
