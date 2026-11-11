import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:glob/glob.dart';
import 'package:stacked_generator/src/generators/introspection/introspection_code_generator.dart';
import 'package:stacked_generator/src/generators/introspection/introspection_models.dart';
import 'package:stacked_generator/src/generators/introspection/view_model_scanner.dart';

/// Writes `lib/stacked.introspection.dart`, which tells agents and journey
/// tests what every ViewModel of the app exposes.
///
/// This builder must never fail a user's build: when something can't be
/// analyzed it is skipped, and the file is always written.
class StackedIntrospectionBuilder implements Builder {
  StackedIntrospectionBuilder({this.stackedLibraryPrefix = 'package:stacked/'});

  /// Library URI prefix of the package that declares the ViewModel base
  /// classes. Tests override this.
  final String stackedLibraryPrefix;

  @override
  final buildExtensions = const {
    r'$lib$': ['stacked.introspection.dart'],
  };

  static const _generatedSuffixes = [
    '.g.dart',
    '.freezed.dart',
    '.form.dart',
    '.router.dart',
    '.locator.dart',
    '.logger.dart',
    '.dialogs.dart',
    '.bottomsheets.dart',
    '.mocks.dart',
    '.config.dart',
  ];

  @override
  Future<void> build(BuildStep buildStep) async {
    final package = buildStep.inputId.package;
    var result = const IntrospectionScanResult();
    try {
      result = await _scan(buildStep);
    } catch (e) {
      log.warning('Stacked introspection could not scan the app: $e');
      result = IntrospectionScanResult(skipped: ['(app): $e']);
    }

    String source;
    try {
      source = IntrospectionCodeGenerator(result).generate();
    } catch (e) {
      log.warning('Stacked introspection could not generate code: $e');
      source = IntrospectionCodeGenerator(
        const IntrospectionScanResult(),
      ).generate();
    }

    await buildStep.writeAsString(
      AssetId(package, 'lib/stacked.introspection.dart'),
      _format(source),
    );
  }

  Future<IntrospectionScanResult> _scan(BuildStep buildStep) async {
    final libraries = <LibraryElement>[];
    final formLibraries = <String>{};

    final ids = <AssetId>[];
    await for (final id in buildStep.findAssets(Glob('lib/**.dart'))) {
      ids.add(id);
    }
    ids.sort((a, b) => a.path.compareTo(b.path));

    for (final id in ids) {
      if (_isGeneratedFile(id.path)) continue;
      try {
        final formId = AssetId(
          id.package,
          '${id.path.substring(0, id.path.length - 5)}.form.dart',
        );
        if (await buildStep.canRead(formId)) {
          formLibraries.add(formId.uri.toString());
        }
        if (!await buildStep.resolver.isLibrary(id)) continue;
        libraries.add(await buildStep.resolver.libraryFor(id));
      } catch (e) {
        log.fine('Stacked introspection skipped ${id.path}: $e');
      }
    }

    return ViewModelScanner(
      stackedLibraryPrefix: stackedLibraryPrefix,
      availableFormLibraries: formLibraries,
    ).scan(libraries);
  }

  bool _isGeneratedFile(String path) {
    if (path == 'lib/stacked.introspection.dart') return true;
    return _generatedSuffixes.any(path.endsWith);
  }

  String _format(String source) {
    try {
      return DartFormatter(
        languageVersion: DartFormatter.latestShortStyleLanguageVersion,
      ).format(source);
    } catch (_) {
      return source;
    }
  }
}
