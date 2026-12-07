import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../run/run_models.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Pure-black modal bottom sheet for pinning prayer notes & reflections at the
/// walker's current GPS coordinates, with quick-tap prompt chips and delete support.
class WalkNoteSheet extends StatefulWidget {
  final double currentLat;
  final double currentLng;
  final List<WalkNote> existingNotes;
  final ValueChanged<WalkNote> onNoteAdded;
  final ValueChanged<String> onNoteDeleted;

  const WalkNoteSheet({
    super.key,
    required this.currentLat,
    required this.currentLng,
    required this.existingNotes,
    required this.onNoteAdded,
    required this.onNoteDeleted,
  });

  static Future<void> show({
    required BuildContext context,
    required double currentLat,
    required double currentLng,
    required List<WalkNote> existingNotes,
    required ValueChanged<WalkNote> onNoteAdded,
    required ValueChanged<String> onNoteDeleted,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => WalkNoteSheet(
        currentLat: currentLat,
        currentLng: currentLng,
        existingNotes: existingNotes,
        onNoteAdded: onNoteAdded,
        onNoteDeleted: onNoteDeleted,
      ),
    );
  }

  @override
  State<WalkNoteSheet> createState() => _WalkNoteSheetState();
}

class _WalkNoteSheetState extends State<WalkNoteSheet> {
  static const List<String> _quickPrompts = [
    'Prayer for neighborhood',
    'Grateful',
    'Peace & healing',
    'Praise',
  ];

  final TextEditingController _noteController = TextEditingController();
  late List<WalkNote> _notes;

  @override
  void initState() {
    super.initState();
    _notes = List<WalkNote>.from(widget.existingNotes);
    _noteController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _applyPrompt(String prompt) {
    HapticFeedback.selectionClick();
    final current = _noteController.text.trim();
    final updated = current.isEmpty ? prompt : '$current · $prompt';
    _noteController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: updated.length),
    );
  }

  void _pinNote() {
    final text = _noteController.text.trim();
    if (text.isEmpty) return;

    HapticFeedback.mediumImpact();
    final now = DateTime.now();
    final note = WalkNote(
      id: '${now.microsecondsSinceEpoch}',
      text: text,
      latitude: widget.currentLat,
      longitude: widget.currentLng,
      timestamp: now,
    );
    widget.onNoteAdded(note);
    _noteController.clear();
    Navigator.of(context).pop();
  }

  void _deleteNote(WalkNote note) {
    HapticFeedback.lightImpact();
    setState(() {
      _notes.removeWhere((n) => n.id == note.id);
    });
    widget.onNoteDeleted(note.id);
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final canSubmit = _noteController.text.trim().isNotEmpty;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.84,
      ),
      padding: EdgeInsets.only(top: 12, bottom: bottomInset + 20),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header + subtle GPS badge
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Add Walk Note',
                      style: AppTypography.base.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141418),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          color: AppColors.primaryLight,
                          size: 13,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${widget.currentLat.toStringAsFixed(4)}, ${widget.currentLng.toStringAsFixed(4)}',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Quick-tap prayer/reflection chips
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quickPrompts.map((prompt) {
                  return GestureDetector(
                    onTap: () => _applyPrompt(prompt),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        prompt,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 14),

              // Borderless dark rounded text input
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF121215),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: TextField(
                  controller: _noteController,
                  maxLines: 3,
                  minLines: 3,
                  autofocus: false,
                  cursorColor: AppColors.primary,
                  style: AppTypography.base.copyWith(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    hintText:
                        'Write a prayer note or reflection at this spot...',
                    hintStyle: AppTypography.base.copyWith(
                      color: AppColors.textMuted,
                      fontSize: 14.5,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Full-rounded Primary CTA
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: canSubmit ? _pinNote : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    disabledBackgroundColor: const Color(0xFF28292F),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: AppColors.textMuted,
                    elevation: 0,
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: Text(
                    'Pin Note to Map',
                    style: AppTypography.button.copyWith(
                      color: canSubmit ? Colors.white : AppColors.textMuted,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),

              // Existing notes pinned during this walk
              if (_notes.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Pinned on This Walk (${_notes.length})',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _notes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final note = _notes[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141418),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.starGold,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  note.text,
                                  style: AppTypography.base.copyWith(
                                    color: AppColors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _formatTime(note.timestamp),
                                  style: AppTypography.bodySmall.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _deleteNote(note),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: AppColors.textMuted,
                              size: 20,
                            ),
                            tooltip: 'Delete note',
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
