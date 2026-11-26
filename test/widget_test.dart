import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/src/app.dart';

void main() {
  testWidgets('unconfigured application gives setup steps without mock data', (
    tester,
  ) async {
    await tester.pumpWidget(const StockControlApp());
    expect(find.text('Connect StockControl to Supabase'), findsOneWidget);
    expect(
      find.textContaining('No example records or local mock data'),
      findsOneWidget,
    );
  });
}
