import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:pdf_manipulator/pdf_manipulator.dart';
import 'package:pdf_manipulator/io.dart';
import 'package:get/get.dart';

import '../../home/controllers/home_controller.dart';

class PdfReaderView extends StatefulWidget {
  final String filePath;

  const PdfReaderView({super.key, required this.filePath});

  @override
  State<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends State<PdfReaderView> {
  late final PdfViewerController pdfController;
  late final PdfDocumentRef pdfDocumentRef;
  PdfTextSearcher? textSearcher;

  final TextEditingController searchController = TextEditingController();
  final TextEditingController renameController = TextEditingController();

  bool isSearching = false;

  int _passwordAttemptCount = 0;
  bool _passwordCancelled = false;

  final TextEditingController pageNumberController = TextEditingController();

  int currentPage = 1;
  int totalPages = 0;

  bool _hasRestoredPosition = false;

  Set<int> bookmarkedPages = {};

  String get _readingPositionKey =>
      'reading_position_${Uri.encodeComponent(widget.filePath)}';

  String get _bookmarkKey =>
      'bookmarks_${Uri.encodeComponent(widget.filePath)}';

  // Save PDF to reading history.
  Future<void> _recordReadingHistory() async {
    try {
      final file = File(widget.filePath);

      if (!await file.exists()) return;

      final prefs = await SharedPreferences.getInstance();

      final history = prefs.getStringList('reading_history') ?? [];

      history.removeWhere((entry) {
        try {
          final data = jsonDecode(entry) as Map<String, dynamic>;
          return data['path'] == widget.filePath;
        } catch (_) {
          return true;
        }
      });

      history.insert(
        0,
        jsonEncode({
          'path': widget.filePath,
          'lastOpened': DateTime.now().toIso8601String(),
        }),
      );

      final updatedHistory = history.take(100).toList();

      await prefs.setStringList('reading_history', updatedHistory);
    } catch (e) {
      debugPrint('Reading history error: $e');
    }
  }

  @override
  void initState() {
    super.initState();

    pdfController = PdfViewerController();
    pdfDocumentRef = PdfDocumentRefFile(
      widget.filePath,
      passwordProvider: _requestPdfPassword,
      firstAttemptByEmptyPassword: true,
      key: PdfDocumentRefKey(widget.filePath, [
        'password_reader',
        DateTime.now().microsecondsSinceEpoch,
      ]),
    );

    _recordReadingHistory();
    _loadBookmarks();
  }

  @override
  void dispose() {
    textSearcher?.removeListener(_onSearchChanged);
    textSearcher?.dispose();
    searchController.dispose();
    pageNumberController.dispose();
    renameController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _startSearch(String query) {
    final searcher = textSearcher;
    if (searcher == null) return;

    if (query.trim().isEmpty) {
      searcher.resetTextSearch();
      return;
    }

    searcher.startTextSearch(
      query.trim(),
      caseInsensitive: true,
      goToFirstMatch: true,
    );
  }

  Future<void> _nextSearchMatch() async {
    final searcher = textSearcher;

    if (searcher == null || searcher.matches.isEmpty) return;

    await searcher.goToNextMatch();

    if (mounted) setState(() {});
  }

  Future<void> _previousSearchMatch() async {
    final searcher = textSearcher;

    if (searcher == null || searcher.matches.isEmpty) return;

    await searcher.goToPrevMatch();

    if (mounted) setState(() {});
  }

  void _closeSearch() {
    textSearcher?.resetTextSearch();
    searchController.clear();

    if (!mounted) return;

    setState(() {
      isSearching = false;
    });
  }

  Future<void> _sharePdf() async {
    try {
      final file = File(widget.filePath);

      if (!await file.exists()) {
        if (!mounted) return;

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PDF file not found.')));
        return;
      }

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(widget.filePath)],
          title: widget.filePath.split(RegExp(r'[/\\]')).last,
        ),
      );
    } catch (e) {
      debugPrint('PDF sharing error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to share this PDF.')),
      );
    }
  }

  Future<void> _printPdf() async {
    try {
      final file = File(widget.filePath);

      if (!await file.exists()) {
        if (!mounted) return;

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PDF file not found.')));
        return;
      }

      final pdfBytes = await file.readAsBytes();

      await Printing.layoutPdf(
        name: widget.filePath.split(RegExp(r'[/\\]')).last,
        onLayout: (format) async => pdfBytes,
      );
    } catch (e) {
      debugPrint('PDF printing error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to print this PDF.')),
      );
    }
  }

  Future<void> _rotatePdf({
    required bool clockwise,
    required bool allPages,
  }) async {
    if (!pdfController.isReady || !mounted) return;

    final originalFile = File(widget.filePath);
    final tempFile = File('${widget.filePath}.rotating.tmp');
    final backupFile = File('${widget.filePath}.rotation.bak');

    final pageToRestore = currentPage;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final pdf = Pdf();

    FileSink? sink;
    bool originalMoved = false;
    bool loadingRouteShown = false;
    bool rotationCompleted = false;

    try {
      if (!await originalFile.exists()) {
        throw Exception('Original PDF file was not found.');
      }

      if (await backupFile.exists()) {
        throw Exception(
          'A rotation backup already exists. '
          'Please check the PDF folder before rotating again.',
        );
      }

      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      sink = await FileSink.open(tempFile);

      await pdf.rewrite(PdfFile(originalFile), sink, (editor) async {
        await editor.rotatePages(
          by: clockwise ? PdfRotation.r90 : PdfRotation.r270,
          pages: allPages
              ? const PdfPages.all()
              : PdfPages.single(pageToRestore - 1),
        );
      });

      await sink.close();
      sink = null;

      if (!await tempFile.exists() || await tempFile.length() == 0) {
        throw Exception('The rotated PDF could not be generated.');
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_readingPositionKey, pageToRestore);

      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Updating PDF...'),
                ],
              ),
            ),
          ),
        ),
      );

      loadingRouteShown = true;

      await Future.delayed(const Duration(milliseconds: 450));
      await WidgetsBinding.instance.endOfFrame;

      await originalFile.rename(backupFile.path);
      originalMoved = true;

      await tempFile.rename(originalFile.path);

      rotationCompleted = true;

      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => PdfReaderView(filePath: widget.filePath),
        ),
      );

      // Backup cleanup must not turn a successful rotation into a failure.
      try {
        await backupFile.delete();
        originalMoved = false;
      } catch (e) {
        debugPrint('Rotation backup cleanup error: $e');
      }
    } catch (e) {
      debugPrint('PDF rotation error: $e');

      try {
        if (originalMoved && await backupFile.exists()) {
          if (await originalFile.exists()) {
            await originalFile.delete();
          }

          await backupFile.rename(originalFile.path);
          originalMoved = false;
        }
      } catch (restoreError) {
        debugPrint('PDF restoration error: $restoreError');
      }

      if (loadingRouteShown && !rotationCompleted) {
        navigator.pushReplacement<void, void>(
          MaterialPageRoute(
            builder: (_) => PdfReaderView(filePath: widget.filePath),
          ),
        );
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text('Unable to rotate PDF: $e'),
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (sink != null) {
        try {
          await sink.abort(Exception('Rotation operation finished.'));
        } catch (e) {
          debugPrint('Rotation sink cleanup error: $e');
        }
      }

      try {
        await pdf.dispose();
      } catch (e) {
        debugPrint('PDF resource cleanup error: $e');
      }

      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (e) {
        debugPrint('Temporary PDF cleanup error: $e');
      }
    }
  }

  Future<void> _restoreReadingPosition(int pageCount) async {
    if (pageCount <= 0 || _hasRestoredPosition) return;

    final prefs = await SharedPreferences.getInstance();

    final savedPage = prefs.getInt(_readingPositionKey) ?? 1;
    final targetPage = savedPage.clamp(1, pageCount);

    if (!mounted || !pdfController.isReady) return;

    setState(() {
      totalPages = pageCount;
    });

    if (targetPage > 1) {
      await pdfController.goToPage(pageNumber: targetPage);
    }

    if (!mounted) return;

    setState(() {
      currentPage = targetPage;
      _hasRestoredPosition = true;
    });
  }

  Future<void> _fitToWidth() async {
    if (!pdfController.isReady || totalPages <= 0) return;

    final matrix = pdfController.calcMatrixFitWidthForPage(
      pageNumber: currentPage,
    );

    if (matrix != null) {
      await pdfController.goTo(
        matrix,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  Future<void> _fitEntirePage() async {
    if (!pdfController.isReady || totalPages <= 0) return;

    final matrix = pdfController.calcMatrixForFit(pageNumber: currentPage);

    if (matrix != null) {
      await pdfController.goTo(
        matrix,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  Future<void> _renamePdf() async {
    final file = File(widget.filePath);

    if (!await file.exists() || !mounted) return;

    renameController.text = file.uri.pathSegments.last.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );

    renameController.selection = TextSelection.collapsed(
      offset: renameController.text.length,
    );
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename PDF'),
        content: TextField(
          controller: renameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'File name',
            suffixText: '.pdf',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, renameController.text.trim());
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );

    if (newName == null || newName.trim().isEmpty || !mounted) return;

    final cleanName = newName.trim();

    if (RegExp(r'[<>:"/\\|?*]').hasMatch(cleanName)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The file name contains invalid characters.'),
        ),
      );
      return;
    }

    final pdfName = cleanName.toLowerCase().endsWith('.pdf')
        ? cleanName
        : '$cleanName.pdf';

    final newPath = '${file.parent.path}${Platform.pathSeparator}$pdfName';

    if (newPath == widget.filePath) return;

    final newFile = File(newPath);

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    if (await newFile.exists()) {
      if (!mounted) return;

      messenger.showSnackBar(
        const SnackBar(content: Text('A file with this name already exists.')),
      );
      return;
    }

    try {
      // Release the current PDF viewer before renaming.
      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Renaming PDF...'),
                ],
              ),
            ),
          ),
        ),
      );

      await Future.delayed(const Duration(milliseconds: 450));
      await WidgetsBinding.instance.endOfFrame;

      // Rename the file.
      await file.rename(newPath);

      final prefs = await SharedPreferences.getInstance();

      final oldPosition = prefs.getInt(_readingPositionKey);
      final oldBookmarks = prefs.getStringList(_bookmarkKey);

      final newPositionKey = 'reading_position_${Uri.encodeComponent(newPath)}';

      final newBookmarkKey = 'bookmarks_${Uri.encodeComponent(newPath)}';

      // Preserve reading position.
      if (oldPosition != null) {
        await prefs.setInt(newPositionKey, oldPosition);
      }

      // Preserve bookmarks.
      if (oldBookmarks != null) {
        await prefs.setStringList(newBookmarkKey, oldBookmarks);
      }

      await prefs.remove(_readingPositionKey);
      await prefs.remove(_bookmarkKey);

      // Update saved favorites if this PDF is a favorite.
      final favoritePaths = prefs.getStringList('favorite_pdf_paths') ?? [];

      final favoriteIndex = favoritePaths.indexOf(widget.filePath);

      if (favoriteIndex != -1) {
        favoritePaths[favoriteIndex] = newPath;

        await prefs.setStringList('favorite_pdf_paths', favoritePaths);
      }
      // Update reading history.
      final history = prefs.getStringList('reading_history') ?? [];

      final updatedHistory = history.map((entry) {
        try {
          final data = jsonDecode(entry) as Map<String, dynamic>;

          if (data['path'] == widget.filePath) {
            data['path'] = newPath;
            return jsonEncode(data);
          }
        } catch (_) {}

        return entry;
      }).toList();

await prefs.setStringList('reading_history', updatedHistory);

// Refresh the shared PDF library after the rename is complete.
if (Get.isRegistered<HomeController>()) {
  await Get.find<HomeController>().refreshLibrary();
}

// Open the renamed PDF.
navigator.pushReplacement<void, void>(
        MaterialPageRoute(builder: (_) => PdfReaderView(filePath: newPath)),
      );
    } catch (e) {
      debugPrint('PDF rename error: $e');

      // If the file was already renamed, reopen it at its new location.
      final renamedFileExists = await newFile.exists();

      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => PdfReaderView(
            filePath: renamedFileExists ? newPath : widget.filePath,
          ),
        ),
      );

      messenger.showSnackBar(
        SnackBar(content: Text('Unable to complete PDF rename: $e')),
      );
    }
  }

  Future<void> _deletePdf() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete PDF?'),
        content: const Text(
          'This will permanently delete this PDF from your device. '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final file = File(widget.filePath);

    try {
      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Deleting PDF...'),
                ],
              ),
            ),
          ),
        ),
      );

      await Future.delayed(const Duration(milliseconds: 450));
      await WidgetsBinding.instance.endOfFrame;

      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('PDF deletion error: $e');

      navigator.pushReplacement<void, void>(
        MaterialPageRoute(
          builder: (_) => PdfReaderView(filePath: widget.filePath),
        ),
      );

      messenger.showSnackBar(
        SnackBar(content: Text('Unable to delete PDF: $e')),
      );

      return;
    }

    // The physical deletion succeeded. Metadata cleanup is independent.
    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove(_readingPositionKey);
      await prefs.remove(_bookmarkKey);

      final favoritePaths = prefs.getStringList('favorite_pdf_paths') ?? [];

      favoritePaths.remove(widget.filePath);

      await prefs.setStringList('favorite_pdf_paths', favoritePaths);

      final history = prefs.getStringList('reading_history') ?? [];

      history.removeWhere((entry) {
        try {
          final data = jsonDecode(entry) as Map<String, dynamic>;
          return data['path'] == widget.filePath;
        } catch (_) {
          return false;
        }
      });

      await prefs.setStringList('reading_history', history);
    } catch (e) {
      debugPrint('PDF metadata cleanup error: $e');
    }

    // Return to the previous screen even if metadata cleanup failed.
    // Refresh the shared PDF library after deletion is complete.
if (Get.isRegistered<HomeController>()) {
  await Get.find<HomeController>().refreshLibrary();
}

navigator.pop(true);
  }

  Future<void> _saveReadingPosition(int page) async {
    if (!_hasRestoredPosition) return;

    final prefs = await SharedPreferences.getInstance();

    await prefs.setInt(_readingPositionKey, page);
  }

  Future<void> _loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();

    final savedBookmarks = prefs.getStringList(_bookmarkKey) ?? [];

    if (!mounted) return;

    setState(() {
      bookmarkedPages = savedBookmarks
          .map((page) => int.tryParse(page))
          .whereType<int>()
          .toSet();
    });
  }

  Future<void> _toggleBookmark() async {
    if (!mounted ||
        !pdfController.isReady ||
        currentPage < 1 ||
        currentPage > totalPages) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    final wasBookmarked = bookmarkedPages.contains(currentPage);

    setState(() {
      if (wasBookmarked) {
        bookmarkedPages.remove(currentPage);
      } else {
        bookmarkedPages.add(currentPage);
      }
    });

    await prefs.setStringList(
      _bookmarkKey,
      bookmarkedPages.map((page) => page.toString()).toList(),
    );

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          wasBookmarked ? 'Bookmark removed' : 'Page $currentPage bookmarked',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showBookmarks() {
    if (!mounted) return;

    final pages = bookmarkedPages.toList()..sort();

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('My Bookmarks'),
          content: SizedBox(
            width: double.maxFinite,
            child: pages.isEmpty
                ? const Text('No bookmarks saved yet.')
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: pages.length,
                    itemBuilder: (context, index) {
                      final page = pages[index];

                      return ListTile(
                        leading: const Icon(
                          Icons.bookmark,
                          color: Colors.orange,
                        ),
                        title: Text('Page $page'),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.red,
                          ),
                          onPressed: () async {
                            final prefs = await SharedPreferences.getInstance();

                            if (!mounted || !dialogContext.mounted) return;

                            setState(() {
                              bookmarkedPages.remove(page);
                            });

                            await prefs.setStringList(
                              _bookmarkKey,
                              bookmarkedPages.map((p) => p.toString()).toList(),
                            );

                            if (!mounted || !dialogContext.mounted) return;

                            Navigator.pop(dialogContext);
                            _showBookmarks();
                          },
                        ),
                        onTap: () {
                          Navigator.pop(dialogContext);

                          if (pdfController.isReady &&
                              page >= 1 &&
                              page <= totalPages) {
                            pdfController.goToPage(pageNumber: page);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'This bookmark is not valid for this PDF.',
                                ),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

Future<String?> _requestPdfPassword() async {
  _passwordAttemptCount++;

  final password = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: false,
    builder: (dialogContext) {
      return PdfPasswordDialog(
        attemptCount: _passwordAttemptCount,
      );
    },
  );

  if (password == null) {
    _passwordCancelled = true;

    // Close the reader after the cancellation error is suppressed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });

    return null;
  }

  return password;
}
  @override
  Widget build(BuildContext context) {
    final fileName = widget.filePath.split(RegExp(r'[/\\]')).last;

    return Scaffold(
      appBar: AppBar(
        title: isSearching
            ? TextField(
                controller: searchController,
                autofocus: true,
                style: const TextStyle(fontSize: 16),
                decoration: const InputDecoration(
                  hintText: 'Search in PDF...',
                  border: InputBorder.none,
                ),
                onChanged: _startSearch,
              )
            : Text(
                fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
        actions: isSearching
            ? [
                if (textSearcher?.isSearching ?? false)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Center(
                      child: Text(
                        textSearcher?.matches.isEmpty ?? true
                            ? (searchController.text.isEmpty ? '' : '0 matches')
                            : '${(textSearcher!.currentIndex ?? 0) + 1}/${textSearcher!.matches.length}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),

                IconButton(
                  onPressed: (textSearcher?.matches.isNotEmpty ?? false)
                      ? _previousSearchMatch
                      : null,
                  icon: const Icon(Icons.keyboard_arrow_up),
                  tooltip: 'Previous match',
                ),
                IconButton(
                  onPressed: (textSearcher?.matches.isNotEmpty ?? false)
                      ? _nextSearchMatch
                      : null,
                  icon: const Icon(Icons.keyboard_arrow_down),
                  tooltip: 'Next match',
                ),
                IconButton(
                  onPressed: _closeSearch,
                  icon: const Icon(Icons.close),
                  tooltip: 'Close search',
                ),
              ]
            : [
                IconButton(
                  onPressed: _sharePdf,
                  icon: const Icon(Icons.share_outlined),
                  tooltip: 'Share PDF',
                ),
                IconButton(
                  onPressed: _printPdf,
                  icon: const Icon(Icons.print_outlined),
                  tooltip: 'Print PDF',
                ),
                PopupMenuButton<String>(
                  tooltip: 'Rotate PDF',
                  icon: const Icon(Icons.rotate_right),
                  enabled: pdfController.isReady,
                  onSelected: (value) {
                    switch (value) {
                      case 'clockwise':
                        _rotatePdf(clockwise: true, allPages: false);
                        break;

                      case 'counterclockwise':
                        _rotatePdf(clockwise: false, allPages: false);
                        break;

                      case 'all_clockwise':
                        _rotatePdf(clockwise: true, allPages: true);
                        break;

                      case 'all_counterclockwise':
                        _rotatePdf(clockwise: false, allPages: true);
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'clockwise',
                      child: ListTile(
                        leading: Icon(Icons.rotate_right),
                        title: Text('Rotate Current Page Right'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'counterclockwise',
                      child: ListTile(
                        leading: Icon(Icons.rotate_left),
                        title: Text('Rotate Current Page Left'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'all_clockwise',
                      child: ListTile(
                        leading: Icon(Icons.rotate_90_degrees_cw),
                        title: Text('Rotate All Pages Right'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'all_counterclockwise',
                      child: ListTile(
                        leading: Icon(Icons.rotate_90_degrees_ccw),
                        title: Text('Rotate All Pages Left'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  onPressed: pdfController.isReady
                      ? () {
                          setState(() {
                            isSearching = true;
                          });
                        }
                      : null,
                  icon: const Icon(Icons.search),
                  tooltip: 'Search in PDF',
                ),

                IconButton(
                  onPressed: pdfController.isReady ? _toggleBookmark : null,
                  icon: Icon(
                    bookmarkedPages.contains(currentPage)
                        ? Icons.bookmark
                        : Icons.bookmark_border,
                    color: bookmarkedPages.contains(currentPage)
                        ? Colors.orange
                        : null,
                  ),
                  tooltip: 'Bookmark Page',
                ),
                IconButton(
                  onPressed: _showBookmarks,
                  icon: const Icon(Icons.bookmarks_outlined),
                  tooltip: 'My Bookmarks',
                ),
                PopupMenuButton<String>(
                  tooltip: 'More Options',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    switch (value) {
                      case 'fit_width':
                        _fitToWidth();
                        break;

                      case 'fit_page':
                        _fitEntirePage();
                        break;

                      case 'rename':
                        _renamePdf();
                        break;

                      case 'info':
                        _showPdfInfo();
                        break;

                      case 'delete':
                        _deletePdf();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'fit_width',
                      child: ListTile(
                        leading: Icon(Icons.width_normal),
                        title: Text('Fit to Width'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'fit_page',
                      child: ListTile(
                        leading: Icon(Icons.fit_screen),
                        title: Text('Fit Entire Page'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'rename',
                      child: ListTile(
                        leading: Icon(Icons.drive_file_rename_outline),
                        title: Text('Rename PDF'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'info',
                      child: ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('PDF Information'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(Icons.delete_outline, color: Colors.red),
                        title: Text(
                          'Delete PDF',
                          style: TextStyle(color: Colors.red),
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: PdfViewer(
              pdfDocumentRef,
              controller: pdfController,
              params: PdfViewerParams(
                pagePaintCallbacks: textSearcher == null
                    ? []
                    : [textSearcher!.pageTextMatchPaintCallback],
errorBannerBuilder: (context, error, stackTrace, documentRef) {
  if (_passwordCancelled) {
    return const SizedBox.shrink();
  }

  return Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        'Unable to open PDF.\n$error',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
        ),
      ),
    ),
  );
},
                onViewerReady: (document, controller) {
                  if (!mounted) return;

                  if (textSearcher == null) {
                    final searcher = PdfTextSearcher(controller);
                    searcher.addListener(_onSearchChanged);
                    textSearcher = searcher;
                  }

                  setState(() {
                    totalPages = document.pages.length;
                  });

                  _restoreReadingPosition(document.pages.length);
                },

                onPageChanged: (pageNumber) {
                  if (mounted && pageNumber != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;

                      setState(() {
                        currentPage = pageNumber;
                      });

                      _saveReadingPosition(pageNumber);
                    });
                  }
                },
                
              ),
            ),
          ),

          // Bottom Controls
          Positioned(
            bottom: 20,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: Colors.black.withAlpha(20), blurRadius: 10),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: currentPage > 1 && pdfController.isReady
                        ? () => pdfController.goToPage(
                            pageNumber: currentPage - 1,
                          )
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),

                  Flexible(
                    child: InkWell(
                      onTap: pdfController.isReady && totalPages > 0
                          ? _showPageJumpDialog
                          : null,
                      child: Text(
                        '$currentPage / $totalPages',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),

                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: currentPage < totalPages && pdfController.isReady
                        ? () => pdfController.goToPage(
                            pageNumber: currentPage + 1,
                          )
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),

                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: pdfController.isReady
                        ? () => pdfController.zoomDown()
                        : null,
                    icon: const Icon(Icons.zoom_out),
                  ),

                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: pdfController.isReady
                        ? () => pdfController.zoomUp()
                        : null,
                    icon: const Icon(Icons.zoom_in),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPageJumpDialog() async {
    if (!mounted || !pdfController.isReady || totalPages <= 0) return;

    pageNumberController.text = currentPage.toString();

    final page = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Go to Page'),
          content: TextField(
            controller: pageNumberController,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Enter page number',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final number = int.tryParse(pageNumberController.text.trim());

                if (number == null || number < 1 || number > totalPages) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text('Enter a page between 1 and $totalPages'),
                    ),
                  );
                  return;
                }

                Navigator.pop(dialogContext, number);
              },
              child: const Text('Go'),
            ),
          ],
        );
      },
    );

    if (!mounted || page == null || !pdfController.isReady) return;

    await pdfController.goToPage(pageNumber: page);
  }

  Future<void> _showPdfInfo() async {
    try {
      final file = File(widget.filePath);

      if (!await file.exists()) {
        if (!mounted) return;

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('PDF file not found.')));
        return;
      }

      final size = await file.length();
      final modified = await file.lastModified();

      if (!mounted) return;

      final fileSize = size < 1024 * 1024
          ? '${(size / 1024).toStringAsFixed(2)} KB'
          : '${(size / (1024 * 1024)).toStringAsFixed(2)} MB';

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('PDF Information'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow('File Name', file.uri.pathSegments.last),
              _infoRow('Total Pages', '$totalPages'),
              _infoRow('File Size', fileSize),
              _infoRow('Location', file.path),
              _infoRow('Modified', modified.toString().split('.')[0]),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('PDF information error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load PDF information.')),
      );
    }
  }

  Widget _infoRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 3),
          SelectableText(value, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class PdfPasswordDialog extends StatefulWidget {
  final int attemptCount;

  const PdfPasswordDialog({super.key, required this.attemptCount});

  @override
  State<PdfPasswordDialog> createState() => _PdfPasswordDialogState();
}

class _PdfPasswordDialogState extends State<PdfPasswordDialog> {
  late final TextEditingController passwordController;

  @override
  void initState() {
    super.initState();
    passwordController = TextEditingController();
  }

  @override
  void dispose() {
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Password Protected PDF'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.attemptCount > 1
                  ? 'Incorrect password. Please try again.'
                  : 'This PDF is password protected. Enter its password to continue.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: passwordController,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'PDF Password',
                prefixIcon: const Icon(Icons.lock_outline),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onSubmitted: (value) {
                if (value.isNotEmpty) {
                  Navigator.pop(context, value);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(context);
          },
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final password = passwordController.text;

            if (password.isNotEmpty) {
              Navigator.pop(context, password);
            }
          },
          child: const Text('Unlock PDF'),
        ),
      ],
    );
  }
}
