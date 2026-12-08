import 'dart:convert';
import 'package:http/http.dart' as http;

const cloudName = 'f0razsw6';
const uploadPreset = 'roguex';

Future<String> uploadFile(String path, String name) async {
  final req = http.MultipartRequest(
      'POST',
      Uri.parse(
          'https://api.cloudinary.com/v1_1/$cloudName/auto/upload'));
  req.fields['upload_preset'] = uploadPreset;
  req.files
      .add(await http.MultipartFile.fromPath('file', path, filename: name));
  final res = await req.send();
  final body = await res.stream.bytesToString();
  if (res.statusCode != 200) {
    throw Exception('Upload failed (${res.statusCode}): $body');
  }
  return jsonDecode(body)['secure_url'].toString();
}
