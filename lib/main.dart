import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'upload_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

enum AppState { idle, recording, reviewing, uploading }

late List<CameraDescription> cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: ".env");

  try {
    cameras = await availableCameras();
  } on CameraException catch (e) {
    print('Error: ${e.code}');
  }

  runApp(const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: CameraScreen()
  ));
}

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});
  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  File? _processedFile;

  AppState _state = AppState.idle;
  String _statusMessage = "";

  final VideoUploader _uploader = S3Uploader();
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) return;
    _controller = CameraController(cameras[0], ResolutionPreset.medium);
    await _controller!.initialize();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  // ==========================================
  //                 ACTIONS
  // ==========================================

  // 1. DIRECT UPLOAD (New Logic)
  // Skips the "Review" screen entirely. Picks -> Uploads -> Done.
  Future<void> _pickAndUploadDirectly() async {
    final XFile? galleryVideo = await _picker.pickVideo(source: ImageSource.gallery);

    if (galleryVideo != null) {
      // 1. Show Uploading State immediately
      setState(() {
        _state = AppState.uploading;
        _statusMessage = "Uploading video...";
      });

      // 2. Perform Upload
      final key = await _uploader.uploadVideo(File(galleryVideo.path));
      final success = key != null;

      // 3. Show Result on Home Screen
      setState(() {
        _state = AppState.idle; // Go straight back to home
        _statusMessage = success ? "✅ Upload Successful!" : "❌ Upload Failed. Check Internet.";
      });

      // Clear message after 4 seconds
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted && _state == AppState.idle) setState(() => _statusMessage = "");
      });
    }
  }

  // 2. START RECORDING
  Future<void> _startRecording() async {
    await _controller!.startVideoRecording();
    setState(() {
      _state = AppState.recording;
      _statusMessage = "Recording...";
    });
  }

  // 3. STOP & RENAME
  Future<void> _stopRecording() async {
    final XFile rawVideo = await _controller!.stopVideoRecording();

    // Rename for professional storage
    final File renamedFile = await _renameToTimestamp(File(rawVideo.path));

    setState(() {
      _processedFile = renamedFile;
      _state = AppState.reviewing;
      _statusMessage = "Review Video";
    });
  }

  // 4. SAVE TO DEDICATED ALBUM
  Future<void> _saveToGallery() async {
    if (_processedFile == null) return;

    try {
      await Gal.putVideo(
          _processedFile!.path,
          album: 'Larva Collector' // The custom album name
      );

      setState(() {
        _state = AppState.idle;
        // Explicit confirmation message
        _statusMessage = "✅ Saved to Album: 'Larva Collector'";
        _processedFile = null;
      });

      Future.delayed(const Duration(seconds: 5), () {
        if (mounted && _state == AppState.idle) setState(() => _statusMessage = "");
      });

    } catch (e) {
      setState(() {
        _statusMessage = "❌ Error: Photos Permission Denied";
      });
    }
  }

  // 5. UPLOAD (From Recording Review)
  Future<void> _uploadFromReview() async {
    if (_processedFile == null) return;

    setState(() {
      _state = AppState.uploading;
      _statusMessage = "Uploading...";
    });

    final key = await _uploader.uploadVideo(_processedFile!);
    print('Uploaded video key: $key');
    final success = key != null;

    if (success) {
      setState(() {
        _statusMessage = "✅ Upload Success!";
        _state = AppState.idle;
        _processedFile = null;
      });
    } else {
      setState(() {
        _statusMessage = "❌ Upload Failed. Try Saving.";
        _state = AppState.reviewing;
      });
    }
  }

  void _cancel() {
    setState(() {
      _processedFile = null;
      _state = AppState.idle;
      _statusMessage = "";
    });
  }

  Future<File> _renameToTimestamp(File rawFile) async {
    final directory = await getApplicationDocumentsDirectory();
    final String timestamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    final String newPath = path.join(directory.path, 'Larva_$timestamp.mp4');
    return rawFile.copy(newPath);
  }

  // ==========================================
  //                   UI
  // ==========================================
  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SizedBox.expand(child: CameraPreview(_controller!)),

          // STATUS MESSAGE
          if (_statusMessage.isNotEmpty)
            Positioned(
              top: 50, left: 20, right: 20, // Added padding
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _statusMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),

          // BUTTONS
          Positioned(
            bottom: 40, left: 20, right: 20,
            child: _buildBottomButtons(),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomButtons() {
    switch (_state) {

    // CASE 1: HOME SCREEN
      case AppState.idle:
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            // LEFT: Direct Upload Button
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _iconBtn(Icons.cloud_upload, Colors.blueAccent, _pickAndUploadDirectly),
                const SizedBox(height: 5),
                const Text("Upload", style: TextStyle(color: Colors.white, fontSize: 12))
              ],
            ),

            // CENTER: Record
            GestureDetector(
              onTap: _startRecording,
              child: Container(
                height: 80, width: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  color: Colors.red,
                ),
                child: const Icon(Icons.videocam, color: Colors.white, size: 40),
              ),
            ),

            // RIGHT: Spacer to keep layout balanced
            const SizedBox(width: 60),
          ],
        );

      case AppState.recording:
        return Center(
          child: GestureDetector(
            onTap: _stopRecording,
            child: Container(
              height: 80, width: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                color: Colors.transparent,
              ),
              child: const Icon(Icons.stop, color: Colors.red, size: 50),
            ),
          ),
        );

      case AppState.reviewing:
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _actionButton("Discard", Icons.delete, Colors.grey, _cancel),
            _actionButton("Save", Icons.save_alt, Colors.blue, _saveToGallery),
            _actionButton("Upload", Icons.cloud_upload, Colors.green, _uploadFromReview),
          ],
        );

      case AppState.uploading:
        return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
  }

  Widget _iconBtn(IconData icon, Color color, VoidCallback onTap) {
    return FloatingActionButton(
      heroTag: icon.toString(),
      backgroundColor: color,
      onPressed: onTap,
      child: Icon(icon, color: Colors.white),
    );
  }

  Widget _actionButton(String label, IconData icon, Color color, VoidCallback onTap) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton(
          heroTag: label,
          backgroundColor: color,
          onPressed: onTap,
          child: Icon(icon, color: Colors.white),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ],
    );
  }
}