import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

// THE CONTRACT
// Every backend (S3, Firebase, API) must implement this function.
abstract class VideoUploader {
  Future<bool> uploadVideo(File videoFile);
}

class SupabaseUploader implements VideoUploader {

  @override
  Future<bool> uploadVideo(File videoFile) async {
    try {
      // 1. Get Config
      final bucket = dotenv.env['SUPABASE_BUCKET']!;

      final String fileName = "larva_${DateTime.now().millisecondsSinceEpoch}.mp4";

      // 2. Upload (Supabase client is already initialized in main)
      await Supabase.instance.client.storage
          .from(bucket)
          .upload(fileName, videoFile);

      return true;
    } catch (e) {
      print("Supabase Error: $e");
      return false;
    }
  }
}

class ApiUploader implements VideoUploader {
  final String apiUrl;

  ApiUploader({required this.apiUrl});

  @override
  Future<bool> uploadVideo(File videoFile) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse(apiUrl));
      request.files.add(await http.MultipartFile.fromPath('file', videoFile.path));

      var response = await request.send();
      return response.statusCode == 200;
    } catch (e) {
      print("API Error: $e");
      return false;
    }
  }
}

/// Uploads directly to an AWS S3 Bucket using a Public PUT request.
class S3Uploader implements VideoUploader {
  // We no longer need a constructor with arguments!

  @override
  Future<bool> uploadVideo(File videoFile) async {
    try {
      // 1. Get Config from Environment
      final bucket = dotenv.env['AWS_BUCKET_NAME']!;
      final region = dotenv.env['AWS_REGION']!;
      final folder = dotenv.env['AWS_FOLDER_PATH'] ?? ''; // Optional

      // 2. Generate Filename
      final String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      String fileName = "larva_$timestamp.mp4";

      if (folder.isNotEmpty) {
        // Remove trailing slash if present to avoid double slashes
        final cleanFolder = folder.endsWith('/')
            ? folder.substring(0, folder.length - 1)
            : folder;
        fileName = "$cleanFolder/$fileName";
      }

      // 3. Upload
      final url = Uri.parse("https://$bucket.s3.$region.amazonaws.com/$fileName");

      print("S3 Uploading to: $url");

      final response = await http.put(
        url,
        body: await videoFile.readAsBytes(),
        headers: {
          "Content-Type": "video/mp4",
        },
      );

      return response.statusCode == 200;
    } catch (e) {
      print("S3 Error: $e");
      return false;
    }
  }
}