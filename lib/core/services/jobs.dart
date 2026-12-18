/// Persistent record of an agent run as a job, for the Automation → Jobs view
/// and the inbox progress note. A run keeps going while the user switches
/// conversations or panels; this record lets them find it again.
class BackgroundJob {
  final String id;
  final String conversationId;
  String title;
  String status; // running | completed | failed | cancelled | interrupted
  final DateTime startedAt;
  DateTime? finishedAt;
  int steps;
  String lastTool;
  String summary;

  BackgroundJob({
    required this.id,
    required this.conversationId,
    required this.title,
    this.status = 'running',
    required this.startedAt,
    this.finishedAt,
    this.steps = 0,
    this.lastTool = '',
    this.summary = '',
  });

  bool get active => status == 'running';
  bool get resumable => status == 'interrupted' || status == 'failed';

  Duration get duration => (finishedAt ?? DateTime.now()).difference(startedAt);

  void finish(String status, {String summary = ''}) {
    this.status = status;
    finishedAt = DateTime.now().toUtc();
    if (summary.isNotEmpty) this.summary = summary;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'conversationId': conversationId,
    'title': title,
    'status': status,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'finishedAt': finishedAt?.toUtc().toIso8601String(),
    'steps': steps,
    'lastTool': lastTool,
    'summary': summary,
  };

  factory BackgroundJob.fromJson(Map<String, dynamic> json) => BackgroundJob(
    id: '${json['id'] ?? ''}',
    conversationId: '${json['conversationId'] ?? ''}',
    title: '${json['title'] ?? ''}',
    status: '${json['status'] ?? 'completed'}',
    startedAt:
        DateTime.tryParse('${json['startedAt']}')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    finishedAt: DateTime.tryParse('${json['finishedAt']}')?.toUtc(),
    steps: (json['steps'] as num?)?.toInt() ?? 0,
    lastTool: '${json['lastTool'] ?? ''}',
    summary: '${json['summary'] ?? ''}',
  );
}
