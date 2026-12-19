import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/models/common/kid_curated_channel.dart';
import 'package:PiliPlus/models/common/member/contribute_type.dart';
import 'package:PiliPlus/models_new/follow/list.dart';
import 'package:PiliPlus/pages/home/view.dart' show userAvatar;
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/setting/parental_control/curated_picker_page.dart';
import 'package:PiliPlus/pages/setting/parental_control/pin_dialog.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 精选模式下打开安全视频并传递来源频道 key（供详情页安全替换相关视频）。
Future<void> openKidSafeVideo(KidSafeVideoItem item) async {
  if (ParentalControlService.instance.shouldBlockPlayback(
    bvid: item.bvid,
    cid: item.cid,
  )) {
    return;
  }
  int? cid = item.cid;
  if (cid == null || cid == 0) {
    SmartDialog.showLoading(msg: '正在打开...');
    cid = await SearchHttp.ab2c(bvid: item.bvid);
    SmartDialog.dismiss();
  }
  if (cid == null || cid == 0) {
    SmartDialog.showToast('视频信息加载失败');
    return;
  }
  PageUtils.toVideoPage(
    aid: item.aid,
    bvid: item.bvid,
    cid: cid,
    cover: item.cover,
    title: item.title,
    extraArguments: {
      if (item.channelKey != null) 'kidChannelKey': item.channelKey,
    },
  );
}

/// 家长长按单条视频卡片加入「宝宝屏蔽单」（若开启家长锁则先验 PIN，防孩子误删）。
Future<bool> promptBlockKidVideo(
  BuildContext context, {
  required String bvid,
  required String title,
}) async {
  HapticFeedback.mediumImpact();
  final service = ParentalControlService.instance;
  if (service.shouldLockSettings) {
    final verified = await showVerifyParentalPinDialog(
      context,
      title: '家长操作验证',
      subtitle: '验证后可将此视频加入宝宝屏蔽单',
    );
    if (!verified || !context.mounted) return false;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('不给宝宝看这条视频？'),
      content: Text(
        '《$title》\n\n加入「宝宝屏蔽单」后将不再出现在精选页与推荐列表中（可在家长控制里随时恢复）。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('屏蔽这条'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await service.blockBvid(bvid, title: title);
    return true;
  }
  return false;
}

/// 4 岁儿童友好的大封面极简视频卡片（去除了播放量/弹幕数/角标干扰）。
class KidVideoCard extends StatelessWidget {
  const KidVideoCard({
    super.key,
    required this.item,
    this.large = true,
    this.onBlocked,
  });

  final KidSafeVideoItem item;
  final bool large;
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final radius = large ? 14.0 : 10.0;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openKidSafeVideo(item),
        onLongPress: () async {
          final blocked = await promptBlockKidVideo(
            context,
            bvid: item.bvid,
            title: item.title,
          );
          if (blocked) {
            onBlocked?.call();
          }
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: Style.aspectRatio,
              child: LayoutBuilder(
                builder: (context, constraints) => NetworkImgLayer(
                  src: item.cover,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  borderRadius: BorderRadius.zero,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                large ? 12 : 8,
                large ? 10 : 7,
                large ? 12 : 8,
                large ? 12 : 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: large ? 15 : 13,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (item.ownerName.isNotEmpty) ...[
                    SizedBox(height: large ? 5 : 3),
                    Text(
                      item.ownerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: large ? 12.5 : 11.5,
                        color: cs.outline,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 第二阶段：精选白名单儿童首页（替代算法推荐瀑布流）。
class KidCuratedHome extends StatefulWidget {
  const KidCuratedHome({super.key, required this.mainController});

  final MainController mainController;

  @override
  State<KidCuratedHome> createState() => _KidCuratedHomeState();
}

class _KidCuratedHomeState extends State<KidCuratedHome> {
  final _service = ParentalControlService.instance;
  int _selectedIndex = 0;

  Future<void> _openPickerWithGuard() async {
    if (_service.shouldLockSettings) {
      final ok = await showVerifyParentalPinDialog(
        context,
        title: '家长密码验证',
        subtitle: '验证后可配置精选收藏夹与关注分组',
      );
      if (!ok || !mounted) return;
    }
    await Get.to(() => const KidCuratedChannelPickerPage());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Obx(() {
      final channels = _service.curatedChannels.toList();
      final hideSearch = _service.hideSearch.value;
      final largeCard = _service.curatedLargeCard.value;
      if (_selectedIndex >= channels.length) {
        _selectedIndex = 0;
      }

      return Column(
        children: [
          if (!widget.mainController.useSideBar &&
              MediaQuery.isPortraitOf(context))
            _buildTopBar(theme, cs, hideSearch),
          if (channels.length > 1) _buildChannelPills(theme, cs, channels),
          Expanded(
            child: !Accounts.main.isLogin
                ? _buildEmptyGuide(
                    theme,
                    icon: Icons.account_circle_outlined,
                    title: '请先登录 B 站账号',
                    subtitle: '登录后即可在家长控制中勾选你的收藏夹与关注分组',
                    actionLabel: '去我的页登录',
                    onAction: widget.mainController.toMinePage,
                  )
                : channels.isEmpty
                ? _buildEmptyGuide(
                    theme,
                    icon: Icons.auto_awesome_rounded,
                    title: '还没有选择精选频道',
                    subtitle:
                        '请家长勾选 1 个或多个 B 站收藏夹 / 关注分组\n宝宝以后就只能看到你挑好的安全内容啦',
                    actionLabel: '配置精选频道',
                    onAction: _openPickerWithGuard,
                  )
                : IndexedStack(
                    index: _selectedIndex,
                    children: [
                      for (final ch in channels)
                        _KidChannelFeed(
                          key: ValueKey(ch.key),
                          channel: ch,
                          largeCard: largeCard,
                        ),
                    ],
                  ),
          ),
        ],
      );
    });
  }

  Widget _buildTopBar(ThemeData theme, ColorScheme cs, bool hideSearch) {
    return Container(
      height: Style.topBarHeight,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.7),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: cs.onPrimaryContainer,
                ),
                const SizedBox(width: 6),
                Text(
                  '宝宝精选',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: cs.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (!hideSearch)
            Expanded(
              child: SizedBox(
                height: 38,
                child: Material(
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  color: cs.onSecondaryContainer.withValues(alpha: 0.06),
                  child: InkWell(
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    onTap: () => Get.toNamed('/search'),
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Icon(
                          Icons.search_outlined,
                          size: 18,
                          color: cs.outline,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '搜索',
                          style: TextStyle(fontSize: 13, color: cs.outline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 10),
          userAvatar(
            colorScheme: cs,
            mainController: widget.mainController,
          ),
        ],
      ),
    );
  }

  Widget _buildChannelPills(
    ThemeData theme,
    ColorScheme cs,
    List<KidCuratedChannel> channels,
  ) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: channels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = index == _selectedIndex;
          return ChoiceChip(
            label: Text(
              channels[index].title,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => setState(() => _selectedIndex = index),
          );
        },
      ),
    );
  }

  Widget _buildEmptyGuide(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final cs = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: cs.onPrimaryContainer),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.outline,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.tonal(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _KidChannelFeed extends StatefulWidget {
  const _KidChannelFeed({
    super.key,
    required this.channel,
    required this.largeCard,
  });

  final KidCuratedChannel channel;
  final bool largeCard;

  @override
  State<_KidChannelFeed> createState() => _KidChannelFeedState();
}

class _KidChannelFeedState extends State<_KidChannelFeed>
    with AutomaticKeepAliveClientMixin {
  final _service = ParentalControlService.instance;
  final _scrollController = ScrollController();

  List<KidSafeVideoItem> _items = [];
  List<FollowItemModel> _groupUps = [];
  int? _selectedUpMid; // null = 全部 UP
  int _page = 1;
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadInitial();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _loadingMore || _loading) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 320) {
      _loadMore();
    }
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
      _hasMore = true;
    });
    if (widget.channel.type == KidChannelType.favFolder) {
      await _fetchFavPage(1, replace: true);
    } else {
      await _fetchFollowGroupInitial();
    }
  }

  Future<void> _loadMore() async {
    if (widget.channel.type == KidChannelType.favFolder) {
      await _fetchFavPage(_page + 1, replace: false);
    } else if (_selectedUpMid != null) {
      await _fetchSingleUpPage(_selectedUpMid!, _page + 1, replace: false);
    }
  }

  Future<void> _fetchFavPage(int pn, {required bool replace}) async {
    if (!replace) setState(() => _loadingMore = true);
    final res = await FavHttp.userFavFolderDetail(
      mediaId: widget.channel.id,
      pn: pn,
      ps: 20,
    );
    if (!mounted) return;
    if (res case Success(:final response)) {
      final fetched = (response.medias ?? const [])
          .map(
            (m) => KidSafeVideoItem.fromFavMedia(
              m,
              channelKey: widget.channel.key,
            ),
          )
          .nonNulls
          .where(_service.isSafeForKid)
          .toList();
      setState(() {
        _page = pn;
        _hasMore = response.hasMore == true;
        if (replace) {
          _items = fetched;
        } else {
          final existing = _items.map((e) => e.bvid).toSet();
          _items.addAll(fetched.where((e) => existing.add(e.bvid)));
        }
        _loading = false;
        _loadingMore = false;
      });
      _service.cacheCuratedVideos(widget.channel.key, _items);
    } else if (res case Error(:final errMsg)) {
      setState(() {
        if (replace) _error = errMsg ?? '加载失败';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _fetchFollowGroupInitial() async {
    final mid = Accounts.main.mid;
    final res = widget.channel.id == -1
        ? await FollowHttp.followings(vmid: mid, pn: 1, ps: 30)
        : await MemberHttp.followUpGroup(
            mid: mid,
            tagid: widget.channel.id,
            pn: 1,
            ps: 30,
          );
    if (!mounted) return;
    if (res case Success(:final response)) {
      _groupUps = response.list ?? const [];
      if (_selectedUpMid != null &&
          !_groupUps.any((u) => u.mid == _selectedUpMid)) {
        _selectedUpMid = null;
      }
      if (_selectedUpMid != null) {
        await _fetchSingleUpPage(_selectedUpMid!, 1, replace: true);
      } else {
        await _fetchGroupMergedVideos();
      }
    } else if (res case Error(:final errMsg)) {
      setState(() {
        _error = errMsg ?? '获取关注分组失败';
        _loading = false;
      });
    }
  }

  Future<void> _fetchGroupMergedVideos() async {
    if (_groupUps.isEmpty) {
      setState(() {
        _items = [];
        _hasMore = false;
        _loading = false;
      });
      return;
    }
    final ups = _groupUps.take(8).toList();
    final lists = await Future.wait(
      ups.map((up) async {
        final arch = await MemberHttp.spaceArchive(
          type: ContributeType.video,
          mid: up.mid,
          pn: 1,
        );
        if (arch case Success(:final response)) {
          return (response.item ?? const [])
              .take(6)
              .map(
                (i) => KidSafeVideoItem.fromSpaceArchive(
                  i,
                  upMid: up.mid,
                  upName: up.uname,
                  channelKey: widget.channel.key,
                ),
              )
              .nonNulls
              .where(_service.isSafeForKid)
              .toList();
        }
        return const <KidSafeVideoItem>[];
      }),
    );
    if (!mounted) return;
    final merged = ParentalControlService.interleaveSafeVideos(lists);
    setState(() {
      _items = merged;
      _hasMore = false;
      _loading = false;
    });
    _service.cacheCuratedVideos(widget.channel.key, merged);
  }

  Future<void> _fetchSingleUpPage(
    int upMid,
    int pn, {
    required bool replace,
  }) async {
    if (replace) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    final up = _groupUps.firstWhereOrNull((u) => u.mid == upMid);
    final res = await MemberHttp.spaceArchive(
      type: ContributeType.video,
      mid: upMid,
      pn: pn,
    );
    if (!mounted) return;
    if (res case Success(:final response)) {
      final fetched = (response.item ?? const [])
          .map(
            (i) => KidSafeVideoItem.fromSpaceArchive(
              i,
              upMid: upMid,
              upName: up?.uname,
              channelKey: widget.channel.key,
            ),
          )
          .nonNulls
          .where(_service.isSafeForKid)
          .toList();
      setState(() {
        _page = pn;
        _hasMore = response.hasNext == true;
        if (replace) {
          _items = fetched;
        } else {
          final existing = _items.map((e) => e.bvid).toSet();
          _items.addAll(fetched.where((e) => existing.add(e.bvid)));
        }
        _loading = false;
        _loadingMore = false;
      });
      if (replace && _items.isNotEmpty) {
        _service.cacheCuratedVideos(widget.channel.key, _items);
      }
    } else if (res case Error(:final errMsg)) {
      setState(() {
        if (replace) _error = errMsg ?? '加载 UP 主视频失败';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Widget _buildUpAvatarStrip(ThemeData theme) {
    final cs = theme.colorScheme;
    return SizedBox(
      height: 82,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: _groupUps.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final isAll = index == 0;
          final up = isAll ? null : _groupUps[index - 1];
          final selected = isAll
              ? _selectedUpMid == null
              : _selectedUpMid == up!.mid;
          return GestureDetector(
            onTap: () {
              final nextMid = isAll ? null : up!.mid;
              if (nextMid == _selectedUpMid) return;
              setState(() => _selectedUpMid = nextMid);
              if (nextMid == null) {
                setState(() => _loading = true);
                _fetchGroupMergedVideos();
              } else {
                _fetchSingleUpPage(nextMid, 1, replace: true);
              }
            },
            child: SizedBox(
              width: 56,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? cs.primary : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: isAll
                        ? CircleAvatar(
                            radius: 21,
                            backgroundColor: selected
                                ? cs.primaryContainer
                                : cs.surfaceContainerHighest,
                            child: Icon(
                              Icons.apps_rounded,
                              size: 20,
                              color: selected
                                  ? cs.onPrimaryContainer
                                  : cs.onSurfaceVariant,
                            ),
                          )
                        : NetworkImgLayer(
                            src: up!.face,
                            width: 42,
                            height: 42,
                            type: ImageType.avatar,
                          ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isAll ? '全部' : (up!.uname ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: selected ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return Obx(() {
      // 订阅 blockedBvids 以便屏蔽后即时从界面移除
      final blocked = _service.blockedBvids;
      final visibleItems = _items
          .where((e) => !blocked.containsKey(e.bvid))
          .toList();

      return RefreshIndicator(
        onRefresh: _loadInitial,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.channel.type == KidChannelType.followGroup &&
                _groupUps.isNotEmpty)
              SliverToBoxAdapter(child: _buildUpAvatarStrip(theme)),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              HttpError(errMsg: _error, onReload: _loadInitial)
            else if (visibleItems.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    '这个频道暂时没有可看的视频',
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ),
              )
            else
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.crossAxisExtent;
                  final columns = widget.largeCard
                      ? (width >= 600 ? 2 : 1)
                      : (width >= 600 ? 3 : 2);
                  if (columns == 1) {
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
                      sliver: SliverList.separated(
                        itemCount: visibleItems.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final item = visibleItems[index];
                          return KidVideoCard(
                            item: item,
                            large: true,
                            onBlocked: () => setState(
                              () => _items.removeWhere(
                                (e) => e.bvid == item.bvid,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }
                  final cardWidth =
                      (width - 28 - (columns - 1) * 10) / columns;
                  final coverHeight = cardWidth / Style.aspectRatio;
                  final textHeight = widget.largeCard ? 78.0 : 62.0;
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                        mainAxisExtent: coverHeight + textHeight,
                      ),
                      itemCount: visibleItems.length,
                      itemBuilder: (context, index) {
                        final item = visibleItems[index];
                        return KidVideoCard(
                          item: item,
                          large: widget.largeCard,
                          onBlocked: () => setState(
                            () => _items.removeWhere(
                              (e) => e.bvid == item.bvid,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            if (_loadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}
