// ============================================================
//  main.dart - Anneannem icin Klasik Takvim + Color Picker
//
//  GÜNCELLEMELER (v3):
//    1. BİLDİRİM İZNİ: Android 13+ (API 33+) için runtime
//       POST_NOTIFICATIONS izni eklendi.
//       - _requestNotificationPermission() fonksiyonu eklendi.
//       - initNotifications() içinde otomatik tetiklenir.
//       - _addReminder() çağrılmadan önce izin kontrol edilir;
//         izin yoksa kullanıcıya dialog gösterilir.
//    2. EXACT ALARM İZNİ: Android 12+ (API 31+) için
//       SCHEDULE_EXACT_ALARM izninin var olup olmadığı kontrol
//       edilir; yoksa sistem ayarlarına yönlendirme yapılır.
//    3. priority: Priority.high + importance: Importance.max
//       AndroidNotificationDetails'de zaten mevcuttu, korundu.
//    4. Widget tıklama PendingIntent: MainActivity.kt üzerinden
//       zaten çalışıyor; Dart tarafında _saveForWidget()'a
//       açıklama eklendi.
//    5. Diğer tüm kod orijinal haliyle korundu.
// ============================================================

import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

// ============================================================
// BOLUM 1 - Bildirim Yoneticisi
// ============================================================

final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

// --------------------------------------------------------
// Android 13+ (API 33) Bildirim İzni İsteği
//
// POST_NOTIFICATIONS çalışma zamanı izni; bu fonksiyon
// olmadan bildirimler susturulur, hiç gösterilmez.
// İzin zaten verilmişse sistem dialog açmaz (idempotent).
// --------------------------------------------------------
Future<bool> _requestNotificationPermission() async {
  if (!Platform.isAndroid) return true;

  final plugin = notificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  if (plugin == null) return false;

  // Android 13+ (API 33) için runtime izni iste
  final granted = await plugin.requestNotificationsPermission();
  return granted ?? false;
}

// --------------------------------------------------------
// Android 12+ (API 31) Exact Alarm İzni Kontrolü
//
// SCHEDULE_EXACT_ALARM veya USE_EXACT_ALARM izni olmadan
// zonedSchedule() ile ayarlanan hatırlatıcılar tam saatinde
// çalışmaz. Bu fonksiyon izin durumunu kontrol eder.
// --------------------------------------------------------
Future<bool> _canScheduleExactAlarms() async {
  if (!Platform.isAndroid) return true;
  final plugin = notificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  if (plugin == null) return false;
  return await plugin.canScheduleExactNotifications() ?? false;
}

Future<void> initNotifications() async {
  const AndroidInitializationSettings androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');

  const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: true,
    requestSoundPermission: true,
  );

  const InitializationSettings initSettings = InitializationSettings(
    android: androidSettings,
    iOS: iosSettings,
  );

  await notificationsPlugin.initialize(settings: initSettings);

  // --------------------------------------------------------
  // Notification Channel oluştur (Android 8.0+ zorunlu)
  // --------------------------------------------------------
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'reminder_channel',
    'Hatirlaticilar',
    description: 'Takvim hatirlaticilari',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  await notificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(channel);

  // --------------------------------------------------------
  // Android 13+ (API 33) bildirim iznini başlangıçta iste.
  // İzin daha önce verilmişse sistem dialog göstermez.
  // --------------------------------------------------------
  await _requestNotificationPermission();
}

// --------------------------------------------------------
// Hatırlatıcı kurulmadan önce izin durumunu doğrulayan
// ve gerekirse kullanıcıya izin dialog'u gösteren fonksiyon.
//
// Parametre:
//   context  → Dialog göstermek için BuildContext
//   onGranted → İzin verildikten / zaten varsa çalışacak callback
// --------------------------------------------------------
Future<void> ensureNotificationPermission({
  required BuildContext context,
  required Future<void> Function() onGranted,
}) async {
  final granted = await _requestNotificationPermission();

  if (granted) {
    // İzin var: exact alarm iznini de kontrol et
    final canExact = await _canScheduleExactAlarms();
    if (!canExact && context.mounted) {
      // Exact alarm izni yoksa kullanıcıyı uyar
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tam Zamanlı Hatırlatıcı'),
          content: const Text(
            'Hatırlatıcıların tam saatinde çalışması için '
            '"Tam Zamanlı Alarmlar" iznine ihtiyaç var.\n\n'
            'Ayarlar → Uygulamalar → Takvimim → İzinler '
            'yolundan etkinleştirin.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
    }
    await onGranted();
    return;
  }

  // İzin reddedildi: kullanıcıya açıklayıcı dialog göster
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Bildirim İzni Gerekli'),
      content: const Text(
        'Hatırlatıcıların çalışabilmesi için bildirim iznine '
        'ihtiyaç var. Lütfen izni verin.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Vazgeç'),
        ),
        ElevatedButton(
          onPressed: () async {
            Navigator.pop(ctx);
            // Tekrar iste (kullanıcı daha önce "Reddet" demişse
            // sistem tekrar göstermeyebilir — bu normal davranış)
            final retryGranted = await _requestNotificationPermission();
            if (retryGranted) await onGranted();
          },
          child: const Text('İzin Ver'),
        ),
      ],
    ),
  );
}

Future<void> scheduleReminder({
  required int id,
  required String title,
  required DateTime scheduledDate,
}) async {
  if (scheduledDate.isBefore(DateTime.now())) return;

  final tz.TZDateTime tzDate = tz.TZDateTime.from(scheduledDate, tz.local);

  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    'reminder_channel',
    'Hatirlaticilar',
    channelDescription: 'Takvim hatirlaticilari',
    importance: Importance.max, // Heads-up bildirimi için zorunlu
    priority: Priority.high, // Bildirimin önceliği en yüksek
    playSound: true,
    enableVibration: true,
    fullScreenIntent: false,
  );

  const NotificationDetails notifDetails = NotificationDetails(
    android: androidDetails,
    iOS: DarwinNotificationDetails(),
  );

  await notificationsPlugin.zonedSchedule(
    id: id,
    title: 'Hatırlatıcı',
    body: title,
    scheduledDate: tzDate,
    notificationDetails: notifDetails,
    androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
  );
}

Future<void> cancelReminder(int id) async {
  await notificationsPlugin.cancel(id: id);
}

// ============================================================
// BOLUM 2 - Ozel Palet & Font Sabit Verileri
// ============================================================

class AppPalette {
  final String name;
  final Color background;
  final Color surface;
  final Color text;
  final Color accent;

  const AppPalette({
    required this.name,
    required this.background,
    required this.surface,
    required this.text,
    required this.accent,
  });

  Color get accentText =>
      accent.computeLuminance() > 0.35 ? Colors.black87 : Colors.white;

  Map<String, int> toMap() => {
    'bg': background.value,
    'sf': surface.value,
    'tx': text.value,
    'ac': accent.value,
  };

  static AppPalette fromMap(Map<String, int> m, String name) => AppPalette(
    name: name,
    background: Color(m['bg']!),
    surface: Color(m['sf']!),
    text: Color(m['tx']!),
    accent: Color(m['ac']!),
  );
}

const List<AppPalette> kPresetPalettes = [
  AppPalette(
    name: 'Pastel Pembe',
    background: Color(0xFFFFF0F5),
    surface: Color(0xFFFFE4EF),
    text: Color(0xFF5C2D44),
    accent: Color(0xFFE91E8C),
  ),
  AppPalette(
    name: 'Pastel Mavi',
    background: Color(0xFFF0F6FF),
    surface: Color(0xFFDEEBFF),
    text: Color(0xFF1A2D5A),
    accent: Color(0xFF2979FF),
  ),
  AppPalette(
    name: 'Pastel Yesil',
    background: Color(0xFFF0FFF4),
    surface: Color(0xFFD6F5E3),
    text: Color(0xFF1B4332),
    accent: Color(0xFF00C853),
  ),
  AppPalette(
    name: 'Pastel Lila',
    background: Color(0xFFF5F0FF),
    surface: Color(0xFFE8DAFF),
    text: Color(0xFF3B1F6E),
    accent: Color(0xFF7C4DFF),
  ),
  AppPalette(
    name: 'Pastel Turuncu',
    background: Color(0xFFFFF8F0),
    surface: Color(0xFFFFE5C8),
    text: Color(0xFF5C2E00),
    accent: Color(0xFFFF6D00),
  ),
  AppPalette(
    name: 'Pastel Kırmızı',
    background: Color.fromARGB(255, 0, 0, 0),
    surface: Color.fromARGB(255, 228, 86, 86),
    text: Color.fromARGB(255, 216, 210, 228),
    accent: Color.fromARGB(255, 131, 4, 4),
  ),
  AppPalette(
    name: 'Pastel Mor',
    background: Color.fromARGB(255, 0, 0, 0),
    surface: Color.fromARGB(255, 163, 118, 208),
    text: Color.fromARGB(255, 216, 210, 228),
    accent: Color.fromARGB(255, 155, 57, 201),
  ),
  AppPalette(
    name: 'Pastel KoyuYesil',
    background: Color.fromARGB(255, 0, 0, 0),
    surface: Color.fromARGB(255, 100, 101, 99),
    text: Color.fromARGB(255, 245, 243, 247),
    accent: Color.fromARGB(255, 10, 56, 77),
  ),
  AppPalette(
    name: 'Pastel KoyuMavi',
    background: Color.fromARGB(255, 0, 0, 0),
    surface: Color.fromARGB(255, 102, 63, 94),
    text: Color.fromARGB(255, 216, 210, 228),
    accent: Color.fromARGB(255, 41, 2, 23),
  ),
  AppPalette(
    name: 'Pastel Sari',
    background: Color.fromARGB(255, 0, 0, 0),
    surface: Color.fromARGB(255, 24, 40, 24),
    text: Color.fromARGB(255, 216, 210, 228),
    accent: Color.fromARGB(255, 6, 24, 1),
  ),
];

class FontLevel {
  final String label;
  final double base;
  const FontLevel(this.label, this.base);
}

const List<FontLevel> kFontLevels = [
  FontLevel('Küçük Font', 20),
  FontLevel('Normal Font', 27),
  FontLevel('Büyük Font', 34),
];

const Map<String, String> kSpecialDays = {
  '01-01': 'Yılbaşı 🎊',
  '03-08': 'Dünya Kadınlar Günü 🌹',
  '03-18': 'Çanakkale Zaferi 🇹🇷',
  '04-23': '23 Nisan Ulusal Egemenlik ve Çocuk Bayramı 🎈',
  '05-01': 'Emek ve Dayanışma Günü 🛠️',
  '05-11': 'Anneler Günü ❤️',
  '05-19': '19 Mayıs Atatürk\'ü Anma, Gençlik ve Spor Bayramı 🏃‍♂️',
  '06-15': 'Babalar Günü 👨‍',
  '07-15': 'Demokrasi ve Milli Birlik Günü 🇹🇷',
  '08-30': '30 Ağustos Zafer Bayramı ⚔️',
  '10-29': '29 Ekim Cumhuriyet Bayramı 🇹🇷',
  '11-10': '10 Kasım Atatürk\'ü Anma Günü 🕊️',
  '11-24': 'Öğretmenler Günü 📚',
  '12-31': 'Yılbaşı Gecesi ✨',
};

// ============================================================
// BOLUM 3 - ThemeModel (Renk + Font + SharedPreferences)
// ============================================================

class ThemeModel extends ChangeNotifier {
  AppPalette _palette = kPresetPalettes[0];
  int _fontIndex = 2;

  AppPalette get palette => _palette;
  FontLevel get font => kFontLevels[_fontIndex];
  int get fontIndex => _fontIndex;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _fontIndex = prefs.getInt('fontIndex') ?? 2;

    final bg = prefs.getInt('color_bg');
    final sf = prefs.getInt('color_sf');
    final tx = prefs.getInt('color_tx');
    final ac = prefs.getInt('color_ac');

    if (bg != null && sf != null && tx != null && ac != null) {
      _palette = AppPalette(
        name: 'Özel',
        background: Color(bg),
        surface: Color(sf),
        text: Color(tx),
        accent: Color(ac),
      );
    } else {
      _palette = kPresetPalettes[0];
    }

    notifyListeners();
  }

  Future<void> setPresetPalette(AppPalette p) async {
    _palette = p;
    notifyListeners();
    await _saveColors();
    await _saveForWidget();
  }

  Future<void> setColor({
    Color? background,
    Color? surface,
    Color? text,
    Color? accent,
  }) async {
    _palette = AppPalette(
      name: 'Özel',
      background: background ?? _palette.background,
      surface: surface ?? _palette.surface,
      text: text ?? _palette.text,
      accent: accent ?? _palette.accent,
    );
    notifyListeners();
    await _saveColors();
    await _saveForWidget();
  }

  Future<void> _saveColors() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('color_bg', _palette.background.value);
    await prefs.setInt('color_sf', _palette.surface.value);
    await prefs.setInt('color_tx', _palette.text.value);
    await prefs.setInt('color_ac', _palette.accent.value);
  }

  // MethodChannel: Android tarafına widget güncelleme broadcast'i gönderir.
  // TakvimWidget.kt içindeki PendingIntent sayesinde widget'a tıklanınca
  // MainActivity açılır — bu kanal sadece renk/font değişimlerini iletir.
  static const _widgetChannel = MethodChannel(
    'com.example.flutter_application_1/widget',
  );

  Future<void> _saveForWidget() async {
    // --------------------------------------------------------
    // Widget renk + font senkronizasyonu
    //
    // KRİTİK: Dart Color.value 32-bit UNSIGNED int (ör: 0xFFFFF0F5).
    // Android SharedPreferences.getInt() bunu SIGNED okur → negatif
    // değer → renk bozulur. ÇÖZÜM: Kotlin tarafı getLong() kullanır.
    // --------------------------------------------------------
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('widget_bg', _palette.background.value);
    await prefs.setInt('widget_ac', _palette.accent.value);
    await prefs.setInt('widget_tx', _palette.text.value);
    await prefs.setInt('fontIndex', _fontIndex);

    try {
      await _widgetChannel.invokeMethod('updateWidget');
    } catch (_) {
      // MethodChannel henüz kurulmamışsa (ör: ilk açılış) sessizce geç.
    }
  }

  Future<void> setFont(int i) async {
    _fontIndex = i;
    notifyListeners();
    await _saveColors();
    await _saveForWidget();
  }
}

// ============================================================
// BOLUM 4 - Hatirlatici Modeli
// ============================================================

class Reminder {
  final int id;
  final String text;
  final DateTime dateTime;

  Reminder({required this.id, required this.text, required this.dateTime});

  String toStorageString() => '$id|||$text|||${dateTime.toIso8601String()}';

  static Reminder? fromStorageString(String s) {
    final p = s.split('|||');
    if (p.length != 3) return null;
    return Reminder(
      id: int.tryParse(p[0]) ?? 0,
      text: p[1],
      dateTime: DateTime.tryParse(p[2]) ?? DateTime.now(),
    );
  }
}

class ReminderStorage {
  static const _key = 'reminders';

  static Future<List<Reminder>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key) ?? [])
        .map(Reminder.fromStorageString)
        .whereType<Reminder>()
        .toList();
  }

  static Future<void> save(List<Reminder> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      list.map((r) => r.toStorageString()).toList(),
    );
  }
}

// ============================================================
// BOLUM 5 - main()
// ============================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('tr_TR', null);
  tz.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));

  // initNotifications() içinde POST_NOTIFICATIONS izni otomatik istenir
  await initNotifications();

  final themeModel = ThemeModel();
  await themeModel.load();

  runApp(
    ChangeNotifierProvider.value(
      value: themeModel,
      child: const AnneanneTakvimApp(),
    ),
  );
}

// ============================================================
// BOLUM 6 - Kok Widget
// ============================================================

class AnneanneTakvimApp extends StatelessWidget {
  const AnneanneTakvimApp({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ThemeModel>().palette;
    return MaterialApp(
      title: 'Takvimim',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.light(
          primary: p.accent,
          secondary: p.accent,
          surface: p.surface,
          onSurface: p.text,
          onPrimary: p.accentText,
        ),
        scaffoldBackgroundColor: p.background,
        cardColor: p.surface,
      ),
      home: const HomeScreen(),
    );
  }
}

// ============================================================
// BOLUM 7 - Ana Ekran (Material 3 NavigationBar)
// ============================================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  List<Reminder> _reminders = [];
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadReminders();
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    super.dispose();
  }

  Future<void> _loadReminders() async {
    final list = await ReminderStorage.load();
    setState(() => _reminders = list);
  }

  // --------------------------------------------------------
  // Hatırlatıcı eklemeden önce bildirim iznini kontrol et.
  // ensureNotificationPermission() izin yoksa kullanıcıya
  // dialog gösterir; izin verildikten sonra scheduleReminder()
  // çağrılır.
  // --------------------------------------------------------
  Future<void> _addReminder(Reminder r) async {
    await ensureNotificationPermission(
      context: context,
      onGranted: () async {
        _reminders.add(r);
        await ReminderStorage.save(_reminders);
        await scheduleReminder(
          id: r.id,
          title: r.text,
          scheduledDate: r.dateTime,
        );
        setState(() {});
      },
    );
  }

  Future<void> _deleteReminder(int id) async {
    _reminders.removeWhere((r) => r.id == id);
    await ReminderStorage.save(_reminders);
    await cancelReminder(id);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeModel>();
    final p = theme.palette;

    return Scaffold(
      body: SafeArea(
        child: _tabIndex == 0
            ? CalendarTab(
                now: _now,
                reminders: _reminders,
                onAddReminder: _addReminder,
                onDeleteReminder: _deleteReminder,
              )
            : const SettingsTab(),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        backgroundColor: p.surface,
        indicatorColor: p.accent.withOpacity(0.15),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: theme.font.base * (selected ? 0.55 : 0.50),
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: selected ? p.accent : p.text.withOpacity(0.5),
          );
        }),
        destinations: [
          NavigationDestination(
            icon: Icon(
              Icons.calendar_month_rounded,
              color: p.text.withOpacity(0.4),
            ),
            selectedIcon: Icon(Icons.calendar_month_rounded, color: p.accent),
            label: 'Takvim',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_rounded, color: p.text.withOpacity(0.4)),
            selectedIcon: Icon(Icons.settings_rounded, color: p.accent),
            label: 'Ayarlar',
          ),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 8 - Takvim Sekmesi (Klasik Grid Gorünümü)
// ============================================================

class CalendarTab extends StatefulWidget {
  final DateTime now;
  final List<Reminder> reminders;
  final Future<void> Function(Reminder) onAddReminder;
  final Future<void> Function(int) onDeleteReminder;

  const CalendarTab({
    super.key,
    required this.now,
    required this.reminders,
    required this.onAddReminder,
    required this.onDeleteReminder,
  });

  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  late int _viewYear;
  late int _viewMonth;
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    _viewYear = widget.now.year;
    _viewMonth = widget.now.month;
    _selectedDay = DateTime(widget.now.year, widget.now.month, widget.now.day);
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _prevMonth() {
    setState(() {
      if (_viewMonth == 1) {
        _viewMonth = 12;
        _viewYear--;
      } else {
        _viewMonth--;
      }
      _selectedDay = null;
    });
  }

  void _nextMonth() {
    setState(() {
      if (_viewMonth == 12) {
        _viewMonth = 1;
        _viewYear++;
      } else {
        _viewMonth++;
      }
      _selectedDay = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeModel>();
    final p = theme.palette;
    final font = theme.font;

    final selectedReminders = _selectedDay == null
        ? <Reminder>[]
        : widget.reminders
              .where((r) => _sameDay(r.dateTime, _selectedDay!))
              .toList();

    return SingleChildScrollView(
      child: Column(
        children: [
          _ClockHeader(now: widget.now, palette: p, font: font),
          _MonthHeader(
            year: _viewYear,
            month: _viewMonth,
            palette: p,
            font: font,
            onPrev: _prevMonth,
            onNext: _nextMonth,
          ),
          _WeekdayRow(palette: p, font: font),
          _CalendarGrid(
            year: _viewYear,
            month: _viewMonth,
            today: widget.now,
            selectedDay: _selectedDay,
            reminders: widget.reminders,
            palette: p,
            font: font,
            onDayTap: (day) {
              setState(() => _selectedDay = day);
              _showAddSheet(context, day);
            },
            onDayLongPress: (day) {
              setState(() => _selectedDay = day);
            },
          ),
          const Divider(height: 1),
          _DayDetailPanel(
            selectedDay: _selectedDay,
            reminders: selectedReminders,
            palette: p,
            font: font,
            onAdd: () {
              if (_selectedDay != null) {
                _showAddSheet(context, _selectedDay!);
              }
            },
            onDelete: widget.onDeleteReminder,
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------
  // Hatırlatıcı ekleme bottom sheet — izin kontrolü
  // _addReminder() içinde ensureNotificationPermission()
  // üzerinden yapılıyor. Burada ekstra kontrol gerekmez.
  // --------------------------------------------------------
  void _showAddSheet(BuildContext context, DateTime day) {
    final theme = context.read<ThemeModel>();
    final p = theme.palette;
    final font = theme.font;
    final textCtrl = TextEditingController();
    TimeOfDay selTime = TimeOfDay.now();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${DateFormat('d MMMM', 'tr_TR').format(day)} için Hatırlatıcı',
                style: TextStyle(
                  fontSize: font.base * 0.75,
                  fontWeight: FontWeight.bold,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: textCtrl,
                style: TextStyle(fontSize: font.base * 0.72, color: p.text),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: 'Örn: Doktor Randevusu',
                  hintStyle: TextStyle(
                    fontSize: font.base * 0.65,
                    color: p.text.withOpacity(0.4),
                  ),
                  filled: true,
                  fillColor: p.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () async {
                  final picked = await showTimePicker(
                    context: ctx,
                    initialTime: selTime,
                  );
                  if (picked != null) setS(() => selTime = picked);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.access_time_rounded,
                        color: p.accent,
                        size: font.base * 0.85,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Saat: ${selTime.format(ctx)}',
                        style: TextStyle(
                          fontSize: font.base * 0.7,
                          color: p.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.accentText,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () async {
                    final text = textCtrl.text.trim();
                    if (text.isEmpty) return;
                    final dt = DateTime(
                      day.year,
                      day.month,
                      day.day,
                      selTime.hour,
                      selTime.minute,
                    );
                    final r = Reminder(
                      id: DateTime.now().millisecondsSinceEpoch % 100000,
                      text: text,
                      dateTime: dt,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    await widget.onAddReminder(r);
                  },
                  child: Text(
                    'Kaydet',
                    style: TextStyle(
                      fontSize: font.base * 0.75,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// BOLUM 9 - Saat & Tarih Basligi
// ============================================================

class _ClockHeader extends StatelessWidget {
  final DateTime now;
  final AppPalette palette;
  final FontLevel font;

  const _ClockHeader({
    required this.now,
    required this.palette,
    required this.font,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final timeStr = DateFormat('HH:mm').format(now);
    final secondStr = DateFormat('ss').format(now);
    final dateStr = DateFormat('d MMMM EEEE', 'tr_TR').format(now);

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: p.accent,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: p.accent.withOpacity(0.35),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        timeStr,
                        style: TextStyle(
                          fontSize: font.base * 2.0,
                          fontWeight: FontWeight.w800,
                          color: p.accentText,
                          letterSpacing: 2,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6, left: 4),
                        child: Text(
                          ':$secondStr',
                          style: TextStyle(
                            fontSize: font.base * 0.9,
                            fontWeight: FontWeight.w400,
                            color: p.accentText.withOpacity(0.7),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dateStr,
                    style: TextStyle(
                      fontSize: font.base * 0.7,
                      fontWeight: FontWeight.w500,
                      color: p.accentText.withOpacity(0.9),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: font.base * 1.8,
            height: font.base * 1.8,
            child: Icon(
              Icons.calendar_today_rounded,
              color: p.accentText.withOpacity(0.8),
              size: font.base * 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 10 - Ay Başlığı
// ============================================================

class _MonthHeader extends StatelessWidget {
  final int year;
  final int month;
  final AppPalette palette;
  final FontLevel font;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _MonthHeader({
    required this.year,
    required this.month,
    required this.palette,
    required this.font,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final monthStr = DateFormat(
      'MMMM yyyy',
      'tr_TR',
    ).format(DateTime(year, month));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: onPrev,
            icon: Icon(
              Icons.chevron_left_rounded,
              color: p.accent,
              size: font.base * 1.2,
            ),
          ),
          Text(
            monthStr.replaceAllMapped(RegExp(r'[iışğüöç]'), (m) {
              const tr = {
                'i': 'İ',
                'ı': 'I',
                'ş': 'Ş',
                'ğ': 'Ğ',
                'ü': 'Ü',
                'ö': 'Ö',
                'ç': 'Ç',
              };
              return tr[m[0]] ?? m[0]!;
            }).toUpperCase(),
            style: TextStyle(
              fontSize: font.base * 0.72,
              fontWeight: FontWeight.w700,
              color: p.text,
              letterSpacing: 1.2,
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: Icon(
              Icons.chevron_right_rounded,
              color: p.accent,
              size: font.base * 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 11 - Haftanın Günleri Satırı
// ============================================================

class _WeekdayRow extends StatelessWidget {
  final AppPalette palette;
  final FontLevel font;

  const _WeekdayRow({required this.palette, required this.font});

  @override
  Widget build(BuildContext context) {
    const days = ['Pt', 'Sa', 'Ça', 'Pe', 'Cu', 'Ct', 'Pz'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: List.generate(7, (i) {
          final isSunday = i == 6;
          return Expanded(
            child: Center(
              child: Text(
                days[i],
                style: TextStyle(
                  fontSize: font.base * 0.58,
                  fontWeight: FontWeight.w700,
                  color: isSunday
                      ? palette.accent
                      : palette.text.withOpacity(0.5),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ============================================================
// BOLUM 12 - Takvim Izgara
// ============================================================

class _CalendarGrid extends StatelessWidget {
  final int year;
  final int month;
  final DateTime today;
  final DateTime? selectedDay;
  final List<Reminder> reminders;
  final AppPalette palette;
  final FontLevel font;
  final void Function(DateTime) onDayTap;
  final void Function(DateTime) onDayLongPress;

  const _CalendarGrid({
    required this.year,
    required this.month,
    required this.today,
    required this.selectedDay,
    required this.reminders,
    required this.palette,
    required this.font,
    required this.onDayTap,
    required this.onDayLongPress,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final firstDay = DateTime(year, month, 1);
    // Pazartesi = 0 bazlı
    int startWeekday = firstDay.weekday - 1;
    final daysInMonth = DateUtils.getDaysInMonth(year, month);
    final totalCells = (startWeekday + daysInMonth + 6) ~/ 7 * 7;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          childAspectRatio: 1.0,
        ),
        itemCount: totalCells,
        itemBuilder: (ctx, index) {
          final dayNum = index - startWeekday + 1;
          if (dayNum < 1 || dayNum > daysInMonth) {
            return const SizedBox.shrink();
          }
          final day = DateTime(year, month, dayNum);
          final isToday = _sameDay(day, today);
          final isSelected = selectedDay != null && _sameDay(day, selectedDay!);
          final isSunday = day.weekday == DateTime.sunday;
          final hasReminder = reminders.any((r) => _sameDay(r.dateTime, day));
          final specialKey =
              '${month.toString().padLeft(2, '0')}-${dayNum.toString().padLeft(2, '0')}';
          final isSpecial = kSpecialDays.containsKey(specialKey);

          Color bgColor = Colors.transparent;
          Color textColor = isSunday ? p.accent : p.text;

          if (isToday) {
            bgColor = p.accent;
            textColor = p.accentText;
          } else if (isSelected) {
            bgColor = p.accent.withOpacity(0.18);
            textColor = p.accent;
          }

          return GestureDetector(
            onTap: () => onDayTap(day),
            onLongPress: () => onDayLongPress(day),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    '$dayNum',
                    style: TextStyle(
                      fontSize: font.base * 0.62,
                      fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                  if (isSpecial && !isToday)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: p.accent.withOpacity(0.7),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  if (hasReminder)
                    Positioned(
                      bottom: 2,
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isToday
                              ? p.accentText.withOpacity(0.8)
                              : p.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================
// BOLUM 13 - Gun Detay Paneli
// ============================================================

class _DayDetailPanel extends StatelessWidget {
  final DateTime? selectedDay;
  final List<Reminder> reminders;
  final AppPalette palette;
  final FontLevel font;
  final VoidCallback onAdd;
  final Future<void> Function(int) onDelete;

  const _DayDetailPanel({
    required this.selectedDay,
    required this.reminders,
    required this.palette,
    required this.font,
    required this.onAdd,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;

    if (selectedDay == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Gün seçmek için takvime dokunun',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: font.base * 0.65,
            color: p.text.withOpacity(0.4),
          ),
        ),
      );
    }

    final dayStr = DateFormat('d MMMM EEEE', 'tr_TR').format(selectedDay!);
    final specialKey =
        '${selectedDay!.month.toString().padLeft(2, '0')}-'
        '${selectedDay!.day.toString().padLeft(2, '0')}';
    final special = kSpecialDays[specialKey];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dayStr,
                      style: TextStyle(
                        fontSize: font.base * 0.75,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    if (special != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        special,
                        style: TextStyle(
                          fontSize: font.base * 0.65,
                          color: p.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: onAdd,
                icon: Icon(Icons.add_rounded, size: font.base * 0.8),
                label: Text(
                  'Ekle',
                  style: TextStyle(fontSize: font.base * 0.6),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.accentText,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
          if (reminders.isEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Bu güne ait hatırlatıcı yok.',
              style: TextStyle(
                fontSize: font.base * 0.62,
                color: p.text.withOpacity(0.4),
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            ...reminders.map(
              (r) => _ReminderTile(
                reminder: r,
                palette: p,
                font: font,
                onDelete: () => onDelete(r.id),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReminderTile extends StatelessWidget {
  final Reminder reminder;
  final AppPalette palette;
  final FontLevel font;
  final VoidCallback onDelete;

  const _ReminderTile({
    required this.reminder,
    required this.palette,
    required this.font,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final timeStr = DateFormat('HH:mm').format(reminder.dateTime);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: p.accent.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              timeStr,
              style: TextStyle(
                fontSize: font.base * 0.65,
                fontWeight: FontWeight.w700,
                color: p.accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              reminder.text,
              style: TextStyle(fontSize: font.base * 0.68, color: p.text),
            ),
          ),
          IconButton(
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              color: p.text.withOpacity(0.4),
              size: font.base * 0.9,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 14 - Ayarlar Sekmesi
// ============================================================

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeModel>();
    final p = theme.palette;
    final font = theme.font;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Görünüm Ayarları',
            style: TextStyle(
              fontSize: font.base * 0.9,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 20),

          _SectionTitle(text: 'Hazır Renkler', p: p, font: font),
          const SizedBox(height: 12),

          // MOR FOTOĞRAFTAKİ PROFESYONEL PALET DÜZENİ
          // TAM OLARAK FOTOĞRAFTAKİ GİBİ: BİRLEŞİK, 3 RENKLİ PALET DÜZENİ
          SizedBox(
            height: font.base * 2.6, // Yükseklik mor fotoğraftaki gibi
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: kPresetPalettes.length,
              itemBuilder: (ctx, i) {
                final preset = kPresetPalettes[i];
                final selected = preset.name == p.name;
                return GestureDetector(
                  onTap: () => theme.setPresetPalette(preset),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(right: 12),
                    width: font.base * 2.6, // Kareye yakın dikey kartlar
                    decoration: BoxDecoration(
                      color: preset.surface, // Temel renk Kart yüzeyi
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? p.text : p.text.withOpacity(0.12),
                        width: selected ? 2.8 : 1,
                      ),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: p.text.withOpacity(0.15),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : [],
                    ),
                    // İşte o 3 dikey şerit (Tam fotoğraf düzeni)
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        children: [
                          // 1. Şerit: Arka Plan Rengi
                          Expanded(
                            flex: 1,
                            child: Container(color: preset.background),
                          ),
                          // 2. Şerit: Yüzey (Kart) Rengi
                          Expanded(
                            flex: 1,
                            child: Container(color: preset.surface),
                          ),
                          // 3. Şerit: Vurgu Rengi (Mor fotoğraftaki gibi)
                          Expanded(
                            flex: 1,
                            child: Container(color: preset.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 28),

          _SectionTitle(text: 'Temayı Ayarla', p: p, font: font),
          const SizedBox(height: 12),

          _ColorPickerRow(
            label: 'Arka Plan',
            currentColor: p.background,
            palette: p,
            font: font,
            onChanged: (c) => theme.setColor(background: c),
          ),
          const SizedBox(height: 10),
          _ColorPickerRow(
            label: 'Yüzey (Kart)',
            currentColor: p.surface,
            palette: p,
            font: font,
            onChanged: (c) => theme.setColor(surface: c),
          ),
          const SizedBox(height: 10),
          _ColorPickerRow(
            label: 'Yazı Rengi',
            currentColor: p.text,
            palette: p,
            font: font,
            onChanged: (c) => theme.setColor(text: c),
          ),
          const SizedBox(height: 10),
          _ColorPickerRow(
            label: 'Vurgu Rengi',
            currentColor: p.accent,
            palette: p,
            font: font,
            onChanged: (c) => theme.setColor(accent: c),
          ),

          const SizedBox(height: 28),

          _SectionTitle(text: 'Yazı Boyutu', p: p, font: font),
          const SizedBox(height: 12),
          ...List.generate(kFontLevels.length, (i) {
            final level = kFontLevels[i];
            final selected = i == theme.fontIndex;
            return GestureDetector(
              onTap: () => theme.setFont(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: selected ? p.accent : p.surface,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: p.accent.withOpacity(0.3),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : [],
                ),
                child: Row(
                  children: [
                    Text(
                      level.label,
                      style: TextStyle(
                        fontSize: level.base * 0.72,
                        fontWeight: FontWeight.w600,
                        color: selected ? p.accentText : p.text,
                      ),
                    ),
                    const Spacer(),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        color: p.accentText,
                        size: level.base * 0.9,
                      ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 32),
          Center(
            child: Text(
              'Anneanneme sevgilerimle... 💖',
              style: TextStyle(
                fontSize: font.base * 0.55,
                color: p.text.withOpacity(0.4),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 15 - Renk Sec Satiri (flutter_colorpicker entegrasyonu)
// ============================================================

class _ColorPickerRow extends StatelessWidget {
  final String label;
  final Color currentColor;
  final AppPalette palette;
  final FontLevel font;
  final void Function(Color) onChanged;

  const _ColorPickerRow({
    required this.label,
    required this.currentColor,
    required this.palette,
    required this.font,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return GestureDetector(
      onTap: () => _showColorPicker(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: currentColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.text.withOpacity(0.15), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: currentColor.withOpacity(0.4),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: font.base * 0.68,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
            ),
            Icon(
              Icons.colorize_rounded,
              color: p.accent,
              size: font.base * 0.85,
            ),
          ],
        ),
      ),
    );
  }

  void _showColorPicker(BuildContext context) {
    Color tempColor = currentColor;
    final p = palette;
    final font = this.font;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '$label Seç',
          style: TextStyle(
            fontSize: font.base * 0.75,
            fontWeight: FontWeight.bold,
            color: p.text,
          ),
        ),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: tempColor,
            onColorChanged: (c) => tempColor = c,
            pickerAreaHeightPercent: 0.7,
            displayThumbColor: true,
            enableAlpha: false,
            labelTypes: const [],
            hexInputBar: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'İptal',
              style: TextStyle(
                color: p.text.withOpacity(0.5),
                fontSize: font.base * 0.65,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.accentText,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              onChanged(tempColor);
              Navigator.pop(ctx);
            },
            child: Text(
              'Tamam',
              style: TextStyle(
                fontSize: font.base * 0.65,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// BOLUM 16 - Yardimci Widget'lar
// ============================================================

class _SectionTitle extends StatelessWidget {
  final String text;
  final AppPalette p;
  final FontLevel font;

  const _SectionTitle({
    required this.text,
    required this.p,
    required this.font,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: font.base * 0.75,
      fontWeight: FontWeight.w700,
      color: p.text.withOpacity(0.7),
    ),
  );
}
