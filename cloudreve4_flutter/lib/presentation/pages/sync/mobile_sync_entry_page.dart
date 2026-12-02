import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mobile_sync_wizard_page.dart';
import 'sync_page_android.dart';

class MobileSyncEntryPage extends StatefulWidget {
  const MobileSyncEntryPage({super.key});

  static const String wizardCompletedKey = 'mobile_sync_wizard_completed_v1';

  @override
  State<MobileSyncEntryPage> createState() => _MobileSyncEntryPageState();
}

class _MobileSyncEntryPageState extends State<MobileSyncEntryPage> {
  bool? _completed;
  bool _openingWizard = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final completed = prefs.getBool(MobileSyncEntryPage.wizardCompletedKey) ?? false;

    if (!mounted) return;

    setState(() {
      _completed = completed;
    });

    if (!completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openWizard();
        }
      });
    }
  }

  Future<void> _openWizard() async {
    if (_openingWizard) return;

    setState(() {
      _openingWizard = true;
    });

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const MobileSyncWizardPage()),
    );

    final prefs = await SharedPreferences.getInstance();
    final completed = prefs.getBool(MobileSyncEntryPage.wizardCompletedKey) ?? false;

    if (!mounted) return;

    setState(() {
      _completed = completed || result == true;
      _openingWizard = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final completed = _completed;

    if (completed == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (completed) {
      return const SyncPageAndroid();
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('文件同步', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 0,
              color: theme.colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sync, size: 56, color: theme.colorScheme.primary),
                    const SizedBox(height: 20),
                    const Text(
                      '需要先完成手机同步向导',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '首次使用文件同步时，需要先选择同步模式和目录。完成一次后，后续进入文件同步将直接打开同步页面。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.hintColor),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openingWizard ? null : _openWizard,
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('开始设置'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}