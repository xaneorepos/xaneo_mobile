import 'dart:convert';

import 'package:cryptography/cryptography.dart';

const pendingStructuredMessagePrefix = 'temp_structured_';
const structuredConfirmationTimeout = Duration(seconds: 30);

bool isStructuredMessageType(Object? type) =>
    type == 'poll' || type == 'todo_list';

bool isPendingStructuredMessage(String id) =>
    id.startsWith(pendingStructuredMessagePrefix);

bool isStructuredMessageSelfReference(
  Object? type,
  String? replyToId,
  String? structuredId,
) =>
    isStructuredMessageType(type) &&
    replyToId != null &&
    replyToId == structuredId;

/// Both WebSocket and history return the ciphertext submitted by the sender.
/// Hash it to match the exact send without storing a second copy of the payload.
Future<String> pendingStructuredMessageId(String ciphertext) async {
  final hash = await Sha256().hash(utf8.encode(ciphertext));
  return '$pendingStructuredMessagePrefix${base64Url.encode(hash.bytes)}';
}
