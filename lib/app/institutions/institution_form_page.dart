import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:monekin/app/categories/form/icon_and_color_selector.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/app/layout/page_framework.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/extensions/color.extensions.dart';
import 'package:monekin/core/extensions/lists.extensions.dart';
import 'package:monekin/core/models/supported-icon/icon_displayer.dart';
import 'package:monekin/core/models/supported-icon/supported_icon.dart';
import 'package:monekin/core/presentation/helpers/snackbar.dart';
import 'package:monekin/core/presentation/styles/button_styles.dart';
import 'package:monekin/core/presentation/theme.dart';
import 'package:monekin/core/presentation/widgets/color_picker/color_picker.dart';
import 'package:monekin/core/presentation/widgets/confirm_dialog.dart';
import 'package:monekin/core/presentation/widgets/icon_selector_modal.dart';
import 'package:monekin/core/presentation/widgets/persistent_footer_button.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/core/services/supported_icon/supported_icon_service.dart';
import 'package:monekin/core/utils/constants.dart';
import 'package:monekin/core/utils/text_field_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

class InstitutionFormPage extends StatefulWidget {
  const InstitutionFormPage({super.key, this.institution});

  /// The institution to edit. A new one is created when null.
  final FinancialInstitutionInDB? institution;

  @override
  State<InstitutionFormPage> createState() => _InstitutionFormPageState();
}

class _InstitutionFormPageState extends State<InstitutionFormPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();

  late SupportedIcon _icon;
  late Color _color;

  bool get _isEditMode => widget.institution != null;

  @override
  void initState() {
    super.initState();

    final institution = widget.institution;

    _nameController.text = institution?.name ?? '';
    _icon = SupportedIconService.instance.getIconByID(
      institution?.iconId ?? defaultInstitutionIconId,
    );
    _color = ColorHex.get(
      institution?.color ?? defaultColorPickerOptions.randomItem(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final t = Translations.of(context);
    final service = FinancialInstitutionService.instance;
    final name = _nameController.text.trim();

    if (await service.nameExists(name, exceptId: widget.institution?.id)) {
      MonekinSnackbar.error(SnackbarParams(t.institutions.already_exists));
      return;
    }

    try {
      if (_isEditMode) {
        await service.updateInstitution(
          widget.institution!.copyWith(
            name: name,
            iconId: _icon.id,
            color: Value(_color.toHex()),
          ),
        );
      } else {
        await service.insertInstitution(
          name: name,
          iconId: _icon.id,
          color: _color.toHex(),
        );
      }
    } catch (error) {
      MonekinSnackbar.error(SnackbarParams.fromError(error));
      return;
    }

    if (!mounted) return;

    RouteUtils.popRoute();
    MonekinSnackbar.success(
      SnackbarParams(
        _isEditMode
            ? t.institutions.edit_success
            : t.institutions.create_success,
      ),
    );
  }

  Future<void> _delete() async {
    final t = Translations.of(context);

    final isConfirmed = await confirmDialog(
      context,
      dialogTitle: t.institutions.delete_warning_header,
      contentParagraphs: [Text(t.institutions.delete_warning_message)],
      confirmationText: t.ui_actions.continue_text,
      showCancelButton: true,
      icon: Icons.delete,
    );

    if (isConfirmed != true) return;

    try {
      await FinancialInstitutionService.instance.deleteInstitution(
        widget.institution!.id,
      );
    } catch (error) {
      MonekinSnackbar.error(SnackbarParams.fromError(error));
      return;
    }

    // Close the form and the rates page of the institution that no longer exists.
    RouteUtils.popRoute();
    RouteUtils.popRoute();
    MonekinSnackbar.success(SnackbarParams(t.institutions.delete_success));
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final isDark = isAppInDarkBrightness(context);

    return PageFramework(
      title: _isEditMode ? t.institutions.edit : t.institutions.add,
      appBarActions: [
        if (_isEditMode)
          IconButton(onPressed: _delete, icon: const Icon(Icons.delete)),
      ],
      persistentFooterButtons: [
        PersistentFooterButton(
          child: FilledButton.icon(
            style: getMediumButtonStyle(context),
            onPressed: () {
              if (_formKey.currentState!.validate()) _submit();
            },
            icon: const Icon(Icons.check),
            label: Text(t.ui_actions.save_changes),
          ),
        ),
      ],
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              TextFormField(
                controller: _nameController,
                maxLength: maxLabelLenghtForDisplayNames,
                decoration: InputDecoration(
                  labelText: '${t.institutions.form.name} *',
                  hintText: t.institutions.form.name_hint,
                ),
                validator: (value) => fieldValidator(value, isRequired: true),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                textInputAction: TextInputAction.done,
              ),
              IconAndColorSelector(
                iconSelectorModalSubtitle: t.institutions.form.select_icon,
                iconDisplayer: IconDisplayer(
                  supportedIcon: _icon,
                  size: 36,
                  isOutline: true,
                  outlineWidth: 1.5,
                  onTap: () => showIconSelectorModal(
                    context,
                    IconSelectorModal(
                      preselectedIconID: _icon.id,
                      subtitle: t.institutions.form.select_icon,
                      onIconSelected: (icon) => setState(() => _icon = icon),
                    ),
                  ),
                  mainColor: _color.lighten(
                    isDark ? IconDisplayer.darkLightenFactor : 0,
                  ),
                  secondaryColor: _color.lighten(
                    isDark ? 0 : IconDisplayer.darkLightenFactor,
                  ),
                  displayMode: IconDisplayMode.polygon,
                ),
                onDataChange: (data) => setState(() {
                  _icon = data.icon;
                  _color = data.color;
                }),
                data: (color: _color, icon: _icon),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
