import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/home/home_picks.dart';

void main() {
  const channels = [
    Channel(streamId: 1, name: 'One', categoryId: 'a'),
    Channel(streamId: 2, name: 'Two', categoryId: 'a'),
    Channel(streamId: 3, name: 'Three', categoryId: 'locked'),
    Channel(streamId: 4, name: 'Four', categoryId: 'a'),
  ];
  List<String> names(List<Channel> channels) => [for (final c in channels) c.name];
  bool hidden(String id) => id == 'locked';

  test('favourites come first, then what was watched last, each once', () {
    final picks = homeChannels(
      channels: channels,
      favorites: ['4'],
      watched: ['2', '4'],
      isHidden: hidden,
    );
    expect(names(picks.channels), ['Four', 'Two']);
    expect(picks.own, isTrue);
  });

  test('a hidden channel is not put on show, even as a favourite', () {
    final picks =
        homeChannels(channels: channels, favorites: ['3'], watched: [], isHidden: hidden);
    expect(names(picks.channels), ['One', 'Two', 'Four']);
    expect(picks.own, isFalse);
  });

  test('the newest lead, and a playlist without dates keeps its order', () {
    const old = Movie(streamId: 1, name: 'Old', added: '99');
    const recent = Movie(streamId: 2, name: 'Recent', added: '1000');
    const undated = Movie(streamId: 3, name: 'Undated');
    final dated = newestFirst([old, undated, recent], (m) => m.added);
    expect([for (final m in dated.items) m.name], ['Recent', 'Old']);
    expect(dated.dated, isTrue);
    expect(newestFirst([undated], (m) => m.added).dated, isFalse);
  });

  test('a backdrop is read from every shape a panel sends', () {
    expect(firstBackdrop('[http://a/1.jpg, http://a/2.jpg]'), 'http://a/1.jpg');
    expect(firstBackdrop('https://a/1.jpg'), 'https://a/1.jpg');
    expect(firstBackdrop('[]'), isEmpty);
    expect(firstBackdrop('null'), isEmpty);
  });

  test('the time left is said the way a person would', () {
    WatchProgress at(int minutes) => WatchProgress(
          id: '1',
          kind: 'movie',
          title: '',
          position: Duration(minutes: minutes),
          duration: const Duration(minutes: 130),
          updatedAt: DateTime(2027),
        );
    expect(timeLeft(at(0)), '2 h 10 min left');
    expect(timeLeft(at(82)), '48 min left');
    expect(timeLeft(at(130)), 'Nearly finished');
  });
}
