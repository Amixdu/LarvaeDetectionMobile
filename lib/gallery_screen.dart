import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart'; // For formatting dates
import 'package:path_provider/path_provider.dart';
import 'upload_service.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  List<FileSystemEntity> _videos = [];
  bool _isLoading = true;

  // Use the S3Uploader (it automatically reads from your .env)
  final VideoUploader _uploader = S3Uploader();

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  /// 1. Load all files from the App's Document Directory
  Future<void> _loadVideos() async {
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();

    // Filter for .mp4 files only and sort by newest first
    setState(() {
      _videos = files.where((file) => file.path.endsWith('.mp4')).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      _isLoading = false;
    });
  }

  /// 2. Upload Logic
  Future<void> _uploadVideo(File videoFile) async {
    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator()),
    );

    final key = await _uploader.uploadVideo(videoFile);
    final success = key != null;

    // Close loading indicator
    if (mounted) Navigator.pop(context);

    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Upload Success! Deleting local file...')),
        );
      }
      // OPTIONAL: Delete the file after successful upload to save space
      await videoFile.delete();
      _loadVideos(); // Refresh list
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ Upload Failed. Check internet connection.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Pending Uploads")),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _videos.isEmpty
          ? const Center(child: Text("No saved videos."))
          : ListView.builder(
        itemCount: _videos.length,
        itemBuilder: (context, index) {
          final file = _videos[index] as File;
          final fileSizeMb = (file.lengthSync() / (1024 * 1024)).toStringAsFixed(1);
          final date = file.statSync().modified;
          final dateString = DateFormat('MMM dd, yyyy - hh:mm a').format(date);

          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: ListTile(
              leading: const Icon(Icons.videocam, size: 40),
              title: Text(dateString),
              subtitle: Text("$fileSizeMb MB"),
              trailing: IconButton(
                icon: const Icon(Icons.cloud_upload, color: Colors.blue),
                onPressed: () => _uploadVideo(file),
              ),
            ),
          );
        },
      ),
    );
  }
}