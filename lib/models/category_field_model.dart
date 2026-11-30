/// Dynamic field from GET/POST `/get-category-fields` for Create Reel With Us.
class CategoryFieldModel {
  const CategoryFieldModel({
    required this.fieldId,
    required this.fieldType,
    required this.fieldLabel,
    required this.fieldValues,
    required this.groupName,
    this.isRequired = false,
    this.ordering = 0,
  });

  final String fieldId;
  /// e.g. `Text`, `Dropdown`, `Radio`, `Checkbox`, `Textarea` (case-insensitive).
  final String fieldType;
  final String fieldLabel;
  final List<String> fieldValues;
  /// Group header (e.g. `Basic`, `Category`) for rendering the form section title.
  final String groupName;

  /// Whether this field is mandatory. When backend omits the flag, defaults to `false`.
  final bool isRequired;

  /// Backend display order when available.
  final int ordering;

  /// Text-like inputs (Textbox/Text/Number/Email/Phone/etc). Non-list fields render as TextField.
  bool get isText {
    final t = fieldType.trim().toLowerCase().replaceAll(' ', '_');
    return t == 'text' ||
        t == 'textbox' ||
        t == 'text_box' ||
        t == 'number' ||
        t == 'numeric' ||
        t == 'phone' ||
        t == 'mobile' ||
        t == 'email';
  }

  bool get isDropdown => fieldType.trim().toLowerCase() == 'dropdown';

  bool get isRadio {
    final t = fieldType.trim().toLowerCase().replaceAll(' ', '_');
    return t == 'radio' ||
        t == 'radiobutton' ||
        t == 'radio_button' ||
        t == 'radio_button_group';
  }

  bool get isMultiline {
    final t = fieldType.trim().toLowerCase();
    return t == 'textarea' || t == 'multiline' || t == 'long text' || t == 'long_text';
  }

  /// Date input (opens date picker in UI).
  bool get isDate {
    final t = fieldType.trim().toLowerCase().replaceAll(' ', '_');
    return t == 'date' || t == 'date_picker' || t == 'datepicker' || t == 'dob';
  }

  /// Dropdown with options (API `field_type` = Dropdown).
  bool get useDropdown => isDropdown && fieldValues.isNotEmpty;

  /// Radio with options (API `field_type` = Radio + `field_values`).
  bool get useRadio => isRadio && fieldValues.isNotEmpty;

  bool get isCheckbox {
    final t = fieldType.trim().toLowerCase().replaceAll(' ', '_');
    return t == 'checkbox' ||
        t == 'check_box' ||
        t == 'checkboxes' ||
        t == 'multi_select' ||
        t == 'multiselect' ||
        t == 'multi_select_checkbox';
  }

  /// Checkbox group: one row per option in `field_values` (multi-select).
  bool get useCheckbox => isCheckbox && fieldValues.isNotEmpty;

  factory CategoryFieldModel.fromJson(Map<String, dynamic> json) {
    bool parseRequired(dynamic v) {
      if (v == null) return false;
      if (v is bool) return v;
      final s = v.toString().trim().toLowerCase();
      if (s.isEmpty) return false;
      return s == '1' ||
          s == 'true' ||
          s == 'yes' ||
          s == 'y' ||
          s == 'required' ||
          s == 'mandatory';
    }

    // Backend can return:
    // - `field_values`: comma-separated string ("A,B") OR list
    // - `field_values_translated`: list of { label, value_key, ... }
    final rawTranslated = json['field_values_translated'];
    final raw = (rawTranslated is List && rawTranslated.isNotEmpty)
        ? rawTranslated
        : (json['field_values'] ?? json['values'] ?? json['options']);
    final list = <String>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          final label = (e['label'] ?? '').toString().trim();
          final key = (e['value_key'] ?? e['valueKey'] ?? '').toString().trim();
          final v = label.isNotEmpty ? label : key;
          if (v.isNotEmpty) list.add(v);
        } else {
          final s = e?.toString() ?? '';
          final v = s.trim();
          if (v.isNotEmpty) list.add(v);
        }
      }
    } else if (raw != null) {
      // Postman/API often returns comma-separated string: "A, B, C"
      final s = raw.toString();
      for (final part in s.split(',')) {
        final v = part.trim();
        if (v.isNotEmpty) list.add(v);
      }
    }
    return CategoryFieldModel(
      fieldId:
          (json['field_id'] ??
                  json['fieldId'] ??
                  json['category_field_id'] ??
                  json['categoryFieldId'] ??
                  json['id'] ??
                  '')
              .toString(),
      fieldType:
          (json['field_type'] ?? json['fieldType'] ?? json['type'] ?? 'Text')
              .toString(),
      // Backend uses `field_lable` (typo) in some responses.
      fieldLabel:
          (json['field_label'] ??
                  json['field_lable'] ??
                  json['fieldLabel'] ??
                  json['label'] ??
                  json['field_name'] ??
                  json['fieldName'] ??
                  json['name'] ??
                  '')
              .toString(),
      fieldValues: list,
      groupName:
          (json['group'] ??
                  json['field_group'] ??
                  json['fieldGroup'] ??
                  json['group_name'] ??
                  '')
              .toString(),
      isRequired: parseRequired(
        json['is_required'] ??
            json['required'] ??
            json['isRequired'] ??
            json['mandatory'] ??
            json['is_mandatory'],
      ),
      ordering:
          int.tryParse((json['ordering'] ?? json['order'] ?? '').toString()) ??
          0,
    );
  }
}
