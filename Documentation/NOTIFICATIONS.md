# Dynamic Floating Notifications

Implemented in `lib/notifications/notification_center.dart` and `lib/notifications/notification_capsule.dart`.

## Design & Behavior

- Original Readora Liquid Glass top capsule respecting safe areas, themes, and Android clean-reading mode.
- **Priority queue**: `error` (4) > `warning` (3) > `progress` (2) > `success` (1) > `info` (0). Active errors are never hidden behind routine info notifications.
- **Interactive**: Immediate dismiss button (`×`), swipe-up-to-dismiss, optional inline action pill (e.g., `Save Copy`, `Save As…`), and persistent in-app Notification History dialog (capped at 50 items, individual remove & clear all).
- **Settings**: Muting floating notifications in Settings suppresses routine info/success alerts while keeping errors and warnings visible. Never uses permanent Android system notifications for in-app events.
