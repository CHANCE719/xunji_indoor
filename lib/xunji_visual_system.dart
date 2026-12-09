import 'dart:ui';
import 'package:flutter/material.dart';

class XunJiColors {
  static const ink = Color(0xFF0A2A5C);
  static const text = Color(0xFF163C73);
  static const subText = Color(0xFF6D86AA);
  static const blue = Color(0xFF3C8DFF);
  static const purple = Color(0xFF7E72FF);
  static const cyan = Color(0xFF35CDEB);
  static const mint = Color(0xFF41D9BF);
  static const coral = Color(0xFFFF8F7A);
  static const cream = Color(0xFFFFF3E6);
  static const card = Color(0xEFFFFFFF);
}

enum XunJiBackgroundType {
  soft,
  competition,
}

class XunJiBackground extends StatelessWidget {
  final Widget child;
  final XunJiBackgroundType bgType;
  const XunJiBackground(
      {super.key, required this.child, this.bgType = XunJiBackgroundType.soft});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFEAF6FF),
                  Color(0xFFF7FBFF),
                  Color(0xFFE7F1FF)
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _SoftMapPainter()))),
        Positioned.fill(
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withOpacity(.08),
                    Colors.white.withOpacity(.52)
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _SoftMapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pathPaint = Paint()
      ..color = const Color(0xFF7BAEFF).withOpacity(.12)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (int i = 0; i < 7; i++) {
      final y = size.height * (.16 + i * .11);
      final path = Path()..moveTo(size.width * -.05, y);
      path.cubicTo(size.width * .22, y - 42, size.width * .36, y + 38,
          size.width * .58, y - 12);
      path.cubicTo(size.width * .78, y - 55, size.width * .92, y + 25,
          size.width * 1.08, y - 5);
      canvas.drawPath(path, pathPaint);
    }
    final dot = Paint()..color = const Color(0xFF3C8DFF).withOpacity(.10);
    for (int i = 0; i < 28; i++) {
      final x = (i * 47 % size.width).toDouble();
      final y = (i * 89 % size.height).toDouble();
      canvas.drawCircle(Offset(x, y), i % 3 == 0 ? 2.6 : 1.6, dot);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class XunJiScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final bool showBack;
  final List<Widget>? actions;
  final EdgeInsetsGeometry padding;
  final XunJiBackgroundType? bgType;
  const XunJiScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.showBack = true,
    this.actions,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 24),
    this.bgType,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: XunJiBackground(
        bgType: bgType ?? XunJiBackgroundType.soft,
        child: SafeArea(
          child: Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                XunJiTopBar(
                    title: title,
                    subtitle: subtitle,
                    showBack: showBack,
                    actions: actions),
                const SizedBox(height: 18),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class XunJiTopBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool showBack;
  final List<Widget>? actions;
  const XunJiTopBar(
      {super.key,
      required this.title,
      this.subtitle,
      this.showBack = true,
      this.actions});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showBack)
          XunJiCircleIconButton(
              icon: Icons.arrow_back_ios_new_rounded,
              onTap: () => Navigator.maybePop(context)),
        if (showBack) const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: XunJiColors.ink,
                      fontSize: 29,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -.5)),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!,
                    style: const TextStyle(
                        color: XunJiColors.subText,
                        fontSize: 14,
                        fontWeight: FontWeight.w500)),
              ],
            ],
          ),
        ),
        ...?actions,
      ],
    );
  }
}

class XunJiCircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const XunJiCircleIconButton({super.key, required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.78),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.4),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFF7EACDF).withOpacity(.18),
                blurRadius: 18,
                offset: const Offset(0, 8))
          ],
        ),
        child: Icon(icon, size: 18, color: XunJiColors.ink),
      ),
    );
  }
}

class XunJiAvatar extends StatelessWidget {
  final String? url;
  final VoidCallback? onTap;
  const XunJiAvatar({super.key, this.url, this.onTap});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(
                color: XunJiColors.blue.withOpacity(.25),
                blurRadius: 18,
                offset: const Offset(0, 8))
          ],
          image: url == null
              ? null
              : DecorationImage(image: NetworkImage(url!), fit: BoxFit.cover),
        ),
        child: url == null
            ? const Icon(Icons.person_rounded, color: XunJiColors.blue)
            : null,
      ),
    );
  }
}

class XunJiSearchPill extends StatelessWidget {
  final String hint;
  final VoidCallback? onTap;
  final TextEditingController? controller;
  final ValueChanged<String>? onSubmitted;
  const XunJiSearchPill(
      {super.key,
      this.hint = '搜索功能或内容',
      this.onTap,
      this.controller,
      this.onSubmitted});
  @override
  Widget build(BuildContext context) {
    final content = Row(
      children: [
        const Icon(Icons.search_rounded, color: XunJiColors.ink, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: controller == null
              ? Text(hint,
                  style:
                      const TextStyle(color: XunJiColors.subText, fontSize: 14))
              : TextField(
                  controller: controller,
                  onSubmitted: onSubmitted,
                  style: const TextStyle(
                      color: XunJiColors.ink, fontWeight: FontWeight.w600),
                  decoration: InputDecoration.collapsed(
                      hintText: hint,
                      hintStyle: const TextStyle(color: XunJiColors.subText)),
                ),
        ),
      ],
    );
    return GestureDetector(
      onTap: onTap,
      child: FrostCard(
        radius: 28,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: content,
      ),
    );
  }
}

class FrostCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;
  final VoidCallback? onTap;
  const FrostCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(18),
      this.radius = 28,
      this.tint,
      this.onTap});
  @override
  Widget build(BuildContext context) {
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tint ?? Colors.white.withOpacity(.70),
            borderRadius: BorderRadius.circular(radius),
            border:
                Border.all(color: Colors.white.withOpacity(.88), width: 1.2),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xFF739FD2).withOpacity(.15),
                  blurRadius: 22,
                  offset: const Offset(0, 12)),
              BoxShadow(
                  color: Colors.white.withOpacity(.65),
                  blurRadius: 1,
                  offset: const Offset(0, 1)),
            ],
          ),
          child: child,
        ),
      ),
    );
    return onTap == null
        ? card
        : InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(radius),
            child: card);
  }
}

class XunJiFeatureCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final Color? secondColor;
  final VoidCallback onTap;
  final bool large;
  const XunJiFeatureCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.secondColor,
    required this.onTap,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    return FrostCard(
      onTap: onTap,
      radius: 30,
      padding: EdgeInsets.zero,
      child: Container(
        height: large ? 205 : 172,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withOpacity(.74),
              (secondColor ?? color).withOpacity(.16),
              color.withOpacity(.22)
            ],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
                right: -8,
                bottom: -10,
                child: _SoftIllustration(
                    icon: icon, color: color, size: large ? 124 : 96)),
            Positioned(
                right: 20,
                top: 18,
                child: Icon(Icons.auto_awesome_rounded,
                    color: Colors.white.withOpacity(.8), size: 15)),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: XunJiColors.ink,
                          fontSize: 23,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 7),
                  Expanded(
                    child: Text(subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: XunJiColors.subText,
                            fontSize: 13.5,
                            height: 1.35,
                            fontWeight: FontWeight.w500)),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                            color: color.withOpacity(.35),
                            blurRadius: 12,
                            offset: const Offset(0, 5))
                      ],
                    ),
                    child: const Icon(Icons.arrow_forward_ios_rounded,
                        color: Colors.white, size: 15),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoftIllustration extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const _SoftIllustration(
      {required this.icon, required this.color, required this.size});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
              width: size * .88,
              height: size * .56,
              margin: EdgeInsets.only(top: size * .32),
              decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: color.withOpacity(.20)))),
          Container(
              width: size * .76,
              height: size * .76,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withOpacity(.16),
                  border: Border.all(
                      color: Colors.white.withOpacity(.75), width: 2))),
          Container(
              width: size * .50,
              height: size * .50,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [
                    Colors.white.withOpacity(.86),
                    color.withOpacity(.72)
                  ]),
                  boxShadow: [
                    BoxShadow(
                        color: color.withOpacity(.25),
                        blurRadius: 18,
                        offset: const Offset(0, 8))
                  ]),
              child: Icon(icon, color: Colors.white, size: size * .27)),
        ],
      ),
    );
  }
}

class XunJiSectionHeader extends StatelessWidget {
  final String title;
  final String? trailing;
  final VoidCallback? onTrailing;
  const XunJiSectionHeader(
      {super.key, required this.title, this.trailing, this.onTrailing});
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
            width: 5,
            height: 22,
            decoration: BoxDecoration(
                color: XunJiColors.blue,
                borderRadius: BorderRadius.circular(8))),
        const SizedBox(width: 9),
        Text(title,
            style: const TextStyle(
                color: XunJiColors.ink,
                fontSize: 19,
                fontWeight: FontWeight.w900)),
        const Spacer(),
        if (trailing != null)
          GestureDetector(
              onTap: onTrailing,
              child: Text(trailing!,
                  style: const TextStyle(
                      color: XunJiColors.subText,
                      fontSize: 13,
                      fontWeight: FontWeight.w600))),
      ],
    );
  }
}

class XunJiBottomBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelected;
  const XunJiBottomBar(
      {super.key, required this.currentIndex, required this.onSelected});
  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.home_rounded, '首页'),
      (Icons.near_me_rounded, '导航'),
      (Icons.videocam_rounded, '采集'),
      (Icons.person_rounded, '我的'),
    ];
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: FrostCard(
        radius: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: List.generate(items.length, (i) {
            final active = i == currentIndex;
            return Expanded(
              child: GestureDetector(
                onTap: () {
                  if (!active) onSelected(i);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                      color: active
                          ? XunJiColors.blue.withOpacity(.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(items[i].$1,
                        color:
                            active ? XunJiColors.blue : const Color(0xFF93A8C8),
                        size: 23),
                    const SizedBox(height: 3),
                    Text(items[i].$2,
                        style: TextStyle(
                            color: active
                                ? XunJiColors.blue
                                : const Color(0xFF93A8C8),
                            fontSize: 11,
                            fontWeight:
                                active ? FontWeight.w800 : FontWeight.w600)),
                  ]),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class XunJiMiniAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  const XunJiMiniAction(
      {super.key,
      required this.label,
      required this.icon,
      required this.color,
      required this.onTap});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white, width: 1.2)),
              child: Icon(icon, color: color, size: 27)),
          const SizedBox(height: 8),
          Text(label,
              style: const TextStyle(
                  color: XunJiColors.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class XunJiFormField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscureText;
  final int maxLines;
  final String? Function(String?)? validator;
  const XunJiFormField(
      {super.key,
      required this.controller,
      required this.label,
      required this.icon,
      this.obscureText = false,
      this.maxLines = 1,
      this.validator});
  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      maxLines: maxLines,
      validator: validator,
      style:
          const TextStyle(color: XunJiColors.ink, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: XunJiColors.blue),
        filled: true,
        fillColor: Colors.white.withOpacity(.78),
        labelStyle: const TextStyle(color: XunJiColors.subText),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: BorderSide(color: Colors.white.withOpacity(.85))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: const BorderSide(color: XunJiColors.blue, width: 1.5)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: const BorderSide(color: XunJiColors.coral)),
        focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: const BorderSide(color: XunJiColors.coral)),
      ),
    );
  }
}

class XunJiPrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  const XunJiPrimaryButton(
      {super.key, required this.text, this.onPressed, this.icon});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: icon == null ? const SizedBox.shrink() : Icon(icon),
        label: Text(text,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: XunJiColors.blue,
          foregroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          shadowColor: XunJiColors.blue.withOpacity(.25),
        ),
      ),
    );
  }
}

class XunJiEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const XunJiEmptyState(
      {super.key,
      required this.icon,
      required this.title,
      required this.subtitle});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: FrostCard(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _SoftIllustration(icon: icon, color: XunJiColors.blue, size: 120),
          const SizedBox(height: 12),
          Text(title,
              style: const TextStyle(
                  color: XunJiColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: XunJiColors.subText, fontSize: 14)),
        ]),
      ),
    );
  }
}
