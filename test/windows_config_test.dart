import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sing_box/sing_box.dart';
import 'package:threevpn/backend/vpn_backend.dart';
import 'package:threevpn/backend/windows_config.dart';

SingBoxServerConfig server(
  String name, {
  String protocol = 'vless',
  String address = 'example.net',
}) {
  return SingBoxServerConfig.fromOutbound(
    {
      'type': protocol,
      'tag': name,
      'server': address,
      'server_port': 443,
      if (protocol == 'vless') 'uuid': '00000000-0000-4000-8000-000000000001',
      if (protocol == 'shadowsocks') ...{
        'method': 'aes-128-gcm',
        'password': 'secret',
      },
    },
    id: 'sub-1/$name',
    name: name,
    subscriptionId: 'sub-1',
  );
}

void main() {
  group('slim-core protocol filter', () {
    test('keeps protocols the slim core contains', () {
      for (final protocol in [
        'vless',
        'vmess',
        'trojan',
        'shadowsocks',
        'socks',
        'http',
        'anytls',
      ]) {
        expect(isSupportedBySlimCore(protocol), isTrue, reason: protocol);
      }
    });

    test('drops protocols built out of the slim core', () {
      for (final protocol in [
        'hysteria2',
        'tuic',
        'wireguard',
        'amneziawg',
        'trusttunnel',
        'Hysteria2',
      ]) {
        expect(isSupportedBySlimCore(protocol), isFalse, reason: protocol);
      }
    });
  });

  group('subscription headers', () {
    test('parses userinfo, base64 title and interval', () {
      final title = base64Encode(utf8.encode('base1'));
      final meta = parseSubscriptionMeta((name) {
        return switch (name) {
          'subscription-userinfo' =>
            'upload=100; download=200; total=1000; expire=1893456000',
          'profile-title' => 'base64:$title',
          'profile-update-interval' => '12',
          'support-url' => 'https://example.net/support',
          _ => null,
        };
      });
      expect(meta.name, 'base1');
      expect(meta.upload, 100);
      expect(meta.download, 200);
      expect(meta.total, 1000);
      expect(meta.expire?.millisecondsSinceEpoch, 1893456000 * 1000);
      expect(meta.updateInterval, const Duration(hours: 12));
      expect(meta.supportUrl, 'https://example.net/support');
    });

    test('falls back to content-disposition file name', () {
      final meta = parseSubscriptionMeta(
        (name) =>
            name == 'content-disposition'
                ? 'attachment; filename="my-sub.yaml"'
                : null,
      );
      expect(meta.name, 'my-sub');
      expect(meta.total, isNull);
      expect(meta.expire, isNull);
    });

    test('rejects absurd expire and interval values', () {
      final meta = parseSubscriptionMeta((name) {
        return switch (name) {
          'subscription-userinfo' => 'expire=99999999999',
          'profile-update-interval' => '99999',
          _ => null,
        };
      });
      expect(meta.expire, isNull);
      expect(meta.updateInterval, isNull);
    });
  });

  group('tagForServer', () {
    test('de-duplicates names and reserved tags', () {
      final servers = [server('proxy'), server('de-1'), server('de-1')];
      // Same name twice: ids differ in real subscriptions; emulate by
      // rebuilding with distinct ids.
      final dup = SingBoxServerConfig.fromOutbound(
        servers[2].outbound!,
        id: 'sub-1/de-1-again',
        name: 'de-1',
        subscriptionId: 'sub-1',
      );
      final list = [servers[0], servers[1], dup];
      expect(tagForServer(list, list[0]), 'proxy (2)');
      expect(tagForServer(list, list[1]), 'de-1');
      expect(tagForServer(list, list[2]), 'de-1 (2)');
    });
  });

  group('buildWindowsConfig', () {
    final servers = [server('de-1'), server('nl-1', address: 'nl.example.net')];

    test('TUN mode: tun inbound, system stack, clash api, cache path', () {
      final config = buildWindowsConfig(
        servers: servers,
        selectedId: servers[1].id,
        mode: VpnConnectionMode.tun,
        clashPort: 19090,
        clashSecret: 's3cret',
        cacheFilePath: r'C:\Users\x\AppData\Roaming\3vpn\cache.db',
      );
      final inbounds = config['inbounds'] as List<dynamic>;
      final tun =
          inbounds.firstWhere((i) => (i as Map)['type'] == 'tun') as Map;
      expect(tun['stack'], 'system');
      expect(tun['interface_name'], '3vpn');
      expect(tun['auto_route'], isTrue);

      final experimental = config['experimental'] as Map;
      final clash = experimental['clash_api'] as Map;
      expect(clash['external_controller'], '127.0.0.1:19090');
      expect(clash['secret'], 's3cret');
      expect(
        (experimental['cache_file'] as Map)['path'],
        r'C:\Users\x\AppData\Roaming\3vpn\cache.db',
      );

      final outbounds = config['outbounds'] as List<dynamic>;
      final selector =
          outbounds.firstWhere((o) => (o as Map)['tag'] == 'proxy') as Map;
      expect(selector['default'], 'nl-1');

      // Latency-probe routes exist for in-tunnel ping.
      final targets = SingBoxConfigBuilder.probeTargets(config);
      expect(targets.keys, containsAll(['de-1', 'nl-1']));
    });

    test('system-proxy mode: no TUN, mixed inbound on the given port', () {
      final config = buildWindowsConfig(
        servers: servers,
        selectedId: servers[0].id,
        mode: VpnConnectionMode.systemProxy,
        clashPort: 19091,
        clashSecret: 's3cret',
        cacheFilePath: 'cache.db',
        proxyPort: 18080,
      );
      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds.any((i) => (i as Map)['type'] == 'tun'), isFalse);
      final mixed =
          inbounds.firstWhere((i) => (i as Map)['type'] == 'mixed') as Map;
      expect(mixed['listen'], '127.0.0.1');
      expect(mixed['listen_port'], 18080);
    });

    test('probe config: one loopback direct inbound per server', () {
      final config = buildWindowsProbeConfig(
        servers: servers,
        ports: const [21001, 21002],
      );
      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds, hasLength(2));
      for (final inbound in inbounds) {
        final map = inbound as Map;
        expect(map['type'], 'direct');
        expect(map['listen'], '127.0.0.1');
        expect(map['override_address'], 'www.gstatic.com');
        expect(map['override_port'], 80);
      }
    });
  });
}
