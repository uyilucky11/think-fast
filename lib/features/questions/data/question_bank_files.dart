/// Paths of every bundled question bank, relative to the project root.
///
/// Pure Dart (no Flutter imports) so command-line tools can share it. Keep in
/// sync with `assets/questions/` — a test fails if they diverge.
const List<String> questionBankFiles = [
  'assets/questions/knowledge.json',
  'assets/questions/trick.json',
  'assets/questions/logic.json',
];
