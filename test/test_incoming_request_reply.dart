import 'package:sip_ua/src/config.dart' as config;
import 'package:sip_ua/src/exceptions.dart' as Exceptions;
import 'package:sip_ua/src/parser.dart' as Parser;
import 'package:sip_ua/src/sip_message.dart';
import 'package:sip_ua/src/transport_type.dart';
import 'package:sip_ua/src/transports/socket_interface.dart';
import 'package:sip_ua/src/transports/web_socket.dart';
import 'package:sip_ua/src/ua.dart';
import 'package:sip_ua/src/uri.dart';
import 'package:test/test.dart';

const String _info = 'INFO sip:100@127.0.0.1 SIP/2.0\r\n'
    'Via: SIP/2.0/WSS pbx.invalid;branch=z9hG4bKinfo1\r\n'
    'Max-Forwards: 69\r\n'
    'To: <sip:100@127.0.0.1>;tag=totag1\r\n'
    'From: <sip:200@127.0.0.1>;tag=fromtag1\r\n'
    'Call-ID: reply-reason\r\n'
    'CSeq: 2 INFO\r\n'
    'Content-Length: 0\r\n'
    '\r\n';

IncomingRequest _request() {
  config.Settings settings = config.Settings();
  settings.sockets = <SIPUASocketInterface>[
    SIPUAWebSocket('ws://127.0.0.1:5070/sip', messageDelay: 0)
  ];
  settings.uri = URI.parse('sip:100@127.0.0.1');
  settings.password = '100';
  settings.transportType = TransportType.WS;
  return Parser.parseMessage(_info, UA(settings)) as IncomingRequest;
}

List<void Function()> testFunctions = <void Function()>[
  () => test('IncomingRequest.reply() accepts a reason phrase', () {
        IncomingRequest request = _request();
        expect(() => request.reply(403, 'Wrong Status'), returnsNormally);
      }),
  () =>
      test('IncomingRequest.reply() still rejects an invalid status code', () {
        IncomingRequest request = _request();
        expect(() => request.reply(99), throwsA(isA<Exceptions.TypeError>()));
      }),
];
