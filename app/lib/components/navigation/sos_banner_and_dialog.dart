import 'package:flutter/material.dart';
import 'package:hiiko/components/navigation/sos_active_coords_block.dart';

export 'package:hiiko/components/navigation/sos_active_coords_block.dart';
export 'package:hiiko/components/navigation/sos_my_active_banner.dart';
export 'package:hiiko/components/navigation/sos_responder_banner.dart';
export 'package:hiiko/components/navigation/sos_trigger_dialog.dart';

/// Red "SOS" button (same look as the navigation one) for the map and the
/// trail page. 48 px so it is easy to hit with a glove.
class SosFloatingButton extends StatelessWidget {
  const SosFloatingButton({
    super.key,
    required this.onPressed,
    this.isActive = false,
    this.isRo,
  });

  static const double size = 48;
  static const Color red = Color(0xFFC8261B);

  final VoidCallback onPressed;
  final bool isActive;
  final bool? isRo;

  @override
  Widget build(BuildContext context) {
    final l10n = sosL10nOf(context, isRo);
    return Tooltip(
      message: l10n.sos_tooltip,
      child: FilledButton(
        key: const ValueKey('nav-sos-btn'),
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: red,
          foregroundColor: Colors.white,
          minimumSize: const Size(size, size),
          fixedSize: const Size(size, size),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          shape: CircleBorder(
            side: BorderSide(
              color: isActive ? Colors.white : red,
              width: isActive ? 2 : 1,
            ),
          ),
          elevation: 2,
        ),
        child: const Text(
          'SOS',
          style: TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}
