import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_colors.dart';
import '../../pdf_reader/views/pdf_reader_view.dart';

class ReadingHistoryView extends StatefulWidget {
  const ReadingHistoryView({super.key});

  @override
  State<ReadingHistoryView> createState() =>
      _ReadingHistoryViewState();
}

class _ReadingHistoryViewState extends State<ReadingHistoryView> {
  List<Map<String, dynamic>> history = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    loadHistory();
  }

  Future<void> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();

    final savedHistory =
        prefs.getStringList('reading_history') ?? [];

    final List<Map<String, dynamic>> validHistory = [];

    for (final entry in savedHistory) {
      try {
        final data = jsonDecode(entry) as Map<String, dynamic>;
        final file = File(data['path']);

        if (await file.exists()) {
          validHistory.add(data);
        }
      } catch (e) {
        debugPrint('Invalid history entry: $e');
      }
    }

    await prefs.setStringList(
      'reading_history',
      validHistory.map((entry) => jsonEncode(entry)).toList(),
    );

    if (!mounted) return;

    setState(() {
      history = validHistory;
      isLoading = false;
    });
  }

  Future<void> removeHistory(int index) async {
    history.removeAt(index);

    final prefs = await SharedPreferences.getInstance();

    await prefs.setStringList(
      'reading_history',
      history.map((entry) => jsonEncode(entry)).toList(),
    );

    if (!mounted) return;

    setState(() {});

    Get.snackbar(
      'Removed',
      'History entry removed.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  Future<void> clearHistory() async {
    final confirm = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('Clear Reading History?'),
        content: const Text(
          'Are you sure you want to clear all reading history?',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text(
              'Clear All',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove('reading_history');

    if (!mounted) return;

    setState(() {
      history.clear();
    });

    Get.snackbar(
      'Cleared',
      'Reading history cleared successfully.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  String formatDate(String dateString) {
    final date = DateTime.tryParse(dateString);

    if (date == null) return 'Unknown date';

    final now = DateTime.now();

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    final time = '$hour:$minute $period';

    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Today, $time';
    }

    return '${date.day}/${date.month}/${date.year}, $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Reading History',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (history.isNotEmpty)
            IconButton(
              onPressed: clearHistory,
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: 'Clear History',
            ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : history.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.history,
                        size: 75,
                        color: AppColors.grey.withAlpha(120),
                      ),
                      const SizedBox(height: 15),
                      const Text(
                        'No Reading History',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'PDFs you open will appear here.',
                        style: TextStyle(
                          color: AppColors.grey,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: history.length,
                  itemBuilder: (context, index) {
                    final entry = history[index];
                    final file = File(entry['path']);
                    final fileName =
                        file.path.split(Platform.pathSeparator).last;

                    return Card(
                      color: Colors.white,
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(
                          color: AppColors.border,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(12),
                        leading: Container(
                          height: 48,
                          width: 48,
                          decoration: BoxDecoration(
                            color: Colors.red.withAlpha(15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.picture_as_pdf,
                            color: Colors.red,
                            size: 28,
                          ),
                        ),
                        title: Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.dark,
                          ),
                        ),
                        subtitle: Text(
                          formatDate(
                            entry['lastOpened'] ?? '',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.grey,
                          ),
                        ),
                        trailing: IconButton(
                          onPressed: () => removeHistory(index),
                          icon: const Icon(
                            Icons.close,
                            color: Colors.red,
                          ),
                          tooltip: 'Remove from History',
                        ),
                        onTap: () {
                          Get.to(
                            () => PdfReaderView(
                              filePath: file.path,
                            ),
                          )?.then((_) => loadHistory());
                        },
                      ),
                    );
                  },
                ),
    );
  }
}