import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

class PhotoCapturePage extends StatefulWidget {
  const PhotoCapturePage({super.key});

  static const int screenIndex = 5;
  static const String route = '/photo-capture';

  @override
  State<PhotoCapturePage> createState() => _PhotoCapturePageState();
}

class _PhotoCapturePageState extends State<PhotoCapturePage> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _textController = TextEditingController();
  XFile? _imageFile;

  Future<void> _pickImage(ImageSource source) async {
    final XFile? image = await _picker.pickImage(
      source: source,
      preferredCameraDevice: CameraDevice.rear,
      imageQuality: 85,
    );

    if (image == null) return;

    setState(() {
      _imageFile = image;
    });
  }

  Future<void> _saveAnnotatedImage() async {
    if (_imageFile == null) return;

    final originalBytes = await File(_imageFile!.path).readAsBytes();
    final decoded = img.decodeImage(originalBytes);
    if (decoded == null) return;

    final image = img.copyResize(decoded, width: decoded.width, height: decoded.height);
    final text = _textController.text.trim();

    if (text.isNotEmpty) {
      final font = img.arial24;
      img.drawString(
        image,
        text,
        font: font,
        x: 24,
        y: image.height - 36,
      );
    }

    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}/photo_note_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(img.encodePng(image));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Bild gespeichert: ${file.path}')),
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imageFile = _imageFile;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Foto / Notiz'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _pickImage(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Foto aufnehmen'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickImage(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library),
                      label: const Text('Galerie'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (imageFile != null)
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.file(
                                File(imageFile.path),
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 16,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _textController.text.trim().isEmpty
                                      ? 'Text hinzufügen...'
                                      : _textController.text.trim(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _textController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Text auf dem Foto',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _saveAnnotatedImage,
                        icon: const Icon(Icons.save_alt),
                        label: const Text('Foto mit Text speichern'),
                      ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.photo_camera, size: 72, color: Colors.grey),
                          SizedBox(height: 12),
                          Text(
                            'Noch kein Foto aufgenommen',
                            style: TextStyle(fontSize: 18, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
