import 'package:flutter/material.dart';

import 'xunji_visual_system.dart';

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    return XunJiScaffold(
      title: '帮助',
      subtitle: '采集、重建与导航常见问题',
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const XunJiSectionHeader(title: '常见问题'),
            const SizedBox(height: 20),
            FrostCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _faq(
                    '如何生成室内路网？',
                    '进入“采集”页，新建建筑和楼层，录制一段覆盖走廊的视频并添加门/楼梯标记，'
                        '停止录制后点击“上传并重建路网”。服务器会调用 SLAM3R 重建点云，'
                        '再提取地面、栅格与骨架，生成路网节点和边。',
                  ),
                  const Divider(color: XunJiColors.subText, thickness: 0.5),
                  _faq(
                    '为什么导航页没有路网？',
                    '该楼层还没有完成重建，或上一次重建失败。请回到“采集”页查看任务状态；'
                        '如果是 GPU 显存不足或服务器未配置 SLAM3R，任务会明确提示失败原因。',
                  ),
                  const Divider(color: XunJiColors.subText, thickness: 0.5),
                  _faq(
                    '服务器地址怎么填？',
                    '在“设置 -> 服务器地址”中填写后端电脑的地址，默认 http://192.168.31.30:8000；'
                        '手机/电脑需与后端在同一 Wi-Fi（Android 模拟器也用这个局域网地址）。',
                  ),
                  const Divider(color: XunJiColors.subText, thickness: 0.5),
                  _faq(
                    '标记有什么作用？',
                    '录制时添加的门、楼梯、楼层切换标记会带上时间戳。后端重建完成后，'
                        '会按时间找到对应相机位置，把标记落到路网上；楼梯节点会在楼层之间建立跨层连接。',
                  ),
                  const Divider(color: XunJiColors.subText, thickness: 0.5),
                  _faq(
                    '能不能手动修改路网？',
                    '当前 App 版本只展示后端生成的路网，手动编辑界面尚未开放；'
                        '后端已经提供路网保存接口，后续可以补编辑页面。',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const XunJiSectionHeader(title: '反馈'),
            const SizedBox(height: 14),
            const FrostCard(
              child: Text(
                '反馈请提交到项目仓库的 Issue，或直接联系开发者。',
                style: TextStyle(color: XunJiColors.text, fontSize: 14, height: 1.5),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _faq(String question, String answer) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question,
              style: const TextStyle(
                  color: XunJiColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(answer,
              style: const TextStyle(
                  color: XunJiColors.subText, fontSize: 14, height: 1.5)),
        ],
      ),
    );
  }
}
