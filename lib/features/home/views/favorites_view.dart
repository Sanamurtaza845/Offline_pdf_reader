import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/constants/app_colors.dart';
import '../controllers/home_controller.dart';
import '../../pdf_reader/views/pdf_reader_view.dart';

class FavoritesView extends StatelessWidget {
  const FavoritesView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<HomeController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Favorite PDFs',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
      ),

      body: Obx(() {
        final files = controller.favoritePdfFiles;

        if (files.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.favorite_border,
                  size: 75,
                  color: AppColors.grey.withAlpha(120),
                ),
                const SizedBox(height: 15),
                const Text(
                  'No Favorite PDFs',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your favorite documents will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.grey,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: files.length,
          itemBuilder: (context, index) {
            final file = files[index];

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

                leading: const Icon(
                  Icons.picture_as_pdf,
                  color: Colors.red,
                  size: 35,
                ),

                title: Text(
                  file.path.split(Platform.pathSeparator).last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.dark,
                  ),
                ),

                subtitle: Text(
                  controller.getFileSize(file),
                ),

                trailing: IconButton(
                  onPressed: () {
                    controller.toggleFavorite(file);
                  },
                  icon: const Icon(
                    Icons.favorite,
                    color: Colors.red,
                  ),
                  tooltip: 'Remove Favorite',
                ),

                onTap: () {
                  Get.to(
                    () => PdfReaderView(
                      filePath: file.path,
                    ),
                  );
                },
              ),
            );
          },
        );
      }),
    );
  }
}