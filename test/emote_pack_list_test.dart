import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:matrix/matrix.dart';

class _Client extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};

  @override
  UserId? get userID => UserId('@me:example.org');

  final writes = <String>[];
  bool fail = false;

  @override
  Future<void> setAccountData(
    String userId,
    String type,
    Map<String, Object?> content,
  ) async {
    if (fail) throw Exception('offline');
    writes.add(type);
  }
}

const _a = (roomId: '!a:example.org', stateKey: '');
const _b = (roomId: '!b:example.org', stateKey: 'cats');

void main() {
  late _Client client;

  setUp(() {
    client = _Client();
    client.accountData[enabledEmotePacksType] = BasicEvent(
      type: enabledEmotePacksType,
      content: {
        'rooms': {
          '!a:example.org': {
            '': {'custom': true},
          },
        },
        'other': 'kept',
      },
    );
  });

  Map<String, Object?> rooms(String type) =>
      client.accountData[type]!.content['rooms'] as Map<String, Object?>;

  test('packs enabled before this list existed are listed', () {
    expect(listedEmotePacks(client), {_a});
    expect(enabledEmotePacks(client), {_a});
  });

  test('turning a pack off keeps it in the list', () async {
    await setEmotePackEnabled(client, _a, false);
    expect(enabledEmotePacks(client), isEmpty);
    expect(listedEmotePacks(client), {_a});
    expect(client.accountData[enabledEmotePacksType]!.content['other'], 'kept');

    await setEmotePackEnabled(client, _a, true);
    expect(enabledEmotePacks(client), {_a});
  });

  test('enabling a pack adds it to both lists', () async {
    await setEmotePackEnabled(client, _b, true);
    expect(enabledEmotePacks(client), {_a, _b});
    expect(listedEmotePacks(client), {_a, _b});
    expect(rooms(enabledEmotePacksType)['!a:example.org'], {
      '': {'custom': true},
    });
    expect(rooms(knownEmotePacksType), {
      '!b:example.org': {'cats': <String, Object?>{}},
    });
  });

  test('removing a pack turns it off and forgets it', () async {
    await setEmotePackEnabled(client, _b, true);
    client.writes.clear();
    await forgetEmotePack(client, _b);
    expect(listedEmotePacks(client), {_a});
    expect(client.writes, [enabledEmotePacksType, knownEmotePacksType]);

    client.writes.clear();
    await forgetEmotePack(client, _b);
    expect(client.writes, isEmpty);
  });

  test('the pack order is saved and survives other changes', () async {
    await setEmotePackEnabled(client, _b, true);
    await setEmotePackOrder(client, [_b, _a]);
    expect(emotePackOrder(client), [_b, _a]);

    await setEmotePackEnabled(client, _b, false);
    expect(emotePackOrder(client), [_b, _a]);

    await forgetEmotePack(client, _b);
    expect(emotePackOrder(client), [_a]);
  });

  test('a failed save puts the old order back', () async {
    await setEmotePackOrder(client, [_a, _b]);
    client.fail = true;
    final saving = setEmotePackOrder(client, [_b, _a]);
    expect(emotePackOrder(client), [_b, _a]);
    await expectLater(saving, throwsException);
    expect(emotePackOrder(client), [_a, _b]);
  });
}
