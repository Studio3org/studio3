import 'package:permission_handler/permission_handler.dart';

/// Notification permission. Photo access lives in `PhotoLibraryService` (photo_manager's own
/// permission calls, testing fix #2); the system photo pickers need none.
class PermissionService {
  PermissionService._();
  static final PermissionService instance = PermissionService._();

  /// Requested once, right after login, alongside device/push registration.
  Future<bool> requestNotifications() async {
    final status = await Permission.notification.status;
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied) return false;
    final result = await Permission.notification.request();
    return result.isGranted;
  }

  /// Whether the phone lets the app show notifications (`NotifSettings` card).
  Future<bool> notificationsAllowed() async =>
      (await Permission.notification.status).isGranted;

  Future<void> openSettings() => openAppSettings();
}
