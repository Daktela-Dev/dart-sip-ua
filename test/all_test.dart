import 'test_classes.dart' as Classes;
import 'test_digest_authentication.dart' as DigestAuthentication;
import 'test_incoming_request_reply.dart' as IncomingRequestReply;
import 'test_normalize_target.dart' as NormalizeTarget;
import 'test_parser.dart' as Parser;
import 'test_rtc_session_answer_cancel.dart' as RTCSessionAnswerCancel;
import 'test_rtc_session_reinvite_before_ack.dart'
    as RTCSessionReinviteBeforeAck;
import 'test_websocket.dart' as Websocket;

void main() {
  for (Function func in Classes.testFunctions) {
    func();
  }
  for (Function func in Parser.testFunctions) {
    func();
  }
  for (Function func in NormalizeTarget.testFunctions) {
    func();
  }
  for (Function func in RTCSessionAnswerCancel.testFunctions) {
    func();
  }
  for (Function func in RTCSessionReinviteBeforeAck.testFunctions) {
    func();
  }
  for (Function func in IncomingRequestReply.testFunctions) {
    func();
  }
  for (Function func in DigestAuthentication.testFunctions) {
    func();
  }
  //for (Function _func in Websocket.testFunctions) {
  //func();
  //}
}
