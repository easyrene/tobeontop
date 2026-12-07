import 'dart:typed_data';
import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

class WaypointCreatePage extends StatefulWidget {
  const WaypointCreatePage({required this.routePoint, super.key});

  final RoutePoint routePoint;

  @override
  State<WaypointCreatePage> createState() => _WaypointCreatePageState();
}

class _WaypointCreatePageState extends State<WaypointCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _imagePicker = ImagePicker();
  final List<Uint8List> _pictures = [];
  String _name = '';
  String _description = '';
  bool _saving = false;

  Future<void> _pickFromGallery() async {
    try {
      final selected = await _imagePicker.pickMultiImage(
        imageQuality: 80,
        maxWidth: 1920,
      );
      if (selected.isEmpty) return;
      final bytes = await Future.wait(
        selected.map((image) => image.readAsBytes()),
      );
      if (mounted) setState(() => _pictures.addAll(bytes));
    } on Exception catch (error) {
      if (mounted) _showError('Fotos konnten nicht geladen werden: $error');
    }
  }

  Future<void> _takePhoto() async {
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1920,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (mounted) setState(() => _pictures.add(bytes));
    } on Exception catch (error) {
      if (mounted) _showError('Foto konnte nicht aufgenommen werden: $error');
    }
  }

  void _removePicture(int index) {
    setState(() => _pictures.removeAt(index));
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final waypoint = BusinessRepository.get().saveWaypoint(
        name: _name,
        description: _description,
        pictures: _pictures,
        tempsave: true,
        longitude: widget.routePoint.longitude,
        latitude: widget.routePoint.latitude,
        altitude: widget.routePoint.altitude,
      );
      widget.routePoint.wayPoints.add(waypoint);
      if (mounted) Navigator.of(context).pop(waypoint);
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        _showError('Wegpunkt konnte nicht gespeichert werden: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Wegpunkt hinzufügen')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (value) => _name = value,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Bitte einen Namen eingeben.'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                textCapitalization: TextCapitalization.sentences,
                onChanged: (value) => _description = value,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Beschreibung',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.location_on_outlined),
                title: const Text('Position'),
                subtitle: Text(
                  '${widget.routePoint.latitude.toStringAsFixed(6)}, '
                  '${widget.routePoint.longitude.toStringAsFixed(6)}',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _takePhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Foto aufnehmen'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickFromGallery,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Aus Galerie wählen'),
                  ),
                ],
              ),
              if (_pictures.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Fotos (${_pictures.length})'),
                const SizedBox(height: 8),
                SizedBox(
                  height: 104,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _pictures.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _pictures[index],
                            width: 104,
                            height: 104,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: IconButton.filledTonal(
                            onPressed: () => _removePicture(index),
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: 'Foto entfernen',
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('Wegpunkt hinzufügen'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
