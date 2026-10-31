import 'package:flutter/material.dart';
import 'package:monekin/app/institutions/institution_form_page.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/extensions/padding.extension.dart';
import 'package:monekin/core/presentation/widgets/modal_container.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

/// Opens a sheet to choose the financial institution of an account.
///
/// The result is a record so that choosing "none" (`id` is null) can be told
/// apart from dismissing the sheet (the result itself is null).
Future<({String? id})?> showInstitutionSelector(
  BuildContext context, {
  required String? selectedId,
}) {
  return RouteUtils.showResponsiveModal<({String? id})>(
    context,
    builder: (context) => _InstitutionSelectorSheet(selectedId: selectedId),
  );
}

class _InstitutionSelectorSheet extends StatelessWidget {
  const _InstitutionSelectorSheet({required this.selectedId});

  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return ModalContainer(
      title: t.institutions.select,
      responseToKeyboard: false,
      body: StreamBuilder(
        stream: FinancialInstitutionService.instance.getInstitutions(),
        builder: (context, snapshot) {
          final institutions = snapshot.data ?? const [];

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
            ).withSafeBottom(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.block_rounded),
                  title: Text(t.institutions.none),
                  selected: selectedId == null,
                  trailing: selectedId == null ? const Icon(Icons.check) : null,
                  onTap: () => RouteUtils.popRoute((id: null)),
                ),
                for (final institution in institutions)
                  ListTile(
                    leading: InstitutionIcon(institution: institution),
                    title: Text(institution.name),
                    selected: institution.id == selectedId,
                    trailing: institution.id == selectedId
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => RouteUtils.popRoute((id: institution.id)),
                  ),
                ListTile(
                  leading: const Icon(Icons.add_rounded),
                  title: Text(t.institutions.add),
                  onTap: () {
                    RouteUtils.popRoute();
                    RouteUtils.showResponsiveForm(const InstitutionFormPage());
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
  }
}
