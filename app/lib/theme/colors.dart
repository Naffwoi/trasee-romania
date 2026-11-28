import 'package:flutter/material.dart';

import 'hiiko_tokens.dart';

class AppColors {
  // Light Mode (backed by HiikoTokens)
  static const Color primaryLight = HiikoTokens.forest;
  static const Color secondaryLight = HiikoTokens.mint;
  static const Color backgroundLight = HiikoTokens.surface;
  static const Color contentLight = HiikoTokens.ink;
  static const Color inputBorderLight = HiikoTokens.borderStrong;

  // Dark Mode (backed by HiikoTokens)
  static const Color primaryDark = HiikoTokens.darkPrimary;
  static const Color secondaryDark = HiikoTokens.darkSurfaceElevated;
  static const Color backgroundDark = HiikoTokens.darkBackground;
  static const Color contentDark = HiikoTokens.darkInk;
  static const Color inputBorderDark = HiikoTokens.darkBorder;

  // WCAG-calibrated Error Tokens (backed by HiikoTokens)
  static const Color errorLight = HiikoTokens.sos;
  static const Color onErrorLight = Colors.white;
  static const Color errorContainerLight = HiikoTokens.dangerBg;
  static const Color onErrorContainerLight = HiikoTokens.dangerText;

  static const Color errorDark = HiikoTokens.darkSos;
  static const Color onErrorDark = HiikoTokens.darkOnSos;
  static const Color errorContainerDark = HiikoTokens.darkDangerBg;
  static const Color onErrorContainerDark = HiikoTokens.darkDangerText;
}
