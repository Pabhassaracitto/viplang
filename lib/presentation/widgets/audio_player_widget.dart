// lib/presentation/widgets/audio_player_widget.dart

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/app_text_styles.dart';
import '../../core/services/audio_path_resolver.dart';
import '../../core/services/download_service.dart';
import '../../core/services/hive_service.dart';
import '../../core/services/local_file_store.dart';
import '../../core/services/safe_audio_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/browser_audio_store.dart';

/// Trình phát audio của bài học.
///
/// **Thứ tự ưu tiên nguồn nghe (không đổi):**
/// 1. MP3 thật đã có sẵn trong máy (file đã tải về / import thủ công).
/// 2. MP3 đóng gói sẵn trong assets.
/// 3. Tải MP3 từ máy chủ (Supabase → GitHub Releases) khi bấm nút cam.
/// 4. Khi MP3 thiếu, đang tải hoặc phát lỗi, luôn có lựa chọn nghe bằng
///    giọng đọc máy (TTS) để buổi học không bị tắc — xem [ttsText].
class AudioPlayerWidget extends StatefulWidget {
  final String? audioUrl;
  final String? themeId;
  final int? trackNum;
  final String title;
  final VoidCallback? onPlayComplete;

  /// Tự phát ngay khi tải xong (dùng cho quiz nghe hiểu).
  final bool autoPlay;

  /// Văn bản tiếng Anh của bài — dùng cho phương án dự phòng TTS khi
  /// chưa có/chưa tải được MP3. Để `null` nếu không muốn hiện lựa chọn này.
  final String? ttsText;

  const AudioPlayerWidget({
    super.key,
    this.audioUrl,
    this.themeId,
    this.trackNum,
    required this.title,
    this.onPlayComplete,
    this.autoPlay = false,
    this.ttsText,
  });

  @override
  State<AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<AudioPlayerWidget> {
  late final AudioPlayer _player;
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isDownloading = false;
  bool _hasError = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  double _speed = 1.0;
  bool _isLooping = false;

  bool _isAudioAvailable = false;
  bool _isServerAvailable = true;
  String _fileName = '';

  /// Đang đọc bài bằng TTS (phương án dự phòng khi chưa có MP3).
  bool _isTtsSpeaking = false;

  /// Có nội dung để đọc bằng TTS hay không.
  bool get _hasTtsText => (widget.ttsText ?? '').trim().isNotEmpty;

  /// MP3 thật KHÔNG dùng được → mới đề xuất nghe TTS.
  bool get _mp3Unavailable =>
      !_isAudioAvailable || _hasError;

  bool get _showTtsFallback =>
      _hasTtsText && (_mp3Unavailable || _isLoading || _isTtsSpeaking);

  Future<void> _toggleLoop() async {
    setState(() {
      _isLooping = !_isLooping;
    });
    await _player.setLoopMode(_isLooping ? LoopMode.one : LoopMode.off);
  }

  Future<void> _rewind() async {
    if (!_isAudioAvailable || _hasError) return;
    final newPosition = _position - const Duration(seconds: 5);
    await _player.seek(newPosition < Duration.zero ? Duration.zero : newPosition);
  }

  Future<void> _forward() async {
    if (!_isAudioAvailable || _hasError) return;
    final newPosition = _position + const Duration(seconds: 5);
    await _player.seek(newPosition > _duration ? _duration : newPosition);
  }

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer();
    _loadPreferredSpeed();
    _initAudio();
  }

  /// Đọc tốc độ phát mặc định từ Settings (nếu có)
  void _loadPreferredSpeed() {
    try {
      final stored = HiveService.settingsBox.get('playback_speed');
      if (stored is num) {
        _speed = stored.toDouble();
      }
    } catch (_) {
      // Chưa init Hive → giữ 1.0
    }
  }

  Future<void> _initAudio() async {
    // Lắng nghe trạng thái phát
    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
        _isLoading =
            state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
      });
      // Gọi callback khi phát xong
      if (state.processingState == ProcessingState.completed) {
        widget.onPlayComplete?.call();
        setState(() => _isPlaying = false);
      }
    });

    // Lắng nghe duration
    _player.durationStream.listen((d) {
      if (!mounted) return;
      setState(() => _duration = d ?? Duration.zero);
    });

    // Lắng nghe position
    _player.positionStream.listen((p) {
      if (!mounted) return;
      setState(() => _position = p);

      // ✅ Fix: Khi bật chế độ lặp (hoặc phát bình thường), nếu vị trí phát đạt >= 95% thời lượng hoặc cách cuối < 1s,
      // coi như đã nghe xong để kích hoạt nút "Tiếp tục" ở Phase 1.
      if (_duration > Duration.zero &&
          (p >= _duration - const Duration(seconds: 1) ||
           p.inMilliseconds >= _duration.inMilliseconds * 0.95)) {
        widget.onPlayComplete?.call();
      }
    });

    _player.playbackEventStream.listen((_) {}, onError: (Object error) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    });

    try {
      // Kiểm tra tính khả dụng trước
      debugPrint('[AudioPlayer] _initAudio: url=${widget.audioUrl}, themeId=${widget.themeId}, trackNum=${widget.trackNum}');
      if (widget.themeId != null && widget.trackNum != null) {
        _fileName = AudioPathResolver.instance.getFileName(widget.themeId!, widget.trackNum!);
        final isLocal = await DownloadService.instance.isDownloaded(_fileName);
        final available = isLocal || await SafeAudioService.instance.isAudioAvailable(widget.themeId!, widget.trackNum!);
        final serverAvailable = AudioPathResolver.instance.isServerFileAvailable(_fileName);
        if (!mounted) return;
        setState(() {
          _isAudioAvailable = available;
          _isServerAvailable = serverAvailable;
        });
      } else if (widget.audioUrl != null && widget.audioUrl!.isNotEmpty) {
        final pathParts = widget.audioUrl!.split('/');
        _fileName = pathParts.last;

        final isLocal = await DownloadService.instance.isDownloaded(_fileName);
        final isAssetAvailable = widget.audioUrl!.startsWith('assets/')
            ? await SafeAudioService.instance.isAssetAvailable(widget.audioUrl!)
            : true; // URL http luôn coi là Streamable
        final serverAvailable = AudioPathResolver.instance.isServerFileAvailable(_fileName);

        if (!mounted) return;
        setState(() {
          _isAudioAvailable = isLocal || isAssetAvailable;
          _isServerAvailable = serverAvailable;
        });
      } else {
        // Không có nguồn MP3 nào (bài chưa gán track) → chỉ còn lựa chọn TTS.
        setState(() {
          _isAudioAvailable = false;
          _isServerAvailable = false;
        });
      }

      if (!mounted) return;

      // Load audio nếu file đã có sẵn
      if (_isAudioAvailable) {
        await _loadAudio();
      }

      // Áp dụng tốc độ mặc định đã lưu (sau khi player sẵn sàng)
      if (_speed != 1.0) {
        await _player.setSpeed(_speed);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
      debugPrint('Không chuẩn bị được MP3, vẫn có thể dùng TTS: $e');
    }
  }

  Future<void> _loadAudio() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      // 1. Thử tải từ file local đã download trước (cho tất cả trường hợp có _fileName)
      //    Web reads imported bytes; native reads the saved file path.
      if (_fileName.isNotEmpty) {
        final isDownloaded = await DownloadService.instance.isDownloaded(_fileName);
        if (isDownloaded && kIsWeb) {
          final bytes = await BrowserAudioStore.read(_fileName);
          if (bytes != null) {
            await _player.setUrl(Uri.dataFromBytes(bytes,
                mimeType: 'audio/mpeg').toString());
            if (!mounted) return;
            setState(() => _isLoading = false);
            await _maybeAutoPlay();
            return;
          }
        }
        if (isDownloaded && !kIsWeb) {
          final localPath = await DownloadService.instance.getLocalPathForFile(_fileName);
          if (localPath != null && await LocalFileStore.exists(localPath)) {
            await _player.setFilePath(localPath);
            if (!mounted) return;
            setState(() => _isLoading = false);
            await _maybeAutoPlay();
            return;
          }
        }
      }

      // 2. Nếu chưa tải local, load bằng dịch vụ chuẩn hóa hoặc fallback
      if (widget.themeId != null && widget.trackNum != null) {
        await SafeAudioService.instance.preparePlayer(
          _player,
          widget.themeId!,
          widget.trackNum!,
        );
      } else if (widget.audioUrl != null && widget.audioUrl!.isNotEmpty) {
        // Fallback cho URL trực tiếp hoặc asset cũ
        if (widget.audioUrl!.startsWith('http')) {
          await _player.setUrl(widget.audioUrl!);
        } else {
          await _player.setAsset(widget.audioUrl!);
        }
      }

      if (!mounted) return;
      setState(() => _isLoading = false);
      await _maybeAutoPlay();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
      debugPrint('AudioPlayer error: $e');
    }
  }

  /// Tự phát nếu widget yêu cầu (quiz nghe hiểu / nghe lại câu).
  Future<void> _maybeAutoPlay() async {
    if (!widget.autoPlay || _hasError || _isTtsSpeaking || !mounted) return;
    try {
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    } catch (e) {
      debugPrint('AutoPlay error: $e');
    }
  }

  Future<void> _downloadOnDemand() async {
    if (_isDownloading || !mounted) return;

    // Web: không tải về máy được — nút này thành "thử phát lại" từ máy chủ.
    if (kIsWeb) {
      await _loadAudio();
      return;
    }

    setState(() {
      _isDownloading = true;
    });

    try {
      // Thử theo thứ tự ưu tiên: Supabase → mirror dự phòng (GitHub Releases)
      final result = await DownloadService.instance.downloadAudioDetailed(
        _fileName,
      );
      if (!mounted) return;

      if (result.isSuccess) {
        setState(() {
          _isAudioAvailable = true;

          _hasError = false;
        });
        await _loadAudio();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Đã tải xong, có thể nghe ngoại tuyến ✅'),
              backgroundColor: AppColors.success,
            ),
          );
        }
      } else {
        // Báo đúng nguyên nhân: mất mạng thiết bị vs sự cố máy chủ dữ liệu
        final kind = result.error ?? DownloadErrorKind.unknown;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              DownloadService.describeError(
                kind,
                statusCode: result.statusCode,
              ),
            ),
            backgroundColor: AppColors.error,
            action: SnackBarAction(
              label: 'Thử lại',
              textColor: Colors.white,
              onPressed: _downloadOnDemand,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error on-demand download: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tải file học thất bại. Vui lòng thử lại sau.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
        });
      }
    }
  }

  Future<void> _togglePlay() async {
    if (_isTtsSpeaking) {
      await TtsService.instance.stop();
      if (!mounted) return;
      setState(() => _isTtsSpeaking = false);
    }
    if (_hasError) {
      await _loadAudio();
      return;
    }
    if (_isPlaying) {
      await _player.pause();
    } else {
      // Nếu đã phát xong thì seek về đầu
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    }
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _speed = speed);
    await _player.setSpeed(speed);
  }

  // ── Phương án dự phòng: đọc bài bằng TTS khi chưa có MP3 ─────────────
  Future<void> _toggleTts() async {
    if (!_hasTtsText) return;

    if (_isTtsSpeaking) {
      await TtsService.instance.stop();
      if (mounted) setState(() => _isTtsSpeaking = false);
      return;
    }

    if (!TtsService.instance.isEnabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Giọng đọc máy đang tắt. Bật lại ở Cài đặt → Phát âm → "Đọc từ và bài học bằng TTS".',
          ),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isTtsSpeaking = true);
    try {
      await _player.pause();
      final finished = await TtsService.instance.speakLongText(widget.ttsText!);
      if (!mounted) return;
      // Only successful, complete speech can satisfy the listening exercise.
      if (finished) {
        widget.onPlayComplete?.call();
      } else if (_isTtsSpeaking) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Chưa đọc hết bài. Nếu không có tiếng, hãy cài/bật giọng tiếng Anh trên thiết bị hoặc trình duyệt rồi thử lại.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Không khởi động được giọng đọc. Hãy kiểm tra giọng tiếng Anh trên thiết bị/trình duyệt.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _isTtsSpeaking = false);
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    // Chỉ dừng TTS nếu chính widget này đang đọc (tránh cắt lời màn khác).
    if (_isTtsSpeaking) {
      unawaited(TtsService.instance.stop());
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppConstants.paddingM),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(AppConstants.radiusL),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Title row ────────────────────────────────────────
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.paddingS,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppConstants.radiusXS),
                ),
                child: Text(
                  '🎵 ${widget.title}',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              // Speed selector
              _buildSpeedSelector(),
            ],
          ),

          const SizedBox(height: AppConstants.paddingM),

          // ── Progress + Duration Full-Width ────────────────────
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Slider
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                  activeTrackColor: AppColors.primary,
                  inactiveTrackColor: AppColors.border,
                  thumbColor: AppColors.primary,
                  overlayColor: AppColors.primary.withValues(alpha: 0.15),
                ),
                child: Slider(
                  value: _duration.inMilliseconds > 0
                      ? (_position.inMilliseconds /
                                _duration.inMilliseconds)
                            .clamp(0.0, 1.0)
                      : 0.0,
                  onChanged: (_duration.inMilliseconds > 0 && _isAudioAvailable)
                      ? (v) {
                          final pos = Duration(
                            milliseconds: (v * _duration.inMilliseconds)
                                .round(),
                          );
                          _player.seek(pos);
                        }
                      : null,
                ),
              ),

              // Time labels
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.paddingS,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatDuration(_position),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 10,
                      ),
                    ),
                    if (_mp3Unavailable)
                      Text(
                        _isServerAvailable
                            ? (kIsWeb
                                  ? 'Không phát được audio — nhấn nút cam để thử lại'
                                  : 'Nhấn nút cam để tải Audio học ngoại tuyến (<1MB)')
                            : (_hasTtsText
                                  ? 'Chưa có MP3 — có thể nghe bằng giọng đọc máy'
                                  : 'Bài học này chưa hỗ trợ Audio'),
                        style: AppTextStyles.caption.copyWith(
                          color: _isServerAvailable ? Colors.amber.shade800 : Colors.grey.shade500,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    else if (_hasError)
                      Text(
                        'Gặp lỗi khi load audio - Click nút để thử lại',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.error,
                          fontSize: 10,
                        ),
                      )
                    else
                      Text(
                        _formatDuration(_duration),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: AppConstants.paddingM),

          // ── Playback Controls Row ────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 1. Loop Button
              Tooltip(
                message: _isLooping ? 'Tắt lặp lại' : 'Lặp lại vô cực',
                child: GestureDetector(
                  onTap: _isAudioAvailable && !_hasError && !_isLoading ? _toggleLoop : null,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _isLooping
                          ? AppColors.primary.withValues(alpha: 0.15)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.repeat_one_rounded,
                      color: _isLooping
                          ? AppColors.primary
                          : (_isAudioAvailable && !_hasError ? AppColors.textSecondary : Colors.grey.shade400),
                      size: 24,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppConstants.paddingM),

              // 2. Rewind 5s Button
              Tooltip(
                message: 'Lùi lại 5s',
                child: IconButton(
                  onPressed: _isAudioAvailable && !_hasError && !_isLoading ? _rewind : null,
                  icon: const Icon(Icons.replay_5_rounded),
                  iconSize: 26,
                  color: AppColors.primary,
                  disabledColor: Colors.grey.shade400,
                ),
              ),
              const SizedBox(width: AppConstants.paddingS),

              // 3. Play/Pause/Download button
              GestureDetector(
                onTap: _isDownloading
                    ? null
                    : (_mp3Unavailable
                        ? (_isServerAvailable ? _downloadOnDemand : null)
                        : (_isLoading ? null : _togglePlay)),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: _isDownloading
                        ? AppColors.primary.withValues(alpha: 0.5)
                        : (_mp3Unavailable
                            ? (_isServerAvailable ? Colors.amber.shade700 : Colors.grey.shade300)
                            : (_hasError ? AppColors.error : AppColors.primary)),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: (_mp3Unavailable && !_isDownloading)
                            ? (_isServerAvailable
                                ? Colors.amber.withValues(alpha: 0.3)
                                : Colors.transparent)
                            : AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: _isDownloading
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : (_mp3Unavailable
                          ? Icon(
                              _isServerAvailable
                                  ? Icons.download_for_offline_rounded
                                  : Icons.music_off_rounded,
                              color: _isServerAvailable ? Colors.white : Colors.grey.shade500,
                              size: 26,
                            )
                          : (_isLoading
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _hasError
                                      ? Icons.refresh_rounded
                                      : _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ))),
                ),
              ),
              const SizedBox(width: AppConstants.paddingS),

              // 4. Forward 5s Button
              Tooltip(
                message: 'Tiến lên 5s',
                child: IconButton(
                  onPressed: _isAudioAvailable && !_hasError && !_isLoading ? _forward : null,
                  icon: const Icon(Icons.forward_5_rounded),
                  iconSize: 26,
                  color: AppColors.primary,
                  disabledColor: Colors.grey.shade400,
                ),
              ),
              const SizedBox(width: AppConstants.paddingM),
            ],
          ),

          // ── Dự phòng: nghe bằng giọng đọc máy khi chưa có MP3 ─────
          if (_showTtsFallback) _buildTtsFallback(),
        ],
      ),
    );
  }

  /// Chỉ hiện khi MP3 thật chưa dùng được — không bao giờ thay thế MP3.
  Widget _buildTtsFallback() {
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.paddingS),
      child: Column(
        children: [
          Divider(color: AppColors.border, height: AppConstants.paddingL),
          Row(
            children: [
              Icon(
                Icons.record_voice_over_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _isDownloading
                      ? 'Đang tải MP3…'
                      : 'Chưa tải được MP3? Nghe tạm bằng giọng đọc máy.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _toggleTts,
              icon: Icon(
                _isTtsSpeaking ? Icons.stop_rounded : Icons.headset_mic_rounded,
                size: 18,
              ),
              label: Text(
                _isTtsSpeaking ? 'Dừng đọc' : 'Nghe bằng giọng đọc máy (TTS)',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.4),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppConstants.radiusM),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedSelector() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [0.75, 1.0, 1.25].map((speed) {
        final isSelected = _speed == speed;
        return GestureDetector(
          onTap: () => _setSpeed(speed),
          child: Container(
            margin: const EdgeInsets.only(left: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary
                  : AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppConstants.radiusXS),
            ),
            child: Text(
              '${speed}x',
              style: AppTextStyles.caption.copyWith(
                color: isSelected ? Colors.white : AppColors.primary,
                fontWeight: FontWeight.w700,
                fontSize: 10,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
