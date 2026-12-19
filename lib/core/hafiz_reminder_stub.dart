/// Non-web stub for browser Notification API & `.ics` direct download.
Future<bool> requestWebNotificationPermission() async => false;

bool get isWebNotificationGranted => false;

bool showWebNotification({
  required String title,
  required String body,
}) =>
    false;

bool downloadIcsOnWeb({
  required String filename,
  required String icsContent,
}) =>
    false;
