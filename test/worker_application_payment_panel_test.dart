import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/data/worker_application_payment.dart';
import 'package:service_frontend/widgets/worker_application_payment_panel.dart';

void main() {
  testWidgets(
    'WorkerApplicationPaymentPanel displays Smart Mazdoor Link Askari Bank details and QR asset',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WorkerApplicationPaymentPanel(
                isUrdu: false,
                onPickReceipt: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(WorkerApplicationPaymentDetails.amountPkr, 500);
      expect(find.text('PKR 500'), findsOneWidget);
      expect(find.text('Askari Bank'), findsOneWidget);
      expect(find.text('Smart Mazdoor Link'), findsOneWidget);
      expect(find.text('01750900017262'), findsOneWidget);
      expect(find.text('PK90ASCM0001750900017262'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2), findsNothing);
    },
  );
}
