import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:recase/recase.dart';
import 'package:source_gen/source_gen.dart';
import 'package:stacked_generator/src/generators/introspection/introspection_models.dart';
import 'package:stacked_shared/stacked_shared.dart';

const _stackedAppChecker = TypeChecker.typeNamed(
  StackedApp,
  inPackage: 'stacked_shared',
);

const _formViewChecker = TypeChecker.typeNamed(
  FormView,
  inPackage: 'stacked_shared',
);

const _formTextFieldChecker = TypeChecker.typeNamed(
  FormTextField,
  inPackage: 'stacked_shared',
);

const _formDropdownFieldChecker = TypeChecker.typeNamed(
  FormDropdownField,
  inPackage: 'stacked_shared',
);

const _formDateFieldChecker = TypeChecker.typeNamed(
  FormDateField,
  inPackage: 'stacked_shared',
);

/// Methods that are lifecycle hooks or plumbing, never actions.
const _ignoredActionNames = {
  'dispose',
  'initialise',
  'onData',
  'onError',
  'onSubscribed',
  'onCancel',
  'onFutureError',
  'transformData',
  'futureToRun',
  'notifyListeners',
  'rebuildUi',
  'toString',
  'noSuchMethod',
};

/// Return types of getters that are not state.
const _ignoredStateTypeNames = {
  'Future',
  'FutureOr',
  'Stream',
  'StreamSubscription',
  'Completer',
  'Timer',
};

/// Annotations that mean "not for use outside the class".
const _ignoredAnnotationNames = {
  'protected',
  'visibleForTesting',
  'internal',
  'deprecated',
  'Deprecated',
};

final _literalDefault = RegExp(
  r'''^(null|true|false|-?\d+(\.\d+)?|'[^']*'|"[^"]*"|const \[\]|const \{\})$''',
);

/// Finds the ViewModels of an app and describes their state and actions.
///
/// Never throws: anything that can't be handled is skipped or marked
/// unsupported.
class ViewModelScanner {
  ViewModelScanner({
    this.stackedLibraryPrefix = 'package:stacked/',
    this.availableFormLibraries = const {},
  });

  /// Library URI prefix of the package that declares `BaseViewModel`,
  /// `StackedView` and the state helpers.
  final String stackedLibraryPrefix;

  /// URIs of `.form.dart` libraries that exist, such as
  /// `package:a/home_view.form.dart`. Form setter actions are only generated
  /// for views whose form library is in this set.
  final Set<String> availableFormLibraries;

  final Map<String, String> _aliases = {};
  var _importCount = 0;
  var _formCount = 0;

  IntrospectionScanResult scan(Iterable<LibraryElement> libraries) {
    _aliases.clear();
    _importCount = 0;
    _formCount = 0;

    final skipped = <String>[];
    final sortedLibraries = libraries.toList()
      ..sort((a, b) => a.uri.toString().compareTo(b.uri.toString()));

    final classes = <ClassElement>[];
    for (final library in sortedLibraries) {
      try {
        classes.addAll(library.classes);
      } catch (e) {
        skipped.add('${library.uri}: could not read classes ($e)');
      }
    }

    final kinds = _readKinds(classes);
    final forms = _readForms(classes);

    final viewModels = <ViewModelInfo>[];
    final candidates = <ClassElement>[];
    for (final c in classes) {
      try {
        if (_isViewModel(c)) candidates.add(c);
      } catch (_) {
        // Not a ViewModel we can reason about.
      }
    }
    candidates.sort((a, b) {
      final byName = (a.name ?? '').compareTo(b.name ?? '');
      return byName != 0
          ? byName
          : a.library.uri.toString().compareTo(b.library.uri.toString());
    });

    for (final c in candidates) {
      final name = c.name ?? '(unnamed)';
      try {
        if (c.isAbstract) continue;
        if (name.startsWith('_')) {
          skipped.add('$name: private ViewModels are not supported');
          continue;
        }
        if (c.typeParameters.isNotEmpty) {
          skipped.add('$name: generic ViewModels are not supported');
          continue;
        }
        final importUri = c.library.uri;
        if (importUri.scheme != 'package') {
          skipped.add('$name: its library $importUri is not importable');
          continue;
        }
        final key = _key(c);
        final info = _describe(
          c,
          kind: kinds[key] ?? 'widget',
          form: forms[key],
        );
        viewModels.add(info);
      } catch (e) {
        skipped.add('$name: $e'.replaceAll(RegExp(r'\s+'), ' '));
      }
    }

    return IntrospectionScanResult(
      viewModels: viewModels,
      skipped: skipped,
      importAliases: Map.of(_aliases),
    );
  }

  // ───────────────────────── identification ─────────────────────────

  String _key(InterfaceElement e) => '${e.library.uri}#${e.name}';

  bool _isStopElement(InterfaceElement e) {
    final uri = e.library.uri.toString();
    return uri.startsWith(stackedLibraryPrefix) ||
        uri.startsWith('package:flutter/') ||
        uri.startsWith('dart:');
  }

  bool _isStackedElement(InterfaceElement e, String name) =>
      e.name == name &&
      e.library.uri.toString().startsWith(stackedLibraryPrefix);

  bool _hasStackedSupertype(ClassElement c, String name) =>
      c.allSupertypes.any((t) => _isStackedElement(t.element, name));

  bool _isViewModel(ClassElement c) => _hasStackedSupertype(c, 'BaseViewModel');

  /// The ViewModel class of a `StackedView<T>`, or null.
  InterfaceElement? _viewModelOf(InterfaceElement view) {
    for (final t in view.allSupertypes) {
      if (_isStackedElement(t.element, 'StackedView') &&
          t.typeArguments.length == 1) {
        final element = t.typeArguments.first.element;
        if (element is InterfaceElement) return element;
      }
    }
    return null;
  }

  /// ViewModel key -> kind, from every `@StackedApp`.
  Map<String, String> _readKinds(List<ClassElement> classes) {
    final kinds = <String, String>{};

    void add(DartType? page, String kind) {
      final element = page?.element;
      if (element is! InterfaceElement) return;
      final vm = _viewModelOf(element);
      if (vm != null) kinds.putIfAbsent(_key(vm), () => kind);
    }

    void addRoutes(ConstantReader? routes) {
      if (routes == null || !routes.isList) return;
      for (final route in routes.listValue) {
        final reader = ConstantReader(route);
        final page = reader.peek('page');
        if (page != null && page.isType) add(page.typeValue, 'route');
        addRoutes(reader.peek('children'));
      }
    }

    void addClassTypes(ConstantReader? entries, String kind) {
      if (entries == null || !entries.isList) return;
      for (final entry in entries.listValue) {
        final classType = ConstantReader(entry).peek('classType');
        if (classType != null && classType.isType) {
          add(classType.typeValue, kind);
        }
      }
    }

    for (final c in classes) {
      try {
        final annotation = _stackedAppChecker.firstAnnotationOf(c);
        if (annotation == null) continue;
        final reader = ConstantReader(annotation);
        addRoutes(reader.peek('routes'));
        addClassTypes(reader.peek('dialogs'), 'dialog');
        addClassTypes(reader.peek('bottomsheets'), 'sheet');
      } catch (_) {
        // A broken annotation just means everything stays a widget.
      }
    }
    return kinds;
  }

  /// ViewModel key -> the text, dropdown and date fields of its `@FormView`.
  Map<String, _FormInfo> _readForms(List<ClassElement> classes) {
    final forms = <String, _FormInfo>{};
    for (final c in classes) {
      try {
        final annotation = _formViewChecker.firstAnnotationOf(c);
        if (annotation == null) continue;
        final vm = _viewModelOf(c) ?? _formViewModelByName(c, classes);
        if (vm == null) continue;
        final viewUri = c.library.uri.toString();
        if (!viewUri.endsWith('.dart')) continue;
        final formUri = '${viewUri.substring(0, viewUri.length - 5)}.form.dart';
        if (!availableFormLibraries.contains(formUri)) continue;

        final fields = ConstantReader(annotation).peek('fields');
        if (fields == null || !fields.isList) continue;
        final names = <_FormField>[];
        for (final field in fields.listValue) {
          final reader = ConstantReader(field);
          final _FormFieldKind kind;
          if (reader.instanceOf(_formTextFieldChecker)) {
            kind = _FormFieldKind.text;
          } else if (reader.instanceOf(_formDropdownFieldChecker)) {
            kind = _FormFieldKind.dropdown;
          } else if (reader.instanceOf(_formDateFieldChecker)) {
            kind = _FormFieldKind.date;
          } else {
            continue;
          }
          final name = reader.peek('name');
          if (name != null && name.isString && name.stringValue.isNotEmpty) {
            names.add(_FormField(name.stringValue, kind));
          }
        }
        if (names.isNotEmpty) {
          forms
              .putIfAbsent(_key(vm), () => _FormInfo(formUri))
              .fields
              .addAll(names);
        }
      } catch (_) {
        // No form actions for this view.
      }
    }
    return forms;
  }

  /// The ViewModel of a form view that builds its own `ViewModelBuilder`
  /// instead of extending `StackedView`: the class named `<View>Model` that
  /// uses `FormStateHelper`.
  InterfaceElement? _formViewModelByName(
    ClassElement view,
    List<ClassElement> classes,
  ) {
    final name = '${view.name}Model';
    for (final c in classes) {
      if (c.name == name && _hasStackedSupertype(c, 'FormStateHelper')) {
        return c;
      }
    }
    return null;
  }

  // ───────────────────────── members ─────────────────────────

  /// The ViewModel class and its user-written superclasses and mixins, nearest
  /// first, stopping at the first class from stacked, flutter or dart.
  List<InterfaceElement> _userChain(ClassElement vm) {
    final chain = <InterfaceElement>[];
    InterfaceElement? current = vm;
    var guard = 0;
    while (current != null && !_isStopElement(current) && guard++ < 64) {
      chain.add(current);
      for (final mixin in current.mixins.reversed) {
        final element = mixin.element;
        if (!_isStopElement(element) && !chain.contains(element)) {
          chain.add(element);
        }
      }
      current = current.supertype?.element;
    }
    return chain;
  }

  /// Names declared by stacked, flutter and dart classes in the hierarchy.
  Set<String> _baseMemberNames(ClassElement vm) {
    final names = <String>{};
    for (final t in vm.allSupertypes) {
      final element = t.element;
      if (!_isStopElement(element)) continue;
      if (element is! ClassElement && element is! MixinElement) continue;
      for (final f in element.fields) {
        _addName(names, f.name);
      }
      for (final g in element.getters) {
        _addName(names, g.name);
      }
      for (final s in element.setters) {
        _addName(names, s.name);
      }
      for (final m in element.methods) {
        _addName(names, m.name);
      }
    }
    return names;
  }

  void _addName(Set<String> names, String? name) {
    if (name == null) return;
    names.add(name.endsWith('=') ? name.substring(0, name.length - 1) : name);
  }

  bool _isExcludedByAnnotation(Element element) {
    for (final annotation in element.metadata.annotations) {
      final target = annotation.element;
      String? name;
      Element? owner;
      if (target is ConstructorElement) {
        name = target.enclosingElement.name;
        owner = target.enclosingElement;
      } else {
        name = target?.name;
        owner = target;
      }
      if (name == null) continue;
      if (name == 'Hidden' &&
          (owner?.library?.uri.toString().startsWith(
                'package:stacked_shared/',
              ) ??
              false)) {
        return true;
      }
      if (_ignoredAnnotationNames.contains(name)) return true;
    }
    return false;
  }

  bool _isStateType(DartType type) {
    if (type is VoidType || type is FunctionType) return false;
    final element = type.element;
    if (element == null) return true;
    if (_ignoredStateTypeNames.contains(element.name) &&
        (element.library?.uri.scheme == 'dart')) {
      return false;
    }
    // Loggers, such as the ones Stacked's getLogger returns, aren't state.
    if (element.name == 'Logger') return false;
    final uri = element.library?.uri.toString() ?? '';
    // dart:ui holds flutter engine types such as Color and Offset.
    if ((uri.startsWith('package:flutter/') || uri.startsWith('dart:ui')) &&
        element is! EnumElement) {
      return false;
    }
    if (element.name == 'BuildContext') return false;
    return true;
  }

  ViewModelInfo _describe(
    ClassElement vm, {
    required String kind,
    _FormInfo? form,
  }) {
    final importUri = vm.library.uri.toString();
    _aliasFor(importUri);

    final chain = _userChain(vm);
    final baseNames = _baseMemberNames(vm);

    // State.
    final state = <StateMember>[];
    final seenGetters = <String>{};
    for (final c in chain) {
      for (final getter in c.getters) {
        final name = getter.name;
        if (name == null || getter.isStatic || !getter.isPublic) continue;
        if (!seenGetters.add(name)) continue;
        if (baseNames.contains(name)) continue;
        if (_isExcludedByAnnotation(getter) ||
            _isExcludedByAnnotation(getter.variable)) {
          continue;
        }
        if (!_isStateType(getter.returnType)) continue;
        state.add(StateMember(name: name, readExpression: 'vm.$name'));
      }
    }
    for (final name in ['isBusy', 'hasError', 'modelError']) {
      state.add(StateMember(name: name, readExpression: 'vm.$name'));
    }
    if (_hasStackedSupertype(vm, 'IndexTrackingStateHelper')) {
      state.add(
        const StateMember(
          name: 'currentIndex',
          readExpression: 'vm.currentIndex',
        ),
      );
    }
    if (_hasStackedSupertype(vm, 'DataStateHelper')) {
      state.add(const StateMember(name: 'data', readExpression: 'vm.data'));
      state.add(
        const StateMember(name: 'dataReady', readExpression: 'vm.dataReady'),
      );
    }
    final isForm = _hasStackedSupertype(vm, 'FormStateHelper');
    if (isForm) {
      state.add(
        const StateMember(
          name: 'formValueMap',
          readExpression: 'vm.formValueMap',
        ),
      );
      state.add(
        const StateMember(
          name: 'fieldsValidationMessages',
          readExpression: 'vm.fieldsValidationMessages',
        ),
      );
    }
    final seenState = <String>{};
    state.removeWhere((s) => !seenState.add(s.name));

    // Actions.
    final actions = <ActionMember>[];
    final seenMethods = <String>{};
    for (final c in chain) {
      for (final method in c.methods) {
        final name = method.name;
        if (name == null || method.isStatic || !method.isPublic) continue;
        if (method.isOperator) continue;
        if (!seenMethods.add(name)) continue;
        if (baseNames.contains(name) || _ignoredActionNames.contains(name)) {
          continue;
        }
        if (_isExcludedByAnnotation(method)) continue;
        if (method.typeParameters.isNotEmpty) continue;
        final returnType = method.returnType;
        final returnsVoid = returnType is VoidType;
        if (!(returnsVoid ||
            returnType is DynamicType ||
            returnType.isDartAsyncFuture ||
            returnType.isDartAsyncFutureOr)) {
          continue;
        }
        actions.add(_action(name, method, returnsVoid));
      }
    }

    if (_hasStackedSupertype(vm, 'IndexTrackingStateHelper') &&
        !actions.any((a) => a.name == 'setIndex')) {
      actions.add(
        const ActionMember(
          name: 'setIndex',
          returnsVoid: true,
          params: [
            ParamInfo(
              name: 'value',
              jsonType: 'int',
              readExpression: "ActionInput.integer(i, 'value')",
            ),
          ],
        ),
      );
    }

    if (isForm && form != null && form.fields.isNotEmpty) {
      final alias = _formAliasFor(form.uri);
      for (final field in form.fields) {
        final recase = ReCase(field.name);
        final name = 'set${recase.pascalCase}';
        if (actions.any((a) => a.name == name)) continue;
        actions.add(switch (field.kind) {
          _FormFieldKind.text => ActionMember(
            name: name,
            returnsVoid: true,
            params: const [
              ParamInfo(
                name: 'value',
                isRequired: false,
                isNullable: true,
                jsonType: 'string',
              ),
            ],
            customInvoke:
                '$alias.ValueProperties(vm).${recase.camelCase}Value = '
                "ActionInput.stringOrNull(i, 'value');",
          ),
          // The form library generates set<Field>(String) for dropdowns.
          _FormFieldKind.dropdown => ActionMember(
            name: name,
            returnsVoid: true,
            params: const [ParamInfo(name: 'value', jsonType: 'string')],
            customInvoke:
                "$alias.Methods(vm).$name(ActionInput.string(i, 'value'));",
          ),
          // Date fields only have select<Field>(context: ...), which opens a
          // picker, so the value is stored the way that method stores it.
          _FormFieldKind.date => ActionMember(
            name: name,
            returnsVoid: true,
            params: const [ParamInfo(name: 'value', jsonType: 'datetime')],
            customInvoke:
                'vm.setData(vm.formValueMap..addAll('
                '{$alias.${recase.pascalCase}ValueKey: '
                "ActionInput.dateTime(i, 'value')}));",
          ),
        });
      }
    }

    return ViewModelInfo(
      className: vm.name!,
      importUri: importUri,
      kind: kind,
      state: state,
      actions: actions,
    );
  }

  // ───────────────────────── parameters ─────────────────────────

  ActionMember _action(String name, MethodElement method, bool returnsVoid) {
    final params = <ParamInfo>[];
    String? unsupported;
    for (final p in method.formalParameters) {
      final info = _param(p);
      params.add(info);
      unsupported ??= info.unsupportedReason;
    }
    return ActionMember(
      name: name,
      returnsVoid: returnsVoid,
      params: params,
      unsupportedReason: unsupported,
    );
  }

  bool _isNullable(DartType type) =>
      type.nullabilitySuffix == NullabilitySuffix.question ||
      type is DynamicType ||
      type is VoidType;

  ParamInfo _param(FormalParameterElement p) {
    final name = p.name ?? '';
    final type = p.type;
    final nullable = _isNullable(type);
    final isRequired = p.isRequiredNamed || p.isRequiredPositional;

    ParamInfo unsupported(String reason, {String jsonType = 'any'}) =>
        ParamInfo(
          name: name,
          isNamed: p.isNamed,
          isRequired: isRequired,
          isNullable: nullable,
          defaultValueCode: p.defaultValueCode,
          jsonType: jsonType,
          unsupportedReason: reason,
        );

    if (name.isEmpty) return unsupported('A parameter has no name.');

    final shape = _shapeOf(type, name);
    if (shape.reason != null) return unsupported(shape.reason!);

    final orNull = nullable || p.isOptional;
    final defaultCode = p.defaultValueCode;
    final String read;
    if (p.isOptional && defaultCode != null) {
      if (!_literalDefault.hasMatch(defaultCode) ||
          defaultCode.contains(r'$')) {
        return unsupported(
          "Parameter $name has a default value the generator can't reproduce.",
          jsonType: shape.jsonType,
        );
      }
      read =
          "i.containsKey('${_dartEscape(name)}') ? "
          '${shape.read(nullable)} : $defaultCode';
    } else {
      read = shape.read(orNull);
    }

    return ParamInfo(
      name: name,
      isNamed: p.isNamed,
      isRequired: isRequired,
      isNullable: nullable,
      defaultValueCode: defaultCode,
      jsonType: shape.jsonType,
      enumValues: shape.enumValues,
      readExpression: read,
    );
  }

  String _dartEscape(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$');

  _Shape _shapeOf(DartType type, String name) {
    final n = _dartEscape(name);
    final display = _displayWithoutNullability(type);
    _Shape unsupported([String? why]) => _Shape.unsupported(
      why ??
          "Parameter $name has type $display, which can't be built from JSON.",
    );

    if (type is DynamicType) {
      return _Shape('any', (orNull) => "ActionInput.any(i, '$n')");
    }
    if (type is! InterfaceType) return unsupported();

    if (type.isDartCoreObject) {
      final nullable = _isNullable(type);
      return _Shape(
        'any',
        (orNull) => nullable || orNull
            ? "ActionInput.any(i, '$n')"
            : "(ActionInput.any(i, '$n') ?? "
                  "(throw const ActionInputException('$n', 'a value', null)))",
      );
    }
    if (type.isDartCoreString) {
      return _Shape('string', _reader('string', 'stringOrNull', n));
    }
    if (type.isDartCoreInt) {
      return _Shape('int', _reader('integer', 'integerOrNull', n));
    }
    if (type.isDartCoreDouble) {
      return _Shape('double', _reader('decimal', 'decimalOrNull', n));
    }
    if (type.isDartCoreNum) {
      return _Shape('num', _reader('number', 'numberOrNull', n));
    }
    if (type.isDartCoreBool) {
      return _Shape('bool', _reader('boolean', 'booleanOrNull', n));
    }
    final element = type.element;
    if (element.name == 'DateTime' && element.library.isDartCore) {
      return _Shape('datetime', _reader('dateTime', 'dateTimeOrNull', n));
    }

    if (element is EnumElement) {
      final ref = _typeReference(element);
      if (ref == null) {
        return unsupported(
          "Parameter $name has type $display, which can't be imported.",
        );
      }
      final values = element.constants
          .map((c) => c.name)
          .whereType<String>()
          .where((c) => c != 'values')
          .toList();
      return _Shape(
        'enum',
        (orNull) => orNull
            ? "ActionInput.enumValueOrNull(i, '$n', $ref.values)"
            : "ActionInput.enumValue(i, '$n', $ref.values)",
        enumValues: values,
      );
    }

    if (type.isDartCoreList && type.typeArguments.length == 1) {
      final item = type.typeArguments.first;
      String? convert;
      if (item.nullabilitySuffix != NullabilitySuffix.question &&
          item is InterfaceType) {
        if (item.isDartCoreString) {
          convert = '(e) => e as String';
        } else if (item.isDartCoreInt) {
          convert = '(e) => (e as num).toInt()';
        } else if (item.isDartCoreDouble) {
          convert = '(e) => (e as num).toDouble()';
        } else if (item.isDartCoreBool) {
          convert = '(e) => e as bool';
        }
      }
      if (convert == null) return unsupported();
      return _Shape(
        'list',
        (orNull) => orNull
            ? "ActionInput.listOrNull(i, '$n', $convert)"
            : "ActionInput.list(i, '$n', $convert)",
      );
    }

    if (type.isDartCoreMap) {
      if (_isStringMap(type)) {
        return _Shape('map', _reader('map', 'mapOrNull', n));
      }
      return unsupported();
    }

    if (element is ClassElement && !element.isDartCoreObject) {
      final fromJson = _fromJsonConstructor(element);
      final ref = fromJson == null ? null : _typeReference(element);
      if (ref != null) {
        return _Shape(
          'object',
          (orNull) => orNull
              ? "ActionInput.mapOrNull(i, '$n') == null ? null : "
                    "$ref.fromJson(ActionInput.map(i, '$n'))"
              : "$ref.fromJson(ActionInput.map(i, '$n'))",
        );
      }
    }
    return unsupported();
  }

  String Function(bool) _reader(String plain, String orNullName, String n) =>
      (orNull) => "ActionInput.${orNull ? orNullName : plain}(i, '$n')";

  /// `Map<String, dynamic>` or `Map<String, Object?>`.
  bool _isStringMap(InterfaceType type) {
    if (type.typeArguments.length != 2) return false;
    final key = type.typeArguments[0];
    final value = type.typeArguments[1];
    final keyIsString =
        key.isDartCoreString &&
        key.nullabilitySuffix != NullabilitySuffix.question;
    final valueOk =
        value is DynamicType ||
        (value.isDartCoreObject &&
            value.nullabilitySuffix == NullabilitySuffix.question);
    return keyIsString && valueOk;
  }

  /// A public `fromJson` constructor taking a string map.
  ConstructorElement? _fromJsonConstructor(ClassElement element) {
    if (element.typeParameters.isNotEmpty) return null;
    if (element.name == null || element.name!.startsWith('_')) return null;
    for (final c in element.constructors) {
      if (c.name != 'fromJson' || !c.isPublic) continue;
      if (element.isAbstract && !c.isFactory) continue;
      final params = c.formalParameters;
      if (params.isEmpty) continue;
      final first = params.first;
      if (!first.isRequiredPositional) continue;
      if (params
          .skip(1)
          .any((p) => p.isRequiredPositional || p.isRequiredNamed)) {
        continue;
      }
      final t = first.type;
      final accepts =
          t is DynamicType ||
          (t is InterfaceType &&
              t.isDartCoreMap &&
              _isStringMap(t) &&
              t.nullabilitySuffix != NullabilitySuffix.question) ||
          (t is InterfaceType &&
              t.isDartCoreObject &&
              t.nullabilitySuffix == NullabilitySuffix.question);
      if (accepts) return c;
    }
    return null;
  }

  String _displayWithoutNullability(DartType type) {
    final text = type.getDisplayString();
    return text.endsWith('?') ? text.substring(0, text.length - 1) : text;
  }

  /// How generated code refers to [element]: bare for dart:core, otherwise
  /// through an import alias. Null when it can't be referenced.
  String? _typeReference(InterfaceElement element) {
    final name = element.name;
    if (name == null || name.startsWith('_')) return null;
    final library = element.library;
    if (library.isDartCore) return name;
    final alias = _aliasFor(library.uri.toString());
    return alias == null ? null : '$alias.$name';
  }

  // ───────────────────────── imports ─────────────────────────

  String? _aliasFor(String uri) {
    if (!uri.startsWith('package:') && !uri.startsWith('dart:')) return null;
    return _aliases.putIfAbsent(uri, () => '_i${++_importCount}');
  }

  String _formAliasFor(String uri) =>
      _aliases.putIfAbsent(uri, () => '_f${++_formCount}');
}

class _Shape {
  _Shape(this.jsonType, this.read, {this.enumValues}) : reason = null;

  _Shape.unsupported(this.reason)
    : jsonType = 'any',
      read = ((_) => ''),
      enumValues = null;

  final String jsonType;
  final String Function(bool orNull) read;
  final List<String>? enumValues;
  final String? reason;
}

class _FormInfo {
  _FormInfo(this.uri);

  /// URI of the `.form.dart` library.
  final String uri;
  final List<_FormField> fields = [];
}

enum _FormFieldKind { text, dropdown, date }

class _FormField {
  const _FormField(this.name, this.kind);

  final String name;
  final _FormFieldKind kind;
}
