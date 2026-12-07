class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.createdAt,
    this.readAt,
    this.link,
  });

  final String id;
  final String type;
  final String title;
  final String message;
  final DateTime createdAt;
  final DateTime? readAt;
  final String? link;

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.tryParse('${json['createdAt']}');
    final readAt = json['readAt'] == null
        ? null
        : DateTime.tryParse('${json['readAt']}');
    if (json['_id'] is! String || createdAt == null ||
        json['title'] is! String || json['message'] is! String) {
      throw const FormatException('The notification response was invalid.');
    }
    return AppNotification(
      id: json['_id'] as String,
      type: json['type'] as String? ?? 'GENERAL',
      title: json['title'] as String,
      message: json['message'] as String,
      createdAt: createdAt.toLocal(),
      readAt: readAt?.toLocal(),
      link: json['link'] as String?,
    );
  }
}
