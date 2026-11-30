import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/constants/app_colors.dart';
import '../controllers/home_controller.dart';
import '../../pdf_reader/views/pdf_reader_view.dart';
import 'all_pdfs_view.dart';
import 'favorites_view.dart';
import 'reading_history_view.dart';
import 'package:pdfrx/pdfrx.dart';

class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.put(HomeController());

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'PDF Reader',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
        ),

        actions: [
          IconButton(
            onPressed: () {
              Get.to(() => const FavoritesView());
            },
            icon: const Icon(Icons.favorite, color: Colors.red),
            tooltip: 'Favorite PDFs',
          ),
          IconButton(
            onPressed: () {
              Get.to(() => const ReadingHistoryView());
            },
            icon: const Icon(Icons.history),
            tooltip: 'Reading History',
          ),
          IconButton(
            onPressed: () {
              Get.to(() => AllPdfsView());
            },
            icon: const Icon(Icons.search),
            tooltip: 'Search PDFs',
          ),
        ],
      ),

      body: Padding(
        padding: const EdgeInsets.all(20),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your Documents',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.bold,
                color: AppColors.dark,
              ),
            ),

            const SizedBox(height: 8),

            const Text(
              'Read your PDFs anytime, anywhere.',
              style: TextStyle(fontSize: 14, color: AppColors.grey),
            ),

            const SizedBox(height: 25),

            // Import PDF Button
            SizedBox(
              width: double.infinity,
              height: 55,

              child: ElevatedButton.icon(
                onPressed: controller.importPdf,
                icon: const Icon(Icons.add),
                label: const Text(
                  'Import PDF',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),

                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 30),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Recent PDFs',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Get.to(() => AllPdfsView());
                  },
                  child: const Text('See All'),
                ),
              ],
            ),

            const SizedBox(height: 15),

            Expanded(
              child: Obx(() {
                if (controller.isLoading.value) {
                  return const Center(child: CircularProgressIndicator());
                }

                final recentFiles = controller.recentPdfFiles;

                if (recentFiles.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 75,
                          color: AppColors.grey.withAlpha(120),
                        ),
                        const SizedBox(height: 15),
                        const Text(
                          'No Recent PDFs',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'PDFs imported in the last 24 hours will appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.grey, fontSize: 14),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: recentFiles.length,
                  itemBuilder: (context, index) {
                    final file = recentFiles[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(8),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),

                        onTap: () async {
                          await Get.to(
                            () => PdfReaderView(filePath: file.path),
                          );

                          await Get.find<HomeController>().loadPdfFiles();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              // PDF Thumbnail
                              SizedBox(
                                width: 65,
                                height: 82,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: PdfDocumentViewBuilder.file(
                                    file.path,
                                    builder: (context, document) {
                                      if (document == null ||
                                          document.pages.isEmpty) {
                                        return _recentPdfPlaceholder();
                                      }

                                      return PdfPageView(
                                        document: document,
                                        pageNumber: 1,
                                        alignment: Alignment.center,
                                      );
                                    },
                                    loadingBuilder: (context) {
                                      return _recentPdfPlaceholder(
                                        loading: true,
                                      );
                                    },
                                    errorBuilder: (context, error, stackTrace) {
                                      return _recentPdfPlaceholder();
                                    },
                                  ),
                                ),
                              ),

                              const SizedBox(width: 14),

                              // PDF Details
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      file.path
                                          .split(Platform.pathSeparator)
                                          .last,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.dark,
                                      ),
                                    ),

                                    const SizedBox(height: 8),

                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.picture_as_pdf,
                                          size: 14,
                                          color: Colors.red,
                                        ),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            controller.getFileSize(file),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.grey,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),

                                    const SizedBox(height: 5),

                                    Text(
                                      controller.getImportDate(file),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Actions
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Obx(
                                    () => IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        controller.toggleFavorite(file);
                                      },
                                      icon: Icon(
                                        controller.isFavorite(file)
                                            ? Icons.favorite
                                            : Icons.favorite_border,
                                        color: Colors.red,
                                        size: 21,
                                      ),
                                      tooltip: 'Favorite',
                                    ),
                                  ),

                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      Get.dialog(
                                        AlertDialog(
                                          title: const Text('Delete PDF?'),
                                          content: const Text(
                                            'Are you sure you want to delete this document?',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Get.back(),
                                              child: const Text('Cancel'),
                                            ),
                                            TextButton(
                                              onPressed: () {
                                                Get.back();
                                                controller.deletePdf(file);
                                              },
                                              child: const Text(
                                                'Delete',
                                                style: TextStyle(
                                                  color: Colors.red,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: AppColors.grey,
                                      size: 21,
                                    ),
                                    tooltip: 'Delete PDF',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _recentPdfPlaceholder({bool loading = false}) {
  return Container(
    color: Colors.red.withAlpha(12),
    alignment: Alignment.center,
    child: loading
        ? const SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.picture_as_pdf, color: Colors.red, size: 32),
  );
}
