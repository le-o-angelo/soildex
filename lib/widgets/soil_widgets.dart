import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../screens/auth_screen.dart';
import '../services/api_service.dart';
import '../theme/soil_theme.dart';

void showSoilMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: Colors.green.shade800,
        showCloseIcon: true,
        closeIconColor: Colors.white,
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

void showSoilError(
  BuildContext context,
  Object error, {
  VoidCallback? onRetry,
}) {
  final message = error is ApiException
      ? error.message
      : 'Something went wrong. $error';
  final isValidationError =
      error is ApiException &&
      (error.statusCode == 400 || error.statusCode == 422);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: isValidationError
            ? Colors.orange.shade900
            : Colors.red.shade800,
        showCloseIcon: true,
        closeIconColor: Colors.white,
        content: Text(message),
        action: onRetry == null
            ? null
            : SnackBarAction(
                label: 'Retry',
                textColor: Colors.white,
                onPressed: onRetry,
              ),
      ),
    );
}

Future<void> logOut(BuildContext context) async {
  await ApiService.instance.clearSession();
  if (!context.mounted) {
    return;
  }
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute<void>(
      builder: (context) =>
          const AuthScreen(initialMessage: 'You have been logged out.'),
    ),
    (route) => false,
  );
}

class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => logOut(context),
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      child: const Text('Logout'),
    );
  }
}

class GradeBadge extends StatelessWidget {
  const GradeBadge({super.key, required this.grade, this.percent});

  final String grade;
  final double? percent;

  @override
  Widget build(BuildContext context) {
    final color = gradeColor(grade);
    final percentText = percent == null ? '' : '  ${formatPercent(percent!)}%';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        '$grade$percentText',
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class SubmissionStatusBadge extends StatelessWidget {
  const SubmissionStatusBadge({super.key, required this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'pending_review' => ('Pending Review', Colors.orange.shade800),
      'approved' => ('Approved', Colors.green.shade800),
      'rejected' => ('Rejected', Colors.red.shade800),
      _ => ('Personal', soilForest),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    final isAdmin = role == 'admin';
    final label = switch (role) {
      'admin' => 'Admin',
      'expert' => 'Expert',
      _ => 'User',
    };
    final color = isAdmin ? soilForest : soilSage;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isAdmin ? soilMint : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.icon = Icons.spa_outlined,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: soilSage),
            const SizedBox(height: 12),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: soilForest, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class KpiWrap extends StatelessWidget {
  const KpiWrap({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 980
            ? 4
            : width >= 640
            ? 2
            : 1;
        const gap = 12.0;
        final itemWidth = (width - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

class SoilPageBody extends StatelessWidget {
  const SoilPageBody({super.key, required this.child, this.maxWidth = 960});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

const soilParameterHelpMessage =
    'Overall Rating: Combined soil health and fertility score (A to F).\n'
    'pH: Soil acidity or alkalinity; 5.5–7.0 is ideal for most Filipino crops.\n'
    'EC (Salinity): Electrical conductivity in dS/m shows dissolved nutrient '
    'salts; overly high EC causes salt stress.\n'
    'Moisture %: Volumetric water content in the root zone (dry, optimal, or '
    'waterlogged).\n'
    'Temperature (°C): Root-zone soil temperature affects germination and '
    'nutrient uptake.';

class SoilDialogTitle extends StatelessWidget {
  const SoilDialogTitle({super.key, required this.child, this.onClose});

  final Widget child;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: child),
        IconButton(
          tooltip: 'Close',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: onClose ?? () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}

class SoilParameterHelpButton extends StatelessWidget {
  const SoilParameterHelpButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'About soil parameters',
      visualDensity: VisualDensity.compact,
      onPressed: () {
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: SoilDialogTitle(child: const Text('Soil parameters')),
            content: const SingleChildScrollView(
              child: Text(soilParameterHelpMessage),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
      icon: const Icon(Icons.info_outline),
    );
  }
}
