enum ReminderSlot {
  morning,
  afternoon,
  night;

  int get baseNotificationId => switch (this) {
    ReminderSlot.morning => 1000,
    ReminderSlot.afternoon => 2000,
    ReminderSlot.night => 3000,
  };

  int notificationIdForDayOffset(int dayOffset) =>
      baseNotificationId + dayOffset;

  String get title => switch (this) {
    ReminderSlot.morning => 'Breakfast Expense Reminder',
    ReminderSlot.afternoon => 'Lunch Expense Reminder',
    ReminderSlot.night => 'Dinner Expense Reminder',
  };

  String get label => switch (this) {
    ReminderSlot.morning => 'Morning (Breakfast)',
    ReminderSlot.afternoon => 'Afternoon (Lunch)',
    ReminderSlot.night => 'Night (Dinner)',
  };

  String get androidIconResource => switch (this) {
    ReminderSlot.morning => 'ic_stat_breakfast',
    ReminderSlot.afternoon => 'ic_stat_lunch',
    ReminderSlot.night => 'ic_stat_dinner',
  };

  String get channelId => switch (this) {
    ReminderSlot.morning => 'daily_breakfast_reminders',
    ReminderSlot.afternoon => 'daily_lunch_reminders',
    ReminderSlot.night => 'daily_dinner_reminders',
  };

  String get channelName => switch (this) {
    ReminderSlot.morning => 'Breakfast Reminders',
    ReminderSlot.afternoon => 'Lunch Reminders',
    ReminderSlot.night => 'Dinner Reminders',
  };

  String get channelDescription => switch (this) {
    ReminderSlot.morning => 'Daily morning reminders to log breakfast expenses',
    ReminderSlot.afternoon => 'Daily afternoon reminders to log lunch expenses',
    ReminderSlot.night => 'Daily night reminders to log dinner expenses',
  };
}

/// Provides 30 unique daily reminder messages per meal slot without repeating
/// any message during a 30-day cycle.
class ReminderMessageRepository {
  const ReminderMessageRepository();

  static const int cycleLengthDays = 30;

  static const List<String> morningMessages = <String>[
    'Good morning! Have you recorded your breakfast expense today?',
    'Start your day organized. Update your breakfast spending.',
    'Breakfast is done? Remember to log the expense!',
    'A fresh day, a fresh record. Add your breakfast expense.',
    "Keep your budget updated. Record this morning's breakfast.",
    "Don't miss the little expenses. Log your breakfast today.",
    'Your daily budget starts here. Update your breakfast expense.',
    'Morning reminder! Have you added your breakfast spending?',
    "Take a moment to record today's breakfast expense.",
    'Stay on top of your money. Log your breakfast.',
    'Breakfast check! Keep your expense journal updated.',
    'A small expense matters too. Record your breakfast.',
    'Make today financially organized. Add your breakfast expense.',
    'Good morning! Your breakfast spending deserves a record.',
    'Keep your financial diary fresh. Update breakfast expenses.',
    'Start smart today. Have you logged your breakfast?',
    'Your expense tracker is ready. Add your morning spending.',
    "Don't forget breakfast! Record what you spent.",
    'Build a better budget, one breakfast entry at a time.',
    'Morning check-in! Update your breakfast transaction.',
    "Record today's first meal expense and stay organized.",
    'Every entry counts. Add your breakfast spending.',
    'Make expense tracking a morning habit. Log breakfast.',
    'Your morning budget check starts now. Update breakfast.',
    'Breakfast expense pending? Take a moment to record it.',
    "Keep your records accurate. Add this morning's expense.",
    'A quick reminder to update your breakfast spending.',
    'Track today, plan better tomorrow. Log your breakfast.',
    'Start the day with organized finances. Record breakfast.',
    'One more day of smart tracking! Add your breakfast expense.',
  ];

  static const List<String> afternoonMessages = <String>[
    'Lunch break! Have you recorded your lunch expense?',
    "Keep your budget updated. Add today's lunch spending.",
    "Lunch is done? Don't forget to log the expense.",
    'A quick afternoon check: update your lunch expense.',
    'Stay organized. Record what you spent on lunch.',
    'Your midday spending matters. Add it to your tracker.',
    "Take a moment to log today's lunch expense.",
    'Afternoon reminder! Keep your expense journal updated.',
    'Have you added your lunch transaction today?',
    'Track your spending before the day gets busy.',
    'Lunch expense pending? Update it now.',
    'Small expenses add up. Remember to record lunch.',
    'Keep your daily budget accurate. Log your lunch.',
    'Midday money check! Update your lunch spending.',
    "Your expense tracker needs today's lunch entry.",
    'Make expense tracking a daily habit. Record lunch.',
    "Don't let lunch spending go unrecorded.",
    'Keep your finances organized. Add your lunch expense.',
    "A little reminder to update today's lunch transaction.",
    'Lunch is another entry in your financial journal.',
    'Stay consistent with your budget. Record lunch today.',
    'Have you tracked your midday spending yet?',
    'Update your lunch expense and keep your records complete.',
    'Your daily spending summary starts with accurate entries.',
    'Pause for a moment and record your lunch expense.',
    "Make every transaction count. Log today's lunch.",
    'Keep track of where your money goes. Add lunch spending.',
    'Afternoon check-in! Have you updated your expenses?',
    'Record your lunch today for a clearer budget.',
    'Stay on track! Add your midday expense now.',
  ];

  static const List<String> nightMessages = <String>[
    'Dinner is done? Remember to record your expense.',
    'End your day organized. Update your dinner spending.',
    "Night reminder! Have you logged today's dinner expense?",
    'Complete your daily expense journal with your dinner entry.',
    'Before you relax, remember to record dinner spending.',
    "Keep today's records complete. Add your dinner expense.",
    'Your final meal expense deserves a place in your tracker.',
    'Wrap up the day by updating your dinner transaction.',
    "A quick reminder to record tonight's dinner expense.",
    'Complete today\'s budget tracking. Log your dinner.',
    'Have you added your dinner spending today?',
    'End the day with accurate financial records.',
    "Don't forget the final expense of the day. Record dinner.",
    'Your daily spending summary is waiting for the dinner entry.',
    'Dinner expense pending? Take a moment to update it.',
    'Keep your money organized, one day at a time.',
    "Make tonight's final expense entry before calling it a day.",
    "Your expense journal needs today's dinner record.",
    'Record dinner spending and keep your budget up to date.',
    'Close the day with a complete expense record.',
    'Every meal counts. Add your dinner expense.',
    "Take a moment to finish today's expense tracking.",
    "Today's spending deserves a complete record. Log dinner.",
    'A final budget check: update your dinner expense.',
    "Stay consistent. Record tonight's meal spending.",
    "Finish your financial diary with today's dinner entry.",
    'One final reminder to update your dinner transaction.',
    "Track today's expenses before starting a new day.",
    'Keep your daily records complete. Log your dinner.',
    "Great job tracking today! Don't forget your dinner expense.",
  ];

  List<String> messagesForSlot(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => morningMessages,
    ReminderSlot.afternoon => afternoonMessages,
    ReminderSlot.night => nightMessages,
  };

  /// Computes a deterministic 0..29 day index using local calendar dates
  /// normalized to date-only UTC so DST 23h/25h days never shift the cycle.
  int dayIndexForDate({
    required DateTime cycleStartDate,
    required DateTime targetDate,
  }) {
    final DateTime startDay = DateTime.utc(
      cycleStartDate.year,
      cycleStartDate.month,
      cycleStartDate.day,
    );
    final DateTime targetDay = DateTime.utc(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final int daysElapsed = targetDay.difference(startDay).inDays;
    return ((daysElapsed % cycleLengthDays) + cycleLengthDays) %
        cycleLengthDays;
  }

  String messageFor({
    required ReminderSlot slot,
    required DateTime cycleStartDate,
    required DateTime targetDate,
  }) {
    final List<String> pool = messagesForSlot(slot);
    final int index = dayIndexForDate(
      cycleStartDate: cycleStartDate,
      targetDate: targetDate,
    );
    return pool[index];
  }
}
