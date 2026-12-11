import 'package:flutter/material.dart';

import 'services/stash_manager.dart';
import 'xunji_visual_system.dart';

/// 视频标记暂存库：离线先拍视频打标记存这里，
/// 联网后选择「载入上传」回到采集页，选建筑楼层后上传建图。
class StashPage extends StatefulWidget {
  const StashPage({super.key});

  @override
  State<StashPage> createState() => _StashPageState();
}

class _StashPageState extends State<StashPage> {
  List<StashItem>? _items;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final items = await StashManager().items();
    if (!mounted) return;
    setState(() => _items = items);
  }

  Future<void> _delete(StashItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除暂存'),
        content: Text('确定删除「${item.name}」吗？本地视频和标记将一并删除。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true) return;
    await StashManager().remove(item.id);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return XunJiScaffold(
      title: '视频标记暂存库',
      subtitle: '离线先采集存这里，联网后载入再上传建图',
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    final items = _items;
    if (items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.video_library_rounded,
                  size: 56, color: XunJiColors.blue),
              SizedBox(height: 12),
              Text(
                '还没有暂存内容。\n在采集页录制视频并打标记后，点击「存入暂存库」，'
                '即使没有网络也能先保存；联网后回到这里载入上传。',
                textAlign: TextAlign.center,
                style: TextStyle(color: XunJiColors.subText, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        final exists = item.videoExists;
        final sizeMb = item.sizeMb;
        final time = item.createdAt;
        String two(int v) => v.toString().padLeft(2, '0');
        final timeText =
            '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
        return FrostCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.videocam_rounded,
                      color: exists ? XunJiColors.blue : XunJiColors.subText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(item.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: XunJiColors.ink,
                            fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (item.buildingName != null || item.floorName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${item.buildingName ?? ''} ${item.floorName ?? ''}',
                    style: const TextStyle(color: XunJiColors.blue, fontSize: 11),
                  ),
                ),
              Text(
                '$timeText · 标记 ${item.markers.length} 个'
                '${item.durationSeconds > 0 ? ' · ${item.durationSeconds.toStringAsFixed(0)} 秒' : ''}'
                '${sizeMb != null ? ' · ${sizeMb.toStringAsFixed(1)} MB' : ''}',
                style: const TextStyle(color: XunJiColors.subText, fontSize: 12),
              ),
              if (!exists)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('视频文件已被系统清理，无法上传，请删除此条',
                      style: TextStyle(color: XunJiColors.coral, fontSize: 12)),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: exists
                          ? () => Navigator.of(context).pop(item)
                          : null,
                      icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                      label: const Text('载入上传'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: () => _delete(item),
                    tooltip: '删除',
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: XunJiColors.coral),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
