import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

typedef _Snapshot = ({
  Rect rect,
  Rect visible,
  ui.Image image,
  Offset? textOffset,
});

/// Capture the tapped boundary before an asynchronous video lookup. Keying the
/// boundary by item prevents a recycled grid cell becoming the return target.
class CardOrigin {
  CardOrigin._(
    RenderRepaintBoundary card,
    this._route,
    this._pixelRatio,
    this._textOffset,
  ) : _card = WeakReference(card);

  final WeakReference<RenderRepaintBoundary> _card;
  final ModalRoute<dynamic> _route;
  final double _pixelRatio;

  // Top-left of the text area, below or beside the thumbnail.
  final Offset Function(Size)? _textOffset;

  static CardOrigin? of(
    BuildContext context, {
    Offset Function(Size)? textOffset,
  }) {
    // Native Cupertino routes install the edge-swipe recognizer themselves.
    if (MediaQuery.disableAnimationsOf(context) ||
        Get.defaultTransition == Transition.noTransition ||
        (Get.defaultTransition == Transition.native &&
            (Platform.isIOS || Platform.isMacOS))) {
      return null;
    }
    final route = ModalRoute.of(context);
    final card = context.findRenderObject();
    if (route == null || card is! RenderRepaintBoundary) return null;
    return CardOrigin._(
      card,
      route,
      MediaQuery.devicePixelRatioOf(context),
      textOffset,
    );
  }

  Future<void> push({
    required RouteSettings settings,
    required GetPageBuilder page,
  }) async {
    // InkWell may have invalidated the card in the tap handler.
    await WidgetsBinding.instance.endOfFrame;
    final navigator = _route.navigator;
    if (navigator == null || !_route.isCurrent) return;

    final snapshot = _capture(navigator);
    if (snapshot == null) {
      return navigator.pushNamed<void>(
        settings.name!,
        arguments: settings.arguments,
      );
    }
    return navigator.push<void>(
      _CardPageRoute(
        snapshot,
        settings: settings,
        page: page,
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

    final textOffset = _textOffset?.call(card.size);
    try {
      final image = card.toImageSync(pixelRatio: math.min(_pixelRatio, 2));
      return (
        rect: rect,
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
class _CardPageRoute extends GetPageRoute<void> {
  _CardPageRoute(
    this._snapshot, {
    required super.settings,
    required super.page,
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
  bool didPop(void result) {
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
