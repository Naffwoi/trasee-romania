import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/region/region_provider.dart';

void main() {
  testWidgets(
    'HiikoError hides raw exception strings, shows friendly RO copy + retry, and never overflows in short sheet',
    (tester) async {
      var retried = false;
      final err = RegionCatalogException(
        'failed to fetch region catalog',
        DioException(
          requestOptions: RequestOptions(path: '/regions'),
          response: Response<void>(
            requestOptions: RequestOptions(path: '/regions'),
            statusCode: 401,
          ),
          type: DioExceptionType.badResponse,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: HiikoError(
                err: err,
                onRetry: () => retried = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('RegionCatalogException'), findsNothing);
      expect(find.textContaining('DioException'), findsNothing);
      expect(find.textContaining('401'), findsNothing);
      expect(find.text('Ceva nu a mers bine'), findsOneWidget);
      expect(
        find.text('Intră în cont ca să vezi și să descarci hărțile fără net.'),
        findsOneWidget,
      );
      expect(find.text('Încearcă din nou'), findsOneWidget);

      final retryBtn = find.byKey(const ValueKey('hiiko-error-retry-btn'));
      await tester.ensureVisible(retryBtn);
      await tester.tap(retryBtn);
      await tester.pump();
      expect(retried, isTrue);
    },
  );
}
