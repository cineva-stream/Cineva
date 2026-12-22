import '../../../download/domain/models/download_item.dart';

/// Unified next-episode candidate supporting both online streaming and
/// offline downloaded episodes (including cross-season transitions).
class NextEpisodeCandidate {
  final int season;
  final int episode;
  final String title;
  final String? stillPath;
  final String? localStillPath;
  final bool isOffline;
  final DownloadItem? offlineItem;

  const NextEpisodeCandidate({
    required this.season,
    required this.episode,
    required this.title,
    this.stillPath,
    this.localStillPath,
    required this.isOffline,
    this.offlineItem,
  });
}
