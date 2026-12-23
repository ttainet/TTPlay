part of '../../video_player_screen.dart';

extension _VideoPlayerErrorMethods on VideoPlayerScreenState {
  String _safePlaybackErrorMessage(Object error) {
    // The native core failed to start; the sentinel carries no prose because
    // the UI owns the wording — show the localized copy directly.
    if (error is PlayerInitializationException) {
      return t.messages.playbackFailed;
    }
    final raw = error.toString();
    final redacted = LogRedactionManager.redact(raw);
    if (raw.contains('No client registered')) {
      return t.messages.errorLoading(error: t.messages.serverUnavailableForProfile);
    }
    return t.messages.errorLoading(error: redacted);
  }

  void _onPlayerError(PlayerError err) {
    appLogger.e('[Player ERROR] ${err.message}');
    if (!mounted || _isExiting.value) return;
    // The open already failed and its verdict is on screen: every further
    // error is the same dead load (a playlist walk, a retrying reconnect)
    // reporting again, and re-running the policy per event is what turned a
    // failed HLS open into an ANR. A new open resets the latch.
    if (_hasFatalPlaybackError) return;

    final activePlayer = player;
    if (activePlayer != null &&
        (_openHttp416Seen || PlayerError.httpStatusFromLog(err.message) == 416) &&
        _tryRecoverPreFirstFrameStartFailure(activePlayer, reason: 'HTTP 416 at start offset')) {
      return;
    }

    // A sidecar subtitle fetch can also log a status, but it never raises the
    // end-file error this handler is wired to, so a latched status belongs to
    // the primary media open.
    final action = resolvePlaybackFailureAction(
      cause: err.cause,
      fatalHttpStatuses: _fatalHttpStatuses,
      isLive: widget.isLive,
      liveRetrying: _live.retrying,
      liveFallbackLevel: _live.fallbackLevel,
      liveRetryFailed: _live.retryFailed,
    );

    switch (action) {
      // Every dialog is unrecoverable until the server side changes, so each
      // replaces the snackbar rather than joining it.
      case PlaybackFailureAction.playbackNotAllowedDialog:
        _latchFatalPlaybackError(action);
        unawaited(_showPlaybackNotAllowedDialog());
      case PlaybackFailureAction.serverLimitDialog:
        _latchFatalPlaybackError(action);
        unawaited(_showServerLimitDialog());
      case PlaybackFailureAction.mediaUnreadableDialog:
        _latchFatalPlaybackError(action);
        void showUnreadable() => unawaited(_showMediaUnreadableDialog());
        if (!_offerLocalVersionSwitch(onNoAlternatives: showUnreadable)) showUnreadable();
      case PlaybackFailureAction.serverBusyDialog:
        _latchFatalPlaybackError(action);
        unawaited(_showServerBusyDialog());
      case PlaybackFailureAction.dvP5UnsupportedGpuDialog:
        _latchFatalPlaybackError(action, cause: err.cause);
        unawaited(_showDvP5UnsupportedGpuDialog());
      // The bounded retry operation owns errors raised while applying/opening
      // its replacement stream. Do not let the same error close the route.
      case PlaybackFailureAction.ignore:
        return;
      case PlaybackFailureAction.liveRetry:
        _beginLiveLadderRetry();
      case PlaybackFailureAction.liveInterrupted:
        showGlobalErrorSnackBar(t.messages.liveStreamInterrupted);
      case PlaybackFailureAction.fatal:
        _latchFatalPlaybackError(action, cause: err.cause);
        // A failed core start carries only diagnostic text; _lastLogError is
        // raw mpv/ffmpeg output, so neither is fit to show bare — use the
        // localized copy, with the redacted diagnostic as its detail. A timed
        // out open raised nothing itself, but the last error line mpv logged
        // on the way to the stall (a chain that failed, a stream that never
        // produced) is the only diagnosis there is, so it rides along too.
        final lastLogError = _lastLogError;
        final message = switch (err.cause) {
          PlayerError.playerInitFailed => t.messages.playbackFailed,
          PlayerError.openTimedOut =>
            lastLogError == null ? t.messages.playbackFailed : t.messages.playbackFailedDetail(error: lastLogError),
          PlayerError.audioOutputFailed => t.messages.audioOutputFailed,
          _ => t.messages.playbackFailedDetail(error: _redactPlayerError(lastLogError ?? err.message)),
        };
        // Live TV has no in-place reload to retry through: its own start
        // flow leaves the route on failure, so a dead live session does too.
        if (widget.isLive) {
          showGlobalErrorSnackBar(message);
          unawaited(_handleBackButton());
          return;
        }
        final mountUnavailable =
            _mountGatewayTimedOut ||
            PlayerError.httpStatusFromLog(err.message) == 504 ||
            err.cause == PlayerError.openTimedOut;
        if (!mountUnavailable || !_offerLocalVersionSwitch(onNoAlternatives: () => _presentPlaybackFailure(message))) {
          _presentPlaybackFailure(message);
        }
    }
  }

  /// A mounted file that failed before playback can be replaced by another
  /// version of this item after an explicit user choice.
  bool _offerLocalVersionSwitch({required VoidCallback onNoAlternatives}) {
    final request = _currentOpenRequest;
    final failedSourceId = _playbackSession?.mediaSourceId ?? request?.mediaSourceId;
    if (request == null ||
        failedSourceId == null ||
        _currentMetadata.serverId != LocalLibraryClient.localServerId ||
        _isOfflinePlayback ||
        _firstFrame.rendered ||
        _transitionGate.transition != PlaybackTransition.idle ||
        widget.launchObserver != null) {
      return false;
    }
    final client = _getOnlineMediaServerClient(context);
    if (client is! LocalLibraryClient) return false;
    unawaited(_pickReplacementLocalVersion(client, request, failedSourceId, onNoAlternatives));
    return true;
  }

  Future<void> _pickReplacementLocalVersion(
    LocalLibraryClient client,
    _PlaybackOpenRequest request,
    String failedSourceId,
    VoidCallback onNoAlternatives,
  ) async {
    final route = ModalRoute.of(context);
    bool isCurrent() => !_shuttingDown && identical(_currentOpenRequest, request) && route?.isCurrent == true;
    final item = request.metadata;
    final List<MediaVersion> versions;
    try {
      versions = (await client.fetchItem(item.id))?.mediaVersions ?? const [];
    } catch (e) {
      appLogger.w('Could not load alternate versions of the mounted file', error: e);
      if (mounted && isCurrent()) onNoAlternatives();
      return;
    }
    if (!mounted || !isCurrent()) return;
    final alternatives = versions.where((version) => version.id != failedSourceId).toList();
    if (alternatives.isEmpty) {
      onNoAlternatives();
      return;
    }

    _firstFrame.forceUiReadyOnFailure();
    unawaited(_wakelockController.setEnabled(false));
    final picked = await showVersionPickerDialog(
      context,
      alternatives,
      t.messages.mediaUnreadableTitle,
      description: t.messages.localFileUnavailableChooseVersion,
      showCancel: true,
    );
    if (!mounted || !isCurrent()) return;
    if (picked == null) {
      await _handleBackButton();
      return;
    }

    final version = alternatives[picked];
    final index = versions.indexOf(version);
    final outcome = await _reloadMediaInPlace(
      metadata: item,
      selectedMediaIndex: index,
      selectedMediaSourceId: version.id,
      qualityPreset: request.qualityPreset,
      useCurrentAudioStreamSelection: false,
      resumePosition: request.resumePosition,
      showErrorUi: false,
      reason: 'switch from unavailable mounted file',
    );
    if (!mounted || _shuttingDown || _currentMetadata.globalKey != item.globalKey) return;
    if (outcome == MediaReloadOutcome.opened && _playbackSession?.mediaSourceId == version.id) {
      final attempt = _playbackAttempt;
      if (attempt == null || !await attempt.outcome.fileLoaded || !attempt.isCurrent || _hasFatalPlaybackError) return;
      try {
        await saveMediaVersionPreferenceFor(item, index: index, versions: versions);
      } catch (e) {
        appLogger.w('Failed to remember the selected file', error: e);
      }
    } else if ((outcome == MediaReloadOutcome.failed || outcome == MediaReloadOutcome.rejected) &&
        _playbackFailureMessage == null) {
      _presentPlaybackFailure(t.messages.playbackFailed);
    }
  }

  /// A terminal player error: the attempt is no longer current, progress
  /// reporting stops, every waiter armed for its open collapses, and the
  /// backend is told to stop — the error UI is the only thing left running
  /// for it. The stop is not optional: on a failed HLS open mpv falls back to
  /// its playlist parser and walks the manifest's entries, each failing in
  /// turn (46 end-file errors in 4 s on a Fire TV), and with the route no
  /// longer popping nothing else halts that walk; a stalled load is likewise
  /// still retrying and a late success must not play behind the failure
  /// view. Further errors from the same dead open are ignored by
  /// [_onPlayerError] until a new open resets the latch. The launch receipt
  /// goes terminal here, not on exit: the route may never close (an
  /// agent-launched player has nothing to pop to), and a caller polling the
  /// receipt must not read a failed open as `opening` or, after Back, as a
  /// user stop.
  void _latchFatalPlaybackError(PlaybackFailureAction action, {String? cause}) {
    _hasFatalPlaybackError = true;
    _progressTracker?.stopTracking();
    _abortCurrentOpen('player error: ${action.name}');
    final currentPlayer = player;
    if (currentPlayer != null) {
      unawaited(
        currentPlayer.stop().catchError((Object e, StackTrace st) {
          appLogger.w('Failed to stop the failed load', error: e, stackTrace: st);
        }),
      );
    }
    if (_ownsLaunchPlayback() && widget.launchObserver?.failure == null) {
      widget.launchObserver?.mark(
        'failed',
        failure: switch (action) {
          PlaybackFailureAction.playbackNotAllowedDialog => 'playbackNotAllowed',
          PlaybackFailureAction.serverLimitDialog => 'serverLimit',
          PlaybackFailureAction.mediaUnreadableDialog => 'mediaUnreadable',
          PlaybackFailureAction.serverBusyDialog => 'serverBusy',
          PlaybackFailureAction.dvP5UnsupportedGpuDialog => 'dvP5UnsupportedGpu',
          _ => cause == PlayerError.audioOutputFailed ? 'audioOutputFailed' : 'playbackFailed',
        },
      );
    }
  }

  /// Raise the persistent failure surface over the player. It stays until
  /// Retry re-runs the open or Back leaves; a snackbar is neither focusable
  /// nor on a remote's path, and it is gone in seconds. The spinner is
  /// forced down so it cannot sit over the view, and Retry takes focus once
  /// the view has built (see [_initializationErrorFocusNode]). The backend's
  /// end-file verdict always lands; a thrown open only fills an empty view,
  /// since the verdict that preceded it is the more specific of the two.
  void _presentPlaybackFailure(String message) {
    if (!mounted || _shuttingDown) return;
    _firstFrame.forceUiReadyOnFailure();
    // Nothing plays behind the view, so it must not hold the screen awake
    // while it waits; the playing-state handler takes the wakelock again once
    // a retried open plays.
    unawaited(_wakelockController.setEnabled(false));
    _setPlayerState(() {
      _playbackFailureMessage = message;
      _playbackFailureRetry = _retryFailedPlayback;
    });
    _focusFailureActionAfterBuild();
  }

  void _dismissPlaybackFailure() {
    if (_playbackFailureMessage == null) return;
    _setPlayerState(() {
      _playbackFailureMessage = null;
      _playbackFailureRetry = null;
    });
  }

  /// The button only exists after the next frame builds, so the request waits
  /// for it; see [_initializationErrorFocusNode] for why autofocus alone
  /// leaves the view with nothing focused.
  void _focusFailureActionAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _shuttingDown || (_playerInitializationError == null && _playbackFailureMessage == null)) {
        return;
      }
      if (_initializationErrorFocusNode.canRequestFocus) _initializationErrorFocusNode.requestFocus();
    });
  }

  /// The open Retry re-runs for the failure on screen. A failed in-place
  /// source switch restores the request that was playing before it — one
  /// attempt, prompted; a restore that fails too leaves the failure view up.
  /// Anything else re-runs the failed open itself, from the playhead when
  /// that open had already rendered.
  _PlaybackOpenRequest? _retryRequestForFailure() {
    final current = _currentOpenRequest;
    if (current == null) return null;
    final working = _workingOpenRequest;
    if (working != null && working.metadata.globalKey == current.metadata.globalKey && !working.sameSourceAs(current)) {
      return working.resumingAt(current.resumePosition ?? working.resumePosition);
    }
    if (_firstFrame.rendered) return current.resumingAt(player?.state.position);
    return current;
  }

  void _retryFailedPlayback() {
    final request = _retryRequestForFailure();
    if (request == null || player == null) {
      // Nothing was ever dispatched (or the core is gone): start over.
      _retryPlayerInitialization();
      return;
    }
    unawaited(_reopenAfterFailure(request));
  }

  Future<void> _reopenAfterFailure(_PlaybackOpenRequest request) async {
    final outcome = await _reloadMediaInPlace(
      metadata: request.metadata,
      selectedMediaIndex: request.mediaIndex,
      selectedMediaSourceId: request.mediaSourceId,
      qualityPreset: request.qualityPreset,
      forceTranscode: request.forceTranscode,
      selectedAudioStreamId: request.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: request.resumePosition,
      preferredSubtitleTrackOverride: SubtitlePreference.trackOrNull(_playbackSession?.subtitleSelection.primaryTrack),
      // A failure before the open rolls the view back to the message it
      // retried from; one after it raises its own through _onPlayerError.
      showErrorUi: false,
      reason: 'retry after playback failure',
    );
    if (outcome == MediaReloadOutcome.failed && mounted && _playbackFailureMessage == null) {
      _presentPlaybackFailure(t.messages.playbackFailed);
    }
  }

  void _onPlayerLog(PlayerLog log) {
    final status = PlayerError.httpStatusFromLog(log.text);
    if (status == 504) _mountGatewayTimedOut = true;
    if (status == 416) _openHttp416Seen = true;
    if (status != null && fatalPlaybackHttpStatuses.contains(status)) _fatalHttpStatuses.add(status);
    // An open the server answers with 503 never fails on its own: ffmpeg's
    // reconnect loop retries 503 forever and mpv just reports buffering
    // (#1830). Bound it. Live TV stays out — its ladder owns retries there.
    // A sidecar subtitle fetch shares this log stream and could arm the
    // watchdog too, but a first frame disarms it, so that only matters when
    // the primary media is itself stuck.
    if (status == 503 && !widget.isLive && !_firstFrame.rendered && !_hasFatalPlaybackError) {
      _http503Watchdog.onOpenPhase503();
    }
    if (log.level == PlayerLogLevel.error || log.level == PlayerLogLevel.fatal) {
      appLogger.e('[Player LOG ERROR] [${log.prefix}] ${log.text}');
      _lastLogError = _redactPlayerError(log.text.trim());
    }
    if (SpuriousEofRecovery.isTransportFaultLog(log)) _transportFaultSeen = true;
    // A stream mpv gives up on at open (`error_on_track`) ends the file only
    // when the other stream is gone too; otherwise the load lives on with no
    // end-file and the viewer waits out the open deadline for an error mpv
    // logged seconds earlier. Fail the open on that line instead. Same guard
    // as the deadline: a first frame or a latched error already settled this
    // open, and a superseded attempt's lines are not this open's business.
    if (_firstFrame.rendered || _hasFatalPlaybackError || !(_playbackAttempt?.isCurrent ?? false)) return;
    final cause = openFailureCauseFromLog(level: log.level, prefix: log.prefix, text: log.text);
    if (cause == null) return;
    appLogger.w('mpv gave up on a stream while opening — giving up on this open');
    _onPlayerError(PlayerError(log.text.trim(), cause: cause));
  }

  /// The open-phase 503 watchdog's deadline passed with no first frame: the
  /// server is still refusing the stream. Synthesize the error the reconnect
  /// loop will never raise on its own so the normal failure policy runs.
  void _onOpenHttp503Persistent() {
    if (!mounted || _isExiting.value || _firstFrame.rendered || _hasFatalPlaybackError) return;
    appLogger.w(
      'Server kept answering the stream with HTTP 503 for '
      '${openHttp503Patience.inSeconds}s without a first frame — giving up on this open',
    );
    _onPlayerError(PlayerError(t.messages.serverBusyTitle, cause: PlayerError.serverHttp503));
  }

  /// The attempt's open deadline passed: the backend started the load and
  /// then stopped moving without loading, failing, or dying. Its waiters are
  /// already aborted; synthesize the error the backend never raised so the
  /// failure policy runs (which stops the still-retrying load) and the viewer
  /// is not left on a spinner. Same guard as the 503 watchdog: a first frame
  /// or a latched error already settled this open.
  void _onOpenDeadlineExpired(Player currentPlayer, int generation) {
    if (!_isCurrentPlaybackGeneration(generation, currentPlayer) || _firstFrame.rendered || _hasFatalPlaybackError) {
      return;
    }
    appLogger.w(
      'No load progress for ${VideoPlayerScreenState._openDeadline.inSeconds}s before the first frame — giving up on this open',
    );
    _onPlayerError(PlayerError(t.messages.playbackFailed, cause: PlayerError.openTimedOut));
  }

  /// When an open requested a positive start offset (e.g. stale resume beyond
  /// actual file length) and the backend hits EOF or HTTP 416 before any frame
  /// renders, reopen once from 0:00 instead of timing out, failing, or
  /// immediately triggering end-of-episode completion.
  bool _tryRecoverPreFirstFrameStartFailure(
    Player sourcePlayer, {
    required String reason,
    bool requireLoadStarted = false,
  }) {
    if (!mounted || _shuttingDown || _isExiting.value || widget.isLive) return false;
    if (_hasFatalPlaybackError || _firstFrame.rendered || _startEofRestartUsed) return false;
    if (player != sourcePlayer) return false;
    final attempt = _playbackAttempt;
    if (attempt == null || !attempt.isCurrent) return false;
    if (requireLoadStarted && !attempt.outcome.loadStarted) return false;
    final startPos = _currentOpenStartPosition;
    if (startPos == null || startPos <= Duration.zero) return false;

    _startEofRestartUsed = true;
    appLogger.w('Restarting playback from 0:00 after $reason (requested start=${startPos.inMilliseconds}ms)');
    _abortCurrentOpen('restarting from 0:00 after $reason');
    unawaited(_restartFromBeginningAfterStartFailure(sourcePlayer, attempt.generation, reason: reason));
    return true;
  }

  Future<void> _restartFromBeginningAfterStartFailure(
    Player currentPlayer,
    int generation, {
    required String reason,
  }) async {
    if (_transitionGate.transition != PlaybackTransition.idle) {
      await _transitionGate.waitForIdle(
        () => _isCurrentPlaybackGeneration(generation, currentPlayer) && !_firstFrame.rendered,
      );
    } else {
      // Yield a microtask so an in-flight synchronous open() finishes unwinding
      // before the replacement reload supersedes its generation.
      await Future<void>.delayed(Duration.zero);
    }
    if (!_isCurrentPlaybackGeneration(generation, currentPlayer) || _firstFrame.rendered || _hasFatalPlaybackError) {
      return;
    }
    final request = _currentOpenRequest;
    if (request == null) return;
    _fatalHttpStatuses.clear();
    _openHttp416Seen = false;
    final outcome = await _reloadMediaInPlace(
      metadata: request.metadata,
      selectedMediaIndex: request.mediaIndex,
      selectedMediaSourceId: request.mediaSourceId,
      qualityPreset: request.qualityPreset,
      forceTranscode: request.forceTranscode,
      selectedAudioStreamId: request.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: Duration.zero,
      preserveCurrentTrackSelection: true,
      preservedAudioTrack: _sessionAudioPreference ?? _preferredAudioTrack,
      preservedSubtitleTrack: _sessionSubtitlePreference ?? _preferredSubtitleTrack,
      preservedSecondarySubtitleTrack: _sessionSecondarySubtitlePreference ?? _preferredSecondarySubtitleTrack,
      showErrorUi: false,
      reason: 'restart from beginning ($reason)',
    );
    if (!mounted || _shuttingDown) return;
    if (outcome == MediaReloadOutcome.failed && !_hasFatalPlaybackError) {
      _latchFatalPlaybackError(PlaybackFailureAction.fatal);
      _presentPlaybackFailure(t.messages.playbackFailed);
    }
  }

  String _redactPlayerError(String message) => LogRedactionManager.redact(message);

  Future<void> _showPlaybackNotAllowedDialog() async {
    if (!mounted) return;
    await showPlaybackNotAllowedDialog(context);
    if (mounted) unawaited(_handleBackButton());
  }

  /// The HTTP 500 modal. Where [offersServerLimitTranscode] allows, it also
  /// offers to have the server transcode the item; picking that reopens the
  /// item as a transcode instead of leaving the route.
  Future<void> _showServerLimitDialog() async {
    if (!mounted) return;
    final offerTranscode = offersServerLimitTranscode(
      isLive: widget.isLive,
      isPlexBacked: _currentMetadata.backend == MediaBackend.plex,
      serverSupportsTranscoding: _serverSupportsTranscoding,
      requestedPreset: _currentOpenRequest?.qualityPreset ?? _selectedQualityPreset,
      fallbackAlreadyUsed: _serverLimitFallbackUsed,
    );
    final transcode = await showServerLimitDialog(context, offerTranscode: offerTranscode);
    if (!mounted) return;
    if (transcode && offerTranscode) {
      await _reopenAsServerLimitTranscode();
      return;
    }
    unawaited(_handleBackButton());
  }

  /// Reopen the item the server refused (HTTP 500) as a server transcode at
  /// the same preset, once. The server picks the output its limit admits; the
  /// raw file is never requested again: the reload withholds direct play and
  /// fails instead of falling back to the file. A refused transcode, before
  /// or after its open, brings the dialog back without the offer, because
  /// [_serverLimitFallbackUsed] is set.
  Future<void> _reopenAsServerLimitTranscode() async {
    final request = _retryRequestForFailure();
    if (request == null || player == null) {
      unawaited(_handleBackButton());
      return;
    }
    _serverLimitFallbackUsed = true;
    // The raw file's 500 must not classify the transcode's own failure.
    _fatalHttpStatuses.clear();
    final outcome = await _reloadMediaInPlace(
      metadata: request.metadata,
      selectedMediaIndex: request.mediaIndex,
      selectedMediaSourceId: request.mediaSourceId,
      qualityPreset: request.qualityPreset,
      forceTranscode: true,
      selectedAudioStreamId: request.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: request.resumePosition,
      // Same carry as episode navigation: the viewer's launch picks, or what
      // they chose since, survive the switch to the transcode.
      preserveCurrentTrackSelection: true,
      preservedAudioTrack: _sessionAudioPreference ?? _preferredAudioTrack,
      preservedSubtitleTrack: _sessionSubtitlePreference ?? _preferredSubtitleTrack,
      preservedSecondarySubtitleTrack: _sessionSecondarySubtitlePreference ?? _preferredSecondarySubtitleTrack,
      showErrorUi: false,
      reason: 'server limit transcode',
    );
    if (!mounted) return;
    switch (outcome) {
      // Playing, or a newer transition owns the player now; a failure after
      // the open arrives through _onPlayerError like any other.
      case MediaReloadOutcome.opened:
      case MediaReloadOutcome.superseded:
      case MediaReloadOutcome.rejected:
        return;
      // The server would not start the transcode: its final answer.
      case MediaReloadOutcome.failed:
        _latchFatalPlaybackError(PlaybackFailureAction.serverLimitDialog);
        unawaited(_showServerLimitDialog());
    }
  }

  Future<void> _showMediaUnreadableDialog() async {
    if (!mounted) return;
    await showMediaUnreadableDialog(context);
    if (mounted) unawaited(_handleBackButton());
  }

  Future<void> _showDvP5UnsupportedGpuDialog() async {
    if (!mounted) return;
    final offerFallback = !_dvP5UnreshapedFallbackUsed && player != null;
    final playAnyway = await showDvP5UnsupportedGpuDialog(context, offerUnreshapedFallback: offerFallback);
    if (!mounted) return;
    if (playAnyway && offerFallback) {
      await _reopenAsDvP5UnreshapedFallback();
      return;
    }
    unawaited(_handleBackButton());
  }

  /// Reopen the DV P5 item without `gpu-next` color reshaping on an OpenGL ES
  /// < 3.0 GPU when the viewer explicitly accepts wrong colors.
  Future<void> _reopenAsDvP5UnreshapedFallback() async {
    final request = _retryRequestForFailure();
    final currentPlayer = player;
    if (request == null || currentPlayer == null) {
      unawaited(_handleBackButton());
      return;
    }
    _dvP5UnreshapedFallbackUsed = true;
    try {
      await currentPlayer.setProperty('dv-p5-unreshaped-fallback', 'yes');
    } catch (e, st) {
      appLogger.w('Failed to enable DV P5 unreshaped fallback', error: e, stackTrace: st);
    }
    final outcome = await _reloadMediaInPlace(
      metadata: request.metadata,
      selectedMediaIndex: request.mediaIndex,
      selectedMediaSourceId: request.mediaSourceId,
      qualityPreset: request.qualityPreset,
      forceTranscode: request.forceTranscode,
      selectedAudioStreamId: request.audioStreamId,
      useCurrentAudioStreamSelection: false,
      resumePosition: request.resumePosition,
      preserveCurrentTrackSelection: true,
      preservedAudioTrack: _sessionAudioPreference ?? _preferredAudioTrack,
      preservedSubtitleTrack: _sessionSubtitlePreference ?? _preferredSubtitleTrack,
      preservedSecondarySubtitleTrack: _sessionSecondarySubtitlePreference ?? _preferredSecondarySubtitleTrack,
      showErrorUi: false,
      reason: 'dv p5 unreshaped fallback',
    );
    if (!mounted) return;
    switch (outcome) {
      case MediaReloadOutcome.opened:
      case MediaReloadOutcome.superseded:
      case MediaReloadOutcome.rejected:
        return;
      case MediaReloadOutcome.failed:
        _latchFatalPlaybackError(PlaybackFailureAction.dvP5UnsupportedGpuDialog);
        unawaited(_showDvP5UnsupportedGpuDialog());
    }
  }

  Future<void> _showServerBusyDialog() async {
    if (!mounted) return;
    // The reconnect loop is still running behind the modal; pause so a server
    // that recovers mid-dialog cannot start playing under it. Best-effort —
    // the route is left on dialog close either way.
    unawaited(player?.pause().catchError((_) {}));
    await showServerBusyDialog(context);
    if (mounted) unawaited(_handleBackButton());
  }

  /// Handle notification when native player switched from ExoPlayer to MPV
  Future<void> _onBackendSwitched() async {
    _playerBackendLabel = 'mpv';
    _recordLifecycleState('backend_switched', action: 'mpv_fallback');

    _toastController.show(
      Symbols.swap_horiz_rounded,
      t.messages.switchingToCompatiblePlayer,
      duration: const Duration(seconds: 2),
    );

    await _trackManager?.onBackendSwitched();
  }
}
