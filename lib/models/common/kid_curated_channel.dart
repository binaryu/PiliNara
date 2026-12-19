import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/utils/id_utils.dart';

enum KidChannelType {
  favFolder,
  followGroup;

  static KidChannelType? fromName(Object? raw) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

class KidCuratedChannel {
  const KidCuratedChannel({
    required this.type,
    required this.id,
    required this.title,
  });

  final KidChannelType type;
  final int id;
  final String title;

  String get key => '${type.name}:$id';

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'id': id,
    'title': title,
  };

  static KidCuratedChannel? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = KidChannelType.fromName(raw['type']);
    final id = raw['id'];
    final title = raw['title'];
    if (type == null || id is! int || title is! String || title.isEmpty) {
      return null;
    }
    return KidCuratedChannel(type: type, id: id, title: title);
  }

  @override
  bool operator ==(Object other) =>
      other is KidCuratedChannel && other.type == type && other.id == id;

  @override
  int get hashCode => Object.hash(type, id);
}

class KidSafeVideoItem {
  const KidSafeVideoItem({
    required this.bvid,
    this.aid,
    this.cid,
    required this.title,
    required this.cover,
    this.duration = 0,
    this.ownerName = '',
    this.ownerMid,
    this.channelKey,
  });

  final String bvid;
  final int? aid;
  final int? cid;
  final String title;
  final String cover;
  final int duration;
  final String ownerName;
  final int? ownerMid;
  final String? channelKey;

  static KidSafeVideoItem? fromFavMedia(
    FavDetailItemModel media, {
    String? channelKey,
  }) {
    final bvid = media.bvid;
    final title = media.title;
    // attr != 0 表示视频已失效/删除
    if (bvid == null ||
        bvid.isEmpty ||
        title == null ||
        title.isEmpty ||
        (media.attr ?? 0) != 0) {
      return null;
    }
    return KidSafeVideoItem(
      bvid: bvid,
      aid: media.id,
      cid: media.ugc?.firstCid,
      title: title,
      cover: media.cover ?? '',
      duration: media.duration ?? 0,
      ownerName: media.upper?.name ?? '',
      ownerMid: media.upper?.mid,
      channelKey: channelKey,
    );
  }

  static KidSafeVideoItem? fromSpaceArchive(
    SpaceArchiveItem item, {
    int? upMid,
    String? upName,
    String? channelKey,
  }) {
    final bvid = item.bvid;
    if (bvid == null || bvid.isEmpty || item.title.isEmpty) {
      return null;
    }
    return KidSafeVideoItem(
      bvid: bvid,
      aid: int.tryParse(item.param ?? ''),
      cid: item.cid,
      title: item.title,
      cover: item.cover ?? '',
      duration: item.duration > 0 ? item.duration : 0,
      ownerName: (upName?.isNotEmpty == true)
          ? upName!
          : (item.owner.name ?? ''),
      ownerMid: upMid ?? item.owner.mid,
      channelKey: channelKey,
    );
  }

  HotVideoItemModel toHotVideoItemModel() {
    final resolvedAid = aid ?? IdUtils.bv2av(bvid);
    return HotVideoItemModel.fromJson({
      'aid': resolvedAid,
      'cid': cid,
      'bvid': bvid,
      'pic': cover,
      'title': title,
      'duration': duration,
      'owner': {
        'mid': ownerMid ?? 0,
        'name': ownerName,
      },
      'stat': const <String, dynamic>{},
    })..owner = Owner(mid: ownerMid ?? 0, name: ownerName);
  }
}
