import 'package:flutter/material.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

bool _postCommentsTimeagoRoRegistered = false;

void _ensurePostCommentsTimeagoLocales() {
  if (_postCommentsTimeagoRoRegistered) return;
  timeago.setLocaleMessages('ro', timeago.RoMessages());
  _postCommentsTimeagoRoRegistered = true;
}

/// Immutable comment item rendered inside [PostCommentsSheet] (`E06`).
class PostComment {
  const PostComment({
    required this.id,
    required this.authorName,
    this.authorAvatar,
    required this.created,
    required this.text,
    this.likeCount = 0,
    this.likedByMe = false,
    this.replyToAuthor,
  });

  final String id;
  final String authorName;
  final String? authorAvatar;
  final DateTime created;
  final String text;
  final int likeCount;
  final bool likedByMe;
  final String? replyToAuthor;

  PostComment copyWith({
    String? id,
    String? authorName,
    String? authorAvatar,
    DateTime? created,
    String? text,
    int? likeCount,
    bool? likedByMe,
    String? replyToAuthor,
  }) {
    return PostComment(
      id: id ?? this.id,
      authorName: authorName ?? this.authorName,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      created: created ?? this.created,
      text: text ?? this.text,
      likeCount: likeCount ?? this.likeCount,
      likedByMe: likedByMe ?? this.likedByMe,
      replyToAuthor: replyToAuthor ?? this.replyToAuthor,
    );
  }
}

/// Opens the E06 post comments bottom sheet.
Future<void> showPostCommentsSheet({
  required BuildContext context,
  required List<PostComment> comments,
  String currentUserName = '',
  ValueChanged<PostComment>? onToggleLike,
  void Function(String text, PostComment? replyTo)? onSubmitComment,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => PostCommentsSheet(
      initialComments: comments,
      currentUserName: currentUserName,
      onToggleLike: onToggleLike,
      onSubmitComment: onSubmitComment,
    ),
  );
}

/// Dedicated bottom sheet for post comments (`E06`), independent of trail reviews.
class PostCommentsSheet extends StatefulWidget {
  const PostCommentsSheet({
    super.key,
    required this.initialComments,
    this.currentUserName = '',
    this.onToggleLike,
    this.onSubmitComment,
  });

  final List<PostComment> initialComments;
  final String currentUserName;
  final ValueChanged<PostComment>? onToggleLike;
  final void Function(String text, PostComment? replyTo)? onSubmitComment;

  @override
  State<PostCommentsSheet> createState() => _PostCommentsSheetState();
}

class _PostCommentsSheetState extends State<PostCommentsSheet> {
  late List<PostComment> _comments = List<PostComment>.of(
    widget.initialComments,
  );
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  PostComment? _replyingTo;

  @override
  void didUpdateWidget(covariant PostCommentsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialComments != widget.initialComments) {
      _comments = List<PostComment>.of(widget.initialComments);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _toggleLike(int index) {
    final current = _comments[index];
    final nextLiked = !current.likedByMe;
    final nextCount = nextLiked
        ? current.likeCount + 1
        : (current.likeCount > 0 ? current.likeCount - 1 : 0);
    final updated = current.copyWith(
      likedByMe: nextLiked,
      likeCount: nextCount,
    );
    setState(() => _comments[index] = updated);
    widget.onToggleLike?.call(updated);
  }

  void _startReply(PostComment comment) {
    setState(() => _replyingTo = comment);
    _focusNode.requestFocus();
  }

  void _submit() {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    final replyTo = _replyingTo;
    final displayAuthor = widget.currentUserName.trim().isNotEmpty
        ? widget.currentUserName.trim()
        : 'G';
    final newComment = PostComment(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      authorName: displayAuthor,
      created: DateTime.now(),
      text: raw,
      replyToAuthor: replyTo?.authorName,
    );
    setState(() {
      _comments.add(newComment);
      _replyingTo = null;
      _controller.clear();
    });
    widget.onSubmitComment?.call(raw, replyTo);
  }

  String _initialFor(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'G';
    return trimmed.substring(0, 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    _ensurePostCommentsTimeagoLocales();
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final inputFill = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final sendBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final sendFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return Padding(
      key: const Key('post-comments-sheet'),
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Centered title with ICU plural + circular close button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
              child: Row(
                children: [
                  const SizedBox(width: 40),
                  Expanded(
                    child: Text(
                      l10n.community_post_comments_count(_comments.length),
                      key: const Key('post-comments-title'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: Material(
                      color: inputFill,
                      shape: const CircleBorder(),
                      child: InkWell(
                        key: const Key('post-comments-close-btn'),
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: Icon(Icons.close, size: 20, color: inkColor),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: borderColor),

            // Comment list
            Flexible(
              child: _comments.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 32,
                      ),
                      child: Text(
                        l10n.no_comments_so_far,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: secondaryColor,
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      itemCount: _comments.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 16),
                      itemBuilder: (context, index) => _PostCommentRow(
                        comment: _comments[index],
                        onToggleLike: () => _toggleLike(index),
                        onReply: () => _startReply(_comments[index]),
                      ),
                    ),
            ),

            // Reply indicator banner (when replying to a specific author)
            if (_replyingTo != null)
              Container(
                color: inputFill,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.community_comment_reply_hint(
                          _replyingTo!.authorName,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: secondaryColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    GestureDetector(
                      key: const Key('post-comments-cancel-reply'),
                      onTap: () => setState(() => _replyingTo = null),
                      child: Icon(Icons.close, size: 16, color: secondaryColor),
                    ),
                  ],
                ),
              ),

            Divider(height: 1, color: borderColor),

            // Bottom composer pinned above keyboard
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                child: Row(
                  children: [
                    _CommentInitialAvatar(
                      name: widget.currentUserName.isNotEmpty
                          ? widget.currentUserName
                          : 'G',
                      overrideInitial: _initialFor(widget.currentUserName),
                      overrideColor: isDark
                          ? HiikoTokens.darkPrimary
                          : HiikoTokens.forest,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('post-comments-input'),
                        controller: _controller,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submit(),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: inkColor,
                        ),
                        decoration: InputDecoration(
                          hintText: _replyingTo != null
                              ? l10n.community_comment_reply_hint(
                                  _replyingTo!.authorName,
                                )
                              : l10n.community_comment_input_hint,
                          hintStyle: theme.textTheme.bodyMedium?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: secondaryColor,
                          ),
                          filled: true,
                          fillColor: inputFill,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Material(
                          color: sendBg,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const Key('post-comments-send-btn'),
                            customBorder: const CircleBorder(),
                            onTap: _submit,
                            child: Tooltip(
                              message: l10n.community_comment_send_tooltip,
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(
                                  Icons.send_outlined,
                                  size: 20,
                                  color: sendFg,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostCommentRow extends StatelessWidget {
  const _PostCommentRow({
    required this.comment,
    required this.onToggleLike,
    required this.onReply,
  });

  final PostComment comment;
  final VoidCallback onToggleLike;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final mutedColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final localeCode = Localizations.localeOf(context).languageCode;
    final relativeTime = timeago.format(comment.created, locale: localeCode);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CommentInitialAvatar(
          name: comment.authorName,
          avatarUrl: comment.authorAvatar,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      comment.authorName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    relativeTime,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: mutedColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                comment.text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: inkColor,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                key: Key('post-comment-reply-${comment.id}'),
                onTap: onReply,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    l10n.community_comment_reply,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w600,
                      color: secondaryColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: Key('post-comment-like-${comment.id}'),
              tooltip: l10n.community_comment_like_tooltip,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              onPressed: onToggleLike,
              icon: Icon(
                comment.likedByMe ? Icons.favorite : Icons.favorite_border,
                size: 18,
                color: comment.likedByMe ? HiikoTokens.record : mutedColor,
              ),
            ),
            Text(
              '${comment.likeCount}',
              style: HiikoTokens.numbers.merge(
                theme.textTheme.labelSmall?.copyWith(
                  color: comment.likedByMe ? HiikoTokens.record : mutedColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CommentInitialAvatar extends StatelessWidget {
  const _CommentInitialAvatar({
    required this.name,
    this.avatarUrl,
    this.overrideInitial,
    this.overrideColor,
  });

  final String name;
  final String? avatarUrl;
  final String? overrideInitial;
  final Color? overrideColor;

  static const List<Color> _palette = [
    HiikoTokens.cabinet,
    HiikoTokens.forest,
    HiikoTokens.textSecondary,
    HiikoTokens.ink,
  ];

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return ClipOval(
        child: SizedBox(
          width: 36,
          height: 36,
          child: HiikoPhoto.network(url, fit: BoxFit.cover),
        ),
      );
    }

    final trimmed = name.trim();
    final initial = overrideInitial ??
        (trimmed.isEmpty ? '?' : trimmed.substring(0, 1).toUpperCase());
    final color =
        overrideColor ?? _palette[trimmed.hashCode.abs() % _palette.length];

    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
