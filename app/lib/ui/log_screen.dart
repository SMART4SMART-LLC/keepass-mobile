import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/log.dart';

class LogScreen extends StatelessWidget {
  const LogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lines = AppLog.lines.reversed.toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Debug log'),
        actions: [
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: () => Clipboard.setData(ClipboardData(text: AppLog.lines.join('\n'))),
          ),
        ],
      ),
      body: lines.isEmpty
          ? const Center(child: Text('The log is empty.'))
          : ListView.builder(
              itemCount: lines.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                child: Text(lines[i].toString(),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ),
    );
  }
}
