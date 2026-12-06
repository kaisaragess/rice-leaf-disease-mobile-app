import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Metadata tampilan dan informasi ilmiah untuk 3 kelas penyakit daun padi.
class DiseaseMeta {
  final String label;
  final String pathogenName;
  final String shortDescription;
  final Color color;
  final IconData icon;

  const DiseaseMeta({
    required this.label,
    required this.pathogenName,
    required this.shortDescription,
    required this.color,
    required this.icon,
  });

  static DiseaseMeta fromClassName(String className) {
    final normalized = className.toLowerCase().trim();
    if (normalized.contains('bacterial')) {
      return const DiseaseMeta(
        label: 'Bacterial leaf blight',
        pathogenName: 'Xanthomonas oryzae',
        shortDescription:
            'Disebabkan oleh bakteri Xanthomonas oryzae. Ditandai garis kekuningan hingga kering memanjang dari ujung atau tepi daun.',
        color: Color(0xFFD97706),
        icon: Icons.warning_amber_rounded,
      );
    }
    if (normalized.contains('brown')) {
      return const DiseaseMeta(
        label: 'Brown spot',
        pathogenName: 'Bipolaris oryzae',
        shortDescription:
            'Disebabkan oleh jamur Bipolaris oryzae. Ditandai bercak bulat/oval cokelat tua dengan tepi kekuningan pada permukaan daun.',
        color: Color(0xFFB45309),
        icon: Icons.coronavirus_outlined,
      );
    }
    if (normalized.contains('smut')) {
      return const DiseaseMeta(
        label: 'Leaf smut',
        pathogenName: 'Entyloma oryzae',
        shortDescription:
            'Disebabkan oleh jamur Entyloma oryzae. Ditandai bintik-bintik kecil kehitaman/abu gelap memanjang yang tersebar di daun.',
        color: Color(0xFF7C3AED),
        icon: Icons.grain_rounded,
      );
    }
    return DiseaseMeta(
      label: className,
      pathogenName: 'Rice leaf disease',
      shortDescription: 'Hasil klasifikasi penyakit daun padi.',
      color: const Color(0xFF1B6B44),
      icon: Icons.eco_rounded,
    );
  }
}

/// Aturan warna berbasis tingkat confidence dan selisih (margin) top-2 kelas.
class ConfidenceColorHelper {
  static const Color green = Color(0xFF16A34A);
  static const Color greenText = Color(0xFF15803D);
  static const Color greenSoftBg = Color(0xFFDCFCE7);

  static const Color yellow = Color(0xFFEAB308);
  static const Color yellowText = Color(0xFFA16207);
  static const Color yellowSoftBg = Color(0xFFFEF9C3);
  static const Color yellowDarkText = Color(0xFF422006);

  static const Color red = Color(0xFFDC2626);
  static const Color redText = Color(0xFFDC2626);
  static const Color redSoftBg = Color(0xFFFEE2E2);

  /// Warna utama badge confidence:
  /// - >= 80%: Hijau
  /// - 40% s.d. 79.99%: Kuning
  /// - < 40%: Merah
  static Color badgeBackground(double confidence) {
    final pct = confidence * 100.0;
    if (pct >= 80.0) return green;
    if (pct >= 40.0) return yellow;
    return red;
  }

  static Color badgeForeground(double confidence) {
    final pct = confidence * 100.0;
    if (pct >= 40.0 && pct < 80.0) return yellowDarkText;
    return Colors.white;
  }

  static Color badgeSubtleForeground(double confidence) {
    final pct = confidence * 100.0;
    if (pct >= 40.0 && pct < 80.0) return yellowDarkText.withValues(alpha: 0.78);
    return Colors.white70;
  }

  static Color softBackground(double confidence) {
    final pct = confidence * 100.0;
    if (pct >= 80.0) return greenSoftBg;
    if (pct >= 40.0) return yellowSoftBg;
    return redSoftBg;
  }

  static Color accentText(double confidence) {
    final pct = confidence * 100.0;
    if (pct >= 80.0) return greenText;
    if (pct >= 40.0) return yellowText;
    return redText;
  }

  /// True jika selisih probabilitas kelas tertinggi ke-1 dan ke-2 <= 7%.
  static bool isCloseTopTwo(
    Map<String, double> probabilities, {
    double marginPct = 7.0,
  }) {
    if (probabilities.length < 2) return false;
    final values = probabilities.values.toList()..sort((a, b) => b.compareTo(a));
    final diffPct = (values[0] - values[1]) * 100.0;
    return diffPct <= marginPct + 1e-9;
  }

  /// Warna batang bar probabilitas (berdasarkan urutan descending):
  /// - Jika selisih kelas #1 dan #2 <= 7% -> semua batang kuning.
  /// - Jika selisih kelas #1 dan #2 > 7%  -> kelas #1 hijau, lainnya kuning.
  static Color probabilityBarColor({
    required int rankIndex,
    required bool isCloseTopTwo,
  }) {
    if (!isCloseTopTwo && rankIndex == 0) {
      return green;
    }
    return yellow;
  }

  static Color probabilityTextColor({
    required int rankIndex,
    required bool isCloseTopTwo,
  }) {
    if (!isCloseTopTwo && rankIndex == 0) {
      return greenText;
    }
    if (isCloseTopTwo && (rankIndex == 0 || rankIndex == 1)) {
      return yellowText;
    }
    return const Color(0xFF475569);
  }
}

class ModelInfo {
  final String pipeline;
  final String classifier;

  const ModelInfo({
    required this.pipeline,
    required this.classifier,
  });

  factory ModelInfo.fromJson(Map<String, dynamic> json) {
    return ModelInfo(
      pipeline: (json['pipeline'] ?? 'P1').toString(),
      classifier: (json['classifier'] ?? 'Ensemble_Voting').toString(),
    );
  }

  String get displayBadge {
    final prettyClassifier = classifier.replaceAll('_', ' ');
    return 'Pipeline $pipeline • $prettyClassifier';
  }
}

class HealthStatus {
  final String status;
  final String database;
  final bool modelLoaded;
  final ModelInfo activeModel;
  final List<String> classNames;
  final int inputWidth;
  final int inputHeight;

  const HealthStatus({
    required this.status,
    required this.database,
    required this.modelLoaded,
    required this.activeModel,
    required this.classNames,
    required this.inputWidth,
    required this.inputHeight,
  });

  bool get isHealthy => status == 'ok' && modelLoaded && database == 'connected';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    final size = (json['input_image_size'] as Map<String, dynamic>?) ?? const {};
    return HealthStatus(
      status: (json['status'] ?? 'unknown').toString(),
      database: (json['database'] ?? 'unknown').toString(),
      modelLoaded: json['model_loaded'] == true,
      activeModel: ModelInfo.fromJson(
        (json['active_model'] as Map<String, dynamic>?) ?? const {},
      ),
      classNames: ((json['class_names'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      inputWidth: (size['width'] as num?)?.toInt() ?? 384,
      inputHeight: (size['height'] as num?)?.toInt() ?? 128,
    );
  }
}

class PredictionDetail {
  final String predictedClass;
  final double confidence;
  final Map<String, double> probabilities;

  const PredictionDetail({
    required this.predictedClass,
    required this.confidence,
    required this.probabilities,
  });

  factory PredictionDetail.fromJson(Map<String, dynamic> json) {
    final rawProbs = (json['probabilities'] as Map<String, dynamic>?) ?? const {};
    final parsedProbs = <String, double>{};
    rawProbs.forEach((key, value) {
      parsedProbs[key] = (value as num).toDouble();
    });
    return PredictionDetail(
      predictedClass: (json['predicted_class'] ?? '').toString(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      probabilities: parsedProbs,
    );
  }
}

class VisualMetrics {
  final double leafAreaRatio;
  final double lesionSeverityRatio;

  const VisualMetrics({
    required this.leafAreaRatio,
    required this.lesionSeverityRatio,
  });

  factory VisualMetrics.fromJson(Map<String, dynamic> json) {
    return VisualMetrics(
      leafAreaRatio: (json['leaf_area_ratio'] as num?)?.toDouble() ?? 0.0,
      lesionSeverityRatio: (json['lesion_severity_ratio'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class TimingMetrics {
  final double preprocessingMs;
  final double predictionMs;
  final double totalMs;

  const TimingMetrics({
    required this.preprocessingMs,
    required this.predictionMs,
    required this.totalMs,
  });

  factory TimingMetrics.fromJson(Map<String, dynamic> json) {
    return TimingMetrics(
      preprocessingMs: (json['preprocessing_ms'] as num?)?.toDouble() ?? 0.0,
      predictionMs: (json['prediction_ms'] as num?)?.toDouble() ?? 0.0,
      totalMs: (json['total_ms'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class BenchmarkMetrics25Fold {
  final String note;
  final double macroF1;
  final double balancedAccuracy;
  final double accuracy;
  final double precision;
  final double recall;
  final double f1Score;

  const BenchmarkMetrics25Fold({
    required this.note,
    required this.macroF1,
    required this.balancedAccuracy,
    required this.accuracy,
    required this.precision,
    required this.recall,
    required this.f1Score,
  });

  factory BenchmarkMetrics25Fold.fromJson(Map<String, dynamic> json) {
    return BenchmarkMetrics25Fold(
      note: (json['note'] ?? 'Metrik benchmark dari validasi silang 25-Fold').toString(),
      macroF1: (json['macro_f1'] as num?)?.toDouble() ?? 0.0,
      balancedAccuracy: (json['balanced_accuracy'] as num?)?.toDouble() ?? 0.0,
      accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0.0,
      precision: (json['precision'] as num?)?.toDouble() ?? 0.0,
      recall: (json['recall'] as num?)?.toDouble() ?? 0.0,
      f1Score: (json['f1_score'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class VisualizationStep {
  final int step;
  final String title;
  final String subtitle;
  final String imageBase64;
  Uint8List? _cachedBytes;

  VisualizationStep({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.imageBase64,
  });

  Uint8List get imageBytes {
    _cachedBytes ??= base64Decode(imageBase64);
    return _cachedBytes!;
  }

  factory VisualizationStep.fromJson(Map<String, dynamic> json) {
    return VisualizationStep(
      step: (json['step'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      imageBase64: (json['image_base64'] ?? '').toString(),
    );
  }
}

class PredictionResponse {
  final String status;
  final int historyId;
  final ModelInfo modelInfo;
  final PredictionDetail prediction;
  final VisualMetrics visualMetrics;
  final TimingMetrics timingMs;
  final BenchmarkMetrics25Fold benchmarkMetrics25Fold;
  final List<VisualizationStep> visualizationsBase64;

  const PredictionResponse({
    required this.status,
    required this.historyId,
    required this.modelInfo,
    required this.prediction,
    required this.visualMetrics,
    required this.timingMs,
    required this.benchmarkMetrics25Fold,
    required this.visualizationsBase64,
  });

  factory PredictionResponse.fromJson(Map<String, dynamic> json) {
    final visuals = ((json['visualizations_base64'] as List<dynamic>?) ?? const [])
        .map((item) => VisualizationStep.fromJson(item as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.step.compareTo(b.step));

    return PredictionResponse(
      status: (json['status'] ?? 'success').toString(),
      historyId: (json['history_id'] as num?)?.toInt() ?? 0,
      modelInfo: ModelInfo.fromJson(
        (json['model_info'] as Map<String, dynamic>?) ?? const {},
      ),
      prediction: PredictionDetail.fromJson(
        (json['prediction'] as Map<String, dynamic>?) ?? const {},
      ),
      visualMetrics: VisualMetrics.fromJson(
        (json['visual_metrics'] as Map<String, dynamic>?) ?? const {},
      ),
      timingMs: TimingMetrics.fromJson(
        (json['timing_ms'] as Map<String, dynamic>?) ?? const {},
      ),
      benchmarkMetrics25Fold: BenchmarkMetrics25Fold.fromJson(
        (json['benchmark_metrics_25fold'] as Map<String, dynamic>?) ?? const {},
      ),
      visualizationsBase64: visuals,
    );
  }
}

class HistoryItem {
  final int id;
  final DateTime createdAt;
  final String pipeline;
  final String classifier;
  final String predictedClass;
  final double confidence;
  final Map<String, double> probabilities;
  final double leafAreaRatio;
  final double lesionRatio;
  final double preprocessingMs;
  final double predictionMs;
  final double totalMs;
  final String? imagePath;
  final String? imageUrl;
  final String? locationLabel;
  final String? notes;
  final String? verifiedClass;
  final DateTime? updatedAt;

  const HistoryItem({
    required this.id,
    required this.createdAt,
    required this.pipeline,
    required this.classifier,
    required this.predictedClass,
    required this.confidence,
    required this.probabilities,
    required this.leafAreaRatio,
    required this.lesionRatio,
    required this.preprocessingMs,
    required this.predictionMs,
    required this.totalMs,
    this.imagePath,
    this.imageUrl,
    this.locationLabel,
    this.notes,
    this.verifiedClass,
    this.updatedAt,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> json) {
    final rawProbs = (json['probabilities'] as Map<String, dynamic>?) ?? const {};
    final parsedProbs = <String, double>{};
    rawProbs.forEach((key, value) {
      parsedProbs[key] = (value as num).toDouble();
    });

    final parsedDate = DateTime.tryParse((json['created_at'] ?? '').toString()) ??
        DateTime.now();
    final rawUpdated = json['updated_at']?.toString();
    final parsedUpdated = rawUpdated != null ? DateTime.tryParse(rawUpdated)?.toLocal() : null;

    return HistoryItem(
      id: (json['id'] as num).toInt(),
      createdAt: parsedDate.toLocal(),
      pipeline: (json['pipeline'] ?? 'P1').toString(),
      classifier: (json['classifier'] ?? 'Ensemble_Voting').toString(),
      predictedClass: (json['predicted_class'] ?? '').toString(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      probabilities: parsedProbs,
      leafAreaRatio: (json['leaf_area_ratio'] as num?)?.toDouble() ?? 0.0,
      lesionRatio: (json['lesion_ratio'] as num?)?.toDouble() ?? 0.0,
      preprocessingMs: (json['preprocessing_ms'] as num?)?.toDouble() ?? 0.0,
      predictionMs: (json['prediction_ms'] as num?)?.toDouble() ?? 0.0,
      totalMs: (json['total_ms'] as num?)?.toDouble() ?? 0.0,
      imagePath: json['image_path']?.toString(),
      imageUrl: json['image_url']?.toString(),
      locationLabel: json['location_label']?.toString(),
      notes: json['notes']?.toString(),
      verifiedClass: json['verified_class']?.toString(),
      updatedAt: parsedUpdated,
    );
  }
}

class HistoryListResponse {
  final String status;
  final int total;
  final int limit;
  final int offset;
  final List<HistoryItem> items;

  const HistoryListResponse({
    required this.status,
    required this.total,
    required this.limit,
    required this.offset,
    required this.items,
  });

  factory HistoryListResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return HistoryListResponse(
      status: (json['status'] ?? 'success').toString(),
      total: (json['total'] as num?)?.toInt() ?? rawItems.length,
      limit: (json['limit'] as num?)?.toInt() ?? 50,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      items: rawItems
          .map((item) => HistoryItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}
