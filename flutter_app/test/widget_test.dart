import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rice_leaf_app/main.dart';
import 'package:rice_leaf_app/models/prediction_response.dart';
import 'package:rice_leaf_app/screens/home_screen.dart';
import 'package:rice_leaf_app/services/api_service.dart';

// 1x1 transparent PNG in Base64 for reliable Image.memory rendering in tests
const String _samplePngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=';

final Uint8List _samplePngBytes = base64Decode(_samplePngBase64);

Map<String, dynamic> _sampleHealthJson() => {
      'status': 'ok',
      'database': 'connected',
      'model_loaded': true,
      'active_model': {
        'pipeline': 'P1',
        'classifier': 'Ensemble_Voting',
      },
      'class_names': ['Bacterial leaf blight', 'Brown spot', 'Leaf smut'],
      'input_image_size': {'width': 384, 'height': 128},
    };

Map<String, dynamic> _samplePredictJson() => {
      'status': 'success',
      'history_id': 7,
      'model_info': {
        'pipeline': 'P1',
        'classifier': 'Ensemble_Voting',
      },
      'prediction': {
        'predicted_class': 'Bacterial leaf blight',
        'confidence': 0.9124,
        'probabilities': {
          'Bacterial leaf blight': 0.9124,
          'Brown spot': 0.0612,
          'Leaf smut': 0.0264,
        },
      },
      'visual_metrics': {
        'leaf_area_ratio': 0.42,
        'lesion_severity_ratio': 0.37,
      },
      'timing_ms': {
        'preprocessing_ms': 84.52,
        'prediction_ms': 6.18,
        'total_ms': 90.70,
      },
      'benchmark_metrics_25fold': {
        'note': 'Metrik evaluasi statis 25-Fold CV untuk P1 + Ensemble_Voting',
        'macro_f1': 0.8542,
        'balanced_accuracy': 0.8567,
        'accuracy': 0.8567,
        'precision': 0.8610,
        'recall': 0.8567,
        'f1_score': 0.8542,
      },
      'visualizations_base64': [
        {
          'step': 1,
          'title': 'Citra Asli',
          'subtitle': 'Input Resized (384x128)',
          'image_base64': _samplePngBase64,
        },
        {
          'step': 2,
          'title': 'Mask Daun (ROI)',
          'subtitle': 'Luas Daun: 0.42',
          'image_base64': _samplePngBase64,
        },
        {
          'step': 3,
          'title': 'Mask Bercak',
          'subtitle': 'Rasio Bercak: 0.37',
          'image_base64': _samplePngBase64,
        },
        {
          'step': 4,
          'title': 'Overlay Deteksi',
          'subtitle': 'Prediksi: Bacterial leaf blight',
          'image_base64': _samplePngBase64,
        },
      ],
    };

Map<String, dynamic> _sampleHistoryJson() => {
      'status': 'success',
      'total': 1,
      'limit': 50,
      'offset': 0,
      'items': [
        {
          'id': 7,
          'created_at': '2026-12-01T02:10:00Z',
          'pipeline': 'P1',
          'classifier': 'Ensemble_Voting',
          'predicted_class': 'Brown spot',
          'confidence': 0.8842,
          'probabilities': {
            'Bacterial leaf blight': 0.0558,
            'Brown spot': 0.8842,
            'Leaf smut': 0.0600,
          },
          'leaf_area_ratio': 0.44,
          'lesion_ratio': 0.29,
          'preprocessing_ms': 64.2,
          'prediction_ms': 5.8,
          'total_ms': 70.0,
          'image_path': null,
          'image_url': null,
        },
      ],
    };

class _FakeImagePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    return XFile.fromData(_samplePngBytes, name: 'test_leaf.png', mimeType: 'image/png');
  }
}

MockClient _createMockHttpClient({List<int>? deletedIds}) {
  return MockClient((request) async {
    if (request.url.path == '/health' && request.method == 'GET') {
      return http.Response(jsonEncode(_sampleHealthJson()), 200);
    }
    if (request.url.path == '/predict' && request.method == 'POST') {
      return http.Response(jsonEncode(_samplePredictJson()), 200);
    }
    if (request.url.path == '/history' && request.method == 'GET') {
      return http.Response(jsonEncode(_sampleHistoryJson()), 200);
    }
    if (request.url.path.startsWith('/history/') && request.method == 'PUT') {
      final idStr = request.url.pathSegments.last;
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final baseItem = Map<String, dynamic>.from(
        (_sampleHistoryJson()['items'] as List).first as Map<String, dynamic>,
      );
      baseItem['id'] = int.parse(idStr);
      baseItem['location_label'] = body['location_label'];
      baseItem['notes'] = body['notes'];
      baseItem['verified_class'] = body['verified_class'];
      baseItem['updated_at'] = '2026-12-05T00:10:00Z';
      return http.Response(
        jsonEncode({
          'status': 'success',
          'message': 'Riwayat prediksi ID $idStr berhasil diperbarui.',
          'item': baseItem,
        }),
        200,
      );
    }
    if (request.url.path.startsWith('/history/') && request.method == 'DELETE') {
      final idStr = request.url.pathSegments.last;
      deletedIds?.add(int.parse(idStr));
      return http.Response(
        jsonEncode({
          'status': 'success',
          'message': 'Riwayat prediksi ID $idStr berhasil dihapus.',
          'deleted_id': int.parse(idStr),
        }),
        200,
      );
    }
    return http.Response(jsonEncode({'detail': 'Not found'}), 404);
  });
}

void main() {
  group('Model & ApiService Unit Tests', () {
    test('PredictionResponse parses JSON and decodes 4 Base64 visualizations', () {
      final parsed = PredictionResponse.fromJson(_samplePredictJson());

      expect(parsed.historyId, 7);
      expect(parsed.modelInfo.displayBadge, 'Pipeline P1 • Ensemble Voting');
      expect(parsed.prediction.predictedClass, 'Bacterial leaf blight');
      expect(parsed.prediction.confidence, closeTo(0.9124, 1e-4));
      expect(parsed.visualMetrics.leafAreaRatio, 0.42);
      expect(parsed.visualMetrics.lesionSeverityRatio, 0.37);
      expect(parsed.timingMs.totalMs, 90.70);
      expect(parsed.benchmarkMetrics25Fold.macroF1, 0.8542);
      expect(parsed.visualizationsBase64.length, 4);
      expect(parsed.visualizationsBase64.first.imageBytes, isNotEmpty);
    });

    test('ApiService calls health, predict, history, and delete endpoints', () async {
      final deletedIds = <int>[];
      final service = ApiService(
        baseUrl: 'http://127.0.0.1:8000',
        client: _createMockHttpClient(deletedIds: deletedIds),
      );

      final health = await service.checkHealth();
      expect(health.isHealthy, isTrue);
      expect(health.classNames.length, 3);

      final pred = await service.predictImage(_samplePngBytes, filename: 'leaf.png');
      expect(pred.historyId, 7);
      expect(pred.prediction.predictedClass, 'Bacterial leaf blight');

      final history = await service.fetchHistory();
      expect(history.total, 1);
      expect(history.items.first.predictedClass, 'Brown spot');

      final updated = await service.updateHistory(
        7,
        locationLabel: 'Petak B2',
        notes: 'Pantau 3 hari lagi',
        verifiedClass: 'Brown spot',
      );
      expect(updated.locationLabel, 'Petak B2');
      expect(updated.notes, 'Pantau 3 hari lagi');
      expect(updated.verifiedClass, 'Brown spot');
      expect(updated.updatedAt, isNotNull);

      await service.deleteHistory(7);
      expect(deletedIds, [7]);
    });

    test('ConfidenceColorHelper enforces threshold and 7% top-2 margin rules', () {
      // Confidence badge thresholds
      expect(ConfidenceColorHelper.badgeBackground(0.931), ConfidenceColorHelper.green);
      expect(ConfidenceColorHelper.badgeBackground(0.80), ConfidenceColorHelper.green);
      expect(ConfidenceColorHelper.badgeBackground(0.7999), ConfidenceColorHelper.yellow);
      expect(ConfidenceColorHelper.badgeBackground(0.40), ConfidenceColorHelper.yellow);
      expect(ConfidenceColorHelper.badgeBackground(0.3999), ConfidenceColorHelper.red);
      expect(ConfidenceColorHelper.badgeBackground(0.382), ConfidenceColorHelper.red);

      // Margin <= 7% -> all bars yellow
      final closeProbs = {
        'Bacterial leaf blight': 0.52,
        'Brown spot': 0.45,
        'Leaf smut': 0.03,
      };
      expect(ConfidenceColorHelper.isCloseTopTwo(closeProbs), isTrue);
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 0, isCloseTopTwo: true),
        ConfidenceColorHelper.yellow,
      );
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 1, isCloseTopTwo: true),
        ConfidenceColorHelper.yellow,
      );
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 2, isCloseTopTwo: true),
        ConfidenceColorHelper.yellow,
      );

      // Margin > 7% -> rank 0 green, others yellow
      final clearWinnerProbs = {
        'Bacterial leaf blight': 0.9311,
        'Brown spot': 0.0600,
        'Leaf smut': 0.0089,
      };
      expect(ConfidenceColorHelper.isCloseTopTwo(clearWinnerProbs), isFalse);
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 0, isCloseTopTwo: false),
        ConfidenceColorHelper.green,
      );
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 1, isCloseTopTwo: false),
        ConfidenceColorHelper.yellow,
      );
      expect(
        ConfidenceColorHelper.probabilityBarColor(rankIndex: 2, isCloseTopTwo: false),
        ConfidenceColorHelper.yellow,
      );
    });
  });

  group('Widget Tests', () {
    testWidgets('WelcomeScreen transitions to HomeScreen and History tab works',
        (tester) async {
      final deletedIds = <int>[];
      final apiService = ApiService(
        baseUrl: 'http://127.0.0.1:8000',
        client: _createMockHttpClient(deletedIds: deletedIds),
      );

      await tester.pumpWidget(
        RiceLeafApp(
          apiService: apiService,
          stepAnimationDelay: const Duration(milliseconds: 10),
        ),
      );
      await tester.pumpAndSettle();

      // Welcome screen elements
      expect(find.text('RiceLeaf AI'), findsOneWidget);
      expect(find.text('Klasifikasi Cerdas\nPenyakit Daun Padi'), findsOneWidget);
      expect(find.text('Mulai Analisis'), findsOneWidget);

      // Tap CTA button to enter MainShell
      await tester.tap(find.text('Mulai Analisis'));
      await tester.pumpAndSettle();

      // Home screen elements
      expect(find.text('Pipeline P1 • Ensemble Voting'), findsOneWidget);
      expect(find.text('Ambil dari Kamera'), findsOneWidget);
      expect(find.text('Pilih dari Galeri'), findsOneWidget);
      expect(find.text('Mulai Klasifikasi'), findsOneWidget);

      // Navigate to History tab
      await tester.tap(find.text('Riwayat'));
      await tester.pumpAndSettle();

      expect(find.text('Total Riwayat: 1'), findsOneWidget);
      expect(find.text('Brown spot'), findsOneWidget);
      expect(find.text('Belum diverifikasi ahli'), findsOneWidget);

      // Edit history entry (PUT /history/7)
      await tester.tap(find.byTooltip('Edit Riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Riwayat #7'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Lokasi / Petak Sawah'),
        'Petak A1 - IR64',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Catatan Lapangan'),
        'Sudah disemprot fungisida',
      );
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leaf smut').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
      await tester.pumpAndSettle();

      // List card shows compact verification badge; full metadata lives in detail sheet
      expect(find.text('Sudah diverifikasi ahli'), findsOneWidget);

      // Tap card to verify full details appear in bottom sheet
      await tester.tap(find.text('Brown spot'));
      await tester.pumpAndSettle();
      expect(find.text('Petak A1 - IR64'), findsOneWidget);
      expect(find.text('Sudah disemprot fungisida'), findsOneWidget);
      expect(find.text('Terverifikasi: Leaf smut'), findsOneWidget);

      // Dismiss bottom sheet before deleting
      Navigator.of(tester.element(find.text('Petak A1 - IR64'))).pop();
      await tester.pumpAndSettle();

      // Delete history entry
      await tester.tap(find.byTooltip('Hapus Riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus Riwayat?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
      await tester.pumpAndSettle();

      expect(deletedIds, [7]);
      expect(find.text('Belum Ada Riwayat Deteksi'), findsOneWidget);
    });

    testWidgets('HomeScreen runs image pick -> 4-step animation -> result cards',
        (tester) async {
      var savedCount = 0;
      final apiService = ApiService(
        baseUrl: 'http://127.0.0.1:8000',
        client: _createMockHttpClient(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(
              apiService: apiService,
              healthStatus: HealthStatus.fromJson(_sampleHealthJson()),
              isCheckingHealth: false,
              onRefreshHealth: () {},
              onOpenServerSettings: () {},
              onPredictionSaved: () => savedCount += 1,
              onOpenHistoryTab: () {},
              stepAnimationDelay: const Duration(milliseconds: 50),
              imagePicker: _FakeImagePicker(),
            ),
          ),
        ),
      );

      // Pick image from gallery
      await tester.tap(find.text('Pilih dari Galeri'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus'), findsOneWidget);

      // Start classification
      await tester.ensureVisible(find.text('Mulai Klasifikasi'));
      await tester.tap(find.text('Mulai Klasifikasi'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(savedCount, 1);
      expect(find.text('Hasil Diagnosa'), findsOneWidget);
      expect(find.text('Bacterial leaf blight'), findsWidgets);
      expect(find.text('Proses Pengolahan Citra'), findsOneWidget);
      expect(find.text('Metrik Real-Time (Inferensi)'), findsOneWidget);
      expect(find.text('Metrik Benchmark Model (25-Fold CV)'), findsOneWidget);
      expect(find.text('85.42%'), findsWidgets);
    });
  });
}
