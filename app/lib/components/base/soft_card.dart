import 'package:flutter/material.dart';

/// Rounded card surface used across Wave D4 Comunitate, Eu, and Settings UIs.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    final padded = Padding(padding: padding, child: child);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 0,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: onTap != null
          ? InkWell(onTap: onTap, borderRadius: radius, child: padded)
          : padded,
    );
  }
}
