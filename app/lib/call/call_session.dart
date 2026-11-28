import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:navid_api/navid_api.dart' show CallInfo;

enum CallState { connecting, connected, reconnecting, failed, ended }

/// One connection to a consult's video room. The call screen talks to this,
/// so tests can swap in a fake instead of real WebRTC.
abstract class CallSession extends ChangeNotifier {
  CallState get state;

  /// Plain words for the person when [state] is failed.
  String? get error;

  /// The doctor is in the room.
  bool get doctorHere;

  /// The doctor's video is coming through.
  bool get doctorVideo;

  /// The patient's own connection is poor or lost.
  bool get weak;

  bool get micOn;
  bool get camOn;

  Future<void> connect(CallInfo call, {required bool video});
  Future<void> setMic(bool on);
  Future<void> setCamera(bool on);
  Future<void> flipCamera();
  Future<void> leave();

  /// The doctor's video, filling its box. Only built while [doctorVideo].
  Widget doctorView();

  /// The patient's own camera. Only built while [camOn].
  Widget selfView();
}

typedef CallSessionFactory = CallSession Function();

/// The real thing: LiveKit over WebRTC.
class LiveKitCallSession extends CallSession {
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;

  CallState _state = CallState.connecting;
  String? _error;
  bool _micOn = true;
  bool _camOn = false;
  bool _weak = false;
  bool _front = true;

  @override
  CallState get state => _state;
  @override
  String? get error => _error;
  @override
  bool get micOn => _micOn;
  @override
  bool get camOn => _camOn;
  @override
  bool get weak => _weak;

  lk.RemoteParticipant? get _doctor =>
      _room?.remoteParticipants.values.firstOrNull;

  lk.VideoTrack? get _doctorTrack {
    for (final p in _doctor?.videoTrackPublications ?? const []) {
      final t = p.track;
      if (t != null && p.subscribed && !p.muted) return t;
    }
    return null;
  }

  lk.VideoTrack? get _selfTrack {
    for (final p
        in _room?.localParticipant?.videoTrackPublications ??
            const <lk.LocalTrackPublication<lk.LocalVideoTrack>>[]) {
      final t = p.track;
      if (t != null && !p.muted) return t;
    }
    return null;
  }

  @override
  bool get doctorHere => _doctor != null;
  @override
  bool get doctorVideo => _doctorTrack != null;

  @override
  Future<void> connect(CallInfo call, {required bool video}) async {
    _state = CallState.connecting;
    _error = null;
    notifyListeners();
    final room = _room ??= lk.Room(
      roomOptions: const lk.RoomOptions(adaptiveStream: true, dynacast: true),
    );
    _events ??= room.createListener()
      ..on<lk.RoomReconnectingEvent>((_) => _set(CallState.reconnecting))
      ..on<lk.RoomReconnectedEvent>((_) => _set(CallState.connected))
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (_state != CallState.ended) _set(CallState.ended);
      })
      ..on<lk.ParticipantConnectionQualityUpdatedEvent>((e) {
        if (e.participant is lk.LocalParticipant) {
          _weak =
              e.connectionQuality == lk.ConnectionQuality.poor ||
              e.connectionQuality == lk.ConnectionQuality.lost;
          notifyListeners();
        }
      });
    room.addListener(notifyListeners);
    try {
      await room.connect(call.url, call.token);
      await room.localParticipant?.setMicrophoneEnabled(true);
      _micOn = true;
      if (video) {
        await room.localParticipant?.setCameraEnabled(true);
        _camOn = true;
      }
      _set(CallState.connected);
    } on Object catch (e) {
      debugPrint('call connect failed: $e');
      _error =
          'We couldn’t connect the call. Check your internet and try again.';
      _set(CallState.failed);
    }
  }

  void _set(CallState s) {
    _state = s;
    notifyListeners();
  }

  @override
  Future<void> setMic(bool on) async {
    await _room?.localParticipant?.setMicrophoneEnabled(on);
    _micOn = on;
    notifyListeners();
  }

  @override
  Future<void> setCamera(bool on) async {
    await _room?.localParticipant?.setCameraEnabled(on);
    _camOn = on;
    notifyListeners();
  }

  @override
  Future<void> flipCamera() async {
    final track = _selfTrack;
    if (track is! lk.LocalVideoTrack) return;
    _front = !_front;
    await track.setCameraPosition(
      _front ? lk.CameraPosition.front : lk.CameraPosition.back,
    );
    notifyListeners();
  }

  @override
  Future<void> leave() async {
    _state = CallState.ended;
    await _room?.disconnect();
    notifyListeners();
  }

  @override
  Widget doctorView() {
    final t = _doctorTrack;
    return t == null
        ? const SizedBox.shrink()
        : lk.VideoTrackRenderer(t, fit: lk.VideoViewFit.cover);
  }

  @override
  Widget selfView() {
    final t = _selfTrack;
    return t == null
        ? const SizedBox.shrink()
        : lk.VideoTrackRenderer(
            t,
            fit: lk.VideoViewFit.cover,
            mirrorMode: _front
                ? lk.VideoViewMirrorMode.mirror
                : lk.VideoViewMirrorMode.off,
          );
  }

  @override
  void dispose() {
    unawaited(_events?.dispose());
    final room = _room;
    if (room != null) {
      room.removeListener(notifyListeners);
      unawaited(room.disconnect().whenComplete(room.dispose));
    }
    super.dispose();
  }
}
