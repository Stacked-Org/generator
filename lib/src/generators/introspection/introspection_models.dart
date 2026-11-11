// Plain data describing what the introspection scanner found.
//
// These classes carry no analyzer types so the code generator can be tested
// by building them by hand.

/// A single parameter of an action.
class ParamInfo {
  const ParamInfo({
    required this.name,
    this.isNamed = false,
    this.isRequired = true,
    this.isNullable = false,
    this.defaultValueCode,
    this.jsonType = 'any',
    this.enumValues,
    this.readExpression,
    this.unsupportedReason,
  });

  final String name;

  /// Named vs positional.
  final bool isNamed;

  /// Required named, or required positional.
  final bool isRequired;
  final bool isNullable;
  final String? defaultValueCode;

  /// string, int, double, num, bool, datetime, enum, list, map, object, any.
  final String jsonType;

  /// Constant names, only for enums.
  final List<String>? enumValues;

  /// The Dart expression that produces the argument value from the input map
  /// `i`. It already accounts for nullability and default values. Null means
  /// the parameter is unsupported.
  final String? readExpression;
  final String? unsupportedReason;

  /// Whether the agent has to send this parameter.
  bool get isRequiredInput => isRequired && !isNullable;
}

class ActionMember {
  const ActionMember({
    required this.name,
    this.returnsVoid = false,
    this.params = const [],
    this.unsupportedReason,
    this.customInvoke,
  });

  final String name;

  /// True when the method returns `void`. The invoker then uses a block body.
  final bool returnsVoid;
  final List<ParamInfo> params;
  final String? unsupportedReason;

  /// Full invoke body for form setters and built-ins.
  final String? customInvoke;
}

class StateMember {
  const StateMember({required this.name, required this.readExpression});

  final String name;

  /// For example `vm.counterLabel`.
  final String readExpression;
}

class ViewModelInfo {
  const ViewModelInfo({
    required this.className,
    required this.importUri,
    required this.kind,
    this.state = const [],
    this.actions = const [],
  });

  final String className;

  /// The `package:` URI of the library that declares the class.
  final String importUri;

  /// route, dialog, sheet or widget.
  final String kind;
  final List<StateMember> state;
  final List<ActionMember> actions;
}

class IntrospectionScanResult {
  const IntrospectionScanResult({
    this.viewModels = const [],
    this.skipped = const [],
    this.importAliases = const {},
  });

  final List<ViewModelInfo> viewModels;

  /// Human readable reasons, one per skipped ViewModel.
  final List<String> skipped;

  /// uri -> alias (_i1, _i2 ...). Form libraries use _f1, _f2 ...
  final Map<String, String> importAliases;
}
