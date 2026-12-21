import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/parental_control/curated_picker_page.dart';
import 'package:PiliPlus/pages/setting/parental_control/pin_dialog.dart';
import 'package:PiliPlus/pages/setting/reply_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/switch_item.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class ParentalControlPage extends StatefulWidget {
  const ParentalControlPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<ParentalControlPage> createState() => _ParentalControlPageState();
}

class _ParentalControlPageState extends State<ParentalControlPage> {
  final _service = ParentalControlService.instance;

  @override
  void initState() {
    super.initState();
    _service.enterParentSettings();
  }

  @override
  void dispose() {
    _service.leaveParentSettings();
    super.dispose();
  }

  Future<void> _onToggleMaster(bool targetValue) async {
    if (targetValue) {
      if (!_service.hasPin) {
        final pin = await showCreateParentalPinDialog(context);
        if (pin == null) return;
        await _service.savePin(pin);
      }
      await GStorage.setting.put(SettingBoxKey.parentalControlEnabled, true);
      _service.syncConfigFromPref();
      if (mounted) setState(() {});
      SmartDialog.showToast('已开启家长控制 / 儿童模式');
    } else {
      if (_service.hasPin) {
        final ok = await showVerifyParentalPinDialog(
          context,
          title: '关闭家长控制',
          subtitle: '请输入家长密码确认关闭',
        );
        if (!ok) return;
      }
      await GStorage.setting.put(SettingBoxKey.parentalControlEnabled, false);
      _service.syncConfigFromPref();
      if (mounted) setState(() {});
      SmartDialog.showToast('已关闭家长控制');
    }
  }

  Future<void> _pickDailyLimit() async {
    int minutes = Pref.parentalDailyLimitMinutes;
    final res = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final theme = Theme.of(ctx);
          return AlertDialog(
            title: const Text('每日总时长上限'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$minutes 分钟',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Slider(
                  value: minutes.toDouble().clamp(10, 180),
                  min: 10,
                  max: 180,
                  divisions: 34,
                  label: '$minutes 分钟',
                  onChanged: (v) => setDialogState(() => minutes = v.round()),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final preset in const [15, 30, 45, 60, 90])
                      ChoiceChip(
                        label: Text('$preset分'),
                        selected: minutes == preset,
                        onSelected: (_) =>
                            setDialogState(() => minutes = preset),
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(minutes),
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (res != null) {
      await GStorage.setting.put(SettingBoxKey.parentalDailyLimitMinutes, res);
      _service.evaluateNow();
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickEyeRest() async {
    int singleMin = Pref.parentalSingleLimitMinutes;
    int restMin = Pref.parentalRestMinutes;
    final res = await showDialog<(int, int)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final theme = Theme.of(ctx);
          return AlertDialog(
            title: const Text('单次护眼休息'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '连续观看：$singleMin 分钟后休息',
                  style: theme.textTheme.titleSmall,
                ),
                Slider(
                  value: singleMin.toDouble().clamp(5, 60),
                  min: 5,
                  max: 60,
                  divisions: 11,
                  label: '$singleMin 分钟',
                  onChanged: (v) => setDialogState(() => singleMin = v.round()),
                ),
                const SizedBox(height: 8),
                Text(
                  '每次休息：$restMin 分钟',
                  style: theme.textTheme.titleSmall,
                ),
                Slider(
                  value: restMin.toDouble().clamp(1, 20),
                  min: 1,
                  max: 20,
                  divisions: 19,
                  label: '$restMin 分钟',
                  onChanged: (v) => setDialogState(() => restMin = v.round()),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop((singleMin, restMin)),
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (res != null) {
      await GStorage.setting.put(
        SettingBoxKey.parentalSingleLimitMinutes,
        res.$1,
      );
      await GStorage.setting.put(SettingBoxKey.parentalRestMinutes, res.$2);
      _service.evaluateNow();
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickCurfewWindow() async {
    final initStart = TimeOfDay(
      hour: Pref.parentalCurfewStartMinutes ~/ 60,
      minute: Pref.parentalCurfewStartMinutes % 60,
    );
    final start = await showTimePicker(
      context: context,
      initialTime: initStart,
      helpText: '选择宵禁开始时间（如 21:00）',
    );
    if (start == null || !mounted) return;
    final initEnd = TimeOfDay(
      hour: Pref.parentalCurfewEndMinutes ~/ 60,
      minute: Pref.parentalCurfewEndMinutes % 60,
    );
    final end = await showTimePicker(
      context: context,
      initialTime: initEnd,
      helpText: '选择宵禁结束时间（如 07:00）',
    );
    if (end == null) return;
    await GStorage.setting.put(
      SettingBoxKey.parentalCurfewStartMinutes,
      start.hour * 60 + start.minute,
    );
    await GStorage.setting.put(
      SettingBoxKey.parentalCurfewEndMinutes,
      end.hour * 60 + end.minute,
    );
    _service.evaluateNow();
    if (mounted) setState(() {});
  }

  Future<void> _importHorrorKeywords() async {
    final added = await _service.appendPresetHorrorKeywords();
    if (added > 0) {
      SmartDialog.showToast('已新增 $added 个防恐怖/惊悚屏蔽词（可在推荐流设置中调整）');
    } else {
      SmartDialog.showToast('常见防恐怖/惊悚屏蔽词均已存在');
    }
    if (mounted) setState(() {});
  }

  Future<void> _openBlockedBvidsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.85,
        builder: (ctx, scrollCtr) => Obx(() {
          final entries = _service.blockedBvids.entries.toList();
          final theme = Theme.of(ctx);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '宝宝屏蔽单（${entries.length}）',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (entries.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          await _service.clearBlockedBvids();
                          SmartDialog.showToast('已清空宝宝屏蔽单');
                        },
                        child: const Text('清空全部'),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          '暂无单条屏蔽视频\n长按精选卡片或点击三点菜单可随时添加',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                            height: 1.6,
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: scrollCtr,
                        itemCount: entries.length,
                        itemBuilder: (ctx, index) {
                          final entry = entries[index];
                          return ListTile(
                            title: Text(
                              entry.value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              entry.key,
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                            trailing: TextButton(
                              onPressed: () => _service.unblockBvid(entry.key),
                              child: const Text('恢复'),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        }),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _sectionHeader(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildStatusCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return Obx(() {
      final isOn = _service.enabled.value;
      final used = _service.dailyUsedSeconds.value;
      final total = _service.effectiveDailyLimitSeconds;
      final ratio = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
      final bypassed = _service.isBypassedToday;

      return Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        elevation: 0,
        color: isOn
            ? cs.primaryContainer.withValues(alpha: 0.45)
            : cs.surfaceContainerHighest.withValues(alpha: 0.5),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isOn ? Icons.verified_user_rounded : Icons.shield_outlined,
                    color: isOn ? cs.primary : cs.outline,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isOn
                          ? bypassed
                              ? '家长控制已开启（今日临时解除限制）'
                              : '家长控制 / 儿童模式已开启'
                          : '家长控制未开启',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (isOn)
                    TextButton(
                      onPressed: () {
                        _service.resetTodayUsage();
                        setState(() {});
                      },
                      child: const Text('重置今日计时'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '今日累计播放：${ParentalControlService.formatUsedSummary(used)}'
                '${Pref.parentalDailyLimitEnabled ? ' / 上限 ${total ~/ 60} 分钟' : ''}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              if (Pref.parentalDailyLimitEnabled) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(4)),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isOn = Pref.parentalControlEnabled && _service.hasPin;
    final banCount = Pref.parseBanWordItems(Pref.banWordForRecommend).length;

    final body = ListView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewPaddingOf(context).bottom + 60,
      ),
      children: [
        _buildStatusCard(theme),
        SwitchListTile(
          secondary: const Icon(Icons.child_care_outlined),
          title: const Text('启用家长控制 / 儿童模式'),
          subtitle: Text(
            _service.hasPin ? '开启后应用下方防沉迷与界面限制' : '首次开启会引导设置 4 位家长密码',
          ),
          value: isOn,
          onChanged: _onToggleMaster,
        ),
        if (_service.hasPin)
          ListTile(
            leading: const Icon(Icons.password_outlined),
            title: const Text('修改家长密码'),
            subtitle: const Text('重新设置 4 位数字解锁密码'),
            onTap: () async {
              final changed = await showChangeParentalPinDialog(context);
              if (changed) {
                SmartDialog.showToast('家长密码已更新');
              }
            },
          ),
        _sectionHeader(theme, '时间防沉迷'),
        SetSwitchItem(
          title: '每日总时长上限',
          subtitle: '当前：${Pref.parentalDailyLimitMinutes} 分钟（点击修改，按实际播放累计）',
          leading: const Icon(Icons.hourglass_bottom_outlined),
          setKey: SettingBoxKey.parentalDailyLimitEnabled,
          defaultVal: true,
          isSplit: true,
          onChanged: (_) => _service.evaluateNow(),
          onTap: (_) => _pickDailyLimit(),
        ),
        SetSwitchItem(
          title: '单次护眼休息',
          subtitle:
              '连续观看 ${Pref.parentalSingleLimitMinutes} 分钟后休息 ${Pref.parentalRestMinutes} 分钟（点击修改）',
          leading: const Icon(Icons.spa_outlined),
          setKey: SettingBoxKey.parentalSingleLimitEnabled,
          defaultVal: true,
          isSplit: true,
          onChanged: (_) => _service.evaluateNow(),
          onTap: (_) => _pickEyeRest(),
        ),
        SetSwitchItem(
          title: '作息宵禁时段',
          subtitle:
              '当前：${ParentalControlService.formatMinutesOfDay(Pref.parentalCurfewStartMinutes)} - ${ParentalControlService.formatMinutesOfDay(Pref.parentalCurfewEndMinutes)}（点击修改）',
          leading: const Icon(Icons.bedtime_outlined),
          setKey: SettingBoxKey.parentalCurfewEnabled,
          defaultVal: true,
          isSplit: true,
          onChanged: (_) => _service.evaluateNow(),
          onTap: (_) => _pickCurfewWindow(),
        ),
        const SetSwitchItem(
          title: '允许看完当前视频再锁定',
          subtitle: '到点时若当前视频剩余不超过 10 分钟，允许播完再休息，避免中途黑屏哭闹',
          leading: Icon(Icons.favorite_border_rounded),
          setKey: SettingBoxKey.parentalFinishCurrentVideo,
          defaultVal: true,
        ),
        _sectionHeader(theme, '儿童模式与权限锁定'),
        SetSwitchItem(
          title: '锁定「设置」入口',
          subtitle: '进入设置页必须输入家长密码，防止孩子自行修改配置',
          leading: const Icon(Icons.lock_outline),
          setKey: SettingBoxKey.parentalLockSettings,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '隐藏播放器「更多设置」按钮',
          subtitle: '隐藏视频右上角三点高级设置菜单，避免误触',
          leading: const Icon(Icons.more_vert_outlined),
          setKey: SettingBoxKey.parentalLockPlayerMore,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '禁用播完自动连播相关视频',
          subtitle: '防止视频播完后无限连刷下一条推荐',
          leading: const Icon(Icons.playlist_remove_outlined),
          setKey: SettingBoxKey.parentalDisableAutoPlayRelated,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '锁定 1.0x 原速播放',
          subtitle: '隐藏倍速按钮并禁用长按倍速，保护专注力',
          leading: const Icon(Icons.speed_outlined),
          setKey: SettingBoxKey.parentalLockNormalSpeed,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '隐藏搜索入口',
          subtitle: '隐藏首页搜索栏与我的页搜索按钮',
          leading: const Icon(Icons.search_off_outlined),
          setKey: SettingBoxKey.parentalHideSearch,
          defaultVal: false,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '屏蔽热搜与搜索发现',
          subtitle: '开放搜索时不显示默认热词、热搜榜与搜索发现',
          leading: const Icon(Icons.trending_down_outlined),
          setKey: SettingBoxKey.parentalHideSearchTrending,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '精简首页与底栏',
          subtitle: '隐藏动态、直播、热门、分区和消息入口（关闭家长模式后自动恢复）',
          leading: const Icon(Icons.dashboard_customize_outlined),
          setKey: SettingBoxKey.parentalHideNonKidTabs,
          defaultVal: true,
          needReboot: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        _sectionHeader(theme, '精选白名单游乐园（第二阶段）'),
        SetSwitchItem(
          title: '开启精选白名单模式',
          subtitle: '首页仅展示已选收藏夹与关注分组，视频下方推荐自动替换为安全精选内容',
          leading: const Icon(Icons.auto_awesome_outlined),
          setKey: SettingBoxKey.parentalCuratedMode,
          defaultVal: false,
          onChanged: (value) async {
            _service.syncConfigFromPref();
            if (mounted) setState(() {});
            if (value && _service.curatedChannels.isEmpty && mounted) {
              await Get.to(() => const KidCuratedChannelPickerPage());
              if (mounted) setState(() {});
            }
          },
        ),
        Obx(() {
          final channels = _service.curatedChannels;
          final subtitle = channels.isEmpty
              ? '尚未选择频道，点击勾选你的收藏夹或关注分组'
              : '已选 ${channels.length} 个：${channels.map((e) => e.title).join('、')}';
          return ListTile(
            leading: const Icon(Icons.folder_special_outlined),
            title: const Text('管理精选频道（收藏夹 / 关注分组）'),
            subtitle: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Get.to(() => const KidCuratedChannelPickerPage());
              if (mounted) setState(() {});
            },
          );
        }),
        SetSwitchItem(
          title: '大封面极简布局',
          subtitle: '精选页与下方安全推荐采用大封面圆角卡片，去掉播放量与角标干扰',
          leading: const Icon(Icons.view_agenda_outlined),
          setKey: SettingBoxKey.parentalCuratedLargeCard,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        SetSwitchItem(
          title: '防跳出安全区',
          subtitle: '精选模式下禁止点击 UP 主主页、标签、简介外链与关注按钮',
          leading: const Icon(Icons.security_outlined),
          setKey: SettingBoxKey.parentalCuratedLockNav,
          defaultVal: true,
          onChanged: (_) => _service.syncConfigFromPref(),
        ),
        Obx(() {
          final count = _service.blockedBvids.length;
          return ListTile(
            leading: const Icon(Icons.block_outlined),
            title: const Text('宝宝屏蔽单（单条视频精确拉黑）'),
            subtitle: Text(
              count == 0
                  ? '暂无屏蔽视频（长按精选卡片可随时把单条视频加入屏蔽单）'
                  : '已精确屏蔽 $count 条视频（点击管理或恢复）',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openBlockedBvidsSheet,
          );
        }),
        _sectionHeader(theme, '低龄内容过滤与净化速览'),
        ListTile(
          leading: const Icon(Icons.auto_fix_high_outlined),
          title: const Text('一键添加防恐怖/惊悚屏蔽词'),
          subtitle: Text(
            '自动追加恐怖、惊悚、诡异、SCP、后室、Herobrine 等 ${ParentalControlService.kKidHorrorBlockKeywords.length} 个关键词（当前共 $banCount 条）',
          ),
          onTap: _importHorrorKeywords,
        ),
        ListTile(
          leading: const Icon(Icons.filter_alt_outlined),
          title: const Text('推荐流与相关视频过滤'),
          subtitle: Text(
            '已设 $banCount 条标题屏蔽词，相关视频过滤：${Pref.applyFilterToRelatedVideos ? '已开' : '已关'}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Get.to(
              () => const CommonSetting(
                settingType: SettingType.recommendSetting,
              ),
            );
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.subtitles_off_outlined),
          title: const Text('弹幕设置'),
          subtitle: Text('弹幕开关：${Pref.enableShowDanmaku ? '开启' : '已彻底关闭'}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Get.to(
              () => const CommonSetting(settingType: SettingType.dmSetting),
            );
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.comments_disabled_outlined),
          title: const Text('评论设置'),
          subtitle: Text(
            '视频评论：${Pref.showVideoReply ? '显示' : '已关闭'}，番剧评论：${Pref.showBangumiReply ? '显示' : '已关闭'}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Get.to(() => const ReplySetting());
            if (mounted) setState(() {});
          },
        ),
        const SetSwitchItem(
          title: '单视频页模式',
          subtitle: '打开新视频时替换上一个视频页，不保留返回历史并释放旧页内存',
          leading: Icon(Icons.layers_clear_outlined),
          setKey: SettingBoxKey.singleVideoPage,
          defaultVal: true,
        ),
        ListTile(
          leading: const Icon(Icons.tune_outlined),
          title: Text(PlatformUtils.isMobile ? '播放与音量限制' : '播放设置'),
          subtitle: Text(
            PlatformUtils.isMobile
                ? '下方操作栏：${Pref.showVideoActionBar ? '显示' : '已隐藏'}'
                      '｜强制音量：${Pref.enableForceVolume ? '${(Pref.forceVolume * 100).round()}%' : '未开'}'
                : '下方操作栏：${Pref.showVideoActionBar ? '显示' : '已隐藏'}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Get.to(
              () => const CommonSetting(settingType: SettingType.playSetting),
            );
            if (mounted) setState(() {});
          },
        ),
      ],
    );

    if (!widget.showAppBar) {
      return body;
    }
    return SimpleScaffold(
      appBar: AppBar(title: const Text('家长控制')),
      body: ViewSafeArea(child: body),
    );
  }
}
