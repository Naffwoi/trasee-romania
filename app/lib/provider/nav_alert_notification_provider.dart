import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';

final navAlertNotificationServiceProvider =
    Provider<NavAlertNotificationService>(
      (_) => NavAlertNotificationService(),
      name: 'navAlertNotificationService',
    );
