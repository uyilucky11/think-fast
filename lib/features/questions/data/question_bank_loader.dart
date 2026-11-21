import 'package:flutter/services.dart';

import '../domain/question_bank.dart';
import 'question_bank_files.dart';

/// Loads the curated question banks bundled with the app.
abstract final class QuestionBankLoader {
  static const List<String> assetPaths = questionBankFiles;

  static Future<QuestionBank> load(AssetBundle bundle) async {
    final sources = await Future.wait(assetPaths.map(bundle.loadString));
    return QuestionBank.fromJsonSources(sources);
  }
}
