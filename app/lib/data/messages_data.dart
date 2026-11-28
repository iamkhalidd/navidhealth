/// Demo message threads for the desktop Messages page. Demo data only.
library;

class ChatLine {
  const ChatLine(this.text, this.time, {this.mine = false});
  final String text;
  final String time;
  final bool mine;
}

class Conversation {
  const Conversation({
    required this.doctorId,
    required this.status,
    required this.time,
    required this.lines,
    this.files = const [],
  });

  final String doctorId;

  /// e.g. "Online · replies in ~5 min".
  final String status;

  /// When the last message came, for the list.
  final String time;
  final List<ChatLine> lines;

  /// (kind, name), e.g. ('PDF', 'Lipid panel request').
  final List<(String, String)> files;
}

const conversations = <Conversation>[
  Conversation(
    doctorId: 'adeyemi',
    status: 'Online · replies in ~5 min',
    time: '9:07',
    lines: [
      ChatLine(
        'Hi Amara, how is the chest tightness today compared to yesterday?',
        '9:02 AM',
      ),
      ChatLine(
        'Better. It only comes when I climb stairs now.',
        '9:05 AM',
        mine: true,
      ),
      ChatLine(
        'Good. Please keep taking the aspirin and do this blood test before '
            'Thursday.',
        '9:07 AM',
      ),
    ],
    files: [
      ('PDF', 'Lipid panel request'),
      ('Rx', 'Aspirin 75 mg prescription'),
    ],
  ),
  Conversation(
    doctorId: 'bello',
    status: 'In consults until 1 PM',
    time: 'Mon',
    lines: [
      ChatLine(
        'Is it fine to keep exercising lightly?',
        'Mon 4:10 PM',
        mine: true,
      ),
      ChatLine(
        'Yes, walking is fine. Avoid heavy lifting. We will talk more at '
            'your consult.',
        'Mon 5:02 PM',
      ),
    ],
  ),
  Conversation(
    doctorId: 'lin',
    status: 'Offline · back tomorrow',
    time: '19 Nov',
    lines: [
      ChatLine(
        'Your receipt and notes are attached. Write down your blood pressure '
            'each morning this week.',
        '19 Nov',
      ),
    ],
    files: [('PDF', 'Consult notes, 19 Nov')],
  ),
];

Conversation? conversationFor(String doctorId) {
  for (final c in conversations) {
    if (c.doctorId == doctorId) return c;
  }
  return null;
}

/// Today's medicines on the desktop home.
const todaysMeds = <(String, String, String)>[
  ('asp', 'Aspirin 75 mg', 'After breakfast'),
  ('aml', 'Amlodipine 5 mg', 'Evening'),
];
