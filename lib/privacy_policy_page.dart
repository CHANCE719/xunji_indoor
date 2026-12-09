import 'package:flutter/material.dart';
import 'xunji_visual_system.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return XunJiScaffold(
      title: '隐私政策',
      subtitle: '了解我们如何保护您的隐私',
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            Text(
              '生效日期：2026年2月2日',
              style: TextStyle(color: XunJiColors.subText, fontSize: 14),
            ),
            const SizedBox(height: 24),
            FrostCard(
              padding: const EdgeInsets.all(16),
              tint: Colors.white.withOpacity(0.70),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('重要提示',
                      style: TextStyle(
                          color: XunJiColors.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  const Text(
                    '欢迎使用寻迹应用（以下简称"我们"）。本隐私政策旨在向您说明我们如何收集、使用、存储和保护您的个人信息。使用我们的服务即表示您同意本政策的条款。',
                    style: TextStyle(
                        color: XunJiColors.text, fontSize: 14, height: 1.6),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _buildPolicySection('1. 信息收集', '我们可能收集的个人信息类型包括：', [
              '1.1 账户信息：包括用户名、邮箱、手机号等注册信息',
              '1.2 设备信息：包括设备型号、操作系统版本、唯一设备标识符等',
              '1.3 使用数据：包括应用使用频率、功能使用情况、崩溃日志等',
              '1.4 位置信息：在您明确授权的情况下，收集您的位置信息以提供导航服务',
              '1.5 相机与麦克风权限：在您采集室内视频时，需要访问相机和麦克风权限',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('2. 信息使用', '我们使用收集的信息用于以下目的：', [
              '2.1 提供和维护我们的核心服务，包括室内导航、地图采集与重建等功能',
              '2.2 改进和优化用户体验，分析用户行为以提升应用性能',
              '2.3 分析应用使用情况，了解用户需求和偏好',
              '2.4 发送重要通知和服务更新，包括功能更新、维护通知等',
              '2.5 处理您的反馈和请求，提供客户支持服务',
              '2.6 防止欺诈和滥用，保护用户账户安全',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('3. 信息共享',
                '我们承诺保护您的隐私，不会在未经您同意的情况下出售、出租或交易您的个人信息。我们可能在以下情况下共享信息：', [
              '3.1 获得您的明确同意，例如您选择分享到社交媒体',
              '3.2 为遵守法律义务或保护我们的权利、财产或安全',
              '3.3 与可信的第三方服务提供商合作，包括云存储、地图服务等（在严格保密的前提下）',
              '3.4 在业务转让或合并的情况下，我们会提前通知您',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('4. 信息安全', '我们采取多种安全措施保护您的信息：', [
              '4.1 使用SSL/TLS加密技术保护数据传输安全',
              '4.2 实施访问控制，限制对个人信息的访问权限',
              '4.3 定期审查安全措施，确保数据安全性和完整性',
              '4.4 不会在服务器上长期存储敏感信息，如密码等',
              '4.5 提供账户安全功能，如密码加密、双重验证等',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('5. 您的权利', '根据相关法律法规，您对自己的个人信息享有以下权利：', [
              '5.1 访问权：了解我们收集了哪些关于您的信息',
              '5.2 更正权：要求更正不准确或不完整的信息',
              '5.3 删除权：要求删除您的个人信息（在法律允许的范围内）',
              '5.4 反对权：反对处理您的个人信息（在特定情况下）',
              '5.5 撤回权：随时撤回您之前给予的授权',
              '5.6 数据可携带权：以结构化、常用和机器可读的格式获取您的数据',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('6. Cookie和类似技术', '我们使用Cookie和类似技术来改善您的体验：', [
              '6.1 Cookie：小型文本文件，存储在您的设备上，用于记住您的偏好设置',
              '6.2 分析工具：帮助我们了解用户如何使用应用',
              '6.3 您可以通过设备设置管理或禁用Cookie',
            ]),
            const SizedBox(height: 16),
            _buildPolicySection('7. 儿童隐私',
                '我们的服务不面向13岁以下的儿童。如果我们发现收集了儿童的个人信息，我们将采取步骤删除这些信息。', []),
            const SizedBox(height: 16),
            _buildPolicySection(
                '8. 政策更新', '我们可能会不时更新本隐私政策。更新后的政策将在应用内发布，并在发布后立即生效。', [
              '8.1 重大变更时，我们会通过应用内通知或邮件通知您',
              '8.2 建议您定期查看本政策，了解最新的隐私保护措施',
            ]),
            const SizedBox(height: 24),
            FrostCard(
              padding: const EdgeInsets.all(16),
              tint: Colors.white.withOpacity(0.70),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.security_rounded,
                        color: XunJiColors.blue, size: 20),
                    SizedBox(width: 8),
                    Text('隐私保护承诺',
                        style: TextStyle(
                            color: XunJiColors.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 8),
                  const Text(
                    '我们重视您的隐私，并致力于保护您的个人信息安全。本隐私政策将根据法律法规的变化和我们的业务实践进行更新。使用我们的服务即表示您同意本政策的条款。',
                    style: TextStyle(
                        color: XunJiColors.text, fontSize: 14, height: 1.6),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
            FrostCard(
              padding: const EdgeInsets.all(16),
              tint: Colors.white.withOpacity(0.50),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('版权所有 © 2026 寻迹',
                      style:
                          TextStyle(color: XunJiColors.subText, fontSize: 12)),
                  const SizedBox(height: 4),
                  const Text('保留所有权利',
                      style:
                          TextStyle(color: XunJiColors.subText, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildPolicySection(
      String title, String description, List<String> items) {
    return FrostCard(
      padding: const EdgeInsets.all(16),
      tint: Colors.white.withOpacity(0.70),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: XunJiColors.ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(description,
              style: const TextStyle(
                  color: XunJiColors.text, fontSize: 14, height: 1.5)),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...items.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(item,
                      style: const TextStyle(
                          color: XunJiColors.subText,
                          fontSize: 14,
                          height: 1.6)),
                )),
          ],
        ],
      ),
    );
  }
}
