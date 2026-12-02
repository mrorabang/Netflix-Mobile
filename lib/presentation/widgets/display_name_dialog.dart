import 'package:flutter/material.dart';
import 'package:netflix_clone/core/colors/colors.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:netflix_clone/infrastructure/watch_party/watch_party_service.dart';

/// Prompts the user to enter their device display name.
/// When [barrierDismissible] is false (first-time launch), the user must enter a non-empty name once;
/// once saved to [LocalUserStore], it is synced to [WatchPartyService] and never prompted again.
Future<String?> showDisplayNamePromptDialog(
  BuildContext context, {
  bool barrierDismissible = false,
  String? initialName,
}) async {
  final controller = TextEditingController(text: initialName ?? '');
  String? errorText;

  final savedName = await showDialog<String>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit() async {
            final trimmed = controller.text.trim();
            if (trimmed.isEmpty) {
              setDialogState(() {
                errorText = 'Vui lòng nhập tên của bạn.';
              });
              return;
            }
            if (trimmed.length > 32) {
              setDialogState(() {
                errorText = 'Tên tối đa 32 ký tự.';
              });
              return;
            }
            await LocalUserStore.instance.setDisplayName(trimmed);
            WatchPartyService.instance.username = trimmed;
            if (ctx.mounted) {
              Navigator.of(ctx).pop(trimmed);
            }
          }

          return PopScope(
            canPop: barrierDismissible,
            child: AlertDialog(
              backgroundColor: kSurfaceColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: Color(0x26FFFFFF)),
              ),
              title: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0x2AE50914),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.person_rounded,
                      color: kNetflixRed,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      barrierDismissible
                          ? 'Đổi tên hiển thị'
                          : 'Nhập tên của bạn',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tên này sẽ được lưu trên thiết bị và dùng trong phòng Xem Chung (Party).',
                    style: TextStyle(
                      color: kGray,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 32,
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() => errorText = null);
                      }
                    },
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      counterStyle: const TextStyle(color: kGray, fontSize: 11),
                      hintText: 'VD: Minh, Linh, Anh Khoa...',
                      hintStyle: const TextStyle(color: kGray, fontSize: 13.5),
                      errorText: errorText,
                      filled: true,
                      fillColor: kCardColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: kNetflixRed,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                if (barrierDismissible)
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text(
                      'Hủy',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kNetflixRed,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: submit,
                  child: Text(
                    barrierDismissible ? 'Lưu tên' : 'Bắt đầu xem',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  controller.dispose();
  return savedName;
}
