import 'package:PiliPlus/router/card_page_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const _start = Rect.fromLTWH(30, 120, 180, 210);
const _detail = Key('detail');
const _source = Key('source');

class _Card extends StatelessWidget {
  const _Card();

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: _source,
    child: GestureDetector(
      onTap: () =>
          CardOrigin.of(
            context,
            textOffset: (size) => size.width < size.height
                ? Offset(0, size.width / 1.6)
                : Offset(size.height * 1.6, 0),
          )?.push(
            settings: const RouteSettings(
              name: '/videoV',
              arguments: {'cid': 42},
            ),
            page: () => const ColoredBox(key: _detail, color: Colors.black),
          ),
      child: const ColoredBox(color: Colors.amber),
    ),
  );
}

Future<ValueNotifier<Rect?>> _mount(
  WidgetTester tester, {
  Transition transition = Transition.native,
  bool disableAnimations = false,
  Rect start = _start,
}) async {
  final position = ValueNotifier<Rect?>(start);
  addTearDown(position.dispose);
  await tester.pumpWidget(
    GetMaterialApp(
      defaultTransition: transition,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      getPages: [
        GetPage(
          name: '/',
          page: () => ValueListenableBuilder(
            valueListenable: position,
            builder: (context, rect, _) => Stack(
              children: [
                if (rect != null)
                  Positioned.fromRect(rect: rect, child: const _Card()),
              ],
            ),
          ),
        ),
      ],
    ),
  );
  await tester.pumpAndSettle();
  return position;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(_source));
  await tester.pump(); // Paint the tapped card before capture.
  await tester.pump(); // Lay out the destination offstage.
  await tester.pump(); // First visible frame.
}

void main() {
  tearDown(Get.reset);

  testWidgets(
    'expands the tapped card without resizing or replacing the player',
    (tester) async {
      await _mount(tester);
      await _open(tester);
      expect(Get.currentRoute, '/videoV');
      expect(Get.arguments['cid'], 42);
      expect(Get.routing.route, isA<GetPageRoute>());
      final player = tester.element(find.byKey(_detail));
      expect(tester.getRect(find.byType(RawImage)), _start);
      await tester.pump(const Duration(milliseconds: 180));
      final midway = tester.getRect(find.byType(RawImage));
      expect(midway.width, inExclusiveRange(_start.width, 800));
      expect(midway.top, inExclusiveRange(0, _start.top));
      expect(tester.getSize(find.byKey(_detail)), const Size(800, 600));
      await tester.pumpAndSettle();
      expect(tester.element(find.byKey(_detail)), same(player));
      expect(
        tester.getRect(find.byKey(_detail)),
        const Rect.fromLTWH(0, 0, 800, 600),
      );
      expect(find.byType(RawImage), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/');
      expect(tester.getRect(find.byKey(_source)), _start);
    },
  );

  testWidgets('reversing mid-flight keeps the current rectangle', (
    tester,
  ) async {
    await _mount(tester);
    await _open(tester);
    await tester.pump(const Duration(milliseconds: 170));
    final midway = tester.getRect(find.byType(RawImage));
    Get.back();
    await tester.pump();
    expect(tester.getRect(find.byType(RawImage)), midway);
    await tester.pumpAndSettle();
    expect(find.byKey(_detail), findsNothing);
  });

  testWidgets('return measures the moved card again', (tester) async {
    final position = await _mount(tester);
    await _open(tester);
    await tester.pumpAndSettle();
    const moved = Rect.fromLTWH(260, 310, 180, 210);
    position.value = moved;
    await tester.pump();
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 319));
    expect(
      tester.getRect(find.byType(RawImage)).topLeft,
      offsetMoreOrLessEquals(moved.topLeft, epsilon: 2),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_source)), moved);
  });

  testWidgets('removed source fades out without a stale card', (tester) async {
    final position = await _mount(tester);
    await _open(tester);
    await tester.pumpAndSettle();
    position.value = null;
    await tester.pump();
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/');
  });

  testWidgets('clips a partially visible card without stretching its image', (
    tester,
  ) async {
    const start = Rect.fromLTWH(16, -40, 360, 120);
    await _mount(tester, start: start);
    await _open(tester);
    final image = find.byType(RawImage);
    expect(tester.getRect(image), start);
    final clip = tester.widget<ClipRRect>(
      find.ancestor(of: image, matching: find.byType(ClipRRect)),
    );
    final visible = clip.clipper!.getClip(const Size(800, 600));
    expect(visible.outerRect, const Rect.fromLTWH(16, 0, 360, 80));
    await tester.pumpAndSettle();
    Get.back();
    await tester.pumpAndSettle();
  });

  testWidgets('disabled system animations opt out of card motion', (
    tester,
  ) async {
    await _mount(tester, disableAnimations: true);
    expect(CardOrigin.of(tester.element(find.byType(_Card))), isNull);
  });

  testWidgets('noTransition opts out of card motion', (tester) async {
    await _mount(tester, transition: Transition.noTransition);
    expect(CardOrigin.of(tester.element(find.byType(_Card))), isNull);
  });
}
