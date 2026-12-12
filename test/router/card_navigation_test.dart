import 'dart:io';

import 'package:PiliPlus/models/common/dynamic/article_type.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/article/article_list/article.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/live/live_search/room_item.dart';
import 'package:PiliPlus/models_new/space/space_article/item.dart';
import 'package:PiliPlus/pages/article_list/widgets/item.dart';
import 'package:PiliPlus/pages/live_search/widgets/live_search_room.dart';
import 'package:PiliPlus/pages/member_article/widget/item.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/router/card_page_route.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _destination = Key('destination');

Future<void> _mount(WidgetTester tester, Widget card) async {
  await tester.pumpWidget(
    GetMaterialApp(
      defaultTransition: Transition.fadeIn,
      getPages: [
        GetPage(
          name: '/',
          page: () => Material(
            child: Center(
              child: SizedBox(width: 240, height: 240, child: card),
            ),
          ),
        ),
        for (final name in [
          '/videoV',
          '/articlePage',
          '/liveRoom',
          '/dynamicDetail',
        ])
          GetPage(
            name: name,
            page: () =>
                const ColoredBox(key: _destination, color: Colors.black),
          ),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(
  WidgetTester tester,
  String name, {
  bool animated = true,
}) async {
  await tester.tap(find.byType(CardSource));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(Get.currentRoute, name);
  final snapshot = find.descendant(
    of: find.byType(ClipRRect),
    matching: find.byType(RawImage),
  );
  // The source can also contain a placeholder image. Only the transition
  // snapshot has the full card's dimensions.
  expect(
    snapshot.evaluate().any(
      (element) => element.size!.width >= 240 && element.size!.height >= 240,
    ),
    animated,
  );
  await tester.pumpAndSettle();
  expect(find.byKey(_destination), findsOneWidget);
}

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili-card-test-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('setting');
  });
  tearDown(() async {
    Get.reset();
    await GStorage.setting.clear();
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  testWidgets('history preserves the video position in milliseconds', (
    tester,
  ) async {
    var refreshed = false;
    await _mount(
      tester,
      MineHistoryItem(
        item: HistoryItemModel(
          history: History(oid: 123, cid: 456, business: 'archive'),
          title: 'history',
          progress: 32,
        ),
        onPop: () => refreshed = true,
      ),
    );
    await _tap(tester, '/videoV');
    expect(Get.arguments['progress'], 32000);
    expect(Get.arguments['cid'], 456);
    expect(refreshed, isFalse);
    Get.back();
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
  });

  testWidgets('live search opens the chosen room', (tester) async {
    await _mount(
      tester,
      LiveCardVSearch(
        item: LiveSearchRoomItemModel(
          roomid: 123,
          name: 'name',
          title: 'live',
          cover: '',
        ),
      ),
    );
    await _tap(tester, '/liveRoom');
    expect(Get.arguments, 123);
  });

  testWidgets('article list keeps opus ids and type', (tester) async {
    await _mount(
      tester,
      ArticleListItem(
        item: ArticleListItemModel(id: 1, dynIdStr: '92', title: 'article'),
      ),
    );
    await _tap(tester, '/articlePage');
    expect(Get.arguments, {'id': '92', 'type': ArticleType.opus});
  });

  testWidgets('a member article URI keeps its card origin', (tester) async {
    await _mount(
      tester,
      MemberArticleItem(
        SpaceArticleItem(title: 'text', uri: 'bilibili://article/73'),
      ),
    );
    await _tap(tester, '/articlePage');
    expect(Get.arguments, {'id': '73', 'type': ArticleType.read});
  });

  testWidgets('dynamic comment action retains its target', (tester) async {
    final item = DynamicItemModel.fromJson({
      'id_str': '71',
      'type': 'DYNAMIC_TYPE_WORD',
    });
    await _mount(
      tester,
      CardSource(
        item: item,
        builder: (context) => GestureDetector(
          onTap: () => PageUtils.pushDynDetail(
            item,
            origin: CardOrigin.of(context),
            isPush: true,
            viewComment: true,
          ),
          child: const ColoredBox(color: Colors.amber),
        ),
      ),
    );
    await _tap(tester, '/dynamicDetail');
    expect(Get.arguments, {'item': item, 'viewComment': true});
  });

  testWidgets('playlist extra arguments survive the transition', (
    tester,
  ) async {
    const extra = {
      'mediaId': 124,
      'sourceType': SourceType.playlist,
      'isContinuePlaying': true,
    };
    await _mount(
      tester,
      CardSource(
        item: extra,
        builder: (context) => GestureDetector(
          onTap: () => PageUtils.toVideoPage(
            origin: CardOrigin.of(context),
            aid: 1,
            cid: 2,
            extraArguments: extra,
          ),
          child: const ColoredBox(color: Colors.amber),
        ),
      ),
    );
    await _tap(tester, '/videoV');
    for (final entry in extra.entries) {
      expect(Get.arguments[entry.key], entry.value);
    }
  });

  testWidgets('disabling card motion preserves ordinary named navigation', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.cardTransition, false),
    );
    await _mount(
      tester,
      ArticleListItem(item: ArticleListItemModel(id: 5, title: 'article')),
    );
    await _tap(tester, '/articlePage', animated: false);
    expect(Get.arguments['id'], '5');
  });
}
