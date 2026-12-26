import 'dart:typed_data';

import 'package:PiliPlus/http/api_connection.dart';
import 'package:PiliPlus/http/dns_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _response({int id = 0x1234, bool cname = false, int rcode = 0}) {
  final b = BytesBuilder()
    ..add([
      id >> 8,
      id & 0xff,
      0x81,
      0x80 | rcode,
      0,
      1,
      0,
      cname ? 2 : 1,
      0,
      0,
      0,
      0,
    ]);
  for (final label in ['api', 'bilibili', 'com']) {
    final bytes = label.codeUnits;
    b
      ..addByte(bytes.length)
      ..add(bytes);
  }
  b
    ..addByte(0)
    ..add([0, 1, 0, 1]);
  if (cname) {
    b.add([0xc0, 0x0c, 0, 5, 0, 1, 0, 0, 0, 60, 0, 2, 0xc0, 0x10]);
  }
  b.add([0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 1, 2, 3, 4]);
  return b.takeBytes();
}

void main() {
  test('parses A records', () {
    final addrs = ApiDnsResolver.parseResponse(_response(), expectedId: 0x1234);
    expect(addrs, hasLength(1));
    expect(addrs!.single.address, '1.2.3.4');
  });

  test('ignores responses with another transaction id', () {
    expect(
      ApiDnsResolver.parseResponse(_response(), expectedId: 0x1235),
      isNull,
    );
  });

  test('parses A records after a CNAME answer', () {
    final addrs = ApiDnsResolver.parseResponse(
      _response(cname: true),
      expectedId: 0x1234,
    );
    expect(addrs!.map((a) => a.address), ['1.2.3.4']);
  });

  test('returns an empty list for error responses', () {
    final addrs = ApiDnsResolver.parseResponse(
      _response(rcode: 3),
      expectedId: 0x1234,
    );
    expect(addrs, isEmpty);
  });

  test('covers Bilibili API and CDN hosts', () {
    for (final host in [
      'api.bilibili.com',
      'app.bilibili.com',
      'api.live.bilibili.com',
      'upos-sz-mirrorcos.bilivideo.com',
      'i0.hdslb.com',
      'api.biliapi.net',
      'b23.tv',
    ]) {
      expect(ApiDnsConnector.isSupportedHost(host), isTrue, reason: host);
    }
    expect(ApiDnsConnector.isSupportedHost('example.com'), isFalse);
    expect(ApiDnsConnector.isSupportedHost('notbilibili.com'), isFalse);
  });
}
