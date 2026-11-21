import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/game_mode.dart';

/// Icon and accent colour for each mode, shared by menus and results.
extension GameModeStyle on GameMode {
  IconData get icon => switch (this) {
    GameMode.classic => Icons.favorite_rounded,
    GameMode.timeAttack => Icons.timer_rounded,
    GameMode.survival => Icons.shield_rounded,
    GameMode.daily => Icons.calendar_today_rounded,
  };

  Color get color => switch (this) {
    GameMode.classic => AppColors.error,
    GameMode.timeAttack => AppColors.accent,
    GameMode.survival => AppColors.success,
    GameMode.daily => AppColors.highlight,
  };
}
