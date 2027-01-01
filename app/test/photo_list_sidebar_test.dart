import 'dart:convert';
import 'dart:io';

import 'package:colophon_app/src/widgets/photo_list_sidebar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Valid minimal 1x1 PNG image bytes.
final _minimalPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Widget _wrapSidebar({
  required Widget child,
  double width = 230,
  double devicePixelRatio = 2.0,
}) {
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2B5B84)),
    ),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 720),
        devicePixelRatio: devicePixelRatio,
      ),
      child: Scaffold(
        body: SizedBox(
          width: width,
          height: 720,
          child: child,
        ),
      ),
    ),
  );
}

void _scheduleTempCleanup(Directory dir) {
  addTearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // On Windows, memory-mapped file handles used during image decoding may
      // remain briefly locked until GC releases them.
    }
  });
}

Future<void> _pumpUntilImagesDecoded(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final rawImages = tester.widgetList<RawImage>(find.byType(RawImage));
    if (rawImages.isNotEmpty && rawImages.every((r) => r.image != null)) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<void> _pumpAsyncIo(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Renders real image file as memory-capped ResizeImage thumbnail',
    (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'colophon_sidebar_thumb_',
      );
      _scheduleTempCleanup(tempDir);

      final photoFile = File('${tempDir.path}${Platform.pathSeparator}IMG_01.png')
        ..writeAsBytesSync(_minimalPngBytes);

      await tester.pumpWidget(
        _wrapSidebar(
          devicePixelRatio: 2.0,
          child: PhotoListSidebar(
            photos: [photoFile.path],
            selectedPath: photoFile.path,
            onAddImages: () {},
            onAddDirectory: () {},
            onClear: () {},
            onSelectPhoto: (_) {},
          ),
        ),
      );

      // Verify Image uses ResizeImage wrapping FileImage with bounded width.
      final imageFinder = find.byType(Image);
      expect(imageFinder, findsOneWidget);
      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.fit, BoxFit.cover);
      expect(imageWidget.gaplessPlayback, isTrue);
      expect(imageWidget.filterQuality, FilterQuality.medium);
      expect(imageWidget.image, isA<ResizeImage>());

      final resizeProvider = imageWidget.image as ResizeImage;
      expect(resizeProvider.imageProvider, isA<FileImage>());
      expect((resizeProvider.imageProvider as FileImage).file.path, photoFile.path);
      expect(resizeProvider.width, 80); // 40 logical px * 2.0 DPR

      // Allow multi-stage real file I/O + PNG decoding to complete and fade in.
      await _pumpUntilImagesDecoded(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('IMG_01.png'), findsOneWidget);
      final rawImage = tester.widget<RawImage>(find.byType(RawImage));
      expect(rawImage.image, isNotNull);

      // Confirm fade-in settled (placeholder hidden at 0.0, image visible at 1.0)
      // and error fallback icon (18px) was not shown.
      final opacities = tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .map((w) => w.opacity)
          .toList();
      expect(opacities, containsAll(<double>[0.0, 1.0]));
      expect(
        find.byWidgetPredicate(
          (w) => w is Icon && w.icon == Icons.image_outlined && w.size == 18,
        ),
        findsNothing,
      );

      // Verify high DPR is strictly capped at 128px to keep memory bounded.
      await tester.pumpWidget(
        _wrapSidebar(
          devicePixelRatio: 4.5,
          child: PhotoListSidebar(
            photos: [photoFile.path],
            selectedPath: photoFile.path,
            onAddImages: () {},
            onAddDirectory: () {},
            onClear: () {},
            onSelectPhoto: (_) {},
          ),
        ),
      );
      await tester.pump();

      final highDprImage = tester.widget<Image>(find.byType(Image));
      final highDprResize = highDprImage.image as ResizeImage;
      expect(highDprResize.width, lessThanOrEqualTo(128));
      expect(highDprResize.width, 128);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Missing and corrupted image paths gracefully fall back to default icon without throwing',
    (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'colophon_sidebar_corrupt_',
      );
      _scheduleTempCleanup(tempDir);

      final missingPath =
          '${tempDir.path}${Platform.pathSeparator}does_not_exist.jpg';
      final corruptFile = File(
        '${tempDir.path}${Platform.pathSeparator}corrupt.jpg',
      )..writeAsBytesSync(const [0x00, 0x11, 0x22, 0x33]);

      await tester.pumpWidget(
        _wrapSidebar(
          child: PhotoListSidebar(
            photos: [missingPath, corruptFile.path],
            selectedPath: missingPath,
            onAddImages: () {},
            onAddDirectory: () {},
            onClear: () {},
            onSelectPhoto: (_) {},
          ),
        ),
      );

      await _pumpAsyncIo(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('does_not_exist.jpg'), findsOneWidget);
      expect(find.text('corrupt.jpg'), findsOneWidget);

      // Both items should render the 18px errorBuilder fallback icon cleanly.
      final fallbackIcons = find.byWidgetPredicate(
        (w) => w is Icon && w.icon == Icons.image_outlined && w.size == 18,
      );
      expect(fallbackIcons, findsNWidgets(2));
    },
  );

  testWidgets(
    'Selection, clear, import callbacks, and drawer mode work across wide and compact chrome',
    (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'colophon_sidebar_interact_',
      );
      _scheduleTempCleanup(tempDir);

      final photoA = File('${tempDir.path}${Platform.pathSeparator}a.png')
        ..writeAsBytesSync(_minimalPngBytes);
      final photoB = File('${tempDir.path}${Platform.pathSeparator}b.png')
        ..writeAsBytesSync(_minimalPngBytes);

      String? selected = photoA.path;
      var cleared = false;
      var addedImages = false;
      var addedDir = false;
      var closedDrawer = false;

      await tester.pumpWidget(
        _wrapSidebar(
          width: 304,
          child: StatefulBuilder(
            builder: (context, setState) {
              return PhotoListSidebar(
                photos: cleared ? const [] : [photoA.path, photoB.path],
                selectedPath: cleared ? null : selected,
                showCardChrome: false,
                onCloseDrawer: () => closedDrawer = true,
                onAddImages: () => addedImages = true,
                onAddDirectory: () => addedDir = true,
                onClear: () => setState(() => cleared = true),
                onSelectPhoto: (path) => setState(() => selected = path),
              );
            },
          ),
        ),
      );
      await _pumpUntilImagesDecoded(tester);

      expect(find.byType(Card), findsNothing);
      expect(find.text('2'), findsOneWidget);

      // Select second photo.
      await tester.tap(find.text('b.png'));
      await tester.pumpAndSettle();
      expect(selected, photoB.path);

      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect(tiles[0].selected, isFalse);
      expect(tiles[1].selected, isTrue);

      // Selected and unselected titles both stay FontWeight.w400 to avoid Windows font shift.
      final titleA = tester.widget<Text>(find.text('a.png'));
      final titleB = tester.widget<Text>(find.text('b.png'));
      expect(titleA.style?.fontWeight, equals(FontWeight.w400));
      expect(titleB.style?.fontWeight, equals(FontWeight.w400));
      expect(titleA.style?.fontFamily, equals(titleB.style?.fontFamily));

      // Trigger add buttons & drawer close.
      await tester.tap(find.text('添加照片'));
      await tester.tap(find.text('添加目录'));
      await tester.tap(find.byTooltip('关闭队列'));
      expect(addedImages, isTrue);
      expect(addedDir, isTrue);
      expect(closedDrawer, isTrue);

      // Clear queue and verify empty state disables clear button.
      await tester.tap(find.byTooltip('清空列表'));
      await tester.pumpAndSettle();
      expect(cleared, isTrue);
      expect(find.text('0'), findsOneWidget);
      final clearBtn = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline),
      );
      expect(clearBtn.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
