import 'package:material_ui/material_ui.dart';

/// Supported content source platforms for SAVEBOX.
enum SocialPlatform {
  instagram(
    id: 'instagram',
    label: 'Instagram',
    accentColor: Color(0xFFE1306C),
    icon: Icons.camera_alt_outlined,
  ),
  youtube(
    id: 'youtube',
    label: 'YouTube',
    accentColor: Color(0xFFFF0000),
    icon: Icons.play_circle_outline,
  ),
  facebook(
    id: 'facebook',
    label: 'Facebook',
    accentColor: Color(0xFF1877F2),
    icon: Icons.public_outlined,
  ),
  threads(
    id: 'threads',
    label: 'Threads',
    accentColor: Color(0xFF1E293B),
    darkAccentColor: Color(0xFFE2E8F0),
    icon: Icons.alternate_email,
  ),
  pinterest(
    id: 'pinterest',
    label: 'Pinterest',
    accentColor: Color(0xFFE60023),
    icon: Icons.push_pin_outlined,
  ),
  x(
    id: 'x',
    label: 'X',
    accentColor: Color(0xFF0F172A),
    darkAccentColor: Color(0xFFF1F5F9),
    icon: Icons.tag,
  ),
  website(
    id: 'website',
    label: 'Website',
    accentColor: Color(0xFF0CA678),
    icon: Icons.language_outlined,
  );

  const SocialPlatform({
    required this.id,
    required this.label,
    required this.accentColor,
    required this.icon,
    this.darkAccentColor,
  });

  /// Stable serialized identifier matching backend enum values.
  final String id;

  /// Human-readable platform display name.
  final String label;

  /// Brand accent color used for platform badges and filter pills in light mode.
  final Color accentColor;

  /// Optional higher-contrast brand accent color for dark surfaces.
  final Color? darkAccentColor;

  /// Vector icon representing the platform in Material UI.
  final IconData icon;

  /// Returns an accessible accent color for the active [Brightness].
  Color adaptiveAccentColor(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return darkAccentColor ?? accentColor;
    }
    return accentColor;
  }

  /// Resolves a [SocialPlatform] from a serialized string ID, defaulting to [website].
  static SocialPlatform fromId(String? rawId) {
    if (rawId == null || rawId.isEmpty) {
      return SocialPlatform.website;
    }
    final normalized = rawId.trim().toLowerCase();
    for (final platform in SocialPlatform.values) {
      if (platform.id == normalized) {
        return platform;
      }
    }
    return SocialPlatform.website;
  }
}
