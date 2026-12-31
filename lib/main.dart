import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const ClipForgeApp());
}

class ClipForgeApp extends StatelessWidget {
  const ClipForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClipForge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B1020),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6366F1),
          secondary: Color(0xFFA855F7),
          surface: Color(0xFF151D36),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0D1428),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF334155)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF6366F1), width: 1.6),
          ),
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ClipForgeHomePage(),
      ),
    );
  }
}

class ClipForgeHomePage extends StatefulWidget {
  const ClipForgeHomePage({super.key});

  @override
  State<ClipForgeHomePage> createState() => _ClipForgeHomePageState();
}

class _ClipForgeHomePageState extends State<ClipForgeHomePage> {
  final _serverCtrl = TextEditingController(text: 'https://YOUR-API-URL.example.com');
  final _urlCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  String _language = 'auto';
  String _cropMode = 'auto_face';
  String _captionStyle = 'Opus Yellow';
  int _clipCount = 3;
  bool _removeSilence = true;
  bool _dynamicZoom = true;
  bool _autoEmoji = true;
  bool _showHook = true;
  bool _showProgress = true;

  bool _isSubmitting = false;
  String? _jobId;
  String _jobStatus = '';
  String _progressText = 'جاهز — حط رابط فيديو يوتيوب واضغط ابدأ.';
  String? _downloadUrl;
  String? _errorText;
  Timer? _pollTimer;

  String get _baseUrl => _serverCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');

  @override
  void dispose() {
    _pollTimer?.cancel();
    _serverCtrl.dispose();
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitJob() async {
    final videoUrl = _urlCtrl.text.trim();
    if (_baseUrl.isEmpty || !_baseUrl.startsWith('http')) {
      setState(() => _errorText = 'اكتب رابط السيرفر صحيح يبدأ بـ https://');
      return;
    }
    if (videoUrl.isEmpty || !videoUrl.startsWith('http')) {
      setState(() => _errorText = 'حط رابط يوتيوب صحيح الأول.');
      return;
    }

    _pollTimer?.cancel();
    setState(() {
      _isSubmitting = true;
      _errorText = null;
      _downloadUrl = null;
      _jobStatus = 'queued';
      _progressText = 'جاري إرسال المهمة للسيرفر...';
    });

    try {
      final headers = <String, String>{'Content-Type': 'application/json'};
      final token = _tokenCtrl.text.trim();
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final resp = await http.post(
        Uri.parse('$_baseUrl/jobs'),
        headers: headers,
        body: jsonEncode({
          'youtube_url': videoUrl,
          'language': _language,
          'target_count': _clipCount,
          'crop_mode': _cropMode,
          'caption_style': _captionStyle,
          'remove_silence': _removeSilence,
          'dynamic_zoom': _dynamicZoom,
          'auto_emoji': _autoEmoji,
          'show_hook_title': _showHook,
          'show_progress_bar': _showProgress,
        }),
      );

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode >= 400) {
        throw Exception(data['detail'] ?? 'فشل إنشاء المهمة (${resp.statusCode})');
      }

      final jobId = data['job_id'] as String;
      final wm = data['watermark_applied'] == true ? 'مع علامة مائية هادئة' : 'بدون علامة مائية (Pro)';
      setState(() {
        _jobId = jobId;
        _jobStatus = data['status'] as String? ?? 'queued';
        _progressText = 'تم استلام المهمة ($wm) — جاري المعالجة...';
      });

      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _pollJob(jobId));
    } catch (e) {
      setState(() {
        _errorText = e.toString().replaceFirst('Exception: ', '');
        _jobStatus = 'failed';
      });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _pollJob(String jobId) async {
    try {
      final resp = await http.get(Uri.parse('$_baseUrl/jobs/$jobId'));
      if (resp.statusCode != 200) return;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final status = data['status'] as String? ?? '';
      final progress = data['progress'] as String? ?? '';

      if (!mounted) return;
      setState(() {
        _jobStatus = status;
        _progressText = progress.isNotEmpty ? progress : status;
      });

      if (status == 'completed') {
        _pollTimer?.cancel();
        setState(() {
          _downloadUrl = '$_baseUrl/jobs/$jobId/download';
          _progressText = 'جاهز! تم تجهيز ${data['clip_count'] ?? 0} مقاطع.';
        });
      } else if (status == 'failed') {
        _pollTimer?.cancel();
        setState(() {
          _errorText = data['error'] as String? ?? 'فشلت المعالجة على السيرفر.';
        });
      }
    } catch (_) {}
  }

  Future<void> _openDownload() async {
    if (_downloadUrl == null) return;
    final uri = Uri.parse(_downloadUrl!);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      setState(() => _errorText = 'تعذّر فتح رابط التحميل.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRunning = _jobStatus == 'queued' || _jobStatus == 'processing';
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClipForge Studio', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: const Color(0xFF0F172A),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF312E81), Color(0xFF581C87)]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حوّل أي فيديو لكليبات 9:16 بالإنترنت',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                  SizedBox(height: 6),
                  Text('النسخة المجانية بعلامة مائية هادئة • وباقة Pro بدون علامة مائية.',
                      style: TextStyle(color: Color(0xFFE2E8F0))),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _serverCtrl,
              decoration: const InputDecoration(
                labelText: 'رابط السيرفر (FastAPI URL)',
                hintText: 'https://api.yourapp.com',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              decoration: const InputDecoration(
                labelText: 'رابط الفيديو (YouTube)',
                hintText: 'https://www.youtube.com/watch?v=...',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tokenCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'مفتاح الاشتراك Pro (اختياري — لإزالة العلامة المائية)',
                hintText: 'pro_...',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _language,
                    decoration: const InputDecoration(labelText: 'اللغة'),
                    items: const [
                      DropdownMenuItem(value: 'auto', child: Text('تلقائي')),
                      DropdownMenuItem(value: 'ar', child: Text('عربي')),
                      DropdownMenuItem(value: 'en', child: Text('إنجليزي')),
                    ],
                    onChanged: (v) => setState(() => _language = v ?? 'auto'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _cropMode,
                    decoration: const InputDecoration(labelText: 'التأطير'),
                    items: const [
                      DropdownMenuItem(value: 'auto_face', child: Text('تتبع الوجه')),
                      DropdownMenuItem(value: 'split_screen', child: Text('شخصين (Pro)')),
                      DropdownMenuItem(value: 'center', child: Text('منتصف')),
                    ],
                    onChanged: (v) => setState(() => _cropMode = v ?? 'auto_face'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _captionStyle,
              decoration: const InputDecoration(labelText: 'لون الكابشن'),
              items: const [
                DropdownMenuItem(value: 'Opus Yellow', child: Text('Opus Yellow')),
                DropdownMenuItem(value: 'Neon Green', child: Text('Neon Green')),
                DropdownMenuItem(value: 'Electric Cyan', child: Text('Electric Cyan')),
                DropdownMenuItem(value: 'Clean White', child: Text('Clean White')),
              ],
              onChanged: (v) => setState(() => _captionStyle = v ?? 'Opus Yellow'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('عدد الكليبات: '),
                Expanded(
                  child: Slider(
                    value: _clipCount.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: '$_clipCount',
                    onChanged: (v) => setState(() => _clipCount = v.round()),
                  ),
                ),
                Text('$_clipCount', style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            SwitchListTile(title: const Text('قصّ السكتات تلقائياً'), value: _removeSilence, onChanged: (v) => setState(() => _removeSilence = v)),
            SwitchListTile(title: const Text('زووم ديناميكي خفيف'), value: _dynamicZoom, onChanged: (v) => setState(() => _dynamicZoom = v)),
            SwitchListTile(title: const Text('إيموجي تلقائي'), value: _autoEmoji, onChanged: (v) => setState(() => _autoEmoji = v)),
            SwitchListTile(title: const Text('عنوان Hook في البداية'), value: _showHook, onChanged: (v) => setState(() => _showHook = v)),
            SwitchListTile(title: const Text('شريط تقدّم سفلي'), value: _showProgress, onChanged: (v) => setState(() => _showProgress = v)),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: (_isSubmitting || isRunning) ? null : _submitJob,
              icon: const Icon(Icons.auto_awesome),
              label: Text(_isSubmitting || isRunning ? 'جاري المعالجة...' : 'اعمل الكليبات الآن'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF151D36),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_progressText, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (_jobId != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('رقم المهمة: $_jobId', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                    ),
                  if (_errorText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_errorText!, style: const TextStyle(color: Colors.redAccent)),
                    ),
                  if (_downloadUrl != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _openDownload,
                          icon: const Icon(Icons.download),
                          label: const Text('تحميل الكليبات (ZIP)'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22C55E),
                            foregroundColor: Colors.black,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
