import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:path/path.dart' as path;
import 'package:http_parser/http_parser.dart';

// THE CONTRACT
// Every backend (S3, Firebase, API) must implement this function and
// return a storage key/identifier on success, or null on failure.
abstract class VideoUploader {
  Future<String?> uploadVideo(File videoFile);
}

class SupabaseUploader implements VideoUploader {

  @override
  Future<String?> uploadVideo(File videoFile) async {
    try {
      // 1. Get Config
      final bucket = dotenv.env['SUPABASE_BUCKET']!;

      final String fileName = "larva_${DateTime.now().millisecondsSinceEpoch}.mp4";

      // 2. Upload (Supabase client is already initialized in main)
      await Supabase.instance.client.storage
          .from(bucket)
          .upload(fileName, videoFile);

      // Return the storage key (file name within the bucket)
      return fileName;
    } catch (e) {
      print("Supabase Error: $e");
      return null;
    }
  }
}

class ApiUploader implements VideoUploader {
  final String apiUrl;

  ApiUploader({required this.apiUrl});

  @override
  Future<String?> uploadVideo(File videoFile) async {
    try {
      var request = http.MultipartRequest('POST', Uri.parse(apiUrl));
      request.files.add(await http.MultipartFile.fromPath('file', videoFile.path));

      var response = await request.send();
      if (response.statusCode == 200) {
        // Backend-specific: if it returns a JSON body with a key/id,
        // you can parse and return it here. For now, just return the
        // local file path as a placeholder identifier.
        return videoFile.path;
      }
      return null;
    } catch (e) {
      print("API Error: $e");
      return null;
    }
  }
}

/// Uploads directly to an AWS S3 Bucket using a Public PUT request.
class S3Uploader implements VideoUploader {
  @override
  Future<String?> uploadVideo(File videoFile) async {
    try {
      final backendBaseUrl = dotenv.env['BACKEND_BASE_URL']!;
      final presignEndpoint = '$backendBaseUrl/generate-upload-url';

      // Derive file extension from the actual file path, e.g. ".mp4" -> "mp4".
      final rawExtension = path.extension(videoFile.path); // includes the leading dot if present
      final sanitizedExtension = rawExtension.isNotEmpty
          ? rawExtension.substring(1).toLowerCase()
          : 'mp4';

      MediaType contentType;
      
      switch (sanitizedExtension) {
        case 'mov':
          contentType = MediaType('video', 'quicktime');
          break;
        case 'avi':
          contentType = MediaType('video', 'x-msvideo');
          break;
        case 'mp4':
        default:
          contentType = MediaType('video', 'mp4');
          break;
      }

      final apiKey = dotenv.env['API_KEY'];

      final presignResponse = await http.post(
        Uri.parse(presignEndpoint),
        headers: {
          'Content-Type': 'application/json',
          if (apiKey != null) 'x-api-key': apiKey,
        },
        body: jsonEncode({
          'extension': sanitizedExtension,
        }),
      );

      if (presignResponse.statusCode != 200) {
        print('Presign Error: HTTP ${presignResponse.statusCode} - ${presignResponse.body}');
        return null;
      }

      final decoded = jsonDecode(presignResponse.body) as Map<String, dynamic>;

      if (decoded['status'] != 'success') {
        print('Presign Error: Unexpected response structure: $decoded');
        return null;
      }

      final data = decoded['data'] as Map<String, dynamic>;
      final urlData = data['url'] as Map<String, dynamic>;
      final videoKey = data['video_key'] as String?;
      final uploadUrl = urlData['url'] as String;
      final fieldsDynamic = urlData['fields'] as Map<String, dynamic>;
      final fields = fieldsDynamic.map((key, value) => MapEntry(key, value.toString()));

      // 3. Perform form-based POST directly to S3 with the provided fields and file.
      final uri = Uri.parse(uploadUrl);
      final request = http.MultipartRequest('POST', uri);

      // Add all policy fields returned by the backend.
      request.fields.addAll(fields);

      // Add the actual file under the expected 'file' field.
      request.files.add(await http.MultipartFile.fromPath(
        'file', 
        videoFile.path,
        contentType: contentType, // <--- Now it handles MOV and AVI correctly
      ));

      final uploadResponse = await request.send();

      // S3 usually returns 204 or 201 for successful POST uploads, but accept any 2xx.
      final statusCode = uploadResponse.statusCode;
      final success = statusCode >= 200 && statusCode < 300;

      if (!success) {
        final responseString = await uploadResponse.stream.bytesToString();
        print('S3 Upload Error: HTTP $statusCode');
        print('S3 Error Body: $responseString');
        return null;
      }

      if (videoKey == null) {
        print('Presign Error: video_key missing from response: $decoded');
        return null;
      }

      return videoKey;
    } catch (e) {
      print("S3 Error: $e");
      return null;
    }
  }
}