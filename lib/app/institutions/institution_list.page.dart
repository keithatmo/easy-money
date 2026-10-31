import 'package:flutter/material.dart';
import 'package:monekin/app/institutions/institution_form_page.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/app/institutions/institution_rates.page.dart';
import 'package:monekin/app/layout/page_framework.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/presentation/widgets/no_results.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

/// The financial institutions the user deals with. Opening one shows the
/// exchange rates it applies.
class InstitutionListPage extends StatelessWidget {
  const InstitutionListPage({super.key});

  void _add() => RouteUtils.showResponsiveForm(const InstitutionFormPage());

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return PageFramework(
      title: t.institutions.title,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: Text(t.institutions.add),
      ),
      body: StreamBuilder(
        stream: FinancialInstitutionService.instance.getInstitutions(),
        builder: (context, snapshot) {
          final institutions = snapshot.data;

          if (institutions == null) return const LinearProgressIndicator();

          if (institutions.isEmpty) {
            return NoResults(
              title: t.general.empty_warn,
              description: t.institutions.empty_list,
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: institutions.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final institution = institutions[index];

              return ListTile(
                leading: InstitutionIcon(institution: institution),
                title: Text(institution.name),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => RouteUtils.pushRoute(
                  InstitutionRatesPage(institutionId: institution.id),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
