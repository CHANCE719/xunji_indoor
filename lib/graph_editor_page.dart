import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'models/building.dart';
import 'models/graph_models.dart';
import 'services/api_service.dart';
import 'widgets/route_canvas.dart';
import 'miji_visual_system.dart';

enum _EditMode { select, add, connect, delete, region }

class GraphEditorPage extends StatefulWidget {
  final FloorInfo floor;

  const GraphEditorPage({super.key, required this.floor});

  @override
  State<GraphEditorPage> createState() => _GraphEditorPageState();
}

class _GraphEditorPageState extends State<GraphEditorPage> {
  bool _loading = true;
  String? _error;
  bool _saving = false;
  bool _dirty = false;
  List<GraphNode> _nodes = [];
  List<GraphEdge> _edges = [];
  List<GraphRegion> _regions = [];
  List<List<Offset>> _footprint = const [];
  List<Offset> _cameraPath = const [];
  List<Offset> _draftRegion = [];
  final List<_EditorSnapshot> _undoStack = [];
  final List<_EditorSnapshot> _redoStack = [];
  static const int _maxHistory = 50;
  _EditMode _mode = _EditMode.add;
  String? _selectedId;
  String? _connectFromId;
  bool _stairsEdge = false;
  int _idSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final graph = await ApiService.getGraph(widget.floor.id);
      if (!mounted) return;
      setState(() {
        _nodes = List.of(graph.nodes);
        _edges = List.of(graph.edges);
        _regions = List.of(graph.regions);
        _footprint = graph.footprint;
        _cameraPath = graph.cameraPath;
        _loading = false;
        _dirty = false;
        _selectedId = null;
        _connectFromId = null;
        _draftRegion = [];
        _undoStack.clear();
        _redoStack.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _setMode(_EditMode mode) {
    setState(() {
      _mode = mode;
      _connectFromId = null;
      if (mode != _EditMode.connect) {
        _stairsEdge = false;
      }
      if (mode != _EditMode.select) {
        _selectedId = null;
      }
      if (mode != _EditMode.region) {
        _draftRegion = [];
      }
    });
  }

  _EditorSnapshot _snapshot() {
    return _EditorSnapshot(
      nodes: List.of(_nodes),
      edges: List.of(_edges),
      regions: List.of(_regions),
      draftRegion: List.of(_draftRegion),
    );
  }

  void _pushHistory() {
    _undoStack.add(_snapshot());
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final current = _snapshot();
    final previous = _undoStack.removeLast();
    _redoStack.add(current);
    _restore(previous);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final current = _snapshot();
    final next = _redoStack.removeLast();
    _undoStack.add(current);
    _restore(next);
  }

  void _restore(_EditorSnapshot snapshot) {
    setState(() {
      _nodes = List.of(snapshot.nodes);
      _edges = List.of(snapshot.edges);
      _regions = List.of(snapshot.regions);
      _draftRegion = _mode == _EditMode.region
          ? List.of(snapshot.draftRegion)
          : [];
      _selectedId = null;
      _connectFromId = null;
      _dirty = true;
    });
  }

  Future<void> _renameNode(GraphNode node) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NodeNameDialog(initialName: node.name),
    );
    if (name == null || !mounted) return;
    final trimmed = name.trim();
    if (trimmed == node.name) return;
    _pushHistory();
    setState(() {
      _nodes = _nodes
          .map((item) => item.id == node.id
              ? GraphNode(
                  id: item.id,
                  floorId: item.floorId,
                  level: item.level,
                  x: item.x,
                  y: item.y,
                  type: item.type,
                  name: trimmed,
                )
              : item)
          .toList();
      _dirty = true;
    });
  }

  void _handleNodeTap(GraphNode node) {
    switch (_mode) {
      case _EditMode.select:
        setState(() => _selectedId = node.id);
        _renameNode(node);
      case _EditMode.add:
        setState(() => _selectedId = node.id);
      case _EditMode.connect:
        _handleConnectTap(node);
      case _EditMode.delete:
        _deleteNode(node);
      case _EditMode.region:
        break;
    }
  }

  void _handleConnectTap(GraphNode node) {
    final fromId = _connectFromId;
    if (fromId == null) {
      setState(() {
        _connectFromId = node.id;
        _selectedId = node.id;
      });
      return;
    }
    if (fromId == node.id) {
      setState(() {
        _connectFromId = null;
        _selectedId = null;
      });
      return;
    }
    final exists = _edges.any((edge) =>
        (edge.fromNodeId == fromId && edge.toNodeId == node.id) ||
        (edge.fromNodeId == node.id && edge.toNodeId == fromId));
    if (exists) {
      setState(() {
        _connectFromId = null;
        _selectedId = null;
      });
      _showMessage('这两个节点已经有连接');
      return;
    }
    final from = _nodes.firstWhere((item) => item.id == fromId);
    final dx = from.x - node.x;
    final dy = from.y - node.y;
    _pushHistory();
    setState(() {
      _edges = [
        ..._edges,
        GraphEdge(
          id: _newId('e'),
          fromNodeId: fromId,
          toNodeId: node.id,
          distance: math.sqrt(dx * dx + dy * dy),
          kind: _stairsEdge ? 'stairs' : 'corridor',
        ),
      ];
      _connectFromId = null;
      _selectedId = null;
      _dirty = true;
    });
  }

  void _deleteNode(GraphNode node) {
    _pushHistory();
    setState(() {
      _nodes = _nodes.where((item) => item.id != node.id).toList();
      _edges = _edges
          .where((edge) =>
              edge.fromNodeId != node.id && edge.toNodeId != node.id)
          .toList();
      if (_selectedId == node.id) _selectedId = null;
      if (_connectFromId == node.id) _connectFromId = null;
      _dirty = true;
    });
  }

  Future<void> _addNodeAt(Offset point) async {
    final draft = await showDialog<_NodeDraft>(
      context: context,
      builder: (_) => const _NodeDraftDialog(),
    );
    if (draft == null || !mounted) return;
    final id = _newId('n');
    _pushHistory();
    setState(() {
      _nodes = [
        ..._nodes,
        GraphNode(
          id: id,
          floorId: widget.floor.id,
          level: widget.floor.level,
          x: point.dx,
          y: point.dy,
          type: draft.type,
          name: draft.name.trim(),
        ),
      ];
      _selectedId = id;
      _dirty = true;
    });
  }

  void _handleEmptyTap(Offset point) {
    switch (_mode) {
      case _EditMode.add:
        _addNodeAt(point);
      case _EditMode.region:
        setState(() => _draftRegion = [..._draftRegion, point]);
      case _EditMode.delete:
        _deleteAtPoint(point);
      case _EditMode.select:
      case _EditMode.connect:
        break;
    }
  }

  Future<void> _finishRegion() async {
    if (_draftRegion.length < 3) {
      _showMessage('至少需要 3 个点才能围成区域');
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _RegionNameDialog(),
    );
    if (name == null || !mounted) return;
    if (name.isEmpty) {
      _showMessage('请填写区域名称');
      return;
    }
    _pushHistory();
    setState(() {
      _regions = [
        ..._regions,
        GraphRegion(
          id: _newId('r'),
          name: name,
          kind: 'region',
          points: List.of(_draftRegion),
        ),
      ];
      _draftRegion = [];
      _dirty = true;
    });
  }

  void _cancelRegion() {
    setState(() => _draftRegion = []);
  }

  void _deleteAtPoint(Offset point) {
    for (final region in _regions.reversed) {
      if (_pointInPolygon(point, region.points)) {
        _deleteRegion(region);
        return;
      }
    }
    _deleteEdgeAt(point);
  }

  Future<void> _deleteRegion(GraphRegion region) async {
    final ok = await _confirm(
      '删除区域',
      '确定删除“${region.name.isEmpty ? '未命名区域' : region.name}”？',
    );
    if (!ok || !mounted) return;
    _pushHistory();
    setState(() {
      _regions =
          _regions.where((item) => item.id != region.id).toList();
      _dirty = true;
    });
  }

  void _deleteEdgeAt(Offset point) {
    GraphEdge? target;
    var best = 0.22;
    for (final edge in _edges) {
      final from = _nodeById(edge.fromNodeId);
      final to = _nodeById(edge.toNodeId);
      if (from == null || to == null) continue;
      final points = [Offset(from.x, from.y), Offset(to.x, to.y)];
      for (var i = 0; i < points.length - 1; i++) {
        final distance =
            _distanceToSegment(point, points[i], points[i + 1]);
        if (distance < best) {
          best = distance;
          target = edge;
        }
      }
    }
    if (target == null) return;
    final edgeToDelete = target;
    _pushHistory();
    setState(() {
      _edges =
          _edges.where((item) => item.id != edgeToDelete.id).toList();
      _dirty = true;
    });
    _showMessage('已删除连线');
  }

  GraphNode? _nodeById(String id) {
    for (final node in _nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  bool _pointInPolygon(Offset point, List<Offset> polygon) {
    if (polygon.length < 3) return false;
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final xi = polygon[i].dx;
      final yi = polygon[i].dy;
      final xj = polygon[j].dx;
      final yj = polygon[j].dy;
      final crosses = (yi > point.dy) != (yj > point.dy) &&
          point.dx < (xj - xi) * (point.dy - yi) / (yj - yi) + xi;
      if (crosses) inside = !inside;
    }
    return inside;
  }

  double _distanceToSegment(Offset point, Offset start, Offset end) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    if (dx == 0 && dy == 0) return (point - start).distance;
    final t = ((point.dx - start.dx) * dx + (point.dy - start.dy) * dy) /
        (dx * dx + dy * dy);
    final clamped = t.clamp(0.0, 1.0).toDouble();
    final projection =
        Offset(start.dx + dx * clamped, start.dy + dy * clamped);
    return (point - projection).distance;
  }

  Future<bool> _confirm(String title, String content) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _clearAll() async {
    final ok = await _confirm('清空路网', '确定清空所有节点、连线和标记区域？');
    if (!ok || !mounted) return;
    _pushHistory();
    setState(() {
      _nodes = [];
      _edges = [];
      _regions = [];
      _draftRegion = [];
      _selectedId = null;
      _connectFromId = null;
      _dirty = true;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ApiService.saveGraph(
        widget.floor.id,
        nodes: _nodes
            .map((node) => {
                  'id': node.id,
                  'x': node.x,
                  'y': node.y,
                  'type': node.type,
                  'name': node.name,
                  'stairId': node.stairId,
                })
            .toList(),
        edges: _edges
            .map((edge) => {
                  'fromNodeId': edge.fromNodeId,
                  'toNodeId': edge.toNodeId,
                  'kind': edge.kind,
                })
            .toList(),
        regions: _regions
            .map((region) => {
                  'id': region.id,
                  'name': region.name,
                  'kind': region.kind,
                  'points': region.points
                      .map((point) => {'x': point.dx, 'y': point.dy})
                      .toList(),
                })
            .toList(),
      );
      if (!mounted) return;
      _undoStack.clear();
      _redoStack.clear();
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败：$e');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return MijiScaffold(
      title: '编辑路网',
      subtitle: '${widget.floor.name} · 第 ${widget.floor.level} 层',
      actions: [
        IconButton(
          onPressed: _undoStack.isEmpty ? null : _undo,
          tooltip: '撤销',
          icon: const Icon(Icons.undo_rounded),
        ),
        IconButton(
          onPressed: _redoStack.isEmpty ? null : _redo,
          tooltip: '重做',
          icon: const Icon(Icons.redo_rounded),
        ),
        IconButton(
            onPressed: (_nodes.isEmpty && _edges.isEmpty && _regions.isEmpty)
                ? null
                : _clearAll,
            tooltip: '清空路网',
            icon: const Icon(Icons.delete_sweep_rounded),
          ),
        if (_saving)
          const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          IconButton(
            onPressed: _dirty ? _save : null,
            tooltip: '保存路网',
            icon: const Icon(Icons.save_rounded),
          ),
      ],
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: FrostCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded,
                  color: MijiColors.coral, size: 44),
              const SizedBox(height: 10),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: MijiColors.coral, fontSize: 12)),
              const SizedBox(height: 10),
              TextButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        _buildToolbar(),
        const SizedBox(height: 12),
        Expanded(
          child: FrostCard(
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: RouteCanvas(
                graph: FloorGraph(
                  nodes: _nodes,
                  edges: _edges,
                  regions: _regions,
                  footprint: _footprint,
                  cameraPath: _cameraPath,
                ),
                selectedNodeId: _selectedId,
                draftRegion: _draftRegion,
                showCameraPath: false,
                straightEdges: true,
                onNodeTap: _handleNodeTap,
                onEmptyTap: _handleEmptyTap,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildFooter(),
      ],
    );
  }

  Widget _buildToolbar() {
    return FrostCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _modeChip(_EditMode.select, Icons.near_me_rounded, '选择'),
              _modeChip(_EditMode.add, Icons.add_location_alt_rounded, '添加'),
              _modeChip(_EditMode.connect, Icons.polyline_rounded, '连接'),
              _modeChip(_EditMode.delete, Icons.delete_outline_rounded, '删除'),
              _modeChip(_EditMode.region, Icons.gesture_rounded, '画区域'),
            ],
          ),
          if (_mode == _EditMode.connect) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _connectFromId == null ? '先点第一个节点' : '再点第二个节点',
                    style: const TextStyle(
                        color: MijiColors.subText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                FilterChip(
                  selected: _stairsEdge,
                  showCheckmark: false,
                  label: const Text('楼梯边'),
                  onSelected: (value) => setState(() => _stairsEdge = value),
                ),
              ],
            ),
          ],
          if (_mode == _EditMode.region) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _draftRegion.isEmpty
                        ? '点按画布依次添加区域顶点'
                        : '已添加 ${_draftRegion.length} 个顶点',
                    style: const TextStyle(
                        color: MijiColors.subText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed:
                      _draftRegion.length >= 3 ? _finishRegion : null,
                  child: const Text('完成区域'),
                ),
                if (_draftRegion.isNotEmpty)
                  TextButton(
                    onPressed: _cancelRegion,
                    child: const Text('取消'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _modeChip(_EditMode mode, IconData icon, String label) {
    final selected = _mode == mode;
    return ChoiceChip(
      selected: selected,
      showCheckmark: false,
      avatar: Icon(icon,
          size: 17,
          color: selected ? MijiColors.blue : MijiColors.subText),
      label: Text(label),
      labelStyle: TextStyle(
        color: selected ? MijiColors.blue : MijiColors.subText,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
      selectedColor: MijiColors.blue.withOpacity(.14),
      backgroundColor: Colors.white.withOpacity(.55),
      side: BorderSide(
        color: selected
            ? MijiColors.blue.withOpacity(.45)
            : Colors.white.withOpacity(.8),
      ),
      onSelected: (_) => _setMode(mode),
    );
  }

  Widget _buildFooter() {
    final hint = switch (_mode) {
      _EditMode.select => '点按节点可选中并重命名',
      _EditMode.add => '点按画布空白处添加节点',
      _EditMode.connect => '依次点两个节点创建连接',
      _EditMode.delete => '点按节点删除；点按区域或连线也可删除',
      _EditMode.region => '点按画布依次添加顶点，至少 3 个点后完成区域',
    };
    return FrostCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 18, color: MijiColors.subText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              style: const TextStyle(
                  color: MijiColors.subText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${_nodes.length} 点 / ${_edges.length} 边 / ${_regions.length} 区域',
            style: const TextStyle(
                color: MijiColors.ink,
                fontSize: 12,
                fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _EditorSnapshot {
  final List<GraphNode> nodes;
  final List<GraphEdge> edges;
  final List<GraphRegion> regions;
  final List<Offset> draftRegion;

  const _EditorSnapshot({
    required this.nodes,
    required this.edges,
    required this.regions,
    required this.draftRegion,
  });
}

class _RegionNameDialog extends StatefulWidget {
  const _RegionNameDialog();

  @override
  State<_RegionNameDialog> createState() => _RegionNameDialogState();
}

class _RegionNameDialogState extends State<_RegionNameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('标记区域'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 32,
        decoration: const InputDecoration(
          labelText: '区域名称',
          hintText: '例如：会议室、展厅、禁止通行区',
        ),
        onSubmitted: (value) =>
            Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

class _NodeNameDialog extends StatefulWidget {
  final String initialName;

  const _NodeNameDialog({required this.initialName});

  @override
  State<_NodeNameDialog> createState() => _NodeNameDialogState();
}

class _NodeNameDialogState extends State<_NodeNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('节点名称'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 32,
        decoration: const InputDecoration(
          labelText: '名称',
          hintText: '例如：会议室门口、楼梯口',
        ),
        onSubmitted: (value) =>
            Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _NodeDraft {
  final String type;
  final String name;

  const _NodeDraft(this.type, this.name);
}

class _NodeDraftDialog extends StatefulWidget {
  const _NodeDraftDialog();

  @override
  State<_NodeDraftDialog> createState() => _NodeDraftDialogState();
}

class _NodeDraftDialogState extends State<_NodeDraftDialog> {
  static const Map<String, String> _typeLabels = {
    'corridor': '通道',
    'door': '门',
    'stairs': '楼梯',
    'floor': '楼层点',
    'manual': '标记点',
  };

  String _type = 'corridor';
  final TextEditingController _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加节点'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            value: _type,
            decoration: const InputDecoration(labelText: '节点类型'),
            items: _typeLabels.entries
                .map((entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ))
                .toList(),
            onChanged: (value) =>
                setState(() => _type = value ?? 'corridor'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameController,
            maxLength: 32,
            decoration: const InputDecoration(
              labelText: '名称（可选）',
              hintText: '例如：走廊尽头',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context)
              .pop(_NodeDraft(_type, _nameController.text)),
          child: const Text('添加'),
        ),
      ],
    );
  }
}
