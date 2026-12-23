import 'package:flutter/material.dart';

class TtbLogo extends StatelessWidget {
  const TtbLogo({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/ttb-logo-mark.png',
      width: height * (357 / 273),
      height: height,
      fit: BoxFit.contain,
      semanticLabel: 'TTB OpsDesk logo',
    );
  }
}
