import 'package:PiliPlus/models/common/kid_curated_channel.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/services/route_stack_observer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ParentalControlService PIN hashing', () {
    test('verifies matching PIN and rejects wrong PIN', () {
      final hash = ParentalControlService.hashPin('2580');
      expect(ParentalControlService.verifyPinHash('2580', hash), isTrue);
      expect(ParentalControlService.verifyPinHash('2581', hash), isFalse);
      expect(ParentalControlService.verifyPinHash('', hash), isFalse);
      expect(ParentalControlService.verifyPinHash('2580', ''), isFalse);
      expect(ParentalControlService.verifyPinHash('2580', 'invalid'), isFalse);
    });

    test('uses distinct random salts for identical PINs', () {
      final h1 = ParentalControlService.hashPin('1234');
      final h2 = ParentalControlService.hashPin('1234');
      expect(h1, isNot(equals(h2)));
      expect(ParentalControlService.verifyPinHash('1234', h1), isTrue);
      expect(ParentalControlService.verifyPinHash('1234', h2), isTrue);
    });
  });

  group('ParentalControlService curfew window', () {
    test('handles overnight curfew window 21:00 - 07:00', () {
      const start = 21 * 60;
      const end = 7 * 60;
      expect(ParentalControlService.isMinuteInCurfew(20 * 60 + 59, start, end), isFalse);
      expect(ParentalControlService.isMinuteInCurfew(21 * 60, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(23 * 60 + 59, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(0, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(6 * 60 + 59, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(7 * 60, start, end), isFalse);
      expect(ParentalControlService.isMinuteInCurfew(14 * 60, start, end), isFalse);
    });

    test('handles daytime nap curfew window 12:30 - 14:00', () {
      const start = 12 * 60 + 30;
      const end = 14 * 60;
      expect(ParentalControlService.isMinuteInCurfew(12 * 60 + 29, start, end), isFalse);
      expect(ParentalControlService.isMinuteInCurfew(12 * 60 + 30, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(13 * 60 + 15, start, end), isTrue);
      expect(ParentalControlService.isMinuteInCurfew(14 * 60, start, end), isFalse);
    });

    test('equal start and end disables curfew', () {
      expect(ParentalControlService.isMinuteInCurfew(12 * 60, 12 * 60, 12 * 60), isFalse);
    });
  });

  group('ParentalControlService formatting', () {
    test('formats time of day and durations', () {
      expect(ParentalControlService.formatMinutesOfDay(7 * 60 + 5), '07:05');
      expect(ParentalControlService.formatMinutesOfDay(21 * 60), '21:00');
      expect(ParentalControlService.formatDurationClock(299), '04:59');
      expect(ParentalControlService.formatDurationClock(0), '00:00');
      expect(ParentalControlService.formatUsedSummary(45), '45 秒');
      expect(ParentalControlService.formatUsedSummary(600), '10 分钟');
      expect(ParentalControlService.formatUsedSummary(615), '10 分 15 秒');
    });
  });

  group('Phase 2 curated channels & blocklist helpers', () {
    test('encodes and decodes curated channels preserving order', () {
      const channels = [
        KidCuratedChannel(
          type: KidChannelType.favFolder,
          id: 1001,
          title: '自然科普',
        ),
        KidCuratedChannel(
          type: KidChannelType.followGroup,
          id: -1,
          title: '全部关注的 UP 主',
        ),
      ];
      final raw = ParentalControlService.encodeCuratedChannels(channels);
      final decoded = ParentalControlService.decodeCuratedChannels(raw);
      expect(decoded, equals(channels));
      expect(decoded[0].key, 'favFolder:1001');
      expect(decoded[1].key, 'followGroup:-1');
    });

    test('interleaves videos across UPs and deduplicates bvids', () {
      const a1 = KidSafeVideoItem(bvid: 'BV1a', title: 'A1', cover: '');
      const a2 = KidSafeVideoItem(bvid: 'BV2a', title: 'A2', cover: '');
      const b1 = KidSafeVideoItem(bvid: 'BV1b', title: 'B1', cover: '');
      const dup = KidSafeVideoItem(bvid: 'BV1a', title: 'A1 dup', cover: '');
      final merged = ParentalControlService.interleaveSafeVideos([
        [a1, a2],
        [b1, dup],
      ]);
      expect(merged.map((e) => e.bvid).toList(), ['BV1a', 'BV1b', 'BV2a']);
    });

    test('decodes blocked bvids safely on invalid JSON', () {
      expect(ParentalControlService.decodeBlockedBvids('not-json'), isEmpty);
      expect(
        ParentalControlService.decodeBlockedBvids('{"BV1xx":"测试视频"}'),
        {'BV1xx': '测试视频'},
      );
    });
  });

  group('RouteStackObserver single-video-page helpers', () {
    Route<void> makeRoute(String name) => PageRouteBuilder<void>(
      settings: RouteSettings(name: name),
      pageBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    test('routesMatching returns older matching routes excluding current', () {
      final observer = RouteStackObserver();
      final home = makeRoute('/');
      final video1 = makeRoute('/videoV');
      final member = makeRoute('/member');
      final video2 = makeRoute('/videoV');

      observer
        ..didPush(home, null)
        ..didPush(video1, home)
        ..didPush(member, video1)
        ..didPush(video2, member);

      expect(
        observer.routesMatching(
          (r) => r.settings.name == '/videoV',
          exclude: video2,
        ),
        [video1],
      );

      observer.didRemove(video1, home);
      expect(
        observer.routesMatching(
          (r) => r.settings.name == '/videoV',
          exclude: video2,
        ),
        isEmpty,
      );

      final video3 = makeRoute('/videoV');
      observer.didReplace(newRoute: video3, oldRoute: video2);
      expect(
        observer.routesMatching(
          (r) => r.settings.name == '/videoV',
          exclude: video3,
        ),
        isEmpty,
      );
    });
  });
}
