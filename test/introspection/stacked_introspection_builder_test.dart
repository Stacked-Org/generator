import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:build/build.dart' show AssetId;
import 'package:build_test/build_test.dart';
import 'package:stacked_generator/src/generators/introspection/stacked_introspection_builder.dart';
import 'package:test/test.dart';

const _fakeStacked = '''
class ChangeNotifier {}
class BaseViewModel extends ChangeNotifier {
  bool get isBusy => false;
  bool get hasError => false;
  dynamic get modelError => null;
  void dispose() {}
  void rebuildUi() {}
}
mixin IndexTrackingStateHelper on ChangeNotifier {
  int get currentIndex => 0;
  void setIndex(int value) {}
}
mixin FormStateHelper on ChangeNotifier {
  Map<String, dynamic> get formValueMap => {};
  Map<String, String?> get fieldsValidationMessages => {};
}
class StackedView<T> {}
''';

const _app = '''
import 'package:stacked_shared/stacked_shared.dart';
import 'home_view.dart';
import 'info_dialog.dart';

@StackedApp(
  routes: [MaterialRoute(page: HomeView)],
  dialogs: [StackedDialog(classType: InfoDialog)],
)
class App {}
''';

const _homeView = '''
import 'package:stacked_shared/stacked_shared.dart';
import 'fake_stacked.dart';

enum Mode { light, dark }

class Profile {
  Profile.fromJson(Map<String, dynamic> json);
}

class HomeView extends StackedView<HomeViewModel> {}

class HomeViewModel extends BaseViewModel {
  String get label => '';
  int _private = 0;
  @Hidden()
  String get secret => '';
  Future<void> get pending async {}
  void increment() {}
  Future<void> load(String id, {int page = 1}) async {}
  int compute() => 1;
  void setMode(Mode mode) {}
  void save(Profile profile, {List<String>? tags}) {}
  void paint({Mode mode = Mode.dark}) {}
  void pick(Stream<int> stream) {}
  void _hidden() {}
}
''';

const _infoDialog = '''
import 'fake_stacked.dart';

class InfoDialog extends StackedView<InfoDialogModel> {}

class InfoDialogModel extends BaseViewModel {
  void close() {}
}
''';

const _tabs = '''
import 'fake_stacked.dart';

class TabsViewModel extends BaseViewModel with IndexTrackingStateHelper {}
''';

const _formView = '''
import 'package:stacked_shared/stacked_shared.dart';
import 'fake_stacked.dart';

@FormView(fields: [FormTextField(name: 'email'), FormTextField(name: 'user_name')])
class LoginView extends StackedView<LoginViewModel> {}

class LoginViewModel extends BaseViewModel with FormStateHelper {}
''';

const _formStub = '''
import 'fake_stacked.dart';

extension ValueProperties on FormStateHelper {
  set emailValue(String? value) {}
  set userNameValue(String? value) {}
}
''';

const _sources = {
  'a|lib/fake_stacked.dart': _fakeStacked,
  'a|lib/app.dart': _app,
  'a|lib/home_view.dart': _homeView,
  'a|lib/info_dialog.dart': _infoDialog,
  'a|lib/tabs.dart': _tabs,
};

Future<String> _run(
  Map<String, String> sources, {
  StackedIntrospectionBuilder? builder,
}) async {
  // Makes stacked_shared (and the SDK) resolvable next to the in-memory
  // package `a`.
  final readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();
  final result = await testBuilder(
    builder ??
        StackedIntrospectionBuilder(
          stackedLibraryPrefix: 'package:a/fake_stacked.dart',
        ),
    sources,
    rootPackage: 'a',
    readerWriter: readerWriter,
    flattenOutput: true,
  );
  expect(result.succeeded, isTrue, reason: '${result.errors}');
  return result.readerWriter.testing.readString(
    AssetId('a', 'lib/stacked.introspection.dart'),
  );
}

void _expectParses(String source) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  expect(result.errors, isEmpty);
}

/// The text of the `_describeX` function, up to the next top-level function.
String _describer(String source, String name) {
  final start = source.indexOf('StackedNode _describe$name(');
  expect(start, greaterThanOrEqualTo(0), reason: 'no describer for $name');
  final next = source.indexOf('\nStackedNode _describe', start + 1);
  // The formatter's line breaks aren't contractual.
  return source
      .substring(start, next == -1 ? source.length : next)
      .replaceAll(RegExp(r'\s+'), ' ');
}

void main() {
  group('StackedIntrospectionBuilder -', () {
    late String output;

    setUpAll(() async {
      output = await _run(_sources);
    });

    test('output parses without errors', () {
      _expectParses(output);
    });

    test('has the generated header and registers every ViewModel', () {
      expect(output, startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND'));
      expect(output, contains('void setupIntrospection()'));
      expect(output, contains('StackedIntrospector.instance.registerAll(['));
      expect(output, contains('IntrospectionEntry<_i'));
    });

    test('route, dialog and widget kinds', () {
      expect(
        _describer(output, 'HomeViewModel'),
        contains('kind: NodeKind.route'),
      );
      expect(
        _describer(output, 'InfoDialogModel'),
        contains('kind: NodeKind.dialog'),
      );
      expect(
        _describer(output, 'TabsViewModel'),
        contains('kind: NodeKind.widget'),
      );
    });

    test('HomeViewModel state', () {
      final home = _describer(output, 'HomeViewModel');
      expect(home, contains("'label': StackedJson.read(() => vm.label)"));
      expect(home, contains("'isBusy'"));
      expect(home, contains("'hasError'"));
      expect(home, contains("'modelError'"));
      expect(home, isNot(contains("'secret'")));
      expect(home, isNot(contains('_private')));
      expect(home, isNot(contains("'pending'")));
    });

    test('HomeViewModel actions', () {
      final home = _describer(output, 'HomeViewModel');
      expect(home, contains("name: 'increment'"));
      expect(home, contains('vm.increment();'));
      expect(home, contains("name: 'load'"));
      expect(home, contains("ActionParam(name: 'id', type: 'string')"));
      expect(
        home,
        contains("ActionParam(name: 'page', type: 'int', required: false)"),
      );
      expect(home, contains("page: i.containsKey('page') ?"));
      expect(home, isNot(contains("name: 'compute'")));
      expect(home, isNot(contains('_hidden')));
      expect(home, isNot(contains("name: 'dispose'")));
      expect(home, isNot(contains("name: 'rebuildUi'")));
    });

    test('enum, object and list parameters', () {
      final home = _describer(output, 'HomeViewModel');
      expect(home, contains("enumValues: const ['light', 'dark']"));
      expect(home, contains("ActionInput.enumValue(i, 'mode', _i"));
      expect(home, contains(".fromJson(ActionInput.map(i, 'profile'))"));
      expect(home, contains("ActionInput.listOrNull(i, 'tags'"));
    });

    test('a default value that cannot be reproduced is unsupported', () {
      final home = _describer(output, 'HomeViewModel');
      expect(
        home,
        contains(
          r"unsupported: 'Parameter mode has a default value the "
          r"generator can\'t reproduce.'",
        ),
      );
    });

    test('a parameter that cannot be built is unsupported', () {
      final home = _describer(output, 'HomeViewModel');
      expect(
        home,
        contains(
          r"unsupported: 'Parameter stream has type Stream<int>, which can\'t be built from JSON.'",
        ),
      );
    });

    test('TabsViewModel has currentIndex and setIndex', () {
      final tabs = _describer(output, 'TabsViewModel');
      expect(tabs, contains("'currentIndex'"));
      expect(tabs, contains("name: 'setIndex'"));
      expect(tabs, contains("ActionInput.integer(i, 'value')"));
    });

    test('sample output', () {
      // ignore: avoid_print
      print(output);
    });
  });

  test('collects members from user base classes and mixins', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/inherit.dart': '''
import 'package:meta/meta.dart';
import 'fake_stacked.dart';

mixin Greeter {
  String get greeting => 'hi';
  void greet() {}
}

abstract class BaseScreenModel extends BaseViewModel {
  String get title => 'base';
  int get count => 0;
  void refresh() {}
  @protected
  void internal() {}
}

class ScreenModel extends BaseScreenModel with Greeter {
  @override
  String get title => 'child';
  @override
  bool get isBusy => true;
  void submit() {}
  void dispose() {}
}
''',
    });
    _expectParses(output);
    final screen = _describer(output, 'ScreenModel');
    expect(screen, contains("'title': StackedJson.read(() => vm.title)"));
    expect(RegExp("'title'").allMatches(screen), hasLength(1));
    expect(screen, contains("'count'"));
    expect(screen, contains("'greeting'"));
    // isBusy is built in, and appears once.
    expect(RegExp("'isBusy'").allMatches(screen), hasLength(1));
    expect(screen, contains("name: 'submit'"));
    expect(screen, contains("name: 'refresh'"));
    expect(screen, contains("name: 'greet'"));
    expect(screen, isNot(contains("name: 'internal'")));
    expect(screen, isNot(contains("name: 'dispose'")));
    // An abstract base is not a ViewModel of its own.
    expect(output, isNot(contains('_describeBaseScreenModel')));
  });

  test('writes an empty registration when no ViewModel exists', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/nothing.dart': 'class Nothing {}',
    });
    _expectParses(output);
    expect(output, contains('registerAll([])'));
  });

  test('generated files are not scanned', () async {
    final output = await _run({
      ..._sources,
      'a|lib/skipped.g.dart': '''
import 'fake_stacked.dart';
class GeneratedViewModel extends BaseViewModel {}
''',
    });
    expect(output, isNot(contains('GeneratedViewModel')));
  });

  test('loggers are not state', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/logged.dart': '''
import 'fake_stacked.dart';
class Logger {}
class LoggedViewModel extends BaseViewModel {
  final log = Logger();
  Logger get otherLog => log;
  String get label => '';
}
''',
    });
    final logged = _describer(output, 'LoggedViewModel');
    expect(logged, contains("'label'"));
    expect(logged, isNot(contains("'log'")));
    expect(logged, isNot(contains("'otherLog'")));
  });

  test('skips generic and private ViewModels with a comment', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/odd.dart': '''
import 'fake_stacked.dart';
class GenericViewModel<T> extends BaseViewModel {}
class _PrivateViewModel extends BaseViewModel {}
class FineViewModel extends BaseViewModel {}
''',
    });
    _expectParses(output);
    expect(
      output,
      contains('// Skipped GenericViewModel: generic ViewModels are not'),
    );
    expect(output, contains('// Skipped _PrivateViewModel:'));
    expect(output, contains('_describeFineViewModel'));
    expect(output, isNot(contains('_describeGenericViewModel')));
  });

  test('form setter actions use the form library', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/login_view.dart': _formView,
      'a|lib/login_view.form.dart': _formStub,
    });
    _expectParses(output);
    final login = _describer(output, 'LoginViewModel');
    expect(login, contains("name: 'setEmail'"));
    expect(login, contains("name: 'setUserName'"));
    expect(login, contains('.ValueProperties(vm).emailValue ='));
    expect(login, contains('.ValueProperties(vm).userNameValue ='));
    expect(login, contains("'formValueMap'"));
    expect(output, contains("login_view.form.dart' as _f1"));
  });

  test('dropdown and date fields get actions', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/profile_view.dart': '''
import 'package:stacked_shared/stacked_shared.dart';
import 'fake_stacked.dart';

@FormView(fields: [
  FormTextField(name: 'name'),
  FormDropdownField(name: 'food', items: []),
  FormDateField(name: 'birth_date'),
])
class ProfileView extends StackedView<ProfileViewModel> {}

class ProfileViewModel extends BaseViewModel with FormStateHelper {}
''',
      'a|lib/profile_view.form.dart': _formStub,
    });
    _expectParses(output);
    final profile = _describer(output, 'ProfileViewModel');
    expect(profile, contains("name: 'setName'"));
    expect(
      profile,
      contains(".Methods(vm).setFood(ActionInput.string(i, 'value'))"),
    );
    expect(profile, contains("name: 'setBirthDate'"));
    expect(profile, contains('.BirthDateValueKey: ActionInput.dateTime('));
  });

  test(
    'form view built with ViewModelBuilder finds its ViewModel by name',
    () async {
      final output = await _run({
        'a|lib/fake_stacked.dart': _fakeStacked,
        'a|lib/signup_view.dart': '''
import 'package:stacked_shared/stacked_shared.dart';
import 'fake_stacked.dart';

@FormView(fields: [FormTextField(name: 'email')])
class SignupView {}

class SignupViewModel extends BaseViewModel with FormStateHelper {}
''',
        'a|lib/signup_view.form.dart': _formStub,
      });
      _expectParses(output);
      expect(
        _describer(output, 'SignupViewModel'),
        contains("name: 'setEmail'"),
      );
    },
  );

  test('no form actions when the form library does not exist', () async {
    final output = await _run({
      'a|lib/fake_stacked.dart': _fakeStacked,
      'a|lib/login_view.dart': _formView,
    });
    _expectParses(output);
    expect(_describer(output, 'LoginViewModel'), isNot(contains('setEmail')));
  });
}
