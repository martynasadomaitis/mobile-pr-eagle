import 'package:pr_eagle/git_providers/site_api.dart';

/// A GraphQL document with one operation, read only as far as a test needs it.
class GraphQlDocument {
  GraphQlDocument.parse(String source)
    : _tokens = [for (final match in _token.allMatches(source)) match[0]!] {
    _next(); // query or mutation
    name = _next();
    _skipArguments();
    _fields = _selection();
  }

  static final _token = RegExp(r'\.\.\.|\w+|"[^"]*"|[^\s,]');
  final List<String> _tokens;
  int _at = 0;

  late final String name;
  late final List<_Field> _fields;

  String get _peek => _tokens[_at];
  String _next() => _tokens[_at++];

  void _skipArguments() {
    if (_peek != '(') return;
    var depth = 0;
    do {
      final token = _next();
      if (token == '(') depth++;
      if (token == ')') depth--;
    } while (depth > 0);
  }

  List<_Field> _selection() {
    _next(); // {
    final fields = <_Field>[];
    while (_peek != '}') {
      final name = _next();
      if (name == '...') {
        _next(); // on
        fields.add(_Field(onType: _next(), fields: _selection()));
        continue;
      }
      _skipArguments();
      fields.add(
        _Field(name: name, fields: _peek == '{' ? _selection() : null),
      );
    }
    _next();
    return fields;
  }

  /// Only what was asked for, as a real server does. Fails when [data] lacks
  /// some of it, because the answer would then not be like a real one.
  Json select(Json data) => _select(data, _fields)! as Json;

  static Object? _select(Object? value, List<_Field> fields) {
    if (value == null) return null;
    if (value is List) return [for (final each in value) _select(each, fields)];
    final json = value as Json;
    final selected = <String, dynamic>{};
    for (final _Field(:name, :onType, fields: inner) in fields) {
      if (name == null) {
        if (json['__typename'] == onType) {
          selected.addAll(_select(json, inner!)! as Json);
        }
        continue;
      }
      if (!json.containsKey(name)) {
        throw StateError('No $name in ${json.keys}');
      }
      selected[name] = inner == null ? json[name] : _select(json[name], inner);
    }
    return selected;
  }
}

/// A field, or what is asked for only [onType].
class _Field {
  const _Field({this.name, this.onType, this.fields});

  final String? name;
  final String? onType;
  final List<_Field>? fields;
}
