import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/camera_provider.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class FilterItem {
  final String id;
  final String name;
  final Color previewColor;
  final IconData icon;
  
  const FilterItem({
    required this.id,
    required this.name,
    required this.previewColor,
    required this.icon,
  });
}

class FilterCatalog {
  static const List<FilterItem> filters = [
    FilterItem(id: 'original', name: 'Original', 
      previewColor: Colors.grey, icon: Icons.circle),
    FilterItem(id: 'natural', name: 'Natural', 
      previewColor: Color(0xFFFFF4E0), icon: Icons.wb_sunny),
    FilterItem(id: 'vintage', name: 'Vintage', 
      previewColor: Color(0xFFD4A574), icon: Icons.auto_stories),
    FilterItem(id: 'bw', name: 'B&W', 
      previewColor: Colors.black87, icon: Icons.brightness_6),
    FilterItem(id: 'warm', name: 'Warm', 
      previewColor: Color(0xFFFFB74D), icon: Icons.whatshot),
    FilterItem(id: 'cool', name: 'Cool', 
      previewColor: Color(0xFF64B5F6), icon: Icons.ac_unit),
    FilterItem(id: 'vivid', name: 'Vivid', 
      previewColor: Color(0xFFFF5252), icon: Icons.color_lens),
    FilterItem(id: 'soft', name: 'Soft', 
      previewColor: Color(0xFFF8BBD0), icon: Icons.blur_on),
    FilterItem(id: 'dramatic', name: 'Dramatic', 
      previewColor: Color(0xFF424242), icon: Icons.contrast),
    FilterItem(id: 'retro', name: 'Retro', 
      previewColor: Color(0xFF8D6E63), icon: Icons.history),
    FilterItem(id: 'ins_style', name: 'Ins Style', 
      previewColor: Color(0xFFE1BEE7), icon: Icons.camera_alt),
    FilterItem(id: 'sepia', name: 'Sepia',
      previewColor: Color(0xFF9C7652), icon: Icons.filter_vintage),
    FilterItem(id: 'rose', name: 'Rose',
      previewColor: Color(0xFFF48FB1), icon: Icons.local_florist),
    FilterItem(id: 'teal', name: 'Teal',
      previewColor: Color(0xFF80DEEA), icon: Icons.water),
    FilterItem(id: 'pastel', name: 'Pastel',
      previewColor: Color(0xFFE1BEE7), icon: Icons.bubble_chart),
    FilterItem(id: 'cinematic', name: 'Cinematic',
      previewColor: Color(0xFF607D8B), icon: Icons.movie_filter),
    FilterItem(id: 'sunset', name: 'Sunset',
      previewColor: Color(0xFFFF8A65), icon: Icons.wb_twilight),
    FilterItem(id: 'emerald', name: 'Emerald',
      previewColor: Color(0xFF43A047), icon: Icons.eco),
    FilterItem(id: 'lavender', name: 'Lavender',
      previewColor: Color(0xFF9575CD), icon: Icons.spa),
    FilterItem(id: 'midnight', name: 'Midnight',
      previewColor: Color(0xFF283593), icon: Icons.nightlight_round),

  ];
}

class FilterCarousel extends StatefulWidget {
  const FilterCarousel({super.key});

  @override
  State<FilterCarousel> createState() => _FilterCarouselState();
}

class _FilterCarouselState extends State<FilterCarousel> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraProvider>();
    final l10n = AppLocalizations.of(context);
    final filters = FilterCatalog.filters;

    return Container(
      height: 70,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black54, Colors.transparent],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.filters,
            style: const TextStyle(
              color: Colors.white70, fontSize: 11, letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.builder(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: filters.length,
              itemBuilder: (context, index) {
                final filter = filters[index];
                final isSelected = provider.currentFilter == filter.id;
                return _FilterChip(
                  filter: filter,
                  isSelected: isSelected,
                  onTap: () {
                    SoundManager.playFilterChangeSound();
                    provider.setFilter(filter.id);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final FilterItem filter;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.filter,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.symmetric(horizontal: 6),
        width: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: filter.previewColor.withOpacity(isSelected ? 1 : 0.6),
          border: Border.all(
            color: isSelected ? const Color(0xFFFFFC00) : Colors.white24,
            width: isSelected ? 2.5 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(filter.icon, color: Colors.white, size: 22),
            const SizedBox(height: 4),
            Text(
              _localizedFilterName(context, filter),
              style: TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

String _localizedFilterName(BuildContext context, FilterItem filter) {
  final l10n = AppLocalizations.of(context);
  if (l10n.locale.languageCode != 'ar') return filter.name;
  const arabicNames = <String, String>{
    'original': 'الأصلي',
    'natural': 'طبيعي',
    'vintage': 'كلاسيكي',
    'bw': 'أبيض وأسود',
    'warm': 'دافئ',
    'cool': 'بارد',
    'vivid': 'حيوي',
    'soft': 'ناعم',
    'dramatic': 'درامي',
    'retro': 'ريترو',
    'ins_style': 'إنستغرام',
    'sepia': 'سيبيا',
    'rose': 'وردي',
    'teal': 'تركواز',
    'pastel': 'باستيل',
    'cinematic': 'سينمائي',
    'sunset': 'غروب',
    'emerald': 'زمردي',
    'lavender': 'لافندر',
    'midnight': 'منتصف الليل',
  };
  return arabicNames[filter.id] ?? filter.name;
}
