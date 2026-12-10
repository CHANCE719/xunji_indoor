import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'models/building.dart';
import 'services/api_service.dart';
import 'user_manager.dart';
import 'xunji_visual_system.dart';

class MapLibraryPage extends StatefulWidget {
  final ValueChanged<String> onOpenBuilding;

  const MapLibraryPage({super.key, required this.onOpenBuilding});

  @override
  State<MapLibraryPage> createState() => _MapLibraryPageState();
}

class _MapLibraryPageState extends State<MapLibraryPage> {
  bool _loading = true;
  String? _error;
  List<Building> _buildings = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final userId =
          Provider.of<UserManager>(context, listen: false).currentUser?.id;
      final buildings = await ApiService.getBuildings(userId: userId);
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 110),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '地图库',
                        style: TextStyle(
                          color: XunJiColors.ink,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '点击建筑直接进入室内导航',
                        style: TextStyle(
                          color: XunJiColors.subText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _load,
                  tooltip: '刷新',
                  icon: const Icon(Icons.refresh_rounded,
                      color: XunJiColors.blue),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_loading)
              const FrostCard(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (_error != null)
              FrostCard(
                child: Column(
                  children: [
                    Text(
                      _error!,
                      style: const TextStyle(color: XunJiColors.coral),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _load,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              )
            else if (_buildings.isEmpty)
              const FrostCard(
                child: Column(
                  children: [
                    Icon(Icons.map_outlined,
                        size: 56, color: XunJiColors.blue),
                    SizedBox(height: 10),
                    Text(
                      '暂无建筑地图',
                      style: TextStyle(
                        color: XunJiColors.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '先在首页的采集建图中创建建筑并重建路网',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: XunJiColors.subText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            else
              ..._buildings.map(
                (building) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FrostCard(
                    padding: const EdgeInsets.all(16),
                    onTap: () => widget.onOpenBuilding(building.id),
                    child: Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: XunJiColors.blue.withOpacity(.10),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.apartment_rounded,
                              color: XunJiColors.blue),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                building.name,
                                style: const TextStyle(
                                  color: XunJiColors.ink,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${building.floorCount} 个楼层 · 点击进入导航',
                                style: const TextStyle(
                                  color: XunJiColors.subText,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded,
                            color: XunJiColors.subText),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
