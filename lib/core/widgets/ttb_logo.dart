import 'package:flutter/material.dart';

class TtbLogo extends StatelessWidget {
  const TtbLogo({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/ttb-app.png',
      width: height * (313 / 198),
      height: height,
      fit: BoxFit.contain,
      semanticLabel: 'T&T Brothers logo',
    );
  }
}
