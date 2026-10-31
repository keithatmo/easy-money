import 'package:flutter/material.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/extensions/color.extensions.dart';
import 'package:monekin/core/models/supported-icon/icon_displayer.dart';
import 'package:monekin/core/presentation/theme.dart';
import 'package:monekin/core/services/supported_icon/supported_icon_service.dart';

/// Icon id new institutions start with.
const defaultInstitutionIconId = 'account_balance';

class InstitutionIcon extends StatelessWidget {
  const InstitutionIcon({super.key, required this.institution, this.size = 24});

  final FinancialInstitutionInDB institution;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = institution.color != null
        ? ColorHex.get(institution.color!)
        : Theme.of(context).colorScheme.primary;
    final isDark = isAppInDarkBrightness(context);

    return IconDisplayer(
      supportedIcon: SupportedIconService.instance.getIconByID(
        institution.iconId,
      ),
      mainColor: color.lighten(isDark ? IconDisplayer.darkLightenFactor : 0),
      secondaryColor: color.lighten(
        isDark ? 0 : IconDisplayer.darkLightenFactor,
      ),
      displayMode: IconDisplayMode.polygon,
      size: size,
      borderRadius: 20,
    );
  }
}
