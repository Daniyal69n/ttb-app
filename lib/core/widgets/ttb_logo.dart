import 'package:flutter/material.dart';

class TtbLogo extends StatelessWidget {
  const TtbLogo({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/ttb-logo.png',
      width: height * 1.28,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: 'TTB OpsDesk logo',
    );
  }
}
