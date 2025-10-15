import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf_render_plus/pdf_render.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image/image.dart' as img;

class PdfExtractScreen extends StatefulWidget {
  const PdfExtractScreen({super.key});

  @override
  State<PdfExtractScreen> createState() => _PdfExtractScreenState();
}

class _PdfExtractScreenState extends State<PdfExtractScreen> {
  String _status = 'No PDF selected';
  String _extractedText = '';
  bool _isProcessing = false;

  Future<void> _pickAndExtract() async {
    try {
      setState(() {
        _status = 'Opening file picker...';
        _extractedText = '';
      });

      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (result == null || result.files.isEmpty) {
        setState(() => _status = 'No file selected');
        return;
      }

      final path = result.files.single.path;
      if (path == null) {
        setState(() => _status = 'Invalid file path');
        return;
      }

      setState(() {
        _isProcessing = true;
        _status = 'Extracting text from ${result.files.single.name}';
      });

      final extracted = await _extractTextFromPdf(path);

      setState(() {
        _extractedText = extracted.isEmpty ? '[No text recognized]' : extracted;
        _status = 'Extraction complete';
      });
    } catch (e) {
      debugPrint('Error: $e');
      setState(() {
        _status = 'Error: $e';
        _extractedText = '';
      });
      Fluttertoast.showToast(msg: 'Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  // Converts BGRA bytes from pdf_render_plus to PNG bytes

  Uint8List convertPdfPageToPng(Uint8List pixels, int width, int height) {
    final image = img.Image(width: width, height: height);

    for (int i = 0, p = 0; i < pixels.length; i += 4, p++) {
      final b = pixels[i];
      final g = pixels[i + 1];
      final r = pixels[i + 2];
      final a = pixels[i + 3];
      image.setPixelRgba(p % width, p ~/ width, r, g, b, a);
    }

    return Uint8List.fromList(img.encodePng(image));
  }

  Future<String> _extractTextFromPdf(String filePath) async {
    final buffer = StringBuffer();
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    PdfDocument? doc;

    try {
      doc = await PdfDocument.openFile(filePath);
      final totalPages = doc.pageCount;

      for (int i = 1; i <= totalPages; i++) {
        setState(() => _status = 'Processing page $i / $totalPages...');
        PdfPage page = await doc.getPage(i);

        try {
          final pageImage = await page.render(
            width: (page.width * 2).toInt(),
            height: (page.height * 2).toInt(),
          );

          final pngBytes = convertPdfPageToPng(
            pageImage.pixels,
            pageImage.width,
            pageImage.height,
          );

          final tempDir = await getTemporaryDirectory();
          final tempFile = File('${tempDir.path}/page_$i.png');
          await tempFile.writeAsBytes(pngBytes);

          final inputImage = InputImage.fromFilePath(tempFile.path);
          final recognized = await recognizer.processImage(inputImage);
          buffer.writeln('--- Page $i ---\n${recognized.text.isEmpty ? "[No text]" : recognized.text}\n');

          await tempFile.delete();
        } catch (e) {
          debugPrint('Error on page $i: $e');
          buffer.writeln('--- Page $i (Error): $e ---\n');
        }
      }
    } catch (e) {
      buffer.writeln('[Error opening PDF: $e]');
    } finally {
      await recognizer.close();
      await doc?.dispose();
    }

    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        backgroundColor: Colors.indigo,
        title: const Text(
          "PDF Text Extractor",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22,color: Colors.white),
        ),
        centerTitle: true,
        elevation: 4,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isProcessing ? null : _pickAndExtract,
        icon: const Icon(Icons.picture_as_pdf,color: Colors.white,),
        label: Text(_isProcessing ? "Processing..." : "Pick PDF",style: TextStyle(color: Colors.white),),
        backgroundColor: Colors.indigo,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 3,
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _status,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                        ),
                      ),
                      if (_isProcessing)
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            valueColor: AlwaysStoppedAnimation(Colors.indigo),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Extracted Text Area
              Expanded(
                child: _extractedText.isEmpty
                    ? const Center(
                  child: Text(
                    "Your extracted text will appear here.",
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                )
                // split by page separator
                    : ListView(
                  children: _extractedText
                      .split('\n--- Page ')

                      .where((pageText) => pageText.trim().isNotEmpty)
                      .map((pageText) {
                    // Extract page number and text
                    final lines = pageText.split(' ---\n');
                    String pageNumber = lines.length > 1 ? lines[0] : "Unknown";
                    String text = lines.length > 1 ? lines[1] : lines[0];

                    return Card(
                      color: Colors.white,
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: Colors.indigo.shade100, width: 1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Page $pageNumber",
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.indigo,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SelectableText(
                              text.trim(),
                              style: const TextStyle(fontSize: 14, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),            ],
          ),
        ),
      ),
    );
  }
}
