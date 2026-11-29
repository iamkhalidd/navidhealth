import 'package:flutter_test/flutter_test.dart';
import 'package:navid_patient/features/payment/checkout_screen.dart';

void main() {
  test('Paystack sending the patient back is spotted', () {
    const ref = 'NVD-ABC123';
    bool back(String url) => isCheckoutReturn(Uri.parse(url), ref);

    expect(
      back(
        'https://api.navid.kleelab.com/v1/payments/return?trxref=$ref&reference=$ref',
      ),
      isTrue,
    );
    expect(back('https://anything.example/done?reference=$ref'), isTrue);
    expect(back('https://standard.paystack.co/close'), isTrue);

    // Paystack's own pages and bank 3-D Secure pages stay open.
    expect(back('https://checkout.paystack.com/abc123'), isFalse);
    expect(back('https://bank.example/3ds?reference=OTHER'), isFalse);
  });
}
