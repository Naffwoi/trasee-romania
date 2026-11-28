import 'package:timeago/timeago.dart' as timeago;

/// Romanian relative-time messages with proper diacritics and grammar.
///
/// Replaces `timeago.RoMessages` which omits diacritics (`acum o luna`).
class HiikoRoTimeagoMessages implements timeago.LookupMessages {
  const HiikoRoTimeagoMessages();

  @override
  String prefixAgo() => 'acum';

  @override
  String prefixFromNow() => 'peste';

  @override
  String suffixAgo() => '';

  @override
  String suffixFromNow() => '';

  @override
  String lessThanOneMinute(int seconds) => 'o clipă';

  @override
  String aboutAMinute(int minutes) => 'un minut';

  @override
  String minutes(int minutes) =>
      minutes >= 20 ? '$minutes de minute' : '$minutes minute';

  @override
  String aboutAnHour(int minutes) => 'o oră';

  @override
  String hours(int hours) => hours >= 20 ? '$hours de ore' : '$hours ore';

  @override
  String aDay(int hours) => 'o zi';

  @override
  String days(int days) {
    if (days == 7) return 'o săptămână';
    return days >= 20 ? '$days de zile' : '$days zile';
  }

  @override
  String aboutAMonth(int days) => 'o lună';

  @override
  String months(int months) => '$months luni';

  @override
  String aboutAYear(int year) => 'un an';

  @override
  String years(int years) => years >= 20 ? '$years de ani' : '$years ani';

  @override
  String wordSeparator() => ' ';
}

bool _hiikoRoTimeagoRegistered = false;

/// Registers [HiikoRoTimeagoMessages] for both `'ro'` and `'ro_RO'`.
void registerHiikoRoTimeago() {
  if (_hiikoRoTimeagoRegistered) return;
  const messages = HiikoRoTimeagoMessages();
  timeago.setLocaleMessages('ro', messages);
  timeago.setLocaleMessages('ro_RO', messages);
  _hiikoRoTimeagoRegistered = true;
}
