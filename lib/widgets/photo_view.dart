import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models.dart';
import '../main.dart';

/// Shows a recipe photo (downloads it from Drive the first time if needed).
class PhotoView extends StatelessWidget {
  final Photo? photo;
  final double? height;
  final BoxFit fit;
  const PhotoView(this.photo, {super.key, this.height, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final p = photo;
    if (p == null) return SizedBox(height: height);
    final repo = AppScope.of(context).repo;
    final local = repo.data.photoFile(p.u);
    if (local.existsSync() && local.lengthSync() > 0) {
      return Image.file(local, height: height, width: double.infinity, fit: fit);
    }
    return FutureBuilder<File?>(
      future: repo.photoFile(p),
      builder: (c, snap) {
        final f = snap.data;
        if (f == null) {
          return Container(height: height ?? 120, color: Theme.of(c).colorScheme.surfaceContainerHighest, alignment: Alignment.center, child: snap.connectionState == ConnectionState.done ? const Icon(Icons.image_not_supported_outlined) : const CircularProgressIndicator(strokeWidth: 2));
        }
        return Image.file(f, height: height, width: double.infinity, fit: fit);
      },
    );
  }
}
