import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'models/building.dart';
import 'models/graph_models.dart';
import 'services/api_service.dart';
import 'widgets/route_canvas.dart';
import 'xunji_visual_system.dart';

enum _EditMode { select, add, connect, delete }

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
  List<List<Offset>> _footprint = const [];
  List<Offset> _cameraPath = const [];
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
        _footprint = graph.footprint;
        _cameraPath = graph.cameraPath;
        _loading = false;
        _dirty = false;
        _selectedId = null;
        _connectFromId = null;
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
    });
  }

  void _handleNodeTap(GraphNode node) {
    switch (_mode) {
      case _EditMode.select:
        setState(() => _selectedId = node.id);
      case _EditMode.add:
        setState(() => _selectedId = node.id);
      case _EditMode.connect:
        _handleConnectTap(node);
      case _EditMode.delete:
        _deleteNode(node);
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
                })
            .toList(),
        edges: _edges
            .map((edge) => {
                  'fromNodeId': edge.fromNodeId,
                  'toNodeId': edge.toNodeId,
                  'kind': edge.kind,
                })
            .toList(),
      );
      if (!mounted) return;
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
    return XunJiScaffold(
      title: '编辑路网',
      subtitle: '${widget.floor.name} · 第 ${widget.floor.level} 层',
      actions: [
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
                  color: XunJiColors.coral, size: 44),
              const SizedBox(height: 10),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: XunJiColors.coral, fontSize: 12)),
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
                  footprint: _footprint,
                  cameraPath: _cameraPath,
                ),
                selectedNodeId: _selectedId,
                onNodeTap: _handleNodeTap,
                onEmptyTap: _mode == _EditMode.add ? _addNodeAt : null,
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _modeChip(_EditMode.select, Icons.near_me_rounded, '选择'),
                _modeChip(_EditMode.add, Icons.add_location_alt_rounded, '添加'),
                _modeChip(_EditMode.connect, Icons.polyline_rounded, '连接'),
                _modeChip(_EditMode.delete, Icons.delete_outline_rounded, '删除'),
              ],
            ),
          ),
          if (_mode == _EditMode.connect) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _connectFromId == null ? '先点第一个节点' : '再点第二个节点',
                    style: const TextStyle(
                        color: XunJiColors.subText,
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
        ],
      ),
    );
  }

  Widget _modeChip(_EditMode mode, IconData icon, String label) {
    final selected = _mode == mode;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: selected,
        showCheckmark: false,
        avatar: Icon(icon,
            size: 17,
            color: selected ? XunJiColors.blue : XunJiColors.subText),
        label: Text(label),
        labelStyle: TextStyle(
          color: selected ? XunJiColors.blue : XunJiColors.subText,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        selectedColor: XunJiColors.blue.withOpacity(.14),
        backgroundColor: Colors.white.withOpacity(.55),
        side: BorderSide(
          color: selected
              ? XunJiColors.blue.withOpacity(.45)
              : Colors.white.withOpacity(.8),
        ),
        onSelected: (_) => _setMode(mode),
      ),
    );
  }

  Widget _buildFooter() {
    final hint = switch (_mode) {
      _EditMode.select => '点按节点可选中查看',
      _EditMode.add => '点按画布空白处添加节点',
      _EditMode.connect => '依次点两个节点创建连接',
      _EditMode.delete => '点按节点删除，关联边会一起删除',
    };
    return FrostCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 18, color: XunJiColors.subText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              style: const TextStyle(
                  color: XunJiColors.subText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${_nodes.length} 点 / ${_edges.length} 边',
            style: const TextStyle(
                color: XunJiColors.ink,
                fontSize: 12,
                fontWeight: FontWeight.w800),
          ),
        ],
      ),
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
