import 'dart:convert';

/// A single cache record stored in Hive.
///
/// [body] holds either the raw response string (encryption off)
/// or Base64 AES-256-GCM ciphertext (encryption on).
class CacheEntry {
  final String key;
  final String body;
  final int statusCode;
  final Map<String, String> headers;
  final DateTime createdAt;
  final DateTime expiresAt;
  final bool isEncrypted;
  final String? iv;
  int hitCount;
  DateTime lastAccessedAt;

  CacheEntry({
    required this.key,
    required this.body,
    required this.statusCode,
    required this.headers,
    required this.createdAt,
    required this.expiresAt,
    required this.isEncrypted,
    this.iv,
    this.hitCount = 0,
    DateTime? lastAccessedAt,
  }) : lastAccessedAt = lastAccessedAt ?? createdAt;

  bool get isExpired => DateTime.now().toUtc().isAfter(expiresAt);
  Duration get age => DateTime.now().toUtc().difference(createdAt);
  Duration get staleFor =>
      isExpired ? DateTime.now().toUtc().difference(expiresAt) : Duration.zero;

  Map<String, dynamic> toMap() => {
        'key': key,
        'body': body,
        'statusCode': statusCode,
        'headers': headers,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt.toIso8601String(),
        'isEncrypted': isEncrypted,
        if (iv != null) 'iv': iv,
        'hitCount': hitCount,
        'lastAccessedAt': lastAccessedAt.toIso8601String(),
      };

  factory CacheEntry.fromMap(Map<dynamic, dynamic> map) => CacheEntry(
        key: map['key'] as String,
        body: map['body'] as String,
        statusCode: map['statusCode'] as int,
        headers: Map<String, String>.from(map['headers'] as Map),
        createdAt: DateTime.parse(map['createdAt'] as String),
        expiresAt: DateTime.parse(map['expiresAt'] as String),
        isEncrypted: map['isEncrypted'] as bool? ?? false,
        iv: map['iv'] as String?,
        hitCount: map['hitCount'] as int? ?? 0,
        lastAccessedAt: map['lastAccessedAt'] != null
            ? DateTime.parse(map['lastAccessedAt'] as String)
            : null,
      );

  String toJson() => jsonEncode(toMap());
  factory CacheEntry.fromJson(String source) =>
      CacheEntry.fromMap(jsonDecode(source) as Map<String, dynamic>);

  CacheEntry copyWith({int? hitCount, DateTime? lastAccessedAt}) => CacheEntry(
        key: key,
        body: body,
        statusCode: statusCode,
        headers: headers,
        createdAt: createdAt,
        expiresAt: expiresAt,
        isEncrypted: isEncrypted,
        iv: iv,
        hitCount: hitCount ?? this.hitCount,
        lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
      );
}
