import 'package:material_ui/material_ui.dart';

import 'src/bridge/colophon_bridge.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const ColophonApp());
}

class ColophonApp extends StatelessWidget {
  const ColophonApp({super.key, this.bridge = const FrbColophonBridge()});

  final ColophonBridge bridge;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Laxpud Colophon',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: .fromSeed(seedColor: const Color(0xFF2B5B84)),
      ),
      home: WorkbenchPage(bridge: bridge),
    );
  }
}

class _SampleSize {
  const _SampleSize(this.label, this.width, this.height);

  final String label;
  final int width;
  final int height;
}

const _sampleSizes = <_SampleSize>[
  _SampleSize('6000 × 4000 (24MP)', 6000, 4000),
  _SampleSize('1200 × 800 (低分辨率测试)', 1200, 800),
];

class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({super.key, required this.bridge});

  final ColophonBridge bridge;

  @override
  State<WorkbenchPage> createState() => _WorkbenchPageState();
}

class _WorkbenchPageState extends State<WorkbenchPage> {
  late final CoreInfo _coreInfo;
  late final List<PresetSummary> _styles;
  late final List<PresetSummary> _profiles;

  late String _selectedStyleId;
  late String _selectedProfileId;
  int _selectedSampleIndex = 0;

  LayoutInspectionDto? _layout;
  String? _error;
  bool _loading = false;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _coreInfo = widget.bridge.getCoreInfo();
    _styles = widget.bridge.listStylePresets();
    _profiles = widget.bridge.listProfilePresets();
    _selectedStyleId = _styles.first.id;
    _selectedProfileId = _profiles.first.id;
    _refreshLayout();
  }

  Future<void> _refreshLayout() async {
    final token = ++_requestToken;
    final sample = _sampleSizes[_selectedSampleIndex];
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final layout = await widget.bridge.inspectLayout(
        sourceWidth: sample.width,
        sourceHeight: sample.height,
        styleIdOrJson: _selectedStyleId,
        profileIdOrJson: _selectedProfileId,
      );
      if (!mounted || token != _requestToken) return;
      setState(() {
        _layout = layout;
        _loading = false;
      });
    } catch (err) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _layout = null;
        _error = err.toString();
        _loading = false;
      });
    }
  }

  void _selectStyle(String id) {
    if (_selectedStyleId == id) return;
    _selectedStyleId = id;
    _refreshLayout();
  }

  void _selectProfile(String id) {
    if (_selectedProfileId == id) return;
    _selectedProfileId = id;
    _refreshLayout();
  }

  void _selectSample(int index) {
    if (_selectedSampleIndex == index) return;
    _selectedSampleIndex = index;
    _refreshLayout();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laxpud Colophon'),
        backgroundColor: colorScheme.surfaceContainerHighest,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                'Core v${_coreInfo.version} · Schema v${_coreInfo.schemaVersion}',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CoreStatusBanner(info: _coreInfo),
            const SizedBox(height: 16),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 340,
                    child: Card(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Text('视觉样式预设', style: textTheme.titleMedium),
                          const SizedBox(height: 8),
                          RadioGroup<String>(
                            groupValue: _selectedStyleId,
                            onChanged: (value) {
                              if (value != null) _selectStyle(value);
                            },
                            child: Column(
                              children: [
                                for (final style in _styles)
                                  RadioListTile<String>(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(style.name),
                                    subtitle: Text(style.id),
                                    value: style.id,
                                  ),
                              ],
                            ),
                          ),
                          const Divider(height: 24),
                          Text('输出规格预设', style: textTheme.titleMedium),
                          const SizedBox(height: 8),
                          RadioGroup<String>(
                            groupValue: _selectedProfileId,
                            onChanged: (value) {
                              if (value != null) _selectProfile(value);
                            },
                            child: Column(
                              children: [
                                for (final profile in _profiles)
                                  RadioListTile<String>(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(profile.name),
                                    subtitle: Text(profile.id),
                                    value: profile.id,
                                  ),
                              ],
                            ),
                          ),
                          const Divider(height: 24),
                          Text('模拟输入尺寸', style: textTheme.titleMedium),
                          const SizedBox(height: 8),
                          RadioGroup<int>(
                            groupValue: _selectedSampleIndex,
                            onChanged: (value) {
                              if (value != null) _selectSample(value);
                            },
                            child: Column(
                              children: [
                                for (var i = 0; i < _sampleSizes.length; i++)
                                  RadioListTile<int>(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(_sampleSizes[i].label),
                                    value: i,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _LayoutInspectionCard(
                      layout: _layout,
                      error: _error,
                      loading: _loading,
                      styleId: _selectedStyleId,
                      profileId: _selectedProfileId,
                      sample: _sampleSizes[_selectedSampleIndex],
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

class _CoreStatusBanner extends StatelessWidget {
  const _CoreStatusBanner({required this.info});

  final CoreInfo info;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, color: colorScheme.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Rust 核心已连接 · Schema v${info.schemaVersion} · '
              '支持格式: ${info.supportedExtensions.join(", ")}',
              style: TextStyle(color: colorScheme.onPrimaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _LayoutInspectionCard extends StatelessWidget {
  const _LayoutInspectionCard({
    required this.layout,
    required this.error,
    required this.loading,
    required this.styleId,
    required this.profileId,
    required this.sample,
  });

  final LayoutInspectionDto? layout;
  final String? error;
  final bool loading;
  final String styleId;
  final String profileId;
  final _SampleSize sample;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('布局求解实时检视', style: textTheme.titleLarge),
                const Spacer(),
                if (loading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '输入 ${sample.width} × ${sample.height} px · 样式 $styleId · 规格 $profileId',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const Divider(height: 24),
            if (error != null)
              Text(
                '求解失败：$error',
                style: TextStyle(color: colorScheme.error),
              )
            else if (layout != null) ...[
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  _MetricTile(
                    label: '画布尺寸',
                    value: '${layout!.canvasWidth} × ${layout!.canvasHeight} px',
                  ),
                  _MetricTile(
                    label: '照片区域',
                    value:
                        '(${layout!.photoRect.x}, ${layout!.photoRect.y}) '
                        '${layout!.photoRect.width} × ${layout!.photoRect.height} px',
                  ),
                  if (layout!.targetDpi != null)
                    _MetricTile(
                      label: '目标 DPI',
                      value: layout!.targetDpi!.toStringAsFixed(0),
                    ),
                  if (layout!.effectiveDpi != null)
                    _MetricTile(
                      label: '有效 DPI',
                      value: layout!.effectiveDpi!.toStringAsFixed(1),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                '四边留白区域：'
                '上 ${layout!.topBar.height}px · '
                '右 ${layout!.rightBar.width}px · '
                '下 ${layout!.bottomBar.height}px · '
                '左 ${layout!.leftBar.width}px',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              if (layout!.warnings.isEmpty)
                Row(
                  children: [
                    Icon(Icons.verified_outlined, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    const Text('无布局或 DPI 告警'),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final warning in layout!.warnings)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${warning.code}: ${warning.message}',
                                style: TextStyle(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: textTheme.titleMedium),
        ],
      ),
    );
  }
}
