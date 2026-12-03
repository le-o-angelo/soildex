import 'package:flutter/material.dart';

class MethodologyScreen extends StatelessWidget {
  const MethodologyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Methodology & Model'),
        actions: [
          IconButton(
            tooltip: 'Close',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'How SoilDex evaluates soil',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'SoilDex uses soil pH, electrical conductivity (EC), moisture, '
                'and temperature to produce a general soil rating. Crop analysis '
                'compares the same readings with crop-specific environmental '
                'ranges and stress limits.',
              ),
              const SizedBox(height: 16),
              const _MethodCard(
                icon: Icons.category_outlined,
                title: 'Crop groups and rankings',
                body:
                    'The backend crop catalog groups Filipino crop options as '
                    'cereal, legume, and vegetable. Each scan receives a '
                    'precomputed suitability rating, grade, and short explanation '
                    'for every catalog crop. SoilDex sorts those stored ratings '
                    'to show rankings; changing a crop filter does not rerun the '
                    'model.',
              ),
              const SizedBox(height: 12),
              const _MethodCard(
                icon: Icons.calculate_outlined,
                title: 'How a crop rating is formed',
                body:
                    'The model predicts a score for each crop category from the '
                    'four soil readings. For each individual crop, SoilDex '
                    'combines 30% of that model score with 70% of a crop-specific '
                    'environment score, then applies explicit caps for severe '
                    'moisture or salinity stress. The resulting 0–100 score, '
                    'grade, and explanation are saved with the scan in '
                    'PostgreSQL JSONB.',
              ),
              const SizedBox(height: 12),
              const _MethodCard(
                icon: Icons.model_training_outlined,
                title: 'How the machine-learning model was built',
                body:
                    'The training script reads agro_environmental_dataset.csv, '
                    'keeps soil pH, moisture, salinity/EC, soil temperature, '
                    'plant category, and suitability_score, and one-hot encodes '
                    'the three plant categories. It uses a reproducible 80/20 '
                    'train/test split (random_state 42) and trains a '
                    'scikit-learn RandomForestRegressor with 50 trees and '
                    'maximum depth 12. The script reports mean absolute error '
                    'and R² on the held-out split, then serializes the model '
                    'together with its feature-column order using joblib. The '
                    'FastAPI service loads that bundle and uses it when a scan '
                    'is created or its ratings need to be rebuilt.',
              ),
              const SizedBox(height: 12),
              Card(
                color: theme.colorScheme.secondaryContainer,
                child: const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Suitability is not a confidence probability'),
                  subtitle: Text(
                    'The model uses predict(), not predict_proba(), and the '
                    'application does not calculate a calibrated confidence '
                    'metric. The displayed suitability scores and rankings are '
                    'ratings, not probabilities that a crop will succeed. Use '
                    'them as decision support alongside local expertise and '
                    'field conditions.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _MethodCard(
                icon: Icons.storage_outlined,
                title: 'Stored ratings and privacy',
                body:
                    'Crop ratings are stored with each scan so the heatmap, '
                    'report, and ranking views can reuse them immediately. '
                    'Private scans remain private; only scans approved under '
                    'SoilDex review rules are included in public map analysis.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(body),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
