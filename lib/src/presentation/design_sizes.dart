/// 中文：行高、控件、图标与提交图尺寸 token（逻辑像素）。
/// English: Row, control, icon and graph size tokens, in logical pixels.
abstract final class GitDesktopSize {
  /// Default reference sidebar width before applying saved geometry or window bounds.
  static const double sidebarWidth = 240;

  /// History (graph) row height at 1.0 text scale.
  static const double rowHistory = 24;

  /// File list and sidebar row height.
  static const double rowList = 26;

  /// Compact buttons inside panes (Stage, Discard).
  static const double controlSm = 22;

  /// Default button and input height.
  static const double controlMd = 28;

  /// Git action bar button: 18px icon above a button label.
  static const double toolbarButton = 48;

  /// Icons inside rows and badges.
  static const double iconSm = 14;

  /// Icons in buttons and menus.
  static const double iconMd = 16;

  /// Toolbar action icons.
  static const double iconLg = 18;

  /// Horizontal pitch between graph lanes.
  static const double laneWidth = 14;

  /// Popup menu item height for compact pickers such as the history scope.
  static const double menuItem = 32;

  /// Narrowest compact popup menu.
  static const double menuMinWidth = 160;

  /// Widest compact popup menu; longer labels are truncated with an ellipsis.
  static const double menuMaxWidth = 420;

  /// Commit node diameter; merge commits use a 2px ring of the same size.
  static const double nodeSize = 9;
}
