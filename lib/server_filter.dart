import 'format.dart';

/// Detects placeholder / dummy entries some panels insert into a
/// subscription (for example a SOCKS entry named after the subscription
/// itself, pointing at loopback). Those are not real servers: they must
/// not be shown in the server list, pinged, or connected to.
bool isPlaceholderServer({
  required String name,
  required String protocol,
  required String server,
  String? subscriptionName,
}) {
  final address = server.trim().toLowerCase();
  const placeholderAddresses = {
    '',
    'localhost',
    '0.0.0.0',
    '::',
    '::1',
    '[::1]',
    'example.com',
    'example.org',
    'example.net',
  };
  if (placeholderAddresses.contains(address) ||
      address.startsWith('127.') ||
      address.endsWith('.example.com') ||
      address.endsWith('.example.org') ||
      address.endsWith('.example.net')) {
    return true;
  }

  // A SOCKS/HTTP entry whose name is exactly the subscription name is the
  // panel's info placeholder (e.g. a node called "base1" when the
  // subscription itself is named "base1").
  final proto = protocol.trim().toLowerCase();
  final subName = subscriptionName?.trim().toLowerCase() ?? '';
  if ((proto == 'socks' || proto == 'http') && subName.isNotEmpty) {
    if (cleanServerName(name).toLowerCase() == subName) return true;
  }
  return false;
}
