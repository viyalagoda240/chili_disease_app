import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chili Disease Detector',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  File? _image;
  bool _isLoading = false;
  Map<String, dynamic>? _result;

  Interpreter? _chiliDetector;
  Interpreter? _healthyDiseased;
  Interpreter? _diseaseType;

  final List<String> _diseaseClasses = [
    'Healthy', 'Leaf Curl', 'Leaf Spot', 'Whitefly', 'Yellowish'
  ];

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  Future<void> _loadModels() async {
    _chiliDetector = await Interpreter.fromAsset('assets/models/chili_detector.tflite');
    _healthyDiseased = await Interpreter.fromAsset('assets/models/healthy_diseased.tflite');
    _diseaseType = await Interpreter.fromAsset('assets/models/disease_type.tflite');
  }

  List<List<List<List<double>>>> _preprocessImage(File imageFile) {
    final bytes = imageFile.readAsBytesSync();
    img.Image? image = img.decodeImage(bytes);
    image = img.copyResize(image!, width: 224, height: 224);

    return [
      List.generate(224, (y) =>
        List.generate(224, (x) {
          final pixel = image!.getPixel(x, y);
          return [
            pixel.r / 255.0,
            pixel.g / 255.0,
            pixel.b / 255.0,
          ];
        })
      )
    ];
  }

  double _getSeverity(File imageFile) {
    final bytes = imageFile.readAsBytesSync();
    img.Image? image = img.decodeImage(bytes);
    image = img.copyResize(image!, width: 224, height: 224);

    int affectedPixels = 0;
    int totalPixels = 224 * 224;

    for (int y = 0; y < 224; y++) {
      for (int x = 0; x < 224; x++) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();

        // Detect yellow/brown (disease) and white (whitefly)
        bool isYellowBrown = r > 100 && g > 80 && b < 100 && r > b;
        bool isWhite = r > 180 && g > 180 && b > 180;

        if (isYellowBrown || isWhite) affectedPixels++;
      }
    }

    return (affectedPixels / totalPixels) * 100;
  }

  Future<void> _analyzeImage() async {
    if (_image == null) return;

    setState(() {
      _isLoading = true;
      _result = null;
    });

    try {
      final input = _preprocessImage(_image!);

      // Step 0 - Chili leaf detector
      var output0 = [[0.0]];
      _chiliDetector!.run(input, output0);
      double chiliPred = output0[0][0];

      if (chiliPred >= 0.35) {
        setState(() {
          _result = {'step': 0, 'message': 'Not a chili leaf', 'confidence': chiliPred * 100};
          _isLoading = false;
        });
        return;
      }

      // Step 1 - Healthy or Diseased
      var output1 = [[0.0]];
      _healthyDiseased!.run(input, output1);
      double healthPred = output1[0][0];

      // Step 2 - Disease Type
      var output2 = [[0.0, 0.0, 0.0, 0.0, 0.0]];
      _diseaseType!.run(input, output2);
      List<double> diseasePred = output2[0];
      int diseaseIdx = diseasePred.indexOf(diseasePred.reduce((a, b) => a > b ? a : b));
      String diseaseName = _diseaseClasses[diseaseIdx];

      if (healthPred >= 0.5 || diseaseName == 'Healthy') {
        setState(() {
          _result = {'step': 1, 'message': 'Healthy', 'confidence': healthPred * 100};
          _isLoading = false;
        });
        return;
      }

      // Step 3 - Severity
      double affectedPercent = _getSeverity(_image!);
      String severity;
      if (affectedPercent < 15) {
        severity = 'Mild';
      } else if (affectedPercent < 40) {
        severity = 'Moderate';
      } else {
        severity = 'Severe';
      }

      setState(() {
        _result = {
          'step': 3,
          'disease': diseaseName,
          'confidence': diseasePred[diseaseIdx] * 100,
          'severity': severity,
          'affected': affectedPercent,
        };
        _isLoading = false;
      });

    } catch (e) {
      setState(() {
        _result = {'step': -1, 'message': 'Error: $e'};
        _isLoading = false;
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source);
    if (picked != null) {
      setState(() {
        _image = File(picked.path);
        _result = null;
      });
    }
  }

  Color _getSeverityColor(String severity) {
    switch (severity) {
      case 'Mild': return Colors.orange;
      case 'Moderate': return Colors.deepOrange;
      case 'Severe': return Colors.red;
      default: return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFF2E7D32),
        title: const Text('🌶️ Chili Disease Detector',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Image display
            GestureDetector(
              onTap: () => _pickImage(ImageSource.gallery),
              child: Container(
                height: 280,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF2E7D32), width: 2),
                ),
                child: _image != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(_image!, fit: BoxFit.cover))
                  : const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_photo_alternate, size: 60, color: Color(0xFF2E7D32)),
                        SizedBox(height: 8),
                        Text('Tap to select image', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
              ),
            ),

            const SizedBox(height: 16),

            // Buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Gallery'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Camera'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF388E3C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Analyze button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _image != null && !_isLoading ? _analyzeImage : null,
                icon: _isLoading
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.search),
                label: Text(_isLoading ? 'Analyzing...' : 'Analyze Leaf'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD32F2F),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Results
            if (_result != null) _buildResult(),
          ],
        ),
      ),
    );
  }

  Widget _buildResult() {
    if (_result!['step'] == 0) {
      return _buildResultCard(
        icon: Icons.cancel,
        iconColor: Colors.red,
        title: 'Not a Chili Leaf',
        subtitle: 'Please upload a clear image of a chili leaf.',
        color: Colors.red.shade50,
      );
    }

    if (_result!['step'] == 1) {
      return _buildResultCard(
        icon: Icons.check_circle,
        iconColor: Colors.green,
        title: 'Healthy Leaf ✅',
        subtitle: 'No disease detected. Your chili plant looks healthy!',
        color: Colors.green.shade50,
      );
    }

    if (_result!['step'] == 3) {
      final severity = _result!['severity'];
      final color = _getSeverityColor(severity);
      return Card(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
              const SizedBox(height: 8),
              const Text('Disease Detected', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              _buildInfoRow('Disease Type', _result!['disease'], Colors.orange),
              const SizedBox(height: 8),
              _buildInfoRow('Confidence', '${_result!['confidence'].toStringAsFixed(1)}%', Colors.blue),
              const SizedBox(height: 8),
              _buildInfoRow('Severity', severity, color),
              const SizedBox(height: 8),
              _buildInfoRow('Affected Area', '${_result!['affected'].toStringAsFixed(1)}%', color),
            ],
          ),
        ),
      );
    }

    return Text(_result!['message'] ?? 'Unknown error');
  }

  Widget _buildResultCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Card(
      color: color,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, size: 48, color: iconColor),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: const TextStyle(color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 15, color: Colors.black54)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: color.withOpacity(0.15),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _chiliDetector?.close();
    _healthyDiseased?.close();
    _diseaseType?.close();
    super.dispose();
  }
}