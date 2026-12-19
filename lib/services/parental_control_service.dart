import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/common/kid_curated_channel.dart';
import 'package:PiliPlus/models/common/member/contribute_type.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';

enum ParentalLockReason {
  none,
  curfew,
  dailyLimit,
  eyeRest,
}

class ParentalControlService {
  ParentalControlService._();
  static final ParentalControlService instance = ParentalControlService._();

  static const int _kMaxGraceRemainingMs = 10 * 60 * 1000;

  static const List<String> kKidHorrorBlockKeywords = [
    '恐怖',
    '惊悚',
    '诡异',
    '灵异',
    '鬼故事',
    '都市传说',
    'SCP',
    '后室',
    'Backrooms',
    '伪人',
    '规则怪谈',
    '细思极恐',
    '童年阴影',
    '慎入',
    '高能预警',
    'Herobrine',
    '中式恐怖',
    '民俗恐怖',
    '吓人',
    '邪门',
    '怪谈',
    '惊吓',
    '鬼片',
    '恐怖游戏',
    '恐怖模组',
    '恐怖MC',
  ];

  // Reactive config mirrors
  final RxBool enabled = false.obs;
  final RxBool hideSearch = false.obs;
  final RxBool hideSearchTrending = false.obs;
  final RxBool hideNonKidTabs = false.obs;
  final RxBool lockPlayerMore = false.obs;
  final RxBool lockNormalSpeed = false.obs;
  final RxBool disableAutoPlayRelated = false.obs;

  // Phase 2: Curated whitelist playground & single-video bvid blocklist
  final RxBool curatedMode = false.obs;
  final RxBool curatedLargeCard = false.obs;
  final RxBool curatedLockNav = false.obs;
  final RxList<KidCuratedChannel> curatedChannels = <KidCuratedChannel>[].obs;
  final RxMap<String, String> blockedBvids = <String, String>{}.obs;
  final Map<String, List<KidSafeVideoItem>> _curatedCache = {};

  // Runtime anti-addiction state
  final Rx<ParentalLockReason> activeLock = ParentalLockReason.none.obs;
  final RxBool waitingFinishCurrentVideo = false.obs;
  final RxBool inParentSettings = false.obs;
  int _parentSettingsDepth = 0;

  void enterParentSettings() {
    _parentSettingsDepth++;
    inParentSettings.value = true;
  }

  void leaveParentSettings() {
    _parentSettingsDepth = max(0, _parentSettingsDepth - 1);
    inParentSettings.value = _parentSettingsDepth > 0;
    if (!inParentSettings.value) {
      evaluateNow();
    }
  }
  final RxInt restRemainingSeconds = 0.obs;
  final RxInt dailyUsedSeconds = 0.obs;
  final RxInt dailyExtraSeconds = 0.obs;
  final RxInt continuousSeconds = 0.obs;

  ParentalLockReason _pendingLockReason = ParentalLockReason.none;
  String? _graceBvid;
  int? _graceCid;
  int _lastActiveEpochMs = 0;
  int _restUntilEpochMs = 0;
  int _curfewAllowUntilMs = 0;
  int _lastSeenEpochMs = 0;
  String _usageDate = '';
  String _bypassDate = '';
  int _ticksSincePersist = 0;
  bool _warned3Min = false;
  bool _warned1Min = false;
  Timer? _timer;
  bool _initialized = false;

  bool get hasPin => Pref.parentalPinHash.isNotEmpty;

  bool get shouldLockSettings =>
      enabled.value && Pref.parentalLockSettings && hasPin;

  bool get shouldHidePlayerMore => lockPlayerMore.value;

  bool get shouldDisableAutoPlayRelated => disableAutoPlayRelated.value;

  bool get isSpeedLockedNormal => lockNormalSpeed.value;

  bool get isBypassedToday => _bypassDate == _todayKey(DateTime.now());

  int get effectiveDailyLimitSeconds =>
      Pref.parentalDailyLimitMinutes * 60 + dailyExtraSeconds.value;

  int get dailyRemainingSeconds =>
      max(0, effectiveDailyLimitSeconds - dailyUsedSeconds.value);

  int get singleRemainingSeconds =>
      max(0, Pref.parentalSingleLimitMinutes * 60 - continuousSeconds.value);

  bool get isOverlayVisible =>
      enabled.value &&
      activeLock.value != ParentalLockReason.none &&
      !inParentSettings.value;

  void init() {
    if (_initialized) return;
    _initialized = true;
    _loadRuntimeState();
    syncConfigFromPref();
  }

  void syncConfigFromPref() {
    final isOn = Pref.parentalControlEnabled && hasPin;
    enabled.value = isOn;
    hideSearch.value = isOn && Pref.parentalHideSearch;
    hideSearchTrending.value = isOn && Pref.parentalHideSearchTrending;
    hideNonKidTabs.value = isOn && Pref.parentalHideNonKidTabs;
    lockPlayerMore.value = isOn && Pref.parentalLockPlayerMore;
    lockNormalSpeed.value = isOn && Pref.parentalLockNormalSpeed;
    disableAutoPlayRelated.value = isOn && Pref.parentalDisableAutoPlayRelated;

    curatedMode.value = isOn && Pref.parentalCuratedMode;
    curatedLargeCard.value =
        curatedMode.value && Pref.parentalCuratedLargeCard;
    curatedLockNav.value = curatedMode.value && Pref.parentalCuratedLockNav;
    _loadCuratedConfig();

    if (isOn) {
      _startTimer();
      evaluateNow();
      if (lockNormalSpeed.value) {
        final ctr = PlPlayerController.instance;
        if (ctr != null && !ctr.isLive && ctr.playbackSpeed != 1.0) {
          unawaited(ctr.setPlaybackSpeed(1.0));
        }
      }
    } else {
      _stopTimer();
      _clearRuntimeLocks();
    }
  }

  void _startTimer() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _clearRuntimeLocks() {
    activeLock.value = ParentalLockReason.none;
    waitingFinishCurrentVideo.value = false;
    _pendingLockReason = ParentalLockReason.none;
    _graceBvid = null;
    _graceCid = null;
    restRemainingSeconds.value = 0;
  }

  void _loadRuntimeState() {
    final cache = GStorage.localCache;
    final now = DateTime.now();
    final today = _todayKey(now);
    final nowMs = now.millisecondsSinceEpoch;

    _usageDate = cache.get(LocalCacheKey.parentalUsageDate, defaultValue: '')
        as String;
    _lastSeenEpochMs =
        (cache.get(LocalCacheKey.parentalLastSeenEpochMs, defaultValue: 0)
                as num)
            .toInt();
    _bypassDate = cache.get(LocalCacheKey.parentalBypassDate, defaultValue: '')
        as String;
    _restUntilEpochMs =
        (cache.get(LocalCacheKey.parentalRestUntilEpochMs, defaultValue: 0)
                as num)
            .toInt();
    _curfewAllowUntilMs =
        (cache.get(LocalCacheKey.parentalCurfewAllowUntilMs, defaultValue: 0)
                as num)
            .toInt();
    _lastActiveEpochMs =
        (cache.get(LocalCacheKey.parentalLastActiveEpochMs, defaultValue: 0)
                as num)
            .toInt();

    if (_usageDate == today || (nowMs < _lastSeenEpochMs && _usageDate.isNotEmpty)) {
      dailyUsedSeconds.value =
          (cache.get(LocalCacheKey.parentalDailyUsedSeconds, defaultValue: 0)
                  as num)
              .toInt();
      dailyExtraSeconds.value =
          (cache.get(LocalCacheKey.parentalExtraSeconds, defaultValue: 0)
                  as num)
              .toInt();
      continuousSeconds.value =
          (cache.get(LocalCacheKey.parentalContinuousSeconds, defaultValue: 0)
                  as num)
              .toInt();
    } else {
      _resetDay(today, nowMs);
    }

    if (_lastActiveEpochMs > 0 &&
        nowMs - _lastActiveEpochMs >= Pref.parentalRestMinutes * 60 * 1000) {
      continuousSeconds.value = 0;
    }
  }

  void _resetDay(String today, int nowMs) {
    _usageDate = today;
    dailyUsedSeconds.value = 0;
    dailyExtraSeconds.value = 0;
    continuousSeconds.value = 0;
    _restUntilEpochMs = 0;
    _curfewAllowUntilMs = 0;
    _warned3Min = false;
    _warned1Min = false;
    _lastSeenEpochMs = nowMs;
    _persistRuntimeState();
  }

  void _persistRuntimeState() {
    GStorage.localCache
      ..put(LocalCacheKey.parentalUsageDate, _usageDate)
      ..put(LocalCacheKey.parentalDailyUsedSeconds, dailyUsedSeconds.value)
      ..put(LocalCacheKey.parentalExtraSeconds, dailyExtraSeconds.value)
      ..put(LocalCacheKey.parentalBypassDate, _bypassDate)
      ..put(LocalCacheKey.parentalContinuousSeconds, continuousSeconds.value)
      ..put(LocalCacheKey.parentalLastActiveEpochMs, _lastActiveEpochMs)
      ..put(LocalCacheKey.parentalRestUntilEpochMs, _restUntilEpochMs)
      ..put(LocalCacheKey.parentalCurfewAllowUntilMs, _curfewAllowUntilMs)
      ..put(LocalCacheKey.parentalLastSeenEpochMs, _lastSeenEpochMs);
  }

  void evaluateNow() {
    if (!enabled.value) return;
    _onTick(countPlaybackSecond: false);
  }

  void _onTick({bool countPlaybackSecond = true}) {
    if (!enabled.value) return;
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final today = _todayKey(now);

    if (_usageDate != today && nowMs >= _lastSeenEpochMs) {
      _resetDay(today, nowMs);
      _clearRuntimeLocks();
    }
    if (nowMs > _lastSeenEpochMs) {
      _lastSeenEpochMs = nowMs;
    }

    // Bypassed for today
    if (_bypassDate == today) {
      if (activeLock.value != ParentalLockReason.none ||
          waitingFinishCurrentVideo.value) {
        _clearRuntimeLocks();
      }
      return;
    }

    // 1. Active eye-rest countdown
    if (_restUntilEpochMs > nowMs) {
      final leftSec = ((_restUntilEpochMs - nowMs) / 1000).ceil();
      restRemainingSeconds.value = leftSec;
      _engageLock(ParentalLockReason.eyeRest, startRestIfNeeded: false);
      return;
    } else if (_restUntilEpochMs > 0) {
      _restUntilEpochMs = 0;
      restRemainingSeconds.value = 0;
      continuousSeconds.value = 0;
      _warned3Min = false;
      _warned1Min = false;
      if (activeLock.value == ParentalLockReason.eyeRest) {
        activeLock.value = ParentalLockReason.none;
      }
      _persistRuntimeState();
    }

    final player = PlPlayerController.instance;
    final isPlaying = player != null && player.playerStatus.isPlaying;

    // If waiting to finish current video but player is gone, lock now.
    if (waitingFinishCurrentVideo.value && player == null) {
      _engageLock(_pendingLockReason);
      return;
    }

    // 2. Curfew check
    final inCurfew = Pref.parentalCurfewEnabled &&
        nowMs >= _curfewAllowUntilMs &&
        isMinuteInCurfew(
          now.hour * 60 + now.minute,
          Pref.parentalCurfewStartMinutes,
          Pref.parentalCurfewEndMinutes,
        );
    if (inCurfew) {
      if (waitingFinishCurrentVideo.value) {
        if (!isPlaying && player == null) {
          _engageLock(ParentalLockReason.curfew);
        }
        return;
      }
      if (isPlaying &&
          Pref.parentalFinishCurrentVideo &&
          _canGraceFinish(player)) {
        _enterGraceMode(
          ParentalLockReason.curfew,
          player,
          '快到睡觉时间啦，看完当前视频就休息哦~',
        );
        return;
      }
      _engageLock(ParentalLockReason.curfew);
      return;
    } else if (activeLock.value == ParentalLockReason.curfew) {
      activeLock.value = ParentalLockReason.none;
    }

    // 3. Daily limit check (even if not currently playing)
    if (Pref.parentalDailyLimitEnabled &&
        dailyUsedSeconds.value >= effectiveDailyLimitSeconds) {
      if (!waitingFinishCurrentVideo.value) {
        _engageLock(ParentalLockReason.dailyLimit);
        return;
      }
    } else if (activeLock.value == ParentalLockReason.dailyLimit) {
      activeLock.value = ParentalLockReason.none;
    }

    // 4. Track active playback seconds
    if (countPlaybackSecond && isPlaying) {
      if (_lastActiveEpochMs > 0 &&
          nowMs - _lastActiveEpochMs >= Pref.parentalRestMinutes * 60 * 1000) {
        continuousSeconds.value = 0;
      }
      _lastActiveEpochMs = nowMs;
      dailyUsedSeconds.value += 1;
      continuousSeconds.value += 1;
      _ticksSincePersist += 1;
      if (_ticksSincePersist >= 10) {
        _ticksSincePersist = 0;
        _persistRuntimeState();
      }

      if (!waitingFinishCurrentVideo.value) {
        _maybeShowAdvanceWarning(now);

        if (Pref.parentalDailyLimitEnabled &&
            dailyUsedSeconds.value >= effectiveDailyLimitSeconds) {
          _persistRuntimeState();
          if (Pref.parentalFinishCurrentVideo && _canGraceFinish(player)) {
            _enterGraceMode(
              ParentalLockReason.dailyLimit,
              player,
              '今日观看时长到啦，看完当前视频就休息哦~',
            );
          } else {
            _engageLock(ParentalLockReason.dailyLimit);
          }
          return;
        }

        if (Pref.parentalSingleLimitEnabled &&
            continuousSeconds.value >= Pref.parentalSingleLimitMinutes * 60) {
          _persistRuntimeState();
          if (Pref.parentalFinishCurrentVideo && _canGraceFinish(player)) {
            _enterGraceMode(
              ParentalLockReason.eyeRest,
              player,
              '看完当前视频后眼睛要休息 ${Pref.parentalRestMinutes} 分钟哦~',
            );
          } else {
            _engageLock(ParentalLockReason.eyeRest);
          }
          return;
        }
      }
    } else if (!isPlaying && _ticksSincePersist > 0) {
      _ticksSincePersist = 0;
      _persistRuntimeState();
    } else if (!isPlaying &&
        continuousSeconds.value > 0 &&
        _lastActiveEpochMs > 0 &&
        nowMs - _lastActiveEpochMs >= Pref.parentalRestMinutes * 60 * 1000) {
      continuousSeconds.value = 0;
      _warned3Min = false;
      _warned1Min = false;
      _persistRuntimeState();
    }
  }

  void _maybeShowAdvanceWarning(DateTime now) {
    final candidates = <int>[];
    if (Pref.parentalDailyLimitEnabled) {
      candidates.add(dailyRemainingSeconds);
    }
    if (Pref.parentalSingleLimitEnabled) {
      candidates.add(singleRemainingSeconds);
    }
    if (Pref.parentalCurfewEnabled &&
        now.millisecondsSinceEpoch >= _curfewAllowUntilMs) {
      final secUntilCurfew = _secondsUntilCurfewStart(now);
      if (secUntilCurfew != null) {
        candidates.add(secUntilCurfew);
      }
    }
    if (candidates.isEmpty) return;
    final minLeft = candidates.reduce(min);
    if (minLeft <= 60 && minLeft > 0 && !_warned1Min) {
      _warned1Min = true;
      SmartDialog.showToast('还有 1 分钟就要休息啦~');
    } else if (minLeft <= 180 && minLeft > 60 && !_warned3Min) {
      _warned3Min = true;
      SmartDialog.showToast('还有 3 分钟就要休息啦~');
    }
  }

  int? _secondsUntilCurfewStart(DateTime now) {
    final startMin = Pref.parentalCurfewStartMinutes;
    final endMin = Pref.parentalCurfewEndMinutes;
    if (startMin == endMin) return null;
    final nowSec = now.hour * 3600 + now.minute * 60 + now.second;
    final startSec = startMin * 60;
    final diff = startSec - nowSec;
    if (diff > 0 && diff <= 300) return diff;
    return null;
  }

  bool _canGraceFinish(PlPlayerController player) {
    if (player.isLive) return false;
    final durationMs = player.durationInMilliseconds;
    final positionMs = player.positionInMilliseconds;
    if (durationMs <= 0) return false;
    final remainingMs = durationMs - positionMs;
    return remainingMs > 0 && remainingMs <= _kMaxGraceRemainingMs;
  }

  void _enterGraceMode(
    ParentalLockReason reason,
    PlPlayerController player,
    String toast,
  ) {
    waitingFinishCurrentVideo.value = true;
    _pendingLockReason = reason;
    _graceBvid = player.currentBvid;
    _graceCid = player.cid;
    SmartDialog.showToast(toast);
  }

  void _engageLock(
    ParentalLockReason reason, {
    bool startRestIfNeeded = true,
  }) {
    if (reason == ParentalLockReason.none) return;
    waitingFinishCurrentVideo.value = false;
    _pendingLockReason = ParentalLockReason.none;
    _graceBvid = null;
    _graceCid = null;

    if (reason == ParentalLockReason.eyeRest && startRestIfNeeded) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (_restUntilEpochMs <= nowMs) {
        _restUntilEpochMs = nowMs + Pref.parentalRestMinutes * 60 * 1000;
        restRemainingSeconds.value = Pref.parentalRestMinutes * 60;
      }
    }

    if (activeLock.value != reason) {
      activeLock.value = reason;
      _persistRuntimeState();
    }

    final player = PlPlayerController.instance;
    if (player != null) {
      if (player.playerStatus.isPlaying) {
        unawaited(player.pause());
      }
      if (player.isFullScreen.value) {
        unawaited(player.triggerFullScreen(status: false));
      }
    }
  }

  /// 当前视频播完时调用；若正处于"播完当前视频再锁"阶段，返回 true 阻止自动连播。
  bool handleVideoCompleted() {
    if (!enabled.value || !waitingFinishCurrentVideo.value) return false;
    _engageLock(_pendingLockReason);
    return true;
  }

  /// 拦截播放启动或切新视频。
  bool shouldBlockPlayback({String? bvid, int? cid}) {
    if (!enabled.value || isBypassedToday) return false;
    evaluateNow();
    if (activeLock.value != ParentalLockReason.none) {
      return true;
    }
    if (waitingFinishCurrentVideo.value) {
      final sameVideo =
          (_graceBvid != null && bvid != null && _graceBvid == bvid) &&
          (_graceCid == null || cid == null || _graceCid == cid);
      if (!sameVideo) {
        _engageLock(_pendingLockReason);
        return true;
      }
    }
    return false;
  }

  /// 家长临时续时（适用于每日上限、护眼休息以及宵禁临时放行）
  void grantExtraMinutes(int minutes) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    dailyExtraSeconds.value += minutes * 60;
    continuousSeconds.value = 0;
    _restUntilEpochMs = 0;
    restRemainingSeconds.value = 0;
    if (Pref.parentalCurfewEnabled &&
        isMinuteInCurfew(
          DateTime.now().hour * 60 + DateTime.now().minute,
          Pref.parentalCurfewStartMinutes,
          Pref.parentalCurfewEndMinutes,
        )) {
      _curfewAllowUntilMs = nowMs + minutes * 60 * 1000;
    }
    _warned3Min = false;
    _warned1Min = false;
    _clearRuntimeLocks();
    _persistRuntimeState();
    SmartDialog.showToast('已临时续时 $minutes 分钟');
  }

  void skipCurrentEyeRest() {
    _restUntilEpochMs = 0;
    restRemainingSeconds.value = 0;
    continuousSeconds.value = 0;
    _warned3Min = false;
    _warned1Min = false;
    if (activeLock.value == ParentalLockReason.eyeRest) {
      activeLock.value = ParentalLockReason.none;
    }
    _persistRuntimeState();
    SmartDialog.showToast('已结束本次护眼休息');
  }

  void bypassForToday() {
    _bypassDate = _todayKey(DateTime.now());
    _restUntilEpochMs = 0;
    restRemainingSeconds.value = 0;
    _clearRuntimeLocks();
    _persistRuntimeState();
    SmartDialog.showToast('今日已暂时解除时长与宵禁限制，明日自动恢复');
  }

  void resetTodayUsage() {
    final now = DateTime.now();
    _bypassDate = '';
    _resetDay(_todayKey(now), now.millisecondsSinceEpoch);
    _clearRuntimeLocks();
    evaluateNow();
    SmartDialog.showToast('已重置今日观看计时');
  }

  Future<void> savePin(String pin) async {
    final hashed = hashPin(pin);
    await GStorage.setting.put(SettingBoxKey.parentalPinHash, hashed);
  }

  bool verifyPin(String pin) => verifyPinHash(pin, Pref.parentalPinHash);

  /// 一键向共用的标题屏蔽词追加常见恐怖/惊悚关键词，返回新增条数。
  Future<int> appendPresetHorrorKeywords() async {
    final stored = Pref.banWordForRecommend;
    final items = Pref.parseBanWordItems(stored);
    var added = 0;
    for (final word in kKidHorrorBlockKeywords) {
      final escaped = RegExp.escape(word);
      if (!items.contains(escaped) && !items.contains(word)) {
        items.add(escaped);
        added++;
      }
    }
    if (added > 0) {
      final joined = items.join('\n');
      await GStorage.setting.put(SettingBoxKey.banWordForRecommend, joined);
      final compiled = Pref.compileBanWord(joined);
      RecommendFilter.rcmdRegExp = compiled;
      RecommendFilter.enableFilter = compiled.isNotEmpty;
    }
    return added;
  }

  bool isBvidBlocked(String? bvid) =>
      bvid != null && bvid.isNotEmpty && blockedBvids.containsKey(bvid);

  bool isSafeForKid(KidSafeVideoItem item) {
    if (isBvidBlocked(item.bvid)) return false;
    if (RecommendFilter.filterTitle(item.title)) return false;
    if (RecommendFilter.filterUpName(item.ownerName)) return false;
    if (RecommendFilter.filterUser(item.ownerMid)) return false;
    return true;
  }

  void _loadCuratedConfig() {
    curatedChannels.assignAll(decodeCuratedChannels(Pref.parentalCuratedChannels));
    blockedBvids.assignAll(decodeBlockedBvids(Pref.parentalBlockedBvids));
  }

  Future<void> saveCuratedChannels(List<KidCuratedChannel> channels) async {
    final encoded = encodeCuratedChannels(channels);
    await GStorage.setting.put(SettingBoxKey.parentalCuratedChannels, encoded);
    curatedChannels.assignAll(channels);
    _curatedCache.clear();
  }

  Future<void> blockBvid(String bvid, {String title = ''}) async {
    if (bvid.isEmpty) return;
    blockedBvids[bvid] = title.trim().isEmpty ? bvid : title.trim();
    await GStorage.setting.put(
      SettingBoxKey.parentalBlockedBvids,
      jsonEncode(blockedBvids),
    );
    for (final list in _curatedCache.values) {
      list.removeWhere((e) => e.bvid == bvid);
    }
    SmartDialog.showToast('已加入宝宝屏蔽单');
  }

  Future<void> unblockBvid(String bvid) async {
    if (!blockedBvids.containsKey(bvid)) return;
    blockedBvids.remove(bvid);
    await GStorage.setting.put(
      SettingBoxKey.parentalBlockedBvids,
      jsonEncode(blockedBvids),
    );
  }

  Future<void> clearBlockedBvids() async {
    blockedBvids.clear();
    await GStorage.setting.put(SettingBoxKey.parentalBlockedBvids, '{}');
  }

  void cacheCuratedVideos(String channelKey, List<KidSafeVideoItem> items) {
    _curatedCache[channelKey] = List<KidSafeVideoItem>.of(items);
  }

  /// 精选模式下加载视频详情页下方的安全替代推荐列表
  Future<LoadingState<List<HotVideoItemModel>?>> loadSafeRelatedVideos({
    required String currentBvid,
    String? preferredChannelKey,
  }) async {
    if (_curatedCache.isEmpty && curatedChannels.isNotEmpty) {
      await _warmChannelCache(curatedChannels.first);
    }

    final seen = <String>{currentBvid};
    final result = <HotVideoItemModel>[];

    void addFrom(Iterable<KidSafeVideoItem>? items) {
      if (items == null) return;
      for (final item in items) {
        if (result.length >= 20) break;
        if (!isSafeForKid(item)) continue;
        if (seen.add(item.bvid)) {
          result.add(item.toHotVideoItemModel());
        }
      }
    }

    if (preferredChannelKey != null) {
      addFrom(_curatedCache[preferredChannelKey]);
    }
    for (final channel in curatedChannels) {
      if (channel.key == preferredChannelKey) continue;
      addFrom(_curatedCache[channel.key]);
    }
    for (final entry in _curatedCache.entries) {
      addFrom(entry.value);
    }

    return Success(result);
  }

  Future<void> _warmChannelCache(KidCuratedChannel channel) async {
    try {
      if (channel.type == KidChannelType.favFolder) {
        final res = await FavHttp.userFavFolderDetail(
          mediaId: channel.id,
          pn: 1,
          ps: 20,
        );
        if (res case Success(:final response)) {
          final items = (response.medias ?? const [])
              .map((m) => KidSafeVideoItem.fromFavMedia(m, channelKey: channel.key))
              .nonNulls
              .where(isSafeForKid)
              .toList();
          cacheCuratedVideos(channel.key, items);
        }
      } else {
        final mid = Accounts.main.mid;
        if (mid == 0) return;
        final followRes = channel.id == -1
            ? await FollowHttp.followings(vmid: mid, pn: 1, ps: 12)
            : await MemberHttp.followUpGroup(
                mid: mid,
                tagid: channel.id,
                pn: 1,
                ps: 12,
              );
        if (followRes case Success(:final response)) {
          final ups = (response.list ?? const []).take(6).toList();
          final lists = await Future.wait(
            ups.map((up) async {
              final arch = await MemberHttp.spaceArchive(
                type: ContributeType.video,
                mid: up.mid,
                pn: 1,
              );
              if (arch case Success(:final response)) {
                return (response.item ?? const [])
                    .take(5)
                    .map(
                      (i) => KidSafeVideoItem.fromSpaceArchive(
                        i,
                        upMid: up.mid,
                        upName: up.uname,
                        channelKey: channel.key,
                      ),
                    )
                    .nonNulls
                    .where(isSafeForKid)
                    .toList();
              }
              return const <KidSafeVideoItem>[];
            }),
          );
          final merged = interleaveSafeVideos(lists);
          cacheCuratedVideos(channel.key, merged);
        }
      }
    } catch (_) {}
  }

  static List<KidSafeVideoItem> interleaveSafeVideos(
    List<List<KidSafeVideoItem>> lists,
  ) {
    final seen = <String>{};
    final out = <KidSafeVideoItem>[];
    for (var i = 0; lists.any((l) => i < l.length); i++) {
      for (final list in lists) {
        if (i >= list.length) continue;
        final item = list[i];
        if (seen.add(item.bvid)) {
          out.add(item);
        }
      }
    }
    return out;
  }

  static String encodeCuratedChannels(List<KidCuratedChannel> channels) =>
      jsonEncode(channels.map((e) => e.toJson()).toList());

  static List<KidCuratedChannel> decodeCuratedChannels(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map(KidCuratedChannel.fromJson)
            .nonNulls
            .toList();
      }
    } catch (_) {}
    return <KidCuratedChannel>[];
  }

  static Map<String, String> decodeBlockedBvids(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (k, v) => MapEntry(k.toString(), v is String ? v : v.toString()),
        );
      }
    } catch (_) {}
    return <String, String>{};
  }

  // ---- Pure static helpers (easily unit-testable) ----

  static String hashPin(String pin, {String? salt}) {
    final effectiveSalt = salt ?? _generateSalt();
    final digest = sha256.convert(utf8.encode('$effectiveSalt:$pin'));
    return '$effectiveSalt:$digest';
  }

  static bool verifyPinHash(String pin, String storedHash) {
    final sep = storedHash.indexOf(':');
    if (sep <= 0 || sep == storedHash.length - 1) return false;
    final salt = storedHash.substring(0, sep);
    final expected = hashPin(pin, salt: salt);
    if (expected.length != storedHash.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= expected.codeUnitAt(i) ^ storedHash.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _generateSalt() {
    final rng = Random.secure();
    const chars = '0123456789abcdef';
    return List.generate(16, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static bool isMinuteInCurfew(
    int nowMinutes,
    int startMinutes,
    int endMinutes,
  ) {
    if (startMinutes == endMinutes) return false;
    if (startMinutes < endMinutes) {
      return nowMinutes >= startMinutes && nowMinutes < endMinutes;
    }
    // Overnight window, e.g. 21:00 (1260) -> 07:00 (420)
    return nowMinutes >= startMinutes || nowMinutes < endMinutes;
  }

  static String formatMinutesOfDay(int minutes) {
    final clamped = minutes.clamp(0, 1439);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String formatDurationClock(int totalSeconds) {
    final safe = max(0, totalSeconds);
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String formatUsedSummary(int totalSeconds) {
    final safe = max(0, totalSeconds);
    final mins = safe ~/ 60;
    final secs = safe % 60;
    if (mins == 0) return '$secs 秒';
    if (secs == 0) return '$mins 分钟';
    return '$mins 分 $secs 秒';
  }

  static String _todayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';
}
