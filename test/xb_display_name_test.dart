import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/widgets/xb_display_name.dart';
import '../lib/widgets/xb_reaction_picker.dart';

void main() {
  testWidgets('built-in emoji is rendered and an empty choice removes it',
      (tester) async {
    Widget view(Map person) => MaterialApp(
          home: Center(
            child: SizedBox(
              width: 110,
              child: XbDisplayName(
                'Длинное имя собеседника',
                dio: null,
                person: person,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        );
    await tester.pumpWidget(view({
      'id': 17,
      'name_emojis': ['👍']
    }));
    expect(find.text('👍'), findsOneWidget);
    await tester.pumpWidget(view({'id': 17, 'name_emojis': []}));
    expect(find.text('👍'), findsNothing);
    await tester.pumpWidget(view({
      'id': 17,
      'is_deleted': true,
      'name_emojis': ['👍']
    }));
    expect(find.text('👍'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom emoji uses the authenticated user media URL once',
      (tester) async {
    const uuid = '01234567-9876-1234-abcd-123456789abc';
    final pixels = base64Decode(
        'UklGRjIAAABXRUJQVlA4ICYAAACQAQCdASoCAAIAAgA0JaACdLoAA5gA/vDo9/uDM+rscPm+x7McAA==');
    final requests = <RequestOptions>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://xaneo.example/api/v1/'));
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      handler.resolve(Response<List<int>>(
          requestOptions: request, statusCode: 200, data: pixels));
    }));
    const person = {
      'id': 17,
      'name_emojis': ['[xe:$uuid]']
    };
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        XbDisplayName('Имя', dio: dio, person: person),
        XbDisplayName('Другое отображение', dio: dio, person: person),
      ]),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(XbReactionGlyph), findsNWidgets(2));
    expect(requests, hasLength(1));
    expect(find.byType(Image), findsNWidgets(2));
    expect(requests.single.uri.path, '/api/expressions/media/$uuid/');
    expect(requests.single.uri.queryParameters,
        {'kind': 'emoji', 'user': '17', 'still': '1'});
    expect(requests.single.followRedirects, false);
    expect(find.text(uuid), findsNothing);
  });

  test('channel and unattributed forwarded identities do not reveal a person',
      () {
    expect(
        xbMessagePerson({
          'chat_id': 'channel_42',
          'author': {'id': 1}
        }),
        isNull);
    expect(
        xbForwardedPerson({'original_author_id': 1, 'show_attribution': false}),
        isNull);
    expect(
        xbContactPerson({
          'contact_user_id': 2,
          'contact_user_name_emojis': ['👍']
        })['name_emojis'],
        ['👍']);
  });

  testWidgets(
      'falls back to the original protected WebP if the poster is absent',
      (tester) async {
    const uuid = '01234567-9876-1234-abcd-123456789abc';
    final pixels = base64Decode(
        'UklGRjIAAABXRUJQVlA4ICYAAACQAQCdASoCAAIAAgA0JaACdLoAA5gA/vDo9/uDM+rscPm+x7McAA==');
    final requests = <RequestOptions>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://xaneo.example/api/v1/'));
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final poster = request.uri.queryParameters['still'] == '1';
      handler.resolve(Response<List<int>>(
        requestOptions: request,
        statusCode: poster ? 404 : 200,
        data: poster ? null : pixels,
      ));
    }));
    await tester.pumpWidget(MaterialApp(
      home: XbDisplayName('Имя', dio: dio, person: const {
        'id': 17,
        'name_emojis': [uuid],
      }),
    ));
    await tester.pumpAndSettle();
    expect(requests.map((request) => request.uri.queryParameters['still']),
        ['1', null]);
    expect(
        requests
            .every((request) => request.uri.queryParameters['user'] == '17'),
        isTrue);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text(uuid), findsNothing);
  });
}
