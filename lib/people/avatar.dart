import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:abonman/core.dart';
import 'package:abonman/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import 'shared.dart';

const _pixels = 512;
const _limit = 524288;

// Rendering just the visible crop in RGB drops GPS and other metadata.
Uint8List _encode(Uint8List rgba) {
  final rgb = img.Image.fromBytes(
    width: _pixels,
    height: _pixels,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  ).convert(numChannels: 3);
  final result = img.encodeJpg(rgb, quality: 88);
  return result.length <= _limit ? result : img.encodeJpg(rgb, quality: 70);
}

Future<void> saveAvatar(Json profile, Uint8List? jpeg) async {
  final String user = profile['id'];
  final old = profile['avatar_url'] as String?;
  final storage = db.storage.from('player-avatars');
  String? path, url;
  if (jpeg != null) {
    if (jpeg.length > _limit) {
      throw const FormatException(
        'Fotoğraf çok büyük. Daha küçük bir görsel seç.',
      );
    }
    final suffix = math.Random.secure().nextInt(1 << 31).toRadixString(16);
    path = '$user/${DateTime.now().microsecondsSinceEpoch}-$suffix.jpg';
    await storage.uploadBinary(
      path,
      jpeg,
      fileOptions: const FileOptions(
        contentType: 'image/jpeg',
        cacheControl: '31536000',
      ),
    );
    url = storage.getPublicUrl(path);
  }

  Future<void> cleanupUploaded() async {
    if (path == null) return;
    try {
      await storage.remove([path]);
    } catch (_) {
      // Best-effort cleanup of orphan upload.
    }
  }

  // Guard against replacing an avatar that changed on a different device.
  Json? saved;
  try {
    final update = db
        .from('profiles')
        .update({'avatar_url': url})
        .eq('id', user);
    saved =
        await (old == null
                ? update.isFilter('avatar_url', null)
                : update.eq('avatar_url', old))
            .select('id')
            .maybeSingle();
  } catch (_) {
    await cleanupUploaded();
    rethrow;
  }
  if (saved == null) {
    await cleanupUploaded();
    throw const FormatException(
      'Fotoğraf başka bir cihazda değişti. Profili yenileyip tekrar dene.',
    );
  }
  final prefix = storage.getPublicUrl('$user/');
  if (old != null && old.startsWith(prefix)) {
    final filename = old.substring(prefix.length);
    if (RegExp(r'^[0-9a-f-]+\.jpg$').hasMatch(filename)) {
      try {
        await storage.remove(['$user/$filename']);
      } catch (_) {
        // A cleanup failure must not undo the new profile photo.
      }
    }
  }
}

class AvatarEditor extends StatefulWidget {
  const AvatarEditor(this.profile, {super.key});
  final Json profile;
  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  ui.Image? image;
  double zoom = 1, startZoom = 1;
  Offset offset = Offset.zero, start = Offset.zero;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<ImageSource?> _chooseSource() async {
    if (kIsWeb) return ImageSource.gallery;
    return sheet<ImageSource>(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Fotoğraf kaynağı'),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.image, size: 20),
            title: const Text('Galeri'),
            subtitle: const Text('Cihazından fotoğraf seç'),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.camera, size: 20),
            title: const Text('Kamera'),
            subtitle: const Text('Yeni fotoğraf çek'),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
        ],
      ),
    );
  }

  Future<void> pick() async {
    final source = await _chooseSource();
    if (source == null || !mounted) return;
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        image?.dispose();
        setState(() {
          image = frame.image;
          zoom = 1;
          offset = Offset.zero;
          error = null;
        });
      } finally {
        codec.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<Uint8List> crop() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _Crop(image!, zoom, offset).paint(canvas, const Size.square(_pixels * 1.0));
    final picture = recorder.endRecording();
    final ui.Image bitmap;
    try {
      bitmap = await picture.toImage(_pixels, _pixels);
    } finally {
      picture.dispose();
    }
    final ByteData? raw;
    try {
      raw = await bitmap.toByteData();
    } finally {
      bitmap.dispose();
    }
    if (raw == null) {
      throw const FormatException('Fotoğraf okunamadı. Başka bir görsel seç.');
    }
    return compute(
      _encode,
      raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
    );
  }

  Future<void> save({bool remove = false}) async {
    final refresh = context
        .getInheritedWidgetOfExactType<Preferences>()!
        .refresh;
    if (remove) {
      final ok = await confirm(
        context,
        'Fotoğraf kaldırılsın mı?',
        'Profilinde baş harflerin görünecek.',
        label: 'Kaldır',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await saveAvatar(widget.profile, remove ? null : await crop());
      await refresh();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = image;
    final user = widget.profile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SectionTitle('Profil fotoğrafı'),
        gap,
        if (source == null)
          PersonAvatar(
            user['display_name'] ?? 'Oyuncu',
            url: user['avatar_url'],
            size: 104,
          )
        else ...[
          Text(
            'İki parmakla yakınlaştır, sürükleyerek yerleştir.',
            style: detailText(context),
          ),
          gap,
          LayoutBuilder(
            builder: (context, box) {
              final side = math.min(282.0, box.maxWidth);
              return ClipOval(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: (details) {
                    startZoom = zoom;
                    start =
                        (details.localFocalPoint / side -
                            const Offset(.5, .5) -
                            offset) /
                        zoom;
                  },
                  onScaleUpdate: (details) {
                    final scale = (startZoom * details.scale).clamp(1.0, 5.0);
                    final extent = math.min(source.width, source.height);
                    final desired =
                        details.localFocalPoint / side -
                        const Offset(.5, .5) -
                        start * scale;
                    final x = (source.width / extent * scale - 1) / 2;
                    final y = (source.height / extent * scale - 1) / 2;
                    setState(() {
                      zoom = scale;
                      offset = Offset(
                        desired.dx.clamp(-x, x),
                        desired.dy.clamp(-y, y),
                      );
                    });
                  },
                  child: CustomPaint(
                    size: Size.square(side),
                    painter: _Crop(source, zoom, offset),
                  ),
                ),
              );
            },
          ),
        ],
        gap,
        Text(
          'Fotoğrafın bağlantısına sahip herkes görseli açabilir.',
          textAlign: TextAlign.center,
          style: detailText(context),
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(error!, style: TextStyle(color: context.c.danger)),
        ],
        gap,
        if (source != null) ...[
          ActionButton('Fotoğrafı kaydet', onPressed: saving ? null : save),
          gap,
        ],
        ActionButton(
          kIsWeb
              ? 'Galeriden seç'
              : (source == null ? 'Fotoğraf seç' : 'Başka fotoğraf seç'),
          secondary: source != null,
          icon: kIsWeb ? LucideIcons.image : LucideIcons.camera,
          onPressed: saving ? null : pick,
        ),
        if (user['avatar_url'] != null && source == null)
          TextButton(
            onPressed: saving ? null : () => save(remove: true),
            child: Text(
              'Fotoğrafı kaldır',
              style: TextStyle(color: context.c.danger),
            ),
          ),
      ],
    );
  }
}

class _Crop extends CustomPainter {
  const _Crop(this.image, this.zoom, this.offset);
  final ui.Image image;
  final double zoom;
  final Offset offset;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = zoom * size.width / math.min(image.width, image.height);
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dst = Rect.fromCenter(
      center: size.center(Offset.zero) + offset * size.width,
      width: src.width * scale,
      height: src.height * scale,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xff121916),
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_Crop oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.offset != offset ||
      oldDelegate.zoom != zoom;
}
