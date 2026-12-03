import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/src/config.dart' as config;
import 'package:sip_ua/src/enums.dart';
import 'package:sip_ua/src/event_manager/event_manager.dart';
import 'package:sip_ua/src/exceptions.dart' as Exceptions;
import 'package:sip_ua/src/parser.dart' as Parser;
import 'package:sip_ua/src/rtc_session.dart';
import 'package:sip_ua/src/sip_message.dart';
import 'package:sip_ua/src/transport_type.dart';
import 'package:sip_ua/src/transports/socket_interface.dart';
import 'package:sip_ua/src/transports/web_socket.dart';
import 'package:sip_ua/src/ua.dart';
import 'package:sip_ua/src/uri.dart';
import 'package:test/test.dart';

class _FakePeerConnection implements RTCPeerConnection {
  bool closed = false;
  bool disposed = false;

  @override
  Future<void> close() async => closed = true;

  @override
  Future<void> dispose() async => disposed = true;

  // Event-handler setters and anything else the session touches are no-ops.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeMediaStream implements MediaStream {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const String _callId = 'answer-cancel-race';

String _invite() {
  const String sdp = 'v=0\r\n'
      'o=- 1 2 IN IP4 127.0.0.1\r\n'
      's=-\r\n'
      't=0 0\r\n'
      'm=audio 20000 UDP/TLS/RTP/SAVPF 0\r\n'
      'c=IN IP4 127.0.0.1\r\n'
      'a=rtpmap:0 PCMU/8000\r\n'
      'a=sendrecv\r\n';
  return 'INVITE sip:100@127.0.0.1 SIP/2.0\r\n'
      'Via: SIP/2.0/WSS caller.invalid;branch=z9hG4bK111\r\n'
      'Max-Forwards: 69\r\n'
      'To: <sip:100@127.0.0.1>\r\n'
      'From: <sip:200@127.0.0.1>;tag=fromtag1\r\n'
      'Call-ID: $_callId\r\n'
      'CSeq: 1 INVITE\r\n'
      'Contact: <sip:200@caller.invalid;transport=ws>\r\n'
      'Content-Type: application/sdp\r\n'
      'Content-Length: ${sdp.length}\r\n'
      '\r\n'
      '$sdp';
}

String _cancel() {
  return 'CANCEL sip:100@127.0.0.1 SIP/2.0\r\n'
      'Via: SIP/2.0/WSS caller.invalid;branch=z9hG4bK111\r\n'
      'Max-Forwards: 69\r\n'
      'To: <sip:100@127.0.0.1>\r\n'
      'From: <sip:200@127.0.0.1>;tag=fromtag1\r\n'
      'Call-ID: $_callId\r\n'
      'CSeq: 1 CANCEL\r\n'
      'Content-Length: 0\r\n'
      '\r\n';
}

UA _ua() {
  config.Settings settings = config.Settings();
  settings.sockets = <SIPUASocketInterface>[
    SIPUAWebSocket('ws://127.0.0.1:5070/sip', messageDelay: 0)
  ];
  settings.uri = URI.parse('sip:100@127.0.0.1');
  settings.password = '100';
  settings.transportType = TransportType.WS;
  return UA(settings);
}

List<void Function()> testFunctions = <void Function()>[
  () => test(
          'RTCSession: CANCEL while answer() creates the PeerConnection disposes it and fails answer()',
          () async {
        UA ua = _ua();
        RTCSession session = RTCSession(ua);
        session.init_incoming(
            Parser.parseMessage(_invite(), ua) as IncomingRequest);
        expect(session.state, RtcSessionState.waitingForAnswer);

        Completer<RTCPeerConnection> pcCreation =
            Completer<RTCPeerConnection>();
        RTCSession.peerConnectionFactory =
            (Map<String, dynamic> _, Map<String, dynamic> __) =>
                pcCreation.future;
        addTearDown(() => RTCSession.peerConnectionFactory = createPeerConnection);

        List<EventStream> localStreams = <EventStream>[];
        session.on(EventStream(), (EventStream event) {
          if (event.originator == Originator.local) localStreams.add(event);
        });

        Future<void> answer = session.answer(
            <String, dynamic>{'mediaStream': _FakeMediaStream()});
        // Let answer() reach the PeerConnection creation.
        await Future<void>.delayed(Duration.zero);
        expect(session.state, RtcSessionState.answered);

        session.receiveRequest(
            Parser.parseMessage(_cancel(), ua) as IncomingRequest);
        expect(session.state, RtcSessionState.terminated);

        _FakePeerConnection pc = _FakePeerConnection();
        pcCreation.complete(pc);

        await expectLater(
            answer,
            throwsA(isA<Exceptions.InvalidStateError>()
                .having((Exceptions.InvalidStateError e) => e.status, 'status',
                    'terminated')));
        expect(pc.closed, isTrue, reason: 'late PeerConnection not closed');
        expect(pc.disposed, isTrue,
            reason: 'late PeerConnection not disposed');
        expect(session.connection, isNull);
        expect(localStreams, isEmpty,
            reason: 'local stream emitted for a cancelled session');
      }),
];
