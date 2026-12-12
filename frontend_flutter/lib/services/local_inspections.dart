import 'dart:convert';

/// An inspection kept on this phone only: works with no server and no
/// sign-in. Checks made while it is active are tagged with its id.
class LocalInspection {
  final String id; // 'L-...'
  final String number; // e.g. INS-20261212-01
  final String title;
  final String platform;
  final String serialNumber;
  final String location;
  final String remarks;
  final DateTime createdAt;
  final String createdBy;
  String status; // open | completed | escalated
  String signedBy;
  DateTime? signedAt;
  String signRemarks;

  LocalInspection({
    required this.id, required this.number, this.title = '', this.platform = '',
    this.serialNumber = '', this.location = '', this.remarks = '',
    required this.createdAt, this.createdBy = '', this.status = 'open',
    this.signedBy = '', this.signedAt, this.signRemarks = '',
  });

  bool get isOpen => status == 'open';

  String get label {
    final parts = [title, platform, serialNumber].where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? number : parts.join(' - ');
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'number': number, 'title': title, 'platform': platform,
        'serial_number': serialNumber, 'location': location, 'remarks': remarks,
        'created_at': createdAt.toIso8601String(), 'created_by': createdBy,
        'status': status, 'signed_by': signedBy,
        'signed_at': signedAt?.toIso8601String(), 'sign_remarks': signRemarks,
      };

  factory LocalInspection.fromJson(Map<String, dynamic> j) => LocalInspection(
        id: j['id'] as String, number: j['number'] as String? ?? '',
        title: j['title'] as String? ?? '', platform: j['platform'] as String? ?? '',
        serialNumber: j['serial_number'] as String? ?? '',
        location: j['location'] as String? ?? '', remarks: j['remarks'] as String? ?? '',
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
        createdBy: j['created_by'] as String? ?? '', status: j['status'] as String? ?? 'open',
        signedBy: j['signed_by'] as String? ?? '',
        signedAt: DateTime.tryParse(j['signed_at'] as String? ?? ''),
        signRemarks: j['sign_remarks'] as String? ?? '',
      );

  static List<LocalInspection> decodeList(String raw) {
    try {
      return (jsonDecode(raw) as List)
          .map((e) => LocalInspection.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  static String encodeList(List<LocalInspection> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());
}
