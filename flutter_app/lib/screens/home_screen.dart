import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/prediction_response.dart';
import '../services/api_service.dart';

class HomeScreen extends StatefulWidget {
  final ApiService apiService;
  final HealthStatus? healthStatus;
  final bool isCheckingHealth;
  final VoidCallback onRefreshHealth;
  final VoidCallback onOpenServerSettings;
  final VoidCallback onPredictionSaved;
  final VoidCallback onOpenHistoryTab;
  final Duration stepAnimationDelay;
  final ImagePicker? imagePicker;

  const HomeScreen({
    super.key,
    required this.apiService,
    required this.healthStatus,
    required this.isCheckingHealth,
    required this.onRefreshHealth,
    required this.onOpenServerSettings,
    required this.onPredictionSaved,
    required this.onOpenHistoryTab,
    this.stepAnimationDelay = const Duration(milliseconds: 500),
    this.imagePicker,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ImagePicker _picker;

  Uint8List? _selectedImageBytes;
  String _selectedFileName = 'leaf.jpg';

  bool _isUploading = false;
  bool _isAnimatingSteps = false;
  int _activeStepIndex = -1;
  PredictionResponse? _result;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _picker = widget.imagePicker ?? ImagePicker();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 92,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      setState(() {
        _selectedImageBytes = bytes;
        _selectedFileName = picked.name.isNotEmpty ? picked.name : 'leaf.jpg';
        _result = null;
        _errorMessage = null;
        _isAnimatingSteps = false;
        _activeStepIndex = -1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = source == ImageSource.camera
            ? 'Kamera tidak tersedia atau izin ditolak pada perangkat ini. Coba gunakan Pilih dari Galeri.'
            : 'Gagal memilih gambar: $e';
      });
    }
  }

  void _clearSelection() {
    setState(() {
      _selectedImageBytes = null;
      _selectedFileName = 'leaf.jpg';
      _result = null;
      _errorMessage = null;
      _isAnimatingSteps = false;
      _activeStepIndex = -1;
    });
  }

  Future<void> _startClassification() async {
    final bytes = _selectedImageBytes;
    if (bytes == null || _isUploading || _isAnimatingSteps) return;

    setState(() {
      _isUploading = true;
      _errorMessage = null;
      _result = null;
      _activeStepIndex = -1;
    });

    try {
      final response = await widget.apiService.predictImage(
        bytes,
        filename: _selectedFileName,
      );
      if (!mounted) return;

      setState(() {
        _isUploading = false;
        _result = response;
      });

      widget.onPredictionSaved();
      await _playStepAnimation(response);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _errorMessage = 'Terjadi kesalahan saat klasifikasi: $e';
      });
    }
  }

  Future<void> _playStepAnimation(PredictionResponse response) async {
    final steps = response.visualizationsBase64;
    if (steps.isEmpty) return;

    setState(() {
      _isAnimatingSteps = true;
      _activeStepIndex = 0;
    });

    for (var i = 0; i < steps.length; i++) {
      if (!mounted) return;
      setState(() {
        _activeStepIndex = i;
      });
      await Future.delayed(widget.stepAnimationDelay);
    }

    if (!mounted) return;
    setState(() {
      _isAnimatingSteps = false;
      _activeStepIndex = steps.length - 1;
    });
  }

  void _openZoomDialog(VisualizationStep step) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: const Color(0xFF101815),
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B6B44),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Tahap ${step.step}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            step.subtitle,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      tooltip: 'Tutup',
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 300,
                width: double.infinity,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(18),
                  ),
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 5.0,
                    child: Center(
                      child: Image.memory(
                        step.imageBytes,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'Cubit (pinch) atau geser gambar untuk memperbesar',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeroBanner(),
              const SizedBox(height: 16),
              _buildImageInputCard(theme),
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                _buildErrorBanner(_errorMessage!),
              ],
              if (_isUploading) ...[
                const SizedBox(height: 16),
                _buildUploadingCard(theme),
              ],
              if (_isAnimatingSteps && _result != null) ...[
                const SizedBox(height: 16),
                _buildStepAnimationCard(theme, _result!),
              ],
              if (!_isAnimatingSteps && _result != null) ...[
                const SizedBox(height: 18),
                _buildDiagnosisCard(theme, _result!),
                const SizedBox(height: 16),
                _buildFourPanelGalleryCard(theme, _result!),
                const SizedBox(height: 16),
                _buildRealtimeTimingCard(theme, _result!.timingMs),
                const SizedBox(height: 16),
                _buildBenchmarkCard(theme, _result!.benchmarkMetrics25Fold),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroBanner() {
    final healthy = widget.healthStatus?.isHealthy ?? false;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF145334), Color(0xFF1F7A4D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF145334).withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Klasifikasi 3 Penyakit Daun Padi',
            style: TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Bacterial leaf blight • Brown spot • Leaf smut',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12.5,
            ),
          ),
          if (!healthy && !widget.isCheckingHealth) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'API tidak terjangkau: ${widget.apiService.baseUrl}',
                    style: TextStyle(
                      color: Colors.amber.shade100,
                      fontSize: 11.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.onOpenServerSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.settings_ethernet_rounded, size: 15),
                  label: const Text('Atur URL', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImageInputCard(ThemeData theme) {
    final hasImage = _selectedImageBytes != null;
    final busy = _isUploading || _isAnimatingSteps;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.eco_rounded, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Input Citra Daun Padi',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (hasImage && !busy)
                  TextButton.icon(
                    onPressed: _clearSelection,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Hapus'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade700,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 210,
              decoration: BoxDecoration(
                color: const Color(0xFFF3F6F4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: hasImage
                      ? theme.colorScheme.primary.withValues(alpha: 0.45)
                      : Colors.grey.shade300,
                  width: 1.4,
                ),
              ),
              child: hasImage
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(
                            _selectedImageBytes!,
                            fit: BoxFit.contain,
                          ),
                          Positioned(
                            left: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _selectedFileName,
                                style: const TextStyle(color: Colors.white, fontSize: 11.5),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(alpha: 0.10),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 36,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Belum ada gambar daun dipilih',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Gunakan foto daun padi berlatar terang agar segmentasi P1 optimal',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined, size: 19),
                    label: const Text('Ambil dari Kamera'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined, size: 19),
                    label: const Text('Pilih dari Galeri'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: (hasImage && !busy) ? _startClassification : null,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.biotech_rounded),
              label: Text(
                _isUploading
                    ? 'Memproses Klasifikasi...'
                    : (_isAnimatingSteps
                        ? 'Menampilkan Tahapan Citra...'
                        : 'Mulai Klasifikasi'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFF991B1B), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUploadingCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 14),
            Text(
              'Menjalankan Pipeline P1 & Ensemble Voting...',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              'Segmentasi 2 tahap, perbaikan warna ROI, ekstraksi 140 fitur, dan inferensi model',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepAnimationCard(ThemeData theme, PredictionResponse response) {
    final steps = response.visualizationsBase64;
    final idx = _activeStepIndex.clamp(0, steps.length - 1);
    final currentStep = steps[idx];
    final progress = (idx + 1) / steps.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.movie_filter_rounded, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Visualisasi Tahapan Pengolahan Citra',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  'Tahap ${currentStep.step}/${steps.length}',
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              height: 185,
              decoration: BoxDecoration(
                color: const Color(0xFF111815),
                borderRadius: BorderRadius.circular(12),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Image.memory(
                    currentStep.imageBytes,
                    key: ValueKey<int>(currentStep.step),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tahap ${currentStep.step}: ${currentStep.title}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 3),
            Text(
              currentStep.subtitle,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagnosisCard(ThemeData theme, PredictionResponse response) {
    final pred = response.prediction;
    final meta = DiseaseMeta.fromClassName(pred.predictedClass);
    final sortedProbs = pred.probabilities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final isCloseTopTwo = ConfidenceColorHelper.isCloseTopTwo(pred.probabilities);
    final badgeBg = ConfidenceColorHelper.badgeBackground(pred.confidence);
    final badgeFg = ConfidenceColorHelper.badgeForeground(pred.confidence);
    final badgeSubFg = ConfidenceColorHelper.badgeSubtleForeground(pred.confidence);
    final softBg = ConfidenceColorHelper.softBackground(pred.confidence);
    final accentText = ConfidenceColorHelper.accentText(pred.confidence);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: softBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(meta.icon, color: accentText, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hasil Diagnosa',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        pred.predictedClass,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        meta.pathogenName,
                        style: TextStyle(
                          color: accentText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '${(pred.confidence * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                          color: badgeFg,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Confidence',
                        style: TextStyle(color: badgeSubFg, fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F8F7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                meta.shortDescription,
                style: TextStyle(color: Colors.grey.shade800, fontSize: 12.8, height: 1.4),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Distribusi Probabilitas 3 Kelas',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < sortedProbs.length; i++) ...[
              _buildProbabilityRow(
                label: sortedProbs[i].key,
                probability: sortedProbs[i].value,
                isPrimary: i == 0,
                barColor: ConfidenceColorHelper.probabilityBarColor(
                  rankIndex: i,
                  isCloseTopTwo: isCloseTopTwo,
                ),
                valueColor: ConfidenceColorHelper.probabilityTextColor(
                  rankIndex: i,
                  isCloseTopTwo: isCloseTopTwo,
                ),
              ),
              const SizedBox(height: 9),
            ],
            const Divider(height: 18),
            Row(
              children: [
                Icon(Icons.check_circle_outline_rounded,
                    size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Tersimpan otomatis ke Riwayat (#${response.historyId})',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: widget.onOpenHistoryTab,
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: const Text('Lihat Riwayat'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProbabilityRow({
    required String label,
    required double probability,
    required bool isPrimary,
    required Color barColor,
    required Color valueColor,
  }) {
    final pct = (probability * 100).clamp(0.0, 100.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: isPrimary ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ),
            Text(
              '${pct.toStringAsFixed(2)}%',
              style: TextStyle(
                fontWeight: isPrimary ? FontWeight.w800 : FontWeight.w600,
                color: valueColor,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: probability.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: Colors.grey.shade200,
            color: barColor,
          ),
        ),
      ],
    );
  }

  Widget _buildFourPanelGalleryCard(ThemeData theme, PredictionResponse response) {
    final steps = response.visualizationsBase64;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.layers_rounded, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Proses Pengolahan Citra',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _playStepAnimation(response),
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: const Text('Putar Ulang'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 146,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: steps.length,
                separatorBuilder: (_, _) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: Colors.grey.shade400,
                    ),
                  ),
                ),
                itemBuilder: (context, index) {
                  final step = steps[index];
                  return SizedBox(
                    width: 208,
                    child: InkWell(
                      onTap: () => _openZoomDialog(step),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF121A17),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(11),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      step.imageBytes,
                                      fit: BoxFit.contain,
                                    ),
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.55),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Icon(
                                          Icons.zoom_in_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.vertical(
                                  bottom: Radius.circular(11),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${step.step}. ${step.title}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    step.subtitle,
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 11.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRealtimeTimingCard(ThemeData theme, TimingMetrics timing) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed_rounded, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Metrik Real-Time (Inferensi)',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildMetricTile(
                    label: 'Preprocessing',
                    value: '${timing.preprocessingMs.toStringAsFixed(2)} ms',
                    accent: const Color(0xFF0284C7),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildMetricTile(
                    label: 'Prediksi',
                    value: '${timing.predictionMs.toStringAsFixed(2)} ms',
                    accent: const Color(0xFF7C3AED),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildMetricTile(
                    label: 'Total Waktu',
                    value: '${timing.totalMs.toStringAsFixed(2)} ms',
                    accent: const Color(0xFF15803D),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBenchmarkCard(ThemeData theme, BenchmarkMetrics25Fold bm) {
    final items = [
      ('Accuracy', '${(bm.accuracy * 100).toStringAsFixed(2)}%'),
      ('Precision', '${(bm.precision * 100).toStringAsFixed(2)}%'),
      ('Recall', '${(bm.recall * 100).toStringAsFixed(2)}%'),
      ('F1-Score', '${(bm.f1Score * 100).toStringAsFixed(2)}%'),
      ('Macro-F1', '${(bm.macroF1 * 100).toStringAsFixed(2)}%'),
      ('Balanced Acc', '${(bm.balancedAccuracy * 100).toStringAsFixed(2)}%'),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.analytics_outlined, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Metrik Benchmark Model (25-Fold CV)',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.55,
              ),
              itemBuilder: (context, index) {
                final (label, value) = items[index];
                return _buildMetricTile(
                  label: label,
                  value: value,
                  accent: const Color(0xFF1B6B44),
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: Colors.grey.shade600),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Metrik benchmark dari validasi silang 25-Fold (P1 + Ensemble_Voting)',
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F9F7),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: Colors.grey.shade700,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
