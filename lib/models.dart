// Same JSON as the Android app, so recipes sync between the two through Google Drive.

class Photo {
  final String u; // local file name (uuid)
  final String? d; // Google Drive file id once uploaded
  final String n; // note / caption
  const Photo(this.u, {this.d, this.n = ''});

  Photo copyWith({String? d, String? n}) => Photo(u, d: d ?? this.d, n: n ?? this.n);

  Map<String, dynamic> toJson() => {'u': u, 'd': d, 'n': n};

  static Photo? fromJson(dynamic o) {
    if (o is! Map) return null;
    final u = (o['u'] ?? '').toString();
    if (u.isEmpty) return null;
    final d = o['d'];
    return Photo(u, d: (d == null || d.toString().isEmpty) ? null : d.toString(), n: (o['n'] ?? '').toString());
  }
}

class Ingredient {
  final String amount;
  final String name;
  const Ingredient([this.amount = '', this.name = '']);

  Map<String, dynamic> toJson() => {'amount': amount, 'name': name};
}

class StepItem {
  final String text;
  final int timerSec;
  final Photo? photo;
  const StepItem(this.text, {this.timerSec = 0, this.photo});

  StepItem copyWith({String? text, int? timerSec, Photo? photo, bool clearPhoto = false}) =>
      StepItem(text ?? this.text, timerSec: timerSec ?? this.timerSec, photo: clearPhoto ? null : (photo ?? this.photo));

  Map<String, dynamic> toJson() => {'text': text, 'timerSec': timerSec, 'photo': photo?.toJson()};
}

class Recipe {
  final String id;
  final String title;
  final String description;
  final String servings;
  final int prepMin;
  final int cookMin;
  final List<String> tags;
  final Photo? cover;
  final List<Ingredient> ingredients;
  final List<StepItem> steps;
  final bool shared;
  final int updated;
  final String? driveId;
  final int remoteMod;

  const Recipe({
    required this.id,
    this.title = '',
    this.description = '',
    this.servings = '',
    this.prepMin = 0,
    this.cookMin = 0,
    this.tags = const [],
    this.cover,
    this.ingredients = const [],
    this.steps = const [],
    this.shared = false,
    this.updated = 0,
    this.driveId,
    this.remoteMod = 0,
  });

  int get totalMin => prepMin + cookMin;

  Recipe copyWith({
    String? title,
    String? description,
    String? servings,
    int? prepMin,
    int? cookMin,
    List<String>? tags,
    Photo? cover,
    bool clearCover = false,
    List<Ingredient>? ingredients,
    List<StepItem>? steps,
    bool? shared,
    int? updated,
    String? driveId,
    int? remoteMod,
  }) =>
      Recipe(
        id: id,
        title: title ?? this.title,
        description: description ?? this.description,
        servings: servings ?? this.servings,
        prepMin: prepMin ?? this.prepMin,
        cookMin: cookMin ?? this.cookMin,
        tags: tags ?? this.tags,
        cover: clearCover ? null : (cover ?? this.cover),
        ingredients: ingredients ?? this.ingredients,
        steps: steps ?? this.steps,
        shared: shared ?? this.shared,
        updated: updated ?? this.updated,
        driveId: driveId ?? this.driveId,
        remoteMod: remoteMod ?? this.remoteMod,
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'id': id,
        'title': title,
        'description': description,
        'servings': servings,
        'prepMin': prepMin,
        'cookMin': cookMin,
        'tags': tags,
        'cover': cover?.toJson(),
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'steps': steps.map((e) => e.toJson()).toList(),
        'shared': shared,
        'updated': updated,
        'driveId': driveId,
        'remoteMod': remoteMod,
      };

  static int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  static Recipe fromJson(Map<String, dynamic> o) {
    final tags = ((o['tags'] as List?) ?? const []).map((e) => '$e').where((e) => e.trim().isNotEmpty).toList();
    final ing = ((o['ingredients'] as List?) ?? const [])
        .whereType<Map>()
        .map((x) => Ingredient('${x['amount'] ?? ''}', '${x['name'] ?? ''}'))
        .toList();
    final steps = ((o['steps'] as List?) ?? const [])
        .whereType<Map>()
        .map((x) => StepItem('${x['text'] ?? ''}', timerSec: _int(x['timerSec']), photo: Photo.fromJson(x['photo'])))
        .toList();
    final dr = o['driveId'];
    return Recipe(
      id: '${o['id']}',
      title: '${o['title'] ?? ''}',
      description: '${o['description'] ?? ''}',
      servings: '${o['servings'] ?? ''}',
      prepMin: _int(o['prepMin']),
      cookMin: _int(o['cookMin']),
      tags: tags,
      cover: Photo.fromJson(o['cover']),
      ingredients: ing,
      steps: steps,
      shared: o['shared'] == true,
      updated: _int(o['updated']),
      driveId: (dr == null || '$dr'.isEmpty) ? null : '$dr',
      remoteMod: _int(o['remoteMod']),
    );
  }
}
