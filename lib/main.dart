import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// بدون أي حزم خارجية: الاتصال بـ Supabase عبر REST مباشرة،
// حتى ينجح البناء حتى لو أُعيد إنشاء مشروع أندرويد من الصفر.
const String supabaseUrl = 'https://oapuddsaszhnmernkowu.supabase.co';
const String supabaseKey = 'sb_publishable_gqxmW0Xk6klDzLobAWmZog_hqMV9Es0';

void main() {
  runApp(const SudanRateApp());
}

class SudanRateApp extends StatelessWidget {
  const SudanRateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'سعر السودان',
      theme: ThemeData(colorSchemeSeed: Colors.green, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class CurrencyRate {
  final String name;
  final String code;
  final String flag;
  double? buyValue;
  double? sellValue;
  String get buy => formatNumber(buyValue);
  String get sell => formatNumber(sellValue);

  CurrencyRate({required this.name, required this.code, required this.flag});
}

String formatNumber(num? value) {
  if (value == null || value <= 0) return '--';
  final rounded = value >= 100 ? value.round() : (value * 100).round() / 100;
  final parts = rounded.toString().split('.');
  final whole = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(',');
    buffer.write(whole[i]);
  }
  if (parts.length > 1 && parts[1] != '0') {
    buffer.write('.${parts[1].padRight(2, '0').substring(0, 2)}');
  }
  return buffer.toString();
}

double? parseRate(dynamic value) {
  final number = value is num
      ? value.toDouble()
      : double.tryParse(value.toString());
  return (number == null || number <= 0) ? null : number;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<CurrencyRate> currencies = [
    CurrencyRate(name: 'الريال السعودي', code: 'SAR', flag: '🇸🇦'),
    CurrencyRate(name: 'الدولار الأمريكي', code: 'USD', flag: '🇺🇸'),
    CurrencyRate(name: 'الجنيه المصري', code: 'EGP', flag: '🇪🇬'),
  ];

  bool loading = false;
  String? error;
  DateTime? lastFetched;
  Timer? refreshTimer;
  bool showingCache = false;
  final TextEditingController amountController = TextEditingController(
    text: '100',
  );
  String selectedCode = 'SAR';
  bool convertToSudanese = true;

  @override
  void initState() {
    super.initState();

    loadCache().then((_) => fetchRates());

    refreshTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => fetchRates(),
    );
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    amountController.dispose();
    super.dispose();
  }

  Future<void> loadCache() async {
    try {
      final file = File('${Directory.systemTemp.path}/cached_rates.json');
      if (!await file.exists()) return;
      final raw = await file.readAsString();

      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;

      setState(() {
        for (final currency in currencies) {
          final row = data[currency.code] as Map<String, dynamic>?;
          if (row != null) {
            currency.buyValue = parseRate(row['buy']);
            currency.sellValue = parseRate(row['sell']);
          }
        }

        lastFetched = DateTime.tryParse(data['updated_at']?.toString() ?? '');
        showingCache = true;
      });
    } catch (_) {
      // تجاهل أي خطأ في قراءة النسخة المحفوظة.
    }
  }

  Future<void> saveCache(
    Map<String, Map<String, dynamic>> results,
    DateTime? updated,
  ) async {
    try {
      final data = <String, dynamic>{
        for (final c in currencies)
          c.code: {
            'buy': results[c.code]!['buy'],
            'sell': results[c.code]!['sell'],
          },
        'updated_at': updated?.toIso8601String(),
      };

      await File('${Directory.systemTemp.path}/cached_rates.json')
          .writeAsString(jsonEncode(data));
    } catch (_) {
      // فشل الحفظ لا يجب أن يعطل التطبيق.
    }
  }

  Future<void> fetchRates() async {
    if (loading) return;

    setState(() {
      loading = true;
      error = null;
    });

    try {
      final client = HttpClient();
      final request = await client.getUrl(
        Uri.parse(
          '$supabaseUrl/rest/v1/exchange_rates?select=currency,buy,sell,updated_at',
        ),
      );
      request.headers.set('apikey', supabaseKey);
      request.headers.set('Authorization', 'Bearer $supabaseKey');
      final httpResponse = await request.close();
      final body = await httpResponse.transform(utf8.decoder).join();
      client.close();
      if (httpResponse.statusCode != 200) {
        throw Exception('تعذر جلب الأسعار (${httpResponse.statusCode}).');
      }
      final response = jsonDecode(body) as List<dynamic>;

      final Map<String, Map<String, dynamic>> results = {};

      DateTime? latestUpdate;
      bool hasRealRates = false;

      for (final row in response) {
        final code = row['currency'].toString().toUpperCase();

        results[code] = Map<String, dynamic>.from(row as Map);

        final buy = num.tryParse(row['buy'].toString()) ?? 0;
        final sell = num.tryParse(row['sell'].toString()) ?? 0;

        if (buy > 0 || sell > 0) {
          hasRealRates = true;
        }

        final date = DateTime.tryParse(row['updated_at']?.toString() ?? '');

        if (date != null &&
            (latestUpdate == null || date.isAfter(latestUpdate))) {
          latestUpdate = date;
        }
      }

      for (final currency in currencies) {
        if (!results.containsKey(currency.code)) {
          throw Exception(
            'لم نعثر على بيانات ${currency.code} في قاعدة البيانات.',
          );
        }
      }

      if (!mounted) return;

      setState(() {
        for (final currency in currencies) {
          final row = results[currency.code]!;

          currency.buyValue = parseRate(row['buy']);
          currency.sellValue = parseRate(row['sell']);
        }

        lastFetched = hasRealRates ? latestUpdate : null;
        error = null;
        showingCache = false;
      });

      await saveCache(results, latestUpdate);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = showingCache
              ? 'تعذر تحديث الأسعار الآن، '
                    'تُعرض آخر أسعار محفوظة على جهازك.'
              : e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  String formatTime(DateTime? date) {
    if (date == null) {
      return 'لم يتم تحديث السعر بعد';
    }

    final d = date.toLocal();

    return '${d.day}/${d.month}/${d.year} '
        '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  bool get ratesAreStale {
    if (lastFetched == null) return false;
    return DateTime.now().difference(lastFetched!) > const Duration(hours: 2);
  }

  String get staleAgeText {
    if (lastFetched == null) return '';
    final diff = DateTime.now().difference(lastFetched!);
    if (diff.inDays >= 1) return 'منذ ${diff.inDays} يوم';
    return 'منذ ${diff.inHours} ساعة';
  }

  Widget staleWarning() {
    if (!ratesAreStale) return const SizedBox.shrink();
    return Card(
      color: Colors.red.shade50,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.schedule, color: Colors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'تنبيه: هذه الأسعار قديمة ($staleAgeText). '
                'تأكد من السعر قبل البيع أو الشراء.',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget converterCard() {
    final currency = currencies.firstWhere((c) => c.code == selectedCode);
    final amount =
        double.tryParse(amountController.text.replaceAll(',', '')) ?? 0;
    final rate = convertToSudanese ? currency.buyValue : currency.sellValue;
    String result = '--';
    if (amount > 0 && rate != null) {
      result = formatNumber(convertToSudanese ? amount * rate : amount / rate);
    }
    final fromLabel = convertToSudanese ? currency.name : 'الجنيه السوداني';
    final toLabel = convertToSudanese ? 'الجنيه السوداني' : currency.name;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'حاسبة التحويل',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: selectedCode,
              decoration: const InputDecoration(
                labelText: 'العملة',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final c in currencies)
                  DropdownMenuItem(
                    value: c.code,
                    child: Text('${c.flag} ${c.name}'),
                  ),
              ],
              onChanged: (v) => setState(() => selectedCode = v ?? 'SAR'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: 'المبلغ بـ$fromLabel',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () =>
                  setState(() => convertToSudanese = !convertToSudanese),
              icon: const Icon(Icons.swap_vert),
              label: Text(
                convertToSudanese
                    ? 'حوّل من الجنيه السوداني بدلاً من ذلك'
                    : 'حوّل إلى الجنيه السوداني بدلاً من ذلك',
              ),
            ),
            Text(
              '$result $toLabel',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.green,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              convertToSudanese ? 'محسوب بسعر الشراء' : 'محسوب بسعر البيع',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget currencyCard(CurrencyRate currency) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          children: [
            Row(
              children: [
                Text(currency.flag, style: const TextStyle(fontSize: 32)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    currency.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(currency.code, style: const TextStyle(color: Colors.grey)),
              ],
            ),
            const Divider(height: 28),
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      const Text(
                        'سعر الشراء',
                        style: TextStyle(color: Colors.green),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        currency.buy,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const Text(
                        'سعر البيع',
                        style: TextStyle(color: Colors.blue),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        currency.sell,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('جنيه سوداني', style: TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'سعر السودان',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: loading ? null : fetchRates,
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث الأسعار',
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: fetchRates,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Colors.green.shade50,
                child: const Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.currency_exchange,
                        color: Colors.green,
                        size: 45,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'أسعار العملات في السودان',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text('السوق الموازي مقابل الجنيه السوداني'),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 15),

              if (loading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                const Center(child: Text('جارٍ تحديث الأسعار...')),
                const SizedBox(height: 12),
              ],

              if (error != null)
                Card(
                  color: Colors.orange.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.orange,
                          size: 35,
                        ),
                        const SizedBox(height: 8),
                        Text(error!, textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        ElevatedButton.icon(
                          onPressed: loading ? null : fetchRates,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                ),

              staleWarning(),
              if (ratesAreStale) const SizedBox(height: 12),
              converterCard(),
              for (final currency in currencies) currencyCard(currency),

              const SizedBox(height: 12),

              Center(
                child: Text(
                  'آخر تحديث للأسعار: ${formatTime(lastFetched)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),

              const SizedBox(height: 8),

              const Center(
                child: Text(
                  'المصدر: لوحة سعر السودان',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                'الأسعار استرشادية وقد تختلف حسب المكتب والوقت.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
