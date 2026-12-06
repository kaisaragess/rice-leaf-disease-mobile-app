import 'package:flutter/material.dart';

import '../models/prediction_response.dart';
import '../services/api_service.dart';

class HistoryScreen extends StatefulWidget {
  final ApiService apiService;
  final int refreshTrigger;

  const HistoryScreen({
    super.key,
    required this.apiService,
    required this.refreshTrigger,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<HistoryItem> _items = [];
  int _total = 0;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      _loadHistory(silent: true);
    }
  }

  Future<void> _loadHistory({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final response = await widget.apiService.fetchHistory(limit: 50, offset: 0);
      if (!mounted) return;
      setState(() {
        _items = response.items;
        _total = response.total;
        _isLoading = false;
        _errorMessage = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Gagal memuat riwayat: $e';
      });
    }
  }

  static const List<String> _diseaseClasses = [
    'Bacterial leaf blight',
    'Brown spot',
    'Leaf smut',
  ];

  Future<void> _openEditDialog(HistoryItem item) async {
    final saved = await showDialog<Map<String, String?>>(
      context: context,
      builder: (_) => _EditHistoryDialog(
        item: item,
        diseaseClasses: _diseaseClasses,
      ),
    );

    if (saved == null) return;

    try {
      final updatedItem = await widget.apiService.updateHistory(
        item.id,
        locationLabel: saved['location_label'],
        notes: saved['notes'],
        verifiedClass: saved['verified_class'],
      );
      if (!mounted) return;
      setState(() {
        final idx = _items.indexWhere((e) => e.id == item.id);
        if (idx != -1) {
          _items[idx] = updatedItem;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Riwayat #${item.id} berhasil diperbarui.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  Future<void> _confirmAndDelete(HistoryItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Hapus Riwayat?'),
          content: Text(
            'Hapus riwayat deteksi "${item.predictedClass}" (#${item.id}) secara permanen?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              child: const Text('Hapus'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      await widget.apiService.deleteHistory(item.id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => e.id == item.id);
        if (_total > 0) _total -= 1;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Riwayat #${item.id} berhasil dihapus.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  void _showDetailSheet(HistoryItem item) {
    final meta = DiseaseMeta.fromClassName(item.predictedClass);
    final resolvedImg = widget.apiService.resolveImageUrl(item.imageUrl);
    final sortedProbs = item.probabilities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final isCloseTopTwo = ConfidenceColorHelper.isCloseTopTwo(item.probabilities);
    final softBg = ConfidenceColorHelper.softBackground(item.confidence);
    final accentText = ConfidenceColorHelper.accentText(item.confidence);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                        child: Icon(meta.icon, color: accentText),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.predictedClass,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                        Text(
                          '${meta.pathogenName} • ${_formatDateTime(item.createdAt)}',
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _openEditDialog(item);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Edit Riwayat',
                  ),
                ],
              ),
                  if (resolvedImg != null) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        height: 150,
                        width: double.infinity,
                        color: const Color(0xFF111815),
                        child: Image.network(
                          resolvedImg,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(Icons.image_not_supported_outlined,
                                color: Colors.white54, size: 32),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if ((item.locationLabel != null && item.locationLabel!.isNotEmpty) ||
                      (item.verifiedClass != null && item.verifiedClass!.isNotEmpty) ||
                      (item.notes != null && item.notes!.isNotEmpty)) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF6F9F7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (item.locationLabel != null && item.locationLabel!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  const Icon(Icons.location_on_outlined,
                                      size: 16, color: Color(0xFF1B6B44)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      item.locationLabel!,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (item.verifiedClass != null && item.verifiedClass!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  const Icon(Icons.verified_rounded,
                                      size: 16, color: Color(0xFF15803D)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Terverifikasi: ${item.verifiedClass!}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF15803D),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (item.notes != null && item.notes!.isNotEmpty)
                            Text(
                              item.notes!,
                              style: TextStyle(
                                fontSize: 12.8,
                                color: Colors.grey.shade800,
                                height: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildTag('Confidence: ${(item.confidence * 100).toStringAsFixed(1)}%'),
                      _buildTag('Luas Daun: ${item.leafAreaRatio.toStringAsFixed(2)}'),
                      _buildTag('Rasio Bercak: ${item.lesionRatio.toStringAsFixed(2)}'),
                      _buildTag('Preprocessing: ${item.preprocessingMs.toStringAsFixed(1)} ms'),
                      _buildTag('Prediksi: ${item.predictionMs.toStringAsFixed(1)} ms'),
                      _buildTag('Total: ${item.totalMs.toStringAsFixed(1)} ms'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Probabilitas Kelas',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < sortedProbs.length; i++) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sortedProbs[i].key,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          '${(sortedProbs[i].value * 100).toStringAsFixed(2)}%',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: ConfidenceColorHelper.probabilityTextColor(
                              rankIndex: i,
                              isCloseTopTwo: isCloseTopTwo,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: sortedProbs[i].value.clamp(0.0, 1.0),
                        minHeight: 7,
                        color: ConfidenceColorHelper.probabilityBarColor(
                          rankIndex: i,
                          isCloseTopTwo: isCloseTopTwo,
                        ),
                        backgroundColor: Colors.grey.shade200,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _formatDateTime(DateTime dt) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(dt.day)}/${pad(dt.month)}/${dt.year} ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Memuat riwayat deteksi...'),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFDC2626)),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _loadHistory(),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _loadHistory(silent: true),
      child: _items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(32),
              children: [
                const SizedBox(height: 80),
                Icon(Icons.history_rounded, size: 58, color: Colors.grey.shade400),
                const SizedBox(height: 14),
                const Text(
                  'Belum Ada Riwayat Deteksi',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Hasil klasifikasi penyakit daun padi akan otomatis tersimpan di sini.\nTarik ke bawah untuk menyegarkan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ],
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Row(
                        children: [
                          Text(
                            'Total Riwayat: $_total',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => _loadHistory(),
                            icon: const Icon(Icons.refresh_rounded, size: 17),
                            label: const Text('Segarkan'),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          return _buildHistoryCard(item);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildHistoryCard(HistoryItem item) {
    final meta = DiseaseMeta.fromClassName(item.predictedClass);
    final resolvedImg = widget.apiService.resolveImageUrl(item.imageUrl);

    final isVerified =
        item.verifiedClass != null && item.verifiedClass!.isNotEmpty;

    return Card(
      child: InkWell(
        onTap: () => _showDetailSheet(item),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 82,
                  height: 68,
                  color: const Color(0xFF141E1A),
                  child: resolvedImg != null
                      ? Image.network(
                          resolvedImg,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            meta.icon,
                            color: Colors.white70,
                            size: 28,
                          ),
                        )
                      : Icon(meta.icon, color: Colors.white70, size: 28),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.predictedClass,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: ConfidenceColorHelper.softBackground(item.confidence),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${(item.confidence * 100).toStringAsFixed(1)}%',
                            style: TextStyle(
                              color: ConfidenceColorHelper.accentText(item.confidence),
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isVerified
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isVerified
                                ? Icons.verified_rounded
                                : Icons.pending_outlined,
                            size: 14,
                            color: isVerified
                                ? const Color(0xFF15803D)
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              isVerified
                                  ? 'Sudah diverifikasi ahli'
                                  : 'Belum diverifikasi ahli',
                              style: TextStyle(
                                color: isVerified
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFF475569),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: () => _openEditDialog(item),
                    icon: Icon(Icons.edit_outlined, color: Colors.grey.shade700, size: 20),
                    tooltip: 'Edit Riwayat',
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    onPressed: () => _confirmAndDelete(item),
                    icon: Icon(Icons.delete_outline_rounded,
                        color: Colors.red.shade400, size: 20),
                    tooltip: 'Hapus Riwayat',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F3),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.grey.shade800,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EditHistoryDialog extends StatefulWidget {
  final HistoryItem item;
  final List<String> diseaseClasses;

  const _EditHistoryDialog({
    required this.item,
    required this.diseaseClasses,
  });

  @override
  State<_EditHistoryDialog> createState() => _EditHistoryDialogState();
}

class _EditHistoryDialogState extends State<_EditHistoryDialog> {
  late final TextEditingController _locationController;
  late final TextEditingController _notesController;
  String? _selectedVerified;

  @override
  void initState() {
    super.initState();
    _locationController = TextEditingController(text: widget.item.locationLabel ?? '');
    _notesController = TextEditingController(text: widget.item.notes ?? '');
    _selectedVerified = widget.diseaseClasses.contains(widget.item.verifiedClass)
        ? widget.item.verifiedClass
        : null;
  }

  @override
  void dispose() {
    _locationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Riwayat #${widget.item.id}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _locationController,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Lokasi / Petak Sawah',
                hintText: 'Contoh: Petak B2 - Varietas Ciherang',
                prefixIcon: Icon(Icons.location_on_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _selectedVerified,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Verifikasi Label Pakar',
                prefixIcon: Icon(Icons.verified_outlined),
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Belum diverifikasi'),
                ),
                ...widget.diseaseClasses.map(
                  (cls) => DropdownMenuItem<String?>(
                    value: cls,
                    child: Text(cls),
                  ),
                ),
              ],
              onChanged: (val) {
                setState(() {
                  _selectedVerified = val;
                });
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notesController,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Catatan Lapangan',
                hintText: 'Contoh: Sudah diberi perlakuan, pantau 3 hari lagi.',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(<String, String?>{
              'location_label': _locationController.text.trim(),
              'notes': _notesController.text.trim(),
              'verified_class': _selectedVerified,
            });
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
