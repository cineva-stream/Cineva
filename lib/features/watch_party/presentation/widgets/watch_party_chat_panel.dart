import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../data/services/watch_party_service.dart';
import '../../domain/models/watch_party_room.dart';
import '../providers/watch_party_provider.dart';

/// Side panel for Watch Party: displays Room Code, online member count, Host permission checkbox,
/// realtime chat message feed, Quick Emoji Reactions bar, and message input.
class WatchPartyChatPanel extends ConsumerStatefulWidget {
  final VoidCallback? onClose;

  const WatchPartyChatPanel({super.key, this.onClose});

  @override
  ConsumerState<WatchPartyChatPanel> createState() =>
      _WatchPartyChatPanelState();
}

class _WatchPartyChatPanelState extends ConsumerState<WatchPartyChatPanel> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  int _lastMessageCount = 0;

  static const List<String> _quickEmojis = ['❤️', '😂', '😱', '🔥', '👏', '🍿'];

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  void _handleSendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    ref.read(watchPartyProvider.notifier).sendMessage(text);
    _textController.clear();
    _scrollToBottom();
  }

  void _copyRoomCode(WatchPartyRoom room, AppStrings s) {
    final textToCopy = room.isProtectedByPin
        ? s.watchPartyCodeWithPin(room.roomCode, room.pin ?? '')
        : room.roomCode;
    Clipboard.setData(ClipboardData(text: textToCopy));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          room.isProtectedByPin
              ? s.watchPartyPinCopied
              : s.watchPartyCodeCopied,
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _shareRoomLink(WatchPartyRoom room, AppStrings s) {
    final url = '${AppConstants.watchPartyWebBaseUrl}/${room.roomCode}';
    final textToCopy = s.watchPartyShareText(
      url,
      room.isProtectedByPin,
      roomCode: room.roomCode,
    );
    Clipboard.setData(ClipboardData(text: textToCopy));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(s.watchPartyShareCopied(url, room.isProtectedByPin)),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _confirmLeaveRoom(AppStrings s) {
    final isHost = ref.read(watchPartyProvider).isHost;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          isHost
              ? s.watchPartyEndRoomConfirmTitle
              : s.watchPartyLeaveConfirm,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          isHost
              ? s.watchPartyEndRoomConfirmDesc
              : s.watchPartyLeaveConfirmDesc,
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              s.dialogCancel,
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              if (isHost) {
                ref.read(watchPartyProvider.notifier).deleteRoom();
              } else {
                ref.read(watchPartyProvider.notifier).leaveRoom();
              }
            },
            child: Text(
              isHost
                  ? s.watchPartyDeleteAndLeave
                  : s.watchPartyLeaveBtn,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final watchPartyState = ref.watch(watchPartyProvider);
    final room = watchPartyState.room;
    if (room == null) return const SizedBox.shrink();

    final s = ref.watch(appStringsProvider);
    final isHost = watchPartyState.isHost;
    final e2eeReady = ref.read(watchPartyServiceProvider).isE2eeReady;

    if (room.messages.length != _lastMessageCount) {
      _lastMessageCount = room.messages.length;
      _scrollToBottom();
    }

    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: 340,
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.94),
            border: Border(
              left: BorderSide(
                color: AppColors.subtleFillStrong,
                width: 1,
              ),
            ),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: AppColors.isLight ? 0.12 : 0.25),
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.hairline,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Iconsax.people,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          s.watchPartyTitle,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        // Leave Room Icon Button
                        IconButton(
                          onPressed: () => _confirmLeaveRoom(s),
                          tooltip: s.watchPartyLeaveBtn,
                          icon: const Icon(
                            Icons.exit_to_app_rounded,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        // Close Panel Icon Button
                        IconButton(
                          onPressed: () {
                            if (widget.onClose != null) {
                              widget.onClose!();
                            } else {
                              ref
                                  .read(watchPartyProvider.notifier)
                                  .toggleChatPanel(false);
                            }
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    SizedBox(height: 8),

                    // Room Code Pill + PIN Badge + Member Count
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () => _copyRoomCode(room, s),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    room.roomCode,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.copy_rounded,
                                    size: 13,
                                    color: AppColors.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (room.isProtectedByPin) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.primary.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.lock_rounded,
                                    size: 12,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isHost ? 'PIN: ${room.pin}' : 'PIN',
                                    style: TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          SizedBox(width: 6),
                          InkWell(
                            onTap: () => _shareRoomLink(room, s),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: room.isProtectedByPin
                                    ? AppColors.primary.withValues(alpha: 0.14)
                                    : AppColors.primary.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.primary.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    room.isProtectedByPin
                                        ? Icons.lock_rounded
                                        : Icons.share_rounded,
                                    size: 12,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    room.isProtectedByPin
                                        ? s.watchPartyShareLocked
                                        : s.watchPartyShare,
                                    style: TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.hairline,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF4CAF50),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  s.watchPartyOnlineCount(room.members.length),
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (room.isE2eeEnabled) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            e2eeReady
                                ? Icons.lock_outline_rounded
                                : Icons.sync_lock_rounded,
                            size: 12,
                            color: e2eeReady
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            e2eeReady
                                ? s.watchPartyE2eeActive
                                : s.watchPartyE2eeSecuring,
                            style: TextStyle(
                              color: e2eeReady
                                  ? AppColors.success
                                  : AppColors.primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              if (isHost)
                Container(
                  margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: room.allowGuestControl
                          ? AppColors.primary.withValues(alpha: 0.4)
                          : AppColors.hairline,
                    ),
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        value: room.allowGuestControl,
                        activeColor: AppColors.primary,
                        checkColor: Colors.black,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onChanged: (val) {
                          ref
                              .read(watchPartyProvider.notifier)
                              .setAllowGuestControl(val ?? false);
                        },
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          s.watchPartyAllowGuestControl,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (!room.allowGuestControl)
                Container(
                  margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 13,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          s.watchPartyHostOnlyControlNotice,
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: Builder(
                  builder: (context) {
                    final seenIds = <String>{};
                    final displayMessages = <WatchPartyMessage>[];
                    for (final m in room.messages) {
                      if (seenIds.add(m.id)) {
                        displayMessages.add(m);
                      }
                    }

                    return ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      itemCount: displayMessages.length,
                      itemBuilder: (context, index) {
                        final msg = displayMessages[index];
                        return _buildMessageItem(
                          msg,
                          watchPartyState.myMemberId,
                          s,
                        );
                      },
                    );
                  },
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: AppColors.isLight ? 0.08 : 0.2),
                  border: Border(
                    top: BorderSide(
                      color: AppColors.hairline,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: _quickEmojis.map((emoji) {
                    return InkWell(
                      onTap: () {
                        ref
                            .read(watchPartyProvider.notifier)
                            .sendEmojiReaction(emoji);
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

              Container(
                padding: const EdgeInsets.fromLTRB(10, 6, 8, 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceVariant,
                  border: Border(
                    top: BorderSide(
                      color: AppColors.hairline,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _textController,
                        enabled: e2eeReady,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                        ),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _handleSendMessage(),
                        decoration: InputDecoration(
                          hintText: e2eeReady
                              ? s.watchPartyTypeMessage
                              : s.watchPartyE2eeSecuring,
                          hintStyle: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                          filled: true,
                          fillColor: AppColors.hairline,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 6),
                    IconButton(
                      onPressed: e2eeReady ? _handleSendMessage : null,
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.all(8),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _localizeSystemMessage(String text, AppStrings s) {
    final pauseMatch = RegExp(
      r'^(.+?)\s+(?:menjeda video di|paused the video at|paused video at)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (pauseMatch != null) {
      return s.watchPartyActionPause(
        pauseMatch.group(1)!.trim(),
        pauseMatch.group(2)!.trim(),
      );
    }

    final playMatch = RegExp(
      r'^(.+?)\s+(?:memutar video di|resumed the video at|resumed video at|played video at)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (playMatch != null) {
      return s.watchPartyActionPlay(
        playMatch.group(1)!.trim(),
        playMatch.group(2)!.trim(),
      );
    }

    final forwardMatch = RegExp(
      r'^(.+?)\s+(?:memajukan video ke|forwarded the video to|forwarded video to)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (forwardMatch != null) {
      return s.watchPartyActionForward(
        forwardMatch.group(1)!.trim(),
        forwardMatch.group(2)!.trim(),
      );
    }

    final rewindMatch = RegExp(
      r'^(.+?)\s+(?:memundurkan video ke|rewound the video to|rewound video to)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (rewindMatch != null) {
      return s.watchPartyActionRewind(
        rewindMatch.group(1)!.trim(),
        rewindMatch.group(2)!.trim(),
      );
    }

    final seekMatch = RegExp(
      r'^(.+?)\s+(?:melompat ke|jumped to|seeked to)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (seekMatch != null) {
      return s.watchPartyActionSeek(
        seekMatch.group(1)!.trim(),
        seekMatch.group(2)!.trim(),
      );
    }

    final createdMatch = RegExp(
      r'^(?:Ruang Nonton Bareng dibuat oleh|Watch Party room created by)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (createdMatch != null) {
      return s.watchPartyRoomCreated(createdMatch.group(1)!.trim());
    }

    final joinMatch = RegExp(
      r'^(.+?)\s+(?:telah bergabung ke ruangan|joined the room)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (joinMatch != null) {
      return s.watchPartyMemberJoined(joinMatch.group(1)!.trim());
    }

    final leaveMatch = RegExp(
      r'^(.+?)\s+(?:meninggalkan ruangan|left the room)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (leaveMatch != null) {
      return s.watchPartyMemberLeft(leaveMatch.group(1)!.trim());
    }

    if (text.contains('Host mengizinkan peserta mengontrol video') ||
        text.toLowerCase().contains('allowed members to control') ||
        text.toLowerCase().contains('allowed guests to control')) {
      return s.watchPartyControlUnlocked;
    }

    if (text.contains('Host mengunci kontrol video hanya untuk Host') ||
        text.toLowerCase().contains('locked video controls to host only')) {
      return s.watchPartyControlLocked;
    }

    return text;
  }

  Widget _buildMessageItem(
    WatchPartyMessage msg,
    String? myMemberId,
    AppStrings s,
  ) {
    if (msg.type == 'system') {
      final localizedText = _localizeSystemMessage(msg.text, s);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.subtleFill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              localizedText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
      );
    }

    if (msg.type == 'emoji') {
      final isMe = msg.senderId == myMemberId;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: isMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                msg.senderName,
                style: TextStyle(
                  color: msg.isHost
                      ? AppColors.primary
                      : AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(msg.emoji ?? '🔥', style: const TextStyle(fontSize: 28)),
            ],
          ),
        ),
      );
    }

    final isMe = msg.senderId == myMemberId;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isMe
                ? AppColors.primary.withValues(alpha: 0.85)
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(isMe ? 14 : 2),
              bottomRight: Radius.circular(isMe ? 2 : 14),
            ),
            border: Border.all(
              color: isMe
                  ? AppColors.primary
                  : AppColors.hairline,
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: isMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (!isMe)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      msg.senderName,
                      style: TextStyle(
                        color: msg.isHost
                            ? AppColors.primary
                            : AppColors.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (msg.isHost) ...[
                      SizedBox(width: 4),
                      const Text('👑', style: TextStyle(fontSize: 9)),
                    ],
                  ],
                ),
              const SizedBox(height: 2),
              Text(
                msg.text == WatchPartyService.e2eePendingToken
                    ? s.watchPartyE2eeSecuring
                    : msg.text == WatchPartyService.e2eeDecryptErrorToken
                        ? s.watchPartyE2eeDecryptError
                        : msg.text,
                style: TextStyle(
                  color: msg.text == WatchPartyService.e2eePendingToken ||
                          msg.text == WatchPartyService.e2eeDecryptErrorToken
                      ? (isMe ? Colors.black87 : AppColors.textSecondary)
                      : (isMe ? Colors.black : AppColors.textPrimary),
                  fontSize: 12.5,
                  height: 1.3,
                  fontStyle: msg.text == WatchPartyService.e2eePendingToken ||
                          msg.text == WatchPartyService.e2eeDecryptErrorToken
                      ? FontStyle.italic
                      : FontStyle.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
