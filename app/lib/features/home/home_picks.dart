import '../../data/models/models.dart';

/// What the provider added last, newest first, when it says when that was.
///
/// [dated] tells the heading which of the two it is showing: a playlist that
/// gives no dates keeps the provider's own order, and must not be called new.
({List<T> items, bool dated}) newestFirst<T>(List<T> items, String Function(T) added) {
  final stamps = <(int, T)>[];
  for (final item in items) {
    final stamp = int.tryParse(added(item));
    if (stamp != null && stamp > 0) stamps.add((stamp, item));
  }
  if (stamps.isEmpty) return (items: items, dated: false);
  stamps.sort((a, b) => b.$1.compareTo(a.$1));
  return (items: [for (final stamp in stamps) stamp.$2], dated: true);
}

/// The channels worth a place on Home: the favourites, then the ones watched
/// last, then the top of the list so that a new playlist is not met by a gap.
///
/// [own] is false when only that last resort is left.
({List<Channel> channels, bool own}) homeChannels({
  required List<Channel> channels,
  required List<String> favorites,
  required List<String> watched,
  required bool Function(String categoryId) isHidden,
  int limit = 12,
}) {
  final ids = <String>{...favorites, ...watched};
  final visible = channels.where((channel) => !isHidden(channel.categoryId));
  if (ids.isNotEmpty) {
    final known = {
      for (final channel in visible)
        if (ids.contains('${channel.streamId}')) '${channel.streamId}': channel,
    };
    final own = [for (final id in ids) ?known[id]];
    if (own.isNotEmpty) return (channels: own.take(limit).toList(), own: true);
  }
  return (channels: visible.take(limit).toList(), own: false);
}

/// The first picture in a provider's `backdrop_path`, which arrives as one
/// address, as several with commas, or as a list printed with its brackets.
String firstBackdrop(String raw) {
  final first = raw.replaceAll(RegExp(r'[\[\]"]'), '').split(',').first.trim();
  return first.startsWith('http://') || first.startsWith('https://') ? first : '';
}

/// `48 min left`, or the hours with it once there is one.
String timeLeft(WatchProgress progress) {
  final minutes = (progress.duration - progress.position).inMinutes;
  if (minutes < 1) return 'Nearly finished';
  if (minutes < 60) return '$minutes min left';
  return '${minutes ~/ 60} h ${minutes % 60} min left';
}
