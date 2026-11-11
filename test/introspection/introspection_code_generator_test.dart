import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:stacked_generator/src/generators/introspection/introspection_code_generator.dart';
import 'package:stacked_generator/src/generators/introspection/introspection_models.dart';
import 'package:test/test.dart' hide contains;

String _generate(IntrospectionScanResult result) {
  final source = IntrospectionCodeGenerator(result).generate();
  final parsed = parseString(content: source, throwIfDiagnostics: false);
  expect(parsed.errors, isEmpty, reason: source);
  return source;
}

/// Whitespace-insensitive so tests don't depend on layout.
String _flat(String source) => source.replaceAll(RegExp(r'\s+'), '');

/// Like `contains`, but ignoring all whitespace on both sides.
Matcher contains(String expected) => predicate(
  (actual) => _flat(actual as String).contains(_flat(expected)),
  'contains "$expected" ignoring whitespace',
);

const _busyState = [
  StateMember(name: 'isBusy', readExpression: 'vm.isBusy'),
  StateMember(name: 'hasError', readExpression: 'vm.hasError'),
  StateMember(name: 'modelError', readExpression: 'vm.modelError'),
];

ViewModelInfo _vm(
  String name, {
  String uri = 'package:app/home_viewmodel.dart',
  String kind = 'widget',
  List<StateMember> state = _busyState,
  List<ActionMember> actions = const [],
}) => ViewModelInfo(
  className: name,
  importUri: uri,
  kind: kind,
  state: state,
  actions: actions,
);

void main() {
  group('IntrospectionCodeGenerator -', () {
    test('empty input registers nothing', () {
      final source = _generate(const IntrospectionScanResult());
      expect(source, startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND'));
      expect(source, contains('// dart format width=80'));
      expect(source, contains('// StackedIntrospectionGenerator'));
      expect(
        source,
        contains(
          '// ignore_for_file: type=lint, depend_on_referenced_packages, implementation_imports, unused_import',
        ),
      );
      expect(
        source,
        contains("import 'package:stacked_shared/stacked_introspection.dart';"),
      );
      expect(source, contains('void setupIntrospection()'));
      expect(source, contains('StackedIntrospector.instance.registerAll([]);'));
    });

    test('a route ViewModel with state and a void and a Future action', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {'package:app/home_viewmodel.dart': '_i1'},
          viewModels: [
            _vm(
              'HomeViewModel',
              kind: 'route',
              state: const [
                StateMember(
                  name: 'counterLabel',
                  readExpression: 'vm.counterLabel',
                ),
                ..._busyState,
              ],
              actions: const [
                ActionMember(name: 'incrementCounter', returnsVoid: true),
                ActionMember(name: 'load'),
              ],
            ),
          ],
        ),
      );
      final flat = source;
      expect(
        flat,
        contains("import 'package:app/home_viewmodel.dart' as _i1;"),
      );
      expect(flat, contains('IntrospectionEntry<_i1.HomeViewModel>('));
      expect(flat, contains('kind: NodeKind.route,'));
      expect(flat, contains('describe: _describeHomeViewModel,'));
      expect(
        flat,
        contains('StackedNode _describeHomeViewModel(_i1.HomeViewModel vm)'),
      );
      expect(flat, contains("name: 'HomeViewModel'"));
      expect(
        flat,
        contains("'counterLabel': StackedJson.read(() => vm.counterLabel)"),
      );
      expect(
        flat,
        contains("'modelError': StackedJson.read(() => vm.modelError)"),
      );
      expect(
        flat,
        contains(
          "ActionSpec( name: 'incrementCounter', invoke: (i) { vm.incrementCounter(); }",
        ),
      );
      expect(
        flat,
        contains("ActionSpec( name: 'load', invoke: (i) => vm.load() )"),
      );
    });

    test('parameters of every supported jsonType', () {
      final params = <ParamInfo>[
        const ParamInfo(
          name: 'email',
          jsonType: 'string',
          readExpression: "ActionInput.string(i, 'email')",
        ),
        const ParamInfo(
          name: 'age',
          jsonType: 'int',
          readExpression: "ActionInput.integer(i, 'age')",
        ),
        const ParamInfo(
          name: 'ratio',
          jsonType: 'double',
          readExpression: "ActionInput.decimal(i, 'ratio')",
        ),
        const ParamInfo(
          name: 'amount',
          jsonType: 'num',
          readExpression: "ActionInput.number(i, 'amount')",
        ),
        const ParamInfo(
          name: 'remember',
          jsonType: 'bool',
          isRequired: false,
          isNullable: true,
          readExpression: "ActionInput.booleanOrNull(i, 'remember')",
        ),
        const ParamInfo(
          name: 'when',
          jsonType: 'datetime',
          readExpression: "ActionInput.dateTime(i, 'when')",
        ),
        const ParamInfo(
          name: 'mode',
          jsonType: 'enum',
          enumValues: ['light', 'dark'],
          readExpression: "ActionInput.enumValue(i, 'mode', _i2.Mode.values)",
        ),
        const ParamInfo(
          name: 'tags',
          jsonType: 'list',
          readExpression: "ActionInput.list(i, 'tags', (e) => e as String)",
        ),
        const ParamInfo(
          name: 'extra',
          jsonType: 'map',
          readExpression: "ActionInput.map(i, 'extra')",
        ),
        const ParamInfo(
          name: 'profile',
          jsonType: 'object',
          readExpression: "_i2.Profile.fromJson(ActionInput.map(i, 'profile'))",
        ),
        const ParamInfo(
          name: 'anything',
          jsonType: 'any',
          isNullable: true,
          readExpression: "ActionInput.any(i, 'anything')",
        ),
        const ParamInfo(
          name: 'page',
          isNamed: true,
          isRequired: false,
          jsonType: 'int',
          defaultValueCode: '1',
          readExpression:
              "i.containsKey('page') ? ActionInput.integer(i, 'page') : 1",
        ),
      ];
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {
            'package:app/home_viewmodel.dart': '_i1',
            'package:app/models.dart': '_i2',
          },
          viewModels: [
            _vm(
              'HomeViewModel',
              actions: [ActionMember(name: 'everything', params: params)],
            ),
          ],
        ),
      );
      final flat = source;
      for (final type in [
        'string',
        'int',
        'double',
        'num',
        'bool',
        'datetime',
        'enum',
        'list',
        'map',
        'object',
        'any',
      ]) {
        expect(flat, contains("type: '$type'"));
      }
      expect(
        flat,
        contains(
          "ActionParam(name: 'remember', type: 'bool', required: false)",
        ),
      );
      expect(flat, contains("enumValues: const ['light', 'dark']"));
      expect(flat, isNot(contains("type: 'string', enumValues")));
      // Positional reads come first, named reads last.
      expect(
        flat,
        contains(
          "invoke: (i) => vm.everything( ActionInput.string(i, 'email')",
        ),
      );
      expect(
        flat,
        contains(
          "page: i.containsKey('page') ? ActionInput.integer(i, 'page') : 1",
        ),
      );
    });

    test('an unsupported action has no invoke', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {'package:app/home_viewmodel.dart': '_i1'},
          viewModels: [
            _vm(
              'HomeViewModel',
              actions: const [
                ActionMember(
                  name: 'pickFile',
                  params: [
                    ParamInfo(
                      name: 'file',
                      unsupportedReason:
                          "Parameter file has type File, which can't be built from JSON.",
                    ),
                  ],
                  unsupportedReason:
                      "Parameter file has type File, which can't be built from JSON.",
                ),
              ],
            ),
          ],
        ),
      );
      final flat = source;
      expect(
        flat,
        contains(
          r"unsupported: 'Parameter file has type File, which can\'t be built from JSON.'",
        ),
      );
      expect(flat, isNot(contains('vm.pickFile')));
      expect(flat, isNot(contains('invoke:')));
    });

    test(
      'a parameter without a read expression makes the action unsupported',
      () {
        final source = _generate(
          IntrospectionScanResult(
            importAliases: const {'package:app/home_viewmodel.dart': '_i1'},
            viewModels: [
              _vm(
                'HomeViewModel',
                actions: const [
                  ActionMember(
                    name: 'odd',
                    params: [ParamInfo(name: 'x')],
                  ),
                ],
              ),
            ],
          ),
        );
        expect(source, contains("unsupported: 'Parameter x can\\'t be built"));
        expect(source, isNot(contains('vm.odd')));
      },
    );

    test('a form setter action', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {
            'package:app/login_viewmodel.dart': '_i1',
            'package:app/login_view.form.dart': '_f1',
          },
          viewModels: [
            _vm(
              'LoginViewModel',
              uri: 'package:app/login_viewmodel.dart',
              actions: const [
                ActionMember(
                  name: 'setEmail',
                  returnsVoid: true,
                  params: [
                    ParamInfo(
                      name: 'value',
                      jsonType: 'string',
                      isRequired: false,
                      isNullable: true,
                    ),
                  ],
                  customInvoke:
                      "_f1.ValueProperties(vm).emailValue = ActionInput.stringOrNull(i, 'value');",
                ),
              ],
            ),
          ],
        ),
      );
      final flat = source;
      expect(
        flat,
        contains("import 'package:app/login_view.form.dart' as _f1;"),
      );
      expect(
        flat,
        contains(
          "ActionSpec( name: 'setEmail', params: const [ ActionParam(name: 'value', type: 'string', required: false) ], invoke: (i) { _f1.ValueProperties(vm).emailValue = ActionInput.stringOrNull(i, 'value'); }",
        ),
      );
    });

    test('several ViewModels are sorted by name with sorted imports', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {
            'package:app/zebra.dart': '_i2',
            'package:app/form.form.dart': '_f1',
            'package:app/alpha.dart': '_i1',
            'package:app/ten.dart': '_i10',
          },
          viewModels: [
            _vm('ZebraViewModel', uri: 'package:app/zebra.dart'),
            _vm(
              'AlphaViewModel',
              uri: 'package:app/alpha.dart',
              kind: 'dialog',
            ),
          ],
        ),
      );
      final names = RegExp(
        r'StackedNode _describe(\w+)\(',
      ).allMatches(source).map((m) => m.group(1)).toList();
      expect(names, ['AlphaViewModel', 'ZebraViewModel']);
      final registered = RegExp(
        r'IntrospectionEntry<_i\d+\.(\w+)>',
      ).allMatches(source).map((m) => m.group(1)).toList();
      expect(registered, ['AlphaViewModel', 'ZebraViewModel']);

      final aliases = RegExp(
        r"' as (_\w+);",
      ).allMatches(source).map((m) => m.group(1)).toList();
      expect(aliases, ['_f1', '_i1', '_i2', '_i10']);
    });

    test('ViewModels with the same class name get distinct describers', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {
            'package:app/a.dart': '_i1',
            'package:app/b.dart': '_i2',
          },
          viewModels: [
            _vm('SameViewModel', uri: 'package:app/a.dart'),
            _vm('SameViewModel', uri: 'package:app/b.dart'),
          ],
        ),
      );
      expect(source, contains('_describeSameViewModel_i1'));
      expect(source, contains('_describeSameViewModel_i2'));
    });

    test('names and reasons are escaped into valid strings', () {
      final source = _generate(
        IntrospectionScanResult(
          importAliases: const {'package:app/home_viewmodel.dart': '_i1'},
          viewModels: [
            _vm(
              'HomeViewModel',
              state: const [
                StateMember(name: r'we$ird', readExpression: 'vm.weird'),
              ],
              actions: const [
                ActionMember(
                  name: 'odd',
                  unsupportedReason: "it's \$bad \\ and\nmultiline",
                ),
              ],
            ),
          ],
        ),
      );
      expect(source, contains(r"'we\$ird'"));
      expect(source, contains(r"it\'s \$bad \\ and\nmultiline"));
    });

    test('skipped ViewModels are listed as comments', () {
      final source = _generate(
        const IntrospectionScanResult(
          skipped: [
            'Box: generic ViewModels are not supported',
            'Multi\nline: boom',
          ],
        ),
      );
      expect(
        source,
        contains('// Skipped Box: generic ViewModels are not supported'),
      );
      expect(source, contains('// Skipped Multi line: boom'));
    });
  });
}
