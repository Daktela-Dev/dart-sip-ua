import 'package:fake_async/fake_async.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/src/config.dart' as config;
import 'package:sip_ua/src/enums.dart';
import 'package:sip_ua/src/event_manager/event_manager.dart';
import 'package:sip_ua/src/event_manager/internal_events.dart';
import 'package:sip_ua/src/rtc_session.dart';
import 'package:sip_ua/src/transport_type.dart';
import 'package:sip_ua/src/transports/socket_interface.dart';
import 'package:sip_ua/src/ua.dart';
import 'package:sip_ua/src/uri.dart';
import 'package:test/test.dart';

/// Records what the UA sends and lets the test inject what the PBX sends.
class _FakeSocket extends SIPUASocketInterface {
  final List<String> sent = <String>[];
  bool _connected = false;

  @override
  String? get url => 'wss://pbx.invalid:8089';
  @override
  String? get sip_uri => 'sip:pbx.invalid:8089;transport=ws';
  @override
  String via_transport = 'WSS';
  @override
  int? get weight => 0;

  @override
  void connect() {
    _connected = true;
    onconnect!();
  }

  @override
  void disconnect() => _connected = false;

  @override
  bool send(dynamic message) {
    sent.add(message.toString());
    return true;
  }

  @override
  bool isConnected() => _connected;

  @override
  bool isConnecting() => false;

  void receive(String message) => ondata!(message);

  List<String> responses(int code, String cseq) => sent
      .where((String m) =>
          m.startsWith('SIP/2.0 $code ') && m.contains('\r\nCSeq: $cseq\r\n'))
      .toList();

  List<String> requests(String method) =>
      sent.where((String m) => m.startsWith('$method ')).toList();
}

/// Answers every offer at once and reports ICE gathering complete.
class _FakePeerConnection implements RTCPeerConnection {
  RTCSessionDescription? _local;

  @override
  Function(RTCIceGatheringState state)? onIceGatheringState;

  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) async {}

  @override
  Future<RTCSessionDescription> createAnswer(
          [Map<String, dynamic>? constraints]) async =>
      RTCSessionDescription(_sdp, 'answer');

  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {
    _local = description;
    onIceGatheringState
        ?.call(RTCIceGatheringState.RTCIceGatheringStateComplete);
  }

  @override
  Future<RTCSessionDescription?> getLocalDescription() async => _local;

  @override
  RTCSignalingState? get signalingState =>
      RTCSignalingState.RTCSignalingStateStable;

  @override
  Future<void> close() async {}

  @override
  Future<void> dispose() async {}

  // Other handler setters the session assigns are no-ops.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeMediaStream implements MediaStream {
  @override
  List<MediaStreamTrack> getTracks() => <MediaStreamTrack>[];

  @override
  List<MediaStreamTrack> getAudioTracks() => <MediaStreamTrack>[];

  @override
  List<MediaStreamTrack> getVideoTracks() => <MediaStreamTrack>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const String _callId = 'reinvite-before-ack';
const String _sdp = 'v=0\r\n'
    'o=- 1 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    't=0 0\r\n'
    'm=audio 20000 UDP/TLS/RTP/SAVPF 0\r\n'
    'c=IN IP4 127.0.0.1\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'a=sendrecv\r\n';

String _request(String method, int cseq, String branch,
    {String? toTag, String? body}) {
  String to = '<sip:100@127.0.0.1>${toTag != null ? ';tag=$toTag' : ''}';
  return '$method sip:100@127.0.0.1 SIP/2.0\r\n'
      'Via: SIP/2.0/WSS pbx.invalid;branch=z9hG4bK$branch\r\n'
      'Max-Forwards: 69\r\n'
      'To: $to\r\n'
      'From: <sip:200@127.0.0.1>;tag=fromtag1\r\n'
      'Call-ID: $_callId\r\n'
      'CSeq: $cseq $method\r\n'
      'Contact: <sip:200@pbx.invalid;transport=ws>\r\n'
      '${body != null ? 'Content-Type: application/sdp\r\n' : ''}'
      'Content-Length: ${body?.length ?? 0}\r\n'
      '\r\n'
      '${body ?? ''}';
}

String _toTag(String response) =>
    RegExp(r'\r\nTo: [^\r]*;tag=([^;\r]+)').firstMatch(response)!.group(1)!;

/// One incoming call on a started UA whose app accepts every re-INVITE.
class _Call {
  _Call(FakeAsync async) {
    RTCSession.peerConnectionFactory =
        (Map<String, dynamic> _, Map<String, dynamic> __) async =>
            _FakePeerConnection();
    addTearDown(() => RTCSession.peerConnectionFactory = createPeerConnection);

    config.Settings settings = config.Settings();
    settings.sockets = <SIPUASocketInterface>[socket];
    settings.uri = URI.parse('sip:100@127.0.0.1');
    settings.password = '100';
    settings.register = false;
    settings.transportType = TransportType.WS;
    UA ua = UA(settings);
    ua.on(EventNewRTCSession(), (EventNewRTCSession event) {
      session = event.session;
      session!.on(EventCallConfirmed(), (EventCallConfirmed _) => confirmed++);
      session!.on(EventCallEnded(), ended.add);
      session!.on(EventReInvite(), (EventReInvite event) {
        event.callback!(<String, dynamic>{});
      });
    });
    ua.start();
    async.flushMicrotasks();
  }

  final _FakeSocket socket = _FakeSocket();
  RTCSession? session;
  int confirmed = 0;
  final List<EventCallEnded> ended = <EventCallEnded>[];

  /// Delivers INVITE 1, answers it and returns the To-tag of the 200 OK.
  String answerInvite(FakeAsync async) {
    socket.receive(_request('INVITE', 1, 'inv1', body: _sdp));
    async.flushMicrotasks();
    session!.answer(<String, dynamic>{'mediaStream': _FakeMediaStream()});
    async.flushMicrotasks();
    List<String> ok = socket.responses(200, '1 INVITE');
    expect(ok, hasLength(1));
    expect(session!.state, RtcSessionState.waitingForAck);
    return _toTag(ok.single);
  }
}

List<void Function()> testFunctions = <void Function()>[
  () => test(
          'RTCSession: a re-INVITE that overtakes the ACK of the previous 2xx confirms the session',
          () {
        fakeAsync((FakeAsync async) {
          _Call call = _Call(async);
          String toTag = call.answerInvite(async);

          // The PBX's re-INVITE 2 reaches the app before its ACK 1.
          call.socket
              .receive(_request('INVITE', 2, 'inv2', toTag: toTag, body: _sdp));
          async.flushMicrotasks();
          expect(call.confirmed, 1,
              reason: 're-INVITE did not confirm the call');
          expect(call.socket.responses(200, '2 INVITE'), hasLength(1),
              reason: 'no 200 OK to the re-INVITE');
          expect(call.socket.responses(403, '2 INVITE'), isEmpty);

          // The overtaken ACK 1 arrives late and changes nothing, then ACK 2.
          call.socket.receive(_request('ACK', 1, 'ack1', toTag: toTag));
          async.flushMicrotasks();
          expect(call.session!.state, RtcSessionState.waitingForAck);
          call.socket.receive(_request('ACK', 2, 'ack2', toTag: toTag));
          async.flushMicrotasks();
          expect(call.session!.state, RtcSessionState.confirmed);

          // Past Timer H (32 s): no BYE, the call is still up.
          async.elapse(const Duration(seconds: 40));
          expect(call.socket.requests('BYE'), isEmpty);
          expect(call.ended, isEmpty);
          expect(call.session!.isEnded(), isFalse);
          expect(call.confirmed, 1);
          expect(call.socket.responses(200, '1 INVITE'), hasLength(1),
              reason: '200 OK 1 still retransmitted after the re-INVITE');
        });
      }),
];
