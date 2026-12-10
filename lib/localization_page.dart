import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'models/localization_result.dart';
import 'services/api_service.dart';
import 'xunji_visual_system.dart';

class LocalizationPage extends StatefulWidget {
  final String buildingId;
  final String buildingName;

  const LocalizationPage({
    super.key,
    required this.buildingId,
    required this.buildingName,
  });

  @override
  State<LocalizationPage> createState() => _LocalizationPageState();
}

class _LocalizationPageState extends State<LocalizationPage> {
  CameraController? _controller;
  bool _initializing = true;
  bool _permissionDenied = false;
  String? _cameraError;
  bool _available = false;

  bool _locating = false;
  String? _error;
  LocalizationResult? _result;
  bool _autoStarted = false;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _cameraError = null;
      _permissionDenied = false;
    });
    if (kIsWeb) {
      setState(() {
        _initializing = false;
        _cameraError = '网页端不支持相机定位，请使用手机 App';
      });
      return;
    }
    try {
      final status = await Permission.camera.request();
      if (status.isPermanentlyDenied) {
        setState(() {
          _initializing = false;
          _permissionDenied = true;
          _cameraError = '相机权限被永久拒绝，请到系统设置中开启';
        });
        return;
      }
      if (!status.isGranted) {
        setState(() {
          _initializing = false;
          _cameraError = '需要相机权限才能进行位置识别';
        });
        return;
      }

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _cameraError = '未检测到可用相机';
        });
        return;
      }
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
        _available = true;
      });
      if (!_autoStarted) {
        _autoStarted = true;
        Future.delayed(const Duration(milliseconds: 800), () {
          if (mounted) _locate();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _cameraError = '相机初始化失败：$e';
      });
    }
  }

  Future<void> _locate() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _locating) {
      return;
    }
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final result = await ApiService.locateByImage(
        buildingId: widget.buildingId,
        imageBytes: bytes,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _locating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _locating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return XunJiScaffold(
      title: '摄像头定位',
      subtitle: widget.buildingName,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCameraCard(),
            const SizedBox(height: 14),
            _buildResultCard(),
            const SizedBox(height: 14),
            XunJiPrimaryButton(
              text: _locating ? '定位中…' : '重新定位',
              icon: _locating ? null : Icons.center_focus_strong_rounded,
              onPressed:
                  (!_available || _initializing || _locating) ? null : _locate,
            ),
            const SizedBox(height: 10),
            const Text(
              '尽量对准录制过的走廊、门口或路口；光线和视角变化较大时可能匹配失败。',
              style: TextStyle(color: XunJiColors.subText, fontSize: 12),
            ),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraCard() {
    return FrostCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 320,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Colors.black, child: _buildCameraView()),
              IgnorePointer(
                child: Center(
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white70, width: 2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              if (_locating)
                const Center(
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.6,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraView() {
    if (_initializing) {
      return const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
        ),
      );
    }
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_camera_outlined,
                  color: Colors.white70, size: 48),
              const SizedBox(height: 10),
              Text(
                _cameraError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 10),
              if (_permissionDenied)
                TextButton(
                  onPressed: openAppSettings,
                  child: const Text('打开系统设置'),
                )
              else
                TextButton(
                  onPressed: _initCamera,
                  child: const Text('重试'),
                ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: Text('相机未就绪', style: TextStyle(color: Colors.white70)),
      );
    }
    final previewSize = controller.value.previewSize;
    if (previewSize == null) {
      return const Center(
        child: Text('相机预览不可用',
            style: TextStyle(color: Colors.white70)),
      );
    }
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: previewSize.height,
          height: previewSize.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildResultCard() {
    if (_locating) {
      return FrostCard(
        child: Row(
          children: const [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(width: 10),
            Expanded(child: Text('正在比对关键帧，识别当前位置…')),
          ],
        ),
      );
    }
    if (_error != null) {
      return FrostCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: XunJiColors.coral),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: const TextStyle(
                    color: XunJiColors.coral, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }

    final result = _result;
    if (result == null) {
      return FrostCard(
        child: Text(
          '相机就绪后会自动识别一次位置。',
          style: TextStyle(color: XunJiColors.subText, fontSize: 13),
        ),
      );
    }
    if (!result.matched) {
      return FrostCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.location_off_rounded,
                color: XunJiColors.coral),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                result.reason.isEmpty
                    ? '没有匹配到已建图的位置，请调整方向后重试。'
                    : result.reason,
                style: const TextStyle(
                    color: XunJiColors.ink, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }

    final floorLabel = result.floorName.isEmpty
        ? '${result.level} 层'
        : '${result.level} 层 · ${result.floorName}';
    return FrostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.my_location_rounded,
                  color: XunJiColors.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  floorLabel,
                  style: const TextStyle(
                    color: XunJiColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${(result.confidence * 100).toStringAsFixed(0)}%',
                style: const TextStyle(
                  color: XunJiColors.blue,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            result.nodeName.isEmpty
                ? '已匹配到关键帧位置'
                : '最近节点：${result.nodeName}',
            style: const TextStyle(
                color: XunJiColors.ink, fontSize: 13, height: 1.4),
          ),
          if (result.distanceMeters != null) ...[
            const SizedBox(height: 4),
            Text(
              '距该节点约 ${result.distanceMeters!.toStringAsFixed(1)} 米（相对尺度）',
              style: const TextStyle(
                  color: XunJiColors.subText, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          XunJiPrimaryButton(
            text: '在路网上显示我的位置',
            icon: Icons.my_location_rounded,
            onPressed: () => Navigator.of(context).pop(result),
          ),
          const SizedBox(height: 8),
          Text(
            result.nodeId != null
                ? '只在地图上显示估计位置，不会修改路网。'
                : '附近没有路网节点，地图上只显示估计坐标，不会修改路网。',
            style: const TextStyle(
                color: XunJiColors.subText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
