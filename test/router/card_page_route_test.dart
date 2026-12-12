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
  Widget build(BuildContext context) => CardSource(
    item: _source,
    layout: .video,
    builder: (context) => GestureDetector(
      key: _source,
      onTap: () => CardOrigin.of(context)?.pushNamed<void>(
        '/videoV',
        arguments: {'cid': 42},
      ),
      child: const ColoredBox(color: Colors.amber),
    ),
  );
}

Future<ValueNotifier<Rect?>> _mount(
  WidgetTester tester, {
  Transition transition = Transition.fadeIn,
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
          name: '/videoV',
          page: () => const ColoredBox(key: _detail, color: Colors.black),
        ),
        GetPage(name: '/liveRoom', page: () => const _Card()),
        GetPage(name: '/dynamicDetail', page: () => const _Card()),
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

  test('poster and video cards fade metadata at their own cover edge', () {
    const size = Size(120, 220);
    expect(CardLayout.video.textOffset(size), const Offset(0, 75));
    expect(CardLayout.poster.textOffset(size), const Offset(0, 160));
    expect(
      CardLayout.posterRow.textOffset(const Size(360, 158)),
      const Offset(123, 0),
    );
    expect(
      CardLayout.videoRow.textOffset(const Size(360, 110)),
      const Offset(172, 0),
    );
    expect(CardLayout.plain.textOffset(size), isNull);
  });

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
    expect(CardOrigin.of(tester.element(find.byKey(_source))), isNull);
  });

  testWidgets('noTransition opts out of card motion', (tester) async {
    await _mount(tester, transition: Transition.noTransition);
    expect(CardOrigin.of(tester.element(find.byKey(_source))), isNull);
  });

  testWidgets(
    'query parameters, nested routes and typed results survive a round trip',
    (tester) async {
      await _mount(tester);
      CardOrigin source() =>
          CardOrigin.of(tester.element(find.byKey(_source)))!;
      Get.parameters = {'id': 'previous'};
      final result = source().pushNamed<bool>('/liveRoom?id=42', arguments: 42);
      await tester.pumpAndSettle();
      expect(Get.arguments, 42);
      expect(Get.parameters['id'], '42');
      final args = {'item': Object(), 'viewComment': true};
      source().pushNamed<void>('/dynamicDetail', arguments: args);
      await tester.pumpAndSettle();
      expect(Get.arguments, same(args));
      expect(Get.parameters, isEmpty);
      Get.back();
      await tester.pumpAndSettle();
      expect(Get.arguments, 42);
      Get.back(result: true);
      await tester.pumpAndSettle();
      expect(await result, isTrue);
      expect(Get.currentRoute, '/');
    },
  );

  testWidgets('late lookups cannot navigate from a covered route', (
    tester,
  ) async {
    await _mount(tester);
    final origin = CardOrigin.of(tester.element(find.byKey(_source)))!;
    Get.toNamed('/liveRoom', arguments: 12);
    await tester.pumpAndSettle();
    origin.pushNamed<void>('/videoV');
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/liveRoom');
    expect(find.byKey(_detail), findsNothing);
    Get.back();
    await tester.pumpAndSettle();
  });

  testWidgets('a long post only rasterizes its visible region', (tester) async {
    await _mount(tester, start: const Rect.fromLTWH(40, -1000, 320, 2600));
    await _open(tester);
    final image = tester.widget<RawImage>(find.byType(RawImage));
    expect(
      tester.getRect(find.byType(RawImage)),
      const Rect.fromLTWH(40, 0, 320, 600),
    );
    expect(image.image!.height, lessThanOrEqualTo(1200));
    await tester.pumpAndSettle();
    Get.back();
    await tester.pumpAndSettle();
  });

  testWidgets('a recycled cell cannot receive the previous item on return', (
    tester,
  ) async {
    final item = ValueNotifier(Object());
    addTearDown(item.dispose);
    await tester.pumpWidget(
      GetMaterialApp(
        defaultTransition: Transition.fadeIn,
        getPages: [
          GetPage(
            name: '/',
            page: () => ValueListenableBuilder(
              valueListenable: item,
              builder: (context, value, _) => Center(
                child: SizedBox.square(
                  dimension: 120,
                  child: CardSource(
                    item: value,
                    builder: (context) => GestureDetector(
                      key: _source,
                      onTap: () =>
                          CardOrigin.of(context)!.pushNamed<void>('/detail'),
                      child: const ColoredBox(color: Colors.blue),
                    ),
                  ),
                ),
              ),
            ),
          ),
          GetPage(
            name: '/detail',
            page: () => const ColoredBox(color: Colors.black),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await _open(tester);
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pumpAndSettle();
    item.value = Object();
    await tester.pump();
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpAndSettle();
  });
}
