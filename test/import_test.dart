import 'package:flutter_test/flutter_test.dart';
import 'package:klcooking/import/recipe_import.dart';
import 'package:klcooking/models.dart';

Ingredient ing(String a, String n) => Ingredient(a, n);
void eqIng(Ingredient got, Ingredient want, [String? why]) {
  expect('${got.amount}|${got.name}', '${want.amount}|${want.name}', reason: why);
}

void main() {
  test('ingredient lines split into amount and name', () {
    final cases = <String, Ingredient>{
      '2 lb ground beef': ing('2 lb', 'ground beef'),
      '1 1/2 cups beef broth': ing('1 1/2 cups', 'beef broth'),
      '1½ cups sugar': ing('1½ cups', 'sugar'),
      '½ teaspoon salt': ing('½ teaspoon', 'salt'),
      '2 tbsp. olive oil': ing('2 tbsp', 'olive oil'),
      '1 (15 oz) can kidney beans, drained': ing('1 (15 oz) can', 'kidney beans, drained'),
      '200g plain flour': ing('200 g', 'plain flour'),
      '3 cloves garlic, minced': ing('3 cloves', 'garlic, minced'),
      '2 garlic cloves': ing('2', 'garlic cloves'),
      '2 large eggs': ing('2', 'large eggs'),
      '1-2 tsp hot sauce': ing('1-2 tsp', 'hot sauce'),
      '1 to 2 cups water': ing('1 to 2 cups', 'water'),
      '1.5 kg potatoes': ing('1.5 kg', 'potatoes'),
      'Pinch of salt': ing('Pinch', 'salt'),
      'Salt and pepper, to taste': ing('', 'Salt and pepper, to taste'),
      '1 can diced tomatoes': ing('1 can', 'diced tomatoes'),
      '3/4 cup milk': ing('3/4 cup', 'milk'),
      '1 stick butter': ing('1 stick', 'butter'),
    };
    cases.forEach((line, want) => eqIng(RecipeImport.splitIngredient(line), want, line));
  });

  test('kitchen shorthand T t C # reads as units', () {
    eqIng(RecipeImport.splitIngredient('4T chopped italian parsley'), ing('4 tbsp', 'chopped italian parsley'));
    eqIng(RecipeImport.splitIngredient('1t salt'), ing('1 tsp', 'salt'));
    eqIng(RecipeImport.splitIngredient('4C onion'), ing('4 cup', 'onion'));
    eqIng(RecipeImport.splitIngredient('2# claw crab meat'), ing('2 lb', 'claw crab meat'));
    eqIng(RecipeImport.splitIngredient('1.5T old bay'), ing('1.5 tbsp', 'old bay'));
  });

  test('only a quantity keeps the whole line', () {
    eqIng(RecipeImport.splitIngredient('2 cups'), ing('', '2 cups'));
  });

  test('durations', () {
    expect(RecipeImport.parseDurationMinutes('15 minutes'), 15);
    expect(RecipeImport.parseDurationMinutes('1 hr 30 min'), 90);
    expect(RecipeImport.parseDurationMinutes('1 hour and 30 minutes'), 90);
    expect(RecipeImport.parseDurationMinutes('1h15m'), 75);
    expect(RecipeImport.parseDurationMinutes('45 mins'), 45);
    expect(RecipeImport.parseDurationMinutes('PT1H30M'), 90);
    expect(RecipeImport.parseDurationMinutes('PT20M'), 20);
    expect(RecipeImport.parseDurationMinutes('overnight'), 0);
  });

  test('step timers', () {
    expect(RecipeImport.timerSeconds('Brown the beef for 10 minutes.'), 600);
    expect(RecipeImport.timerSeconds('Bake 25-30 minutes until golden.'), 1500);
    expect(RecipeImport.timerSeconds('Simmer for 20 to 25 mins.'), 1200);
    expect(RecipeImport.timerSeconds('Cook 1 hour 30 minutes.'), 5400);
    expect(RecipeImport.timerSeconds('Roast for 1 hour.'), 3600);
    expect(RecipeImport.timerSeconds('Sear for 30 seconds per side.'), 30);
    expect(RecipeImport.timerSeconds('Preheat the oven to 350°F.'), 0);
    expect(RecipeImport.timerSeconds('Stir in the flour.'), 0);
  });

  test('classic recipe with headers and meta', () {
    const text = '''
Grandma's Slow Chili

A hearty chili that gets better the next day.

Prep Time: 15 minutes
Cook Time: 1 hour 30 minutes
Total Time: 1 hour 45 minutes
Servings: 6

Ingredients
2 lb ground beef
1 (15 oz) can kidney beans
1 1/2 cups beef broth
2 tbsp chili powder
Salt and pepper, to taste

Instructions
1. Brown the beef in a large pot for 10 minutes.
2. Add the beans, broth and chili powder.
3. Simmer for 1 hour 30 minutes, stirring occasionally.
4. Season and serve hot.
''';
    final r = RecipeImport.parseText(text);
    expect(r.title, "Grandma's Slow Chili");
    expect(r.description, 'A hearty chili that gets better the next day.');
    expect(r.servings, '6');
    expect(r.prepMin, 15);
    expect(r.cookMin, 90);
    expect(r.ingredients.length, 5);
    eqIng(r.ingredients[0], ing('2 lb', 'ground beef'));
    eqIng(r.ingredients[1], ing('1 (15 oz) can', 'kidney beans'));
    eqIng(r.ingredients[4], ing('', 'Salt and pepper, to taste'));
    expect(r.steps.length, 4);
    expect(r.steps[0].text, 'Brown the beef in a large pot for 10 minutes.');
    expect(r.steps[0].timerSec, 600);
    expect(r.steps[2].timerSec, 5400);
    expect(r.timerCount, 2);
  });

  test('markdown style with bullets and bold', () {
    const text = '''
# Lemon Garlic Chicken

**Prep:** 10 min | **Cook:** 25 min | **Serves:** 4

## Ingredients
- 4 chicken breasts
- 3 cloves garlic, minced
- 1/4 cup lemon juice
- 2 tbsp olive oil

## Directions
- Heat the oil in a skillet over medium-high heat.
- Cook the chicken 6-7 minutes per side.
- Add garlic and lemon juice and simmer 2 minutes.

## Notes
Great with rice.
''';
    final r = RecipeImport.parseText(text);
    expect(r.title, 'Lemon Garlic Chicken');
    expect(r.prepMin, 10);
    expect(r.cookMin, 25);
    expect(r.servings, '4');
    expect(r.ingredients.length, 4);
    expect(r.steps.length, 3);
    expect(r.steps[1].timerSec, 360);
    expect(r.description.contains('Great with rice'), true);
  });

  test('no headers at all', () {
    const text = '''
Quick Garlic Noodles
8 oz spaghetti
4 cloves garlic
3 tbsp butter
1/4 cup parmesan
Boil the spaghetti for 9 minutes until al dente.
Melt the butter and cook the garlic for 1 minute.
Toss everything together and top with parmesan.
''';
    final r = RecipeImport.parseText(text);
    expect(r.title, 'Quick Garlic Noodles');
    expect(r.ingredients.length, 4);
    expect(r.steps.length, 3);
    expect(r.steps[0].timerSec, 540);
  });

  test('web page copy with noise, nutrition and sub-headings', () {
    const text = '''
Print Recipe
Jump to Recipe
Best Banana Bread
4.8 from 215 votes
Prep Time 10 mins
Cook Time 55 mins
Yield 1 loaf
Ingredients
For the bread:
3 ripe bananas
1/3 cup melted butter
1 tsp baking soda
For the topping:
2 tbsp brown sugar
Instructions
Preheat oven to 350°F and grease a loaf pan.
Mash bananas, then mix in butter.
Bake for 55 minutes, until a toothpick comes out clean.
Nutrition
Calories: 250kcal
Related Recipes
Zucchini Bread
''';
    final r = RecipeImport.parseText(text);
    expect(r.title, 'Best Banana Bread');
    expect(r.prepMin, 10);
    expect(r.cookMin, 55);
    expect(r.ingredients.length, 4);
    expect(r.steps.length, 3);
    expect(r.steps.last.timerSec, 3300);
  });

  test('number on its own line then step text', () {
    const text = 'Toast\nIngredients\n2 slices bread\nMethod\n1\nPut the bread in the toaster.\n2\nWait 2 minutes.';
    final r = RecipeImport.parseText(text);
    expect(r.steps.map((e) => e.text).toList(), ['Put the bread in the toaster.', 'Wait 2 minutes.']);
    expect(r.steps[1].timerSec, 120);
  });

  test('one big paragraph becomes separate steps', () {
    const text = 'Pancakes\nIngredients\n1 cup flour\n1 cup milk\n1 egg\nDirections\n'
        'Whisk the flour, milk and egg together until smooth. Heat a lightly oiled pan over medium heat. '
        'Pour in about a quarter cup of batter per pancake and cook for 2 minutes per side. Serve warm with syrup and fresh berries for the whole family.';
    final r = RecipeImport.parseText(text);
    expect(r.steps.length, 4);
    expect(r.steps[2].timerSec, 120);
  });

  test('inline meta line and prose that mentions servings', () {
    const text = 'Tomato Soup\nThis recipe makes 6 bowls and freezes well.\nPrep: 10 min   Cook: 30 min   Serves: 6\nIngredients\n1 can tomatoes\nInstructions\nBlend.';
    final r = RecipeImport.parseText(text);
    expect(r.prepMin, 10);
    expect(r.cookMin, 30);
    expect(r.servings, '6');
    expect(r.description.startsWith('This recipe makes 6 bowls'), true);
  });

  test('total time only becomes cook time; non-recipe text is empty', () {
    final r = RecipeImport.parseText('Eggs\nTotal Time: 12 minutes\nIngredients\n2 eggs\nInstructions\nBoil.');
    expect(r.prepMin, 0);
    expect(r.cookMin, 12);
    expect(RecipeImport.parseText('hello there').ingredients.isEmpty, true);
  });

  test('crab cakes: "method" heading but no ingredients heading (shorthand units)', () {
    const text = '''
crab cakes

1 med onion diced
6 eggs
2 ribs celery medium diced
4T chopped italian parsley
2# claw crab meat
1.5T old bay
1 cup heavy mayo
1T english dry mustard
1T kosher salt
2T hot sauce
1 lemon, lime,orange zest
5 cups panko (then as needed)

method
1. everything excerpt crab,zest, and panko
2. add crab and fold gently
3. add zest and fold gently
4. add panko 1 cup at a time.
5. let sit 1 hour
6. in a half pan lined with wax paper use a green level scoop
7. flatten balls to about 1" thickness
''';
    final r = RecipeImport.parseText(text);
    expect(r.title, 'crab cakes');
    expect(r.ingredients.length, 12);
    expect(r.ingredients[3].amount, '4 tbsp');
    expect(r.ingredients[4].amount, '2 lb');
    expect(r.ingredients[4].name, 'claw crab meat');
    expect(r.steps.length, 7);
    expect(r.steps[1].text, 'add crab and fold gently');
    expect(r.description, '');
  });

  test('headerless sauce recipe (plain, no step numbers)', () {
    const text = '''7 Roma tomatoes 
1/2 red onion
Hand full of garlic gloves
1 tablespoon sugar
Fresh basil 
Salt and pepper
1/4 cup Italian seasoning 
Olive oil

Cut onion and tomatoes in half

Place on a baking sheet with garlic

Drizzle olive oil and salt and pepper on top''';
    final r = RecipeImport.parseText(text);
    expect(r.ingredients.length, 8);
    expect(r.steps.length, 3);
    expect(r.steps[0].text, 'Cut onion and tomatoes in half');
  });

  test('url detection', () {
    expect(RecipeImport.extractUrl('https://example.com/recipe/chili'), 'https://example.com/recipe/chili');
    expect(RecipeImport.extractUrl('Best chili ever\nhttps://example.com/r?id=5'), 'https://example.com/r?id=5');
    expect(RecipeImport.extractUrl('2 cups flour\n1 egg'), null);
    expect(RecipeImport.extractUrl('${'a' * 400} https://example.com/x'), null);
    expect(RecipeImport.extractUrl('https://a.com/1 and https://b.com/2'), null);
  });

  const html = '''
<html><head><title>x</title>
<script type="application/ld+json">{"@context":"https://schema.org","@type":"WebSite","name":"Site"}</script>
<script type="application/ld+json">
{"@context":"https://schema.org","@graph":[
  {"@type":"Organization","name":"Org"},
  {"@type":["Recipe","NewsArticle"],"name":"Mom&#39;s Mac &amp; Cheese","description":"<p>Creamy &amp; rich.</p>",
   "image":["https://img.example.com/a.jpg","https://img.example.com/b.jpg"],
   "prepTime":"PT15M","cookTime":"PT1H","totalTime":"PT1H15M","recipeYield":["8","8 servings"],
   "recipeCategory":["Dinner"],"recipeCuisine":"American","keywords":"comfort food, pasta, Dinner",
   "recipeIngredient":["1 lb elbow macaroni","2 cups shredded cheddar","1 1/2 cups milk","Salt &amp; pepper"],
   "recipeInstructions":[
     {"@type":"HowToSection","name":"Pasta","itemListElement":[
        {"@type":"HowToStep","text":"Boil the macaroni for 8 minutes."},
        {"@type":"HowToStep","text":"Drain well."}]},
     {"@type":"HowToStep","text":"Stir in cheese and milk.<br>Bake 25-30 minutes."}
   ]}
]}
</script></head><body></body></html>
''';

  test('JSON-LD recipe from a web page', () {
    final r = RecipeImport.parseHtml(html)!;
    expect(r.title, "Mom's Mac & Cheese");
    expect(r.description, 'Creamy & rich.');
    expect(r.imageUrl, 'https://img.example.com/a.jpg');
    expect(r.prepMin, 15);
    expect(r.cookMin, 60);
    expect(r.servings, '8');
    expect(r.tags, ['Dinner', 'American', 'comfort food', 'pasta']);
    expect(r.ingredients.length, 4);
    eqIng(r.ingredients[0], ing('1 lb', 'elbow macaroni'));
    eqIng(r.ingredients[3], ing('', 'Salt & pepper'));
    expect(r.steps.map((e) => e.text).toList(), ['Boil the macaroni for 8 minutes.', 'Drain well.', 'Stir in cheese and milk.', 'Bake 25-30 minutes.']);
    expect(r.steps[0].timerSec, 480);
    expect(r.steps[3].timerSec, 1500);
  });

  test('JSON-LD with only totalTime and string instructions; page source and relative images', () {
    const h = '<script type="application/ld+json">{"@type":"Recipe","name":"Toast","totalTime":"PT5M","recipeYield":"2 slices",'
        '"image":"/img/t.jpg","author":{"name":"Pat"},"recipeIngredient":["2 slices bread"],"recipeInstructions":"Toast the bread.\\nButter it."}</script>';
    final r = RecipeImport.parseHtml(h, pageUrl: 'https://site.example/r/toast')!;
    expect(r.cookMin, 5);
    expect(r.prepMin, 0);
    expect(r.servings, '2');
    expect(r.steps.length, 2);
    expect(r.imageUrl, 'https://site.example/img/t.jpg');
    expect(r.description.contains('By Pat'), true);
    expect(r.description.contains('Source: https://site.example/r/toast'), true);
  });

  test('page without recipe data returns null', () {
    expect(RecipeImport.parseHtml('<html><script type="application/ld+json">{"@type":"Article"}</script></html>'), null);
    expect(RecipeImport.parseHtml('<html>nothing</html>'), null);
    expect(RecipeImport.parseHtml('<script type="application/ld+json">{broken json</script>'), null);
  });

  test('microdata fallback', () {
    const h = '<div itemscope itemtype="https://schema.org/Recipe"><h1 itemprop="name">Tea</h1>'
        '<li itemprop="recipeIngredient">1 cup water</li><li itemprop="recipeIngredient">1 tea bag</li>'
        '<div itemprop="recipeInstructions">Boil water for 3 minutes.</div></div>';
    final r = RecipeImport.parseHtml(h)!;
    expect(r.title, 'Tea');
    expect(r.ingredients.length, 2);
    expect(r.steps[0].timerSec, 180);
  });
}
