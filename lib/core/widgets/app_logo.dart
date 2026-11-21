import 'package:material_ui/material_ui.dart';

import '../constants/app_info.dart';
import '../theme/app_colors.dart';

/// The THINK FAST mark: a glowing bolt badge above the gradient wordmark.
class AppLogo extends StatelessWidget {
  const AppLogo({this.size = 120, this.showWordmark = true, super.key});

  /// Diameter of the bolt badge. The wordmark scales with it.
  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppColors.accentGradient,
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.45),
            blurRadius: size * 0.35,
            spreadRadius: size * 0.02,
          ),
        ],
      ),
      child: Icon(
        Icons.bolt_rounded,
        size: size * 0.66,
        color: AppColors.textPrimary,
      ),
    );

    if (!showWordmark) return badge;

    return Semantics(
      label: AppInfo.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: badge),
          SizedBox(height: size * 0.2),
          ExcludeSemantics(
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) =>
                  AppColors.accentGradient.createShader(bounds),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  AppInfo.name,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.displayMedium
                      ?.copyWith(fontSize: size * 0.4, height: 1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
