import 'dart:math';

import 'package:PiliPlus/common/skeleton/video_card_h.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_h.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/kid_curated_channel.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/home/kid_curated_home.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RelatedVideoPanel extends StatefulWidget {
  const RelatedVideoPanel({super.key, required this.heroTag});
  final String heroTag;
  @override
  State<RelatedVideoPanel> createState() => _RelatedVideoPanelState();
}

class _RelatedVideoPanelState extends State<RelatedVideoPanel> {
  late final RelatedController _relatedController;

  @override
  void initState() {
    super.initState();
    _relatedController = Get.putOrFind(
      RelatedController.new,
      tag: widget.heroTag,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final titleSize = Theme.of(context).textTheme.bodyMedium!.fontSize!;
    final textScale = max(
      1.0,
      max(textScaler.scale(12) / 12, textScaler.scale(titleSize) / titleSize),
    );
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        // 保留列宽偏好，但每列至少 300dp；默认字号下 600dp 才进入双栏。
        final columns = max(
          1,
          min(
            (width / (Grid.smallCardWidth * 2)).ceil(),
            (width / (300 * textScale)).floor(),
          ),
        );
        final gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: 110 * textScale,
          mainAxisSpacing: 2,
        );
        return SliverPadding(
          padding: const EdgeInsets.only(top: 7, bottom: 100),
          sliver: Obx(() {
            final parental = ParentalControlService.instance;
            final curatedMode = parental.curatedMode.value;
            final largeCard = parental.curatedLargeCard.value;
            final blocked = parental.blockedBvids;
            return _buildBody(
              _relatedController.loadingState.value,
              gridDelegate,
              width: width,
              curatedMode: curatedMode,
              largeCard: largeCard,
              blockedBvids: blocked,
            );
          }),
        );
      },
    );
  }

  Widget _buildBody(
    LoadingState<List<HotVideoItemModel>?> loadingState,
    SliverGridDelegate gridDelegate, {
    required double width,
    required bool curatedMode,
    required bool largeCard,
    required Map<String, String> blockedBvids,
  }) {
    return switch (loadingState) {
      Loading() => SliverGrid(
        gridDelegate: gridDelegate,
        delegate: const SliverSingleChildDelegate(
          count: 10,
          child: Align(
            alignment: .topCenter,
            child: SizedBox(height: 110, child: VideoCardHSkeleton()),
          ),
        ),
      ),
      Success(:final response) => () {
        final visible = response
            ?.where((e) => !blockedBvids.containsKey(e.bvid))
            .toList();
        if (visible == null || visible.isEmpty) {
          return const SliverToBoxAdapter();
        }
        if (curatedMode) {
          final safeItems = visible
              .where((e) => e.bvid != null && e.bvid!.isNotEmpty)
              .map(
                (e) => KidSafeVideoItem(
                  bvid: e.bvid!,
                  aid: e.aid,
                  cid: e.cid,
                  title: e.title,
                  cover: e.cover ?? '',
                  duration: e.duration,
                  ownerName: e.owner.name ?? '',
                  ownerMid: e.owner.mid,
                  channelKey: _relatedController.kidChannelKey,
                ),
              )
              .toList();
          if (safeItems.isEmpty) return const SliverToBoxAdapter();
          final kidColumns = largeCard ? (width >= 600 ? 2 : 1) : (width >= 600 ? 3 : 2);
          if (kidColumns == 1) {
            return SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
              sliver: SliverList.separated(
                itemCount: safeItems.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final item = safeItems[index];
                  return KidVideoCard(
                    item: item,
                    large: true,
                    onBlocked: () => _relatedController.loadingState.refresh(),
                  );
                },
              ),
            );
          }
          final cardWidth = (width - 24 - (kidColumns - 1) * 10) / kidColumns;
          final coverHeight = cardWidth / Style.aspectRatio;
          final textHeight = largeCard ? 78.0 : 62.0;
          return SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Style.safeSpace),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: kidColumns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 12,
                mainAxisExtent: coverHeight + textHeight,
              ),
              itemCount: safeItems.length,
              itemBuilder: (context, index) {
                final item = safeItems[index];
                return KidVideoCard(
                  item: item,
                  large: largeCard,
                  onBlocked: () => _relatedController.loadingState.refresh(),
                );
              },
            ),
          );
        }
        return SliverGrid.builder(
          gridDelegate: gridDelegate,
          itemBuilder: (context, index) {
            final item = visible[index];
            return VideoCardH(
              videoItem: item,
              adaptive: true,
              onRemove: () {
                final list = _relatedController.loadingState.value.data;
                if (list == null) return;
                list.removeWhere(
                  (e) =>
                      identical(e, item) ||
                      VideoHttp.shouldFilterRelatedVideo(e) ||
                      (!RecommendFilter.isWhitelisted(e.owner.mid) &&
                          GlobalData().blackMids.contains(e.owner.mid)),
                );
                _relatedController.loadingState.refresh();
              },
            );
          },
          itemCount: visible.length,
        );
      }(),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: _relatedController.onReload,
      ),
    };
  }
}
