import 'package:flutter/services.dart';

/// 语音播报与语音输入。
///
/// 直接走 Android 原生 TextToSpeech / SpeechRecognizer（MethodChannel: miji/voice），
/// 不引入额外插件，避免新增依赖；设备不支持时返回 false，由页面提示用户改用文字输入。
class VoiceService {
  static const MethodChannel _channel = MethodChannel('miji/voice');

  /// 语音识别回调：isFinal=true 表示最终结果。
  static void Function(String text, bool isFinal)? onSpeechResult;

  /// 语音识别失败回调（无网络、未授权、设备不支持等）。
  static void Function(String message)? onSpeechError;

  static bool _handlerInstalled = false;

  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      final raw = call.arguments;
      final args = raw is Map
          ? raw.map((key, value) => MapEntry(key.toString(), value))
          : const <String, dynamic>{};
      switch (call.method) {
        case 'onSpeechResult':
          onSpeechResult?.call(
            (args['text'] ?? '').toString(),
            args['isFinal'] == true,
          );
          break;
        case 'onSpeechError':
          onSpeechError?.call((args['message'] ?? '语音识别失败').toString());
          break;
      }
      return null;
    });
  }

  /// 朗读一段中文；返回是否成功交给系统 TTS。
  static Future<bool> speak(String text) async {
    if (text.trim().isEmpty) return false;
    _installHandler();
    try {
      final result =
          await _channel.invokeMethod<bool>('speak', {'text': text.trim()});
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> stopSpeaking() async {
    try {
      await _channel.invokeMethod<void>('stopSpeak');
    } on MissingPluginException {
      // 非 Android 平台忽略
    } on PlatformException {
      // 忽略
    }
  }

  /// 开始一次语音识别，结果通过 [onSpeechResult] 回调。
  static Future<bool> startListening() async {
    _installHandler();
    try {
      final result = await _channel.invokeMethod<bool>('startListening');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> stopListening() async {
    try {
      await _channel.invokeMethod<void>('stopListening');
    } on MissingPluginException {
      // 忽略
    } on PlatformException {
      // 忽略
    }
  }
}
