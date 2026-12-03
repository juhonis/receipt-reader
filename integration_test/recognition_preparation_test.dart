import 'package:integration_test/integration_test.dart';

import '../test/receipt_ocr_test.dart' show runRecognitionPreparationTests;
import '../test/branch_recommendations_test.dart'
    show runBranchRecommendationTests;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  runRecognitionPreparationTests();
  runBranchRecommendationTests();
}
