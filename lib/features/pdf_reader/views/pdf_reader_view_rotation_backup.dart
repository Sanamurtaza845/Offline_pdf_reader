import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';

class PdfReaderView extends StatefulWidget {
  final String filePath;

  const PdfReaderView({super.key, required this.filePath});

  @override
  State<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends State<PdfReaderView> {
  late final PdfViewerController pdfController;
  late final PdfDocumentRef pdfDocumentRef;
  late final PdfTextSearcher textSearcher;

  final TextEditingController searchController = TextEditingController();

  bool isSearching = false;

  int _passwordAttemptCount = 0;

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
    textSearcher = PdfTextSearcher(pdfController);
    textSearcher.addListener(_onSearchChanged);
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
    textSearcher.removeListener(_onSearchChanged);
    textSearcher.dispose();
    searchController.dispose();
    pageNumberController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _startSearch(String query) {
    if (query.trim().isEmpty) {
      textSearcher.resetTextSearch();
      return;
    }

    textSearcher.startTextSearch(
      query.trim(),
      caseInsensitive: true,
      goToFirstMatch: true,
    );
  }

  Future<void> _nextSearchMatch() async {
    if (textSearcher.matches.isEmpty) return;

    await textSearcher.goToNextMatch();

    if (mounted) setState(() {});
  }

  Future<void> _previousSearchMatch() async {
    if (textSearcher.matches.isEmpty) return;

    await textSearcher.goToPrevMatch();

    if (mounted) setState(() {});
  }

  void _closeSearch() {
    textSearcher.resetTextSearch();
    searchController.clear();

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

  Future<void> _restoreReadingPosition(int pageCount) async {
    if (pageCount <= 0) return;

    final prefs = await SharedPreferences.getInstance();

    final savedPage = prefs.getInt(_readingPositionKey) ?? 1;

    final targetPage = savedPage.clamp(1, pageCount);

    if (!mounted) return;

    setState(() {
      totalPages = pageCount;
    });

    if (targetPage > 1 && pdfController.isReady) {
      pdfController.goToPage(pageNumber: targetPage);
    }

    if (!mounted) return;

    setState(() {
      currentPage = targetPage;
      _hasRestoredPosition = true;
    });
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
    final prefs = await SharedPreferences.getInstance();

    setState(() {
      if (bookmarkedPages.contains(currentPage)) {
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
          bookmarkedPages.contains(currentPage)
              ? 'Page $currentPage bookmarked'
              : 'Bookmark removed',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showBookmarks() {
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

                            setState(() {
                              bookmarkedPages.remove(page);
                            });

                            await prefs.setStringList(
                              _bookmarkKey,
                              bookmarkedPages.map((p) => p.toString()).toList(),
                            );

                            if (!mounted || !dialogContext.mounted) {
                              return;
                            }

                            Navigator.pop(dialogContext);
                            _showBookmarks();
                          },
                        ),
                        onTap: () {
                          Navigator.pop(dialogContext);

                          if (pdfController.isReady) {
                            pdfController.goToPage(pageNumber: page);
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

    return showDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PdfPasswordDialog(attemptCount: _passwordAttemptCount);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final fileName = widget.filePath.split('/').last;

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
                if (textSearcher.isSearching)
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
                        textSearcher.matches.isEmpty
                            ? (searchController.text.isEmpty ? '' : '0 matches')
                            : '${(textSearcher.currentIndex ?? 0) + 1}/${textSearcher.matches.length}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                IconButton(
                  onPressed: textSearcher.matches.isNotEmpty
                      ? _previousSearchMatch
                      : null,
                  icon: const Icon(Icons.keyboard_arrow_up),
                  tooltip: 'Previous match',
                ),
                IconButton(
                  onPressed: textSearcher.matches.isNotEmpty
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
                  onPressed: _showPdfInfo,
                  icon: const Icon(Icons.info_outline),
                  tooltip: 'PDF Information',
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
              ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: PdfViewer(
              pdfDocumentRef,
              controller: pdfController,
              params: PdfViewerParams(
                pagePaintCallbacks: [textSearcher.pageTextMatchPaintCallback],
                onViewerReady: (document, controller) {
                  if (mounted) {
                    setState(() {
                      totalPages = document.pages.length;
                    });
                  }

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
    pageNumberController.text = currentPage.toString();

    final page = await showDialog<int>(
      context: context,
      builder: (context) {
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
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final number = int.tryParse(pageNumberController.text.trim());

                if (number == null || number < 1 || number > totalPages) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Enter a page between 1 and $totalPages'),
                    ),
                  );
                  return;
                }

                Navigator.pop(context, number);
              },
              child: const Text('Go'),
            ),
          ],
        );
      },
    );

    if (page != null && pdfController.isReady) {
      pdfController.goToPage(pageNumber: page);
    }
  }

  void _showPdfInfo() async {
    final file = File(widget.filePath);

    if (!await file.exists()) return;

    final size = await file.length();
    final modified = await file.lastModified();

    String fileSize;

    if (size < 1024 * 1024) {
      fileSize = '${(size / 1024).toStringAsFixed(2)} KB';
    } else {
      fileSize = '${(size / (1024 * 1024)).toStringAsFixed(2)} MB';
    }

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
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
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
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
