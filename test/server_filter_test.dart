import 'package:flutter_test/flutter_test.dart';
import 'package:threevpn/app_config.dart';
import 'package:threevpn/server_filter.dart';

void main() {
  group('isPlaceholderServer', () {
    test('socks entry named after the subscription is a placeholder', () {
      expect(
        isPlaceholderServer(
          name: 'base1',
          protocol: 'socks',
          server: '203.0.113.10',
          subscriptionName: 'base1',
        ),
        isTrue,
      );
    });

    test('loopback entry is a placeholder regardless of name', () {
      expect(
        isPlaceholderServer(
          name: 'base1',
          protocol: 'socks',
          server: '127.0.0.1',
          subscriptionName: null,
        ),
        isTrue,
      );
    });

    test('real vless server is kept', () {
      expect(
        isPlaceholderServer(
          name: 'nl1-tcptunnel',
          protocol: 'vless',
          server: '203.0.113.10',
          subscriptionName: 'base1',
        ),
        isFalse,
      );
    });

    test('real socks server with its own name is kept', () {
      expect(
        isPlaceholderServer(
          name: 'nl-socks',
          protocol: 'socks',
          server: '203.0.113.10',
          subscriptionName: 'base1',
        ),
        isFalse,
      );
    });
  });

  group('allowed subscription hosts', () {
    test('only the owner panel host is accepted', () {
      expect(
        AppConfig.isAllowedSubscriptionUrl(
          Uri.parse('https://p2iran.mofidshim.ir/sub/abc'),
        ),
        isTrue,
      );
      expect(
        AppConfig.isAllowedSubscriptionUrl(
          Uri.parse('https://other.example.com/sub/abc'),
        ),
        isFalse,
      );
      expect(
        AppConfig.isAllowedSubscriptionUrl(
          Uri.parse('https://mofidshim.ir/sub/abc'),
        ),
        isFalse,
      );
      expect(
        AppConfig.isAllowedSubscriptionUrl(
          Uri.parse('https://x.p2iran.mofidshim.ir/sub/abc'),
        ),
        isFalse,
      );
    });
  });
}
