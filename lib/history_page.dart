import 'package:flutter/material.dart';
import 'services/history_manager.dart';
import 'xunji_visual_system.dart';

class HistoryPage extends StatefulWidget {
  final bool showBack;

  const HistoryPage({super.key, this.showBack = true});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String _selectedFilter = '全部';
  final HistoryManager _historyManager = HistoryManager();
  List<Map<String, dynamic>> _historyItems = [];

  List<Map<String, dynamic>> get _filteredItems {
    if (_selectedFilter == '全部') {
      return _historyItems;
    }
    return _historyItems
        .where((item) => item['type'] == _selectedFilter)
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final items = await _historyManager.getHistoryItems();
    setState(() {
      _historyItems = items;
    });
  }

  @override
  Widget build(BuildContext context) {
    return XunJiScaffold(
      title: '历史记录',
      subtitle: '查看使用历史',
      showBack: widget.showBack,
      // 作为底部标签页时，要躲开悬浮的底部导航栏和系统手势区
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        widget.showBack
            ? 24
            : 88 + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('全部'),
                  const SizedBox(width: 8),
                  _buildFilterChip('室内导航'),
                  const SizedBox(width: 8),
                  _buildFilterChip('地图重建'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: _filteredItems.isEmpty
                ? _buildEmptyState()
                : ListView.builder(
                    padding:
                        const EdgeInsets.only(left: 4, right: 4, bottom: 16),
                    itemCount: _filteredItems.length,
                    itemBuilder: (context, index) {
                      return _buildHistoryCard(_filteredItems[index]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label) {
    final isSelected = _selectedFilter == label;
    return FrostCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      tint: isSelected
          ? XunJiColors.blue.withOpacity(0.15)
          : Colors.white.withOpacity(0.85),
      onTap: () {
        setState(() {
          _selectedFilter = label;
        });
      },
      child: Text(
        label,
        style: TextStyle(
          color: isSelected ? XunJiColors.blue : XunJiColors.ink,
          fontWeight: isSelected ? FontWeight.w900 : FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return const XunJiEmptyState(
      icon: Icons.history_rounded,
      title: '暂无历史记录',
      subtitle: '开始使用应用后，这里会显示您的使用记录',
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> item) {
    IconData icon;
    Color color;

    switch (item['type']) {
      case '室内导航':
        icon = Icons.navigation_rounded;
        color = XunJiColors.blue;
        break;
      case '地图重建':
        icon = Icons.videocam_rounded;
        color = XunJiColors.coral;
        break;
      default:
        icon = Icons.history_rounded;
        color = XunJiColors.purple;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FrostCard(
        padding: const EdgeInsets.all(16),
        onTap: () {},
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['title'],
                    style: const TextStyle(
                      color: XunJiColors.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item['description'],
                    style: const TextStyle(
                      color: XunJiColors.subText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item['time'],
                    style: const TextStyle(
                      color: XunJiColors.subText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded,
                  color: XunJiColors.subText),
              onPressed: () => _showDeleteDialog(item),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteDialog(Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('删除记录'),
          content: const Text('确定要删除这条历史记录吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () async {
                await _historyManager.deleteHistoryItem(item);
                setState(() {
                  _historyItems.remove(item);
                });
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('删除成功')),
                );
              },
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
  }
}
