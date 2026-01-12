import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'upload_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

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
  bool _isRecording = false;
  bool _isUploading = false;
  File? _videoFile; // <--- NEW: Holds the video before upload

  String _statusMessage = "Ready";
  Color _statusColor = Colors.green;

  // final VideoUploader _uploader = ApiUploader(
  //     apiUrl: "http://192.168.1.5:8000/api/v1/collect_video" // Your PC IP
  // );

  // final VideoUploader _uploader = SupabaseUploader();
  final VideoUploader _uploader = S3Uploader();

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (cameras.isEmpty) return;
    _controller = CameraController(cameras[0], ResolutionPreset.high);
    await _controller!.initialize();
    setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      // STOP RECORDING (But don't upload yet)
      final file = await _controller!.stopVideoRecording();
      setState(() {
        _isRecording = false;
        _videoFile = File(file.path); // Save file locally
        _statusMessage = "Review Video. Upload or Record Again.";
        _statusColor = Colors.blue;
      });
    } else {
      // START RECORDING (Clears previous unsaved video)
      await _controller!.startVideoRecording();
      setState(() {
        _videoFile = null; // Trash old video
        _isRecording = true;
        _statusMessage = "Recording...";
        _statusColor = Colors.red;
      });
    }
  }

  Future<void> _uploadVideo() async {
    if (_videoFile == null) return;

    setState(() {
      _isUploading = true;
      _statusMessage = "Uploading...";
    });

    bool success = await _uploader.uploadVideo(_videoFile!);

    if (success) {
      setState(() {
        _statusMessage = "✅ Success!";
        _statusColor = Colors.green;
        _videoFile = null;
      });
    } else {
      _showError("Upload Failed");
    }

    setState(() { _isUploading = false; });
  }

  void _showError(String msg) {
    setState(() {
      _statusMessage = msg;
      _statusColor = Colors.red;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null || !_controller!.value.isInitialized) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Camera Preview
          SizedBox.expand(child: CameraPreview(_controller!)),

          // 2. Status Bar
          Positioned(
            top: 50, left: 20, right: 20,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                _statusMessage,
                textAlign: TextAlign.center,
                style: TextStyle(color: _statusColor, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),

          // 3. Control Buttons (Bottom Row)
          Positioned(
            bottom: 40, left: 20, right: 20,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [

                // BUTTON 1: RECORD (Red)
                // If uploading, we hide controls
                if (!_isUploading)
                  GestureDetector(
                    onTap: _toggleRecording,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          height: 80, width: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                            color: _isRecording ? Colors.red : Colors.transparent,
                          ),
                          child: Icon(
                              _isRecording ? Icons.stop : Icons.videocam,
                              color: Colors.white,
                              size: 40
                          ),
                        ),
                        if (_videoFile != null) // Helper text if retaking
                          const Padding(
                            padding: EdgeInsets.only(top: 8.0),
                            child: Text("Retake", style: TextStyle(color: Colors.white)),
                          )
                      ],
                    ),
                  ),

                // BUTTON 2: UPLOAD (Blue)
                // Only appears if we have a file and are NOT recording
                if (_videoFile != null && !_isRecording && !_isUploading)
                  GestureDetector(
                    onTap: _uploadVideo,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          height: 80, width: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.blueAccent,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(Icons.cloud_upload, color: Colors.white, size: 40),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(top: 8.0),
                          child: Text("Upload", style: TextStyle(color: Colors.white)),
                        )
                      ],
                    ),
                  ),

                // Loading Spinner (Replaces buttons during upload)
                if (_isUploading)
                  const CircularProgressIndicator(color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }
}