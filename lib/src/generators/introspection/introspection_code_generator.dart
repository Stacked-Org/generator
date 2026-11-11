import 'package:stacked_generator/src/generators/introspection/introspection_models.dart';

/// Turns an [IntrospectionScanResult] into the source of
/// `lib/stacked.introspection.dart`.
class IntrospectionCodeGenerator {
  IntrospectionCodeGenerator(this.result);

  final IntrospectionScanResult result;

  static const _introspectionImport =
      'package:stacked_shared/stacked_introspection.dart';

  String generate() {
    final viewModels = [...result.viewModels]
      ..sort((a, b) {
        final byName = a.className.compareTo(b.className);
        return byName != 0 ? byName : a.importUri.compareTo(b.importUri);
      });

    final functionNames = _functionNames(viewModels);
    final buffer = StringBuffer()
      ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND')
      ..writeln('// dart format width=80')
      ..writeln()
      ..writeln(
        '// **************************************************************************',
      )
      ..writeln('// StackedIntrospectionGenerator')
      ..writeln(
        '// **************************************************************************',
      )
      ..writeln()
      ..writeln(
        '// ignore_for_file: type=lint, depend_on_referenced_packages, implementation_imports, unused_import',
      )
      ..writeln()
      ..writeln("import '$_introspectionImport';");

    final imports = result.importAliases.entries.toList()
      ..sort((a, b) => _compareAliases(a.value, b.value));
    for (final entry in imports) {
      buffer.writeln("import ${_q(entry.key)} as ${entry.value};");
    }
    buffer.writeln();

    buffer
      ..writeln('/// Registers introspection for every ViewModel in this app.')
      ..writeln('void setupIntrospection() {');
    if (viewModels.isEmpty) {
      buffer.writeln('  StackedIntrospector.instance.registerAll([]);');
    } else {
      buffer.writeln('  StackedIntrospector.instance.registerAll([');
      for (final vm in viewModels) {
        buffer
          ..writeln('    IntrospectionEntry<${_typeRef(vm)}>(')
          ..writeln('      kind: NodeKind.${vm.kind},')
          ..writeln('      describe: ${functionNames[vm]},')
          ..writeln('    ),');
      }
      buffer.writeln('  ]);');
    }
    buffer.writeln('}');

    for (final vm in viewModels) {
      buffer
        ..writeln()
        ..write(_describer(vm, functionNames[vm]!));
    }

    if (result.skipped.isNotEmpty) {
      buffer.writeln();
      for (final reason in result.skipped) {
        buffer.writeln('// Skipped ${_comment(reason)}');
      }
    }

    return buffer.toString();
  }

  String _typeRef(ViewModelInfo vm) {
    final alias = result.importAliases[vm.importUri];
    return alias == null ? vm.className : '$alias.${vm.className}';
  }

  /// `_describeX`, or `_describeX_i2` when two ViewModels share a class name.
  Map<ViewModelInfo, String> _functionNames(List<ViewModelInfo> viewModels) {
    final counts = <String, int>{};
    for (final vm in viewModels) {
      counts[vm.className] = (counts[vm.className] ?? 0) + 1;
    }
    final names = <ViewModelInfo, String>{};
    final used = <String>{};
    for (final vm in viewModels) {
      var name = '_describe${vm.className}';
      if (counts[vm.className]! > 1) {
        name = '$name${result.importAliases[vm.importUri] ?? '_x'}';
      }
      while (!used.add(name)) {
        name = '${name}_';
      }
      names[vm] = name;
    }
    return names;
  }

  String _describer(ViewModelInfo vm, String functionName) {
    final b = StringBuffer()
      ..writeln('StackedNode $functionName(${_typeRef(vm)} vm) => StackedNode(')
      ..writeln('      name: ${_q(vm.className)},')
      ..writeln('      kind: NodeKind.${vm.kind},');

    if (vm.state.isEmpty) {
      b.writeln('      state: {},');
    } else {
      b.writeln('      state: {');
      for (final s in vm.state) {
        b.writeln(
          '        ${_q(s.name)}: StackedJson.read(() => ${s.readExpression}),',
        );
      }
      b.writeln('      },');
    }

    if (vm.actions.isEmpty) {
      b.writeln('      actions: [],');
    } else {
      b.writeln('      actions: [');
      for (final a in vm.actions) {
        b.writeln('        ${_action(a)},');
      }
      b.writeln('      ],');
    }
    b.writeln('    );');
    return b.toString();
  }

  String _action(ActionMember a) {
    final parts = <String>['name: ${_q(a.name)}'];
    if (a.params.isNotEmpty) {
      parts.add('params: const [${a.params.map(_param).join(', ')}]');
    }

    final reason = _unsupportedReason(a);
    if (reason != null) {
      parts.add('unsupported: ${_q(reason)}');
    } else if (a.customInvoke != null) {
      parts.add('invoke: (i) { ${a.customInvoke} }');
    } else {
      final positional = a.params.where((p) => !p.isNamed);
      final named = a.params.where((p) => p.isNamed);
      final args = [
        ...positional.map((p) => p.readExpression!),
        ...named.map((p) => '${p.name}: ${p.readExpression!}'),
      ].join(', ');
      final call = 'vm.${a.name}($args)';
      parts.add(
        a.returnsVoid ? 'invoke: (i) { $call; }' : 'invoke: (i) => $call',
      );
    }
    return 'ActionSpec(${parts.join(', ')})';
  }

  String? _unsupportedReason(ActionMember a) {
    if (a.unsupportedReason != null) return a.unsupportedReason;
    if (a.customInvoke != null) return null;
    for (final p in a.params) {
      if (p.unsupportedReason != null) return p.unsupportedReason;
      if (p.readExpression == null) {
        return "Parameter ${p.name} can't be built from JSON.";
      }
    }
    return null;
  }

  String _param(ParamInfo p) {
    final parts = <String>['name: ${_q(p.name)}', 'type: ${_q(p.jsonType)}'];
    if (!p.isRequired || p.isNullable) parts.add('required: false');
    final values = p.enumValues;
    if (values != null && p.jsonType == 'enum') {
      parts.add('enumValues: const [${values.map(_q).join(', ')}]');
    }
    return 'ActionParam(${parts.join(', ')})';
  }

  /// _f before _i, then by number.
  int _compareAliases(String a, String b) {
    if (a.length != b.length) return a.length.compareTo(b.length);
    return a.compareTo(b);
  }

  /// A valid single-quoted Dart string literal.
  String _q(String value) {
    final escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll(r'$', r'\$')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r');
    return "'$escaped'";
  }

  /// Makes text safe to put after `//`.
  String _comment(String value) => value.replaceAll(RegExp(r'[\r\n]+'), ' ');
}
