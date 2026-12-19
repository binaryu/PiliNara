import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/common/kid_curated_channel.dart';
import 'package:PiliPlus/models/member/tags.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/data.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 家长挑选「精选白名单频道」（收藏夹 / 关注分组）并调整展示顺序。
class KidCuratedChannelPickerPage extends StatefulWidget {
  const KidCuratedChannelPickerPage({super.key});

  @override
  State<KidCuratedChannelPickerPage> createState() =>
      _KidCuratedChannelPickerPageState();
}

class _KidCuratedChannelPickerPageState
    extends State<KidCuratedChannelPickerPage> {
  final _service = ParentalControlService.instance;
  late List<KidCuratedChannel> _selected;
  List<FavFolderInfo> _folders = const [];
  List<MemberTagItemModel> _tags = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service.enterParentSettings();
    _selected = List<KidCuratedChannel>.of(_service.curatedChannels);
    _loadSources();
  }

  @override
  void dispose() {
    _service.leaveParentSettings();
    super.dispose();
  }

  Future<void> _loadSources() async {
    if (!Accounts.main.isLogin) {
      setState(() {
        _loading = false;
        _error = '请先登录 B 站账号后再选择收藏夹与关注分组';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final mid = Accounts.main.mid;
    final results = await Future.wait([
      FavHttp.userfavFolder(pn: 1, ps: 50, mid: mid),
      MemberHttp.followUpTags(),
    ]);
    if (!mounted) return;
    final favRes = results[0];
    final tagRes = results[1];

    final folders = <FavFolderInfo>[];
    if (favRes case Success(:final response) when response is FavFolderData) {
      if (response.list case final list?) {
        folders.addAll(list);
      }
    }

    final tags = <MemberTagItemModel>[
      MemberTagItemModel(tagid: -1, name: '全部关注的 UP 主'),
    ];
    if (tagRes case Success(:final response)
        when response is List<MemberTagItemModel>) {
      tags.addAll(response);
    }

    setState(() {
      _folders = folders;
      _tags = tags;
      _loading = false;
      if (folders.isEmpty && tags.length <= 1 && favRes is Error) {
        _error = favRes.errMsg;
      }
    });
  }

  bool _isSelected(KidChannelType type, int id) =>
      _selected.any((c) => c.type == type && c.id == id);

  void _toggle(KidCuratedChannel channel) {
    setState(() {
      final idx = _selected.indexOf(channel);
      if (idx >= 0) {
        _selected.removeAt(idx);
      } else {
        _selected.add(channel);
      }
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _selected.length) return;
    setState(() {
      final item = _selected.removeAt(index);
      _selected.insert(target, item);
    });
  }

  Future<void> _save() async {
    await _service.saveCuratedChannels(_selected);
    SmartDialog.showToast(
      _selected.isEmpty ? '已清空精选频道' : '已保存 ${_selected.length} 个精选频道',
    );
    if (mounted) Navigator.of(context).pop(true);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('选择精选频道'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('保存'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ViewSafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: _loadSources,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewPaddingOf(context).bottom + 60,
                ),
                children: [
                  if (_selected.isNotEmpty) ...[
                    _sectionHeader(
                      theme,
                      '已选频道顺序（排在第一个的会默认首屏展示）',
                    ),
                    for (int i = 0; i < _selected.length; i++)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          _selected[i].type == KidChannelType.favFolder
                              ? Icons.folder_special_outlined
                              : Icons.people_outline,
                          color: cs.primary,
                        ),
                        title: Text(_selected[i].title),
                        subtitle: Text(
                          _selected[i].type == KidChannelType.favFolder
                              ? '收藏夹'
                              : '关注分组',
                          style: TextStyle(color: cs.outline, fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '上移',
                              icon: const Icon(Icons.arrow_upward, size: 18),
                              onPressed: i == 0 ? null : () => _move(i, -1),
                            ),
                            IconButton(
                              tooltip: '下移',
                              icon: const Icon(Icons.arrow_downward, size: 18),
                              onPressed: i == _selected.length - 1
                                  ? null
                                  : () => _move(i, 1),
                            ),
                            IconButton(
                              tooltip: '移除',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () =>
                                  setState(() => _selected.removeAt(i)),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                  ],
                  _sectionHeader(theme, '我的收藏夹（最推荐，内容 100% 可控）'),
                  if (_folders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        '暂无收藏夹，可在 B 站先创建如「MC 建筑」「自然科普」收藏夹后再来勾选',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                      ),
                    )
                  else
                    for (final folder in _folders)
                      CheckboxListTile(
                        secondary: const Icon(Icons.folder_outlined),
                        title: Text(folder.title),
                        subtitle: Text('${folder.mediaCount} 个视频'),
                        value: _isSelected(KidChannelType.favFolder, folder.id),
                        onChanged: (_) => _toggle(
                          KidCuratedChannel(
                            type: KidChannelType.favFolder,
                            id: folder.id,
                            title: folder.title,
                          ),
                        ),
                      ),
                  _sectionHeader(theme, '关注分组（只看白名单 UP 主的最新视频）'),
                  for (final tag in _tags)
                    if (tag.tagid != null && tag.name != null)
                      CheckboxListTile(
                        secondary: const Icon(Icons.group_outlined),
                        title: Text(tag.name!),
                        subtitle: tag.count != null
                            ? Text('${tag.count} 位 UP 主')
                            : const Text('展示已关注 UP 主的最新投稿'),
                        value: _isSelected(
                          KidChannelType.followGroup,
                          tag.tagid!,
                        ),
                        onChanged: (_) => _toggle(
                          KidCuratedChannel(
                            type: KidChannelType.followGroup,
                            id: tag.tagid!,
                            title: tag.name!,
                          ),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}
