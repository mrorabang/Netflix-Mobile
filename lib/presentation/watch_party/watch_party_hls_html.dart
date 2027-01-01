import 'dart:convert';

/// Builds a self-contained HTML5 + hls.js video player page for Android/iOS WebView.
/// This avoids Android ExoPlayer PesReader / renderFps=0 issues on PhimAPI HLS streams
/// while preserving full programmatic Watch Party sync (pre-seek, smooth playbackRate,
/// Host play/pause/seek, and real-time position reporting via JavaScriptChannel).
String buildWatchPartyHlsHtml({
  required String streamUrl,
  required double startTimeSec,
  required bool autoPlay,
  required int rttMs,
  List<dynamic>? iceServers,
}) {
  final encodedUrl = jsonEncode(streamUrl);
  final safeStart = startTimeSec < 0 ? 0.0 : startTimeSec;
  final safeRtt = rttMs < 0 ? 0 : rttMs;
  final effectiveIceServers = (iceServers != null && iceServers.isNotEmpty)
      ? iceServers
      : [
          {'urls': 'stun:stun.l.google.com:19302'},
          {'urls': 'stun:stun1.l.google.com:19302'},
        ];
  final encodedIceServers = jsonEncode(effectiveIceServers);

  return '''
<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      width: 100%;
      height: 100%;
      background: #000;
      overflow: hidden;
      display: flex;
      align-items: center;
      justify-content: center;
    }
    video {
      width: 100%;
      height: 100%;
      object-fit: contain;
      background: #000;
    }
  </style>
  <script src="https://cdn.jsdelivr.net/npm/hls.js@1.5.17/dist/hls.min.js"></script>
</head>
<body>
  <video id="wpVideo" playsinline webkit-playsinline preload="auto"></video>
  <script>
    (function() {
      var video = document.getElementById('wpVideo');
      var hls = null;
      var mountTs = Date.now();
      var rttMs = $safeRtt;
      var lastEmitTs = 0;

      function post(type, extra) {
        try {
          if (window.WatchPartyPlayer && window.WatchPartyPlayer.postMessage) {
            var payload = Object.assign({
              type: type,
              currentTime: Number.isFinite(video.currentTime) ? video.currentTime : 0,
              duration: Number.isFinite(video.duration) ? video.duration : 0,
              isPlaying: !video.paused && !video.ended
            }, extra || {});
            window.WatchPartyPlayer.postMessage(JSON.stringify(payload));
          }
        } catch (e) {}
      }

      function safePlay() {
        try {
          video.muted = !!userMovieMuted;
          video.volume = isDucked ? 0.35 : userMovieVolume;
        } catch (e) {}
        var p = video.play();
        if (p && typeof p.catch === 'function') {
          p.catch(function() {
            video.muted = true;
            video.play().then(function() {
              setTimeout(function() {
                try {
                  video.muted = !!userMovieMuted;
                  video.volume = isDucked ? 0.35 : userMovieVolume;
                } catch (e) {}
              }, 350);
            }).catch(function() {
              post('autoplay_blocked');
            });
          });
        }
      }

      function loadSource(url, startSec, shouldPlay) {
        mountTs = Date.now();
        if (hls) {
          try { hls.destroy(); } catch (e) {}
          hls = null;
        }
        var target = Math.max(0, Number(startSec) || 0);
        post('buffering', { isBuffering: true });

        var isM3u8 = (url || '').toLowerCase().indexOf('.m3u8') !== -1;
        if (isM3u8 && window.Hls && window.Hls.isSupported()) {
          var retries = 0;
          hls = new window.Hls({
            startPosition: target > 1 ? target : -1,
            autoStartLoad: false,
            enableWorker: true,
            lowLatencyMode: false,
            maxBufferLength: 20,
            maxMaxBufferLength: 40
          });
          hls.loadSource(url);
          hls.attachMedia(video);
          hls.on(window.Hls.Events.MANIFEST_PARSED, function() {
            var deltaLoad = (Date.now() - mountTs) / 1000;
            var tFinal = (shouldPlay && target > 1)
              ? target + deltaLoad + (rttMs / 2000)
              : target;
            hls.startLoad(tFinal > 1 ? tFinal : -1);
            if (tFinal > 0.5) {
              try { video.currentTime = tFinal; } catch (e) {}
            }
            post('ready');
            if (shouldPlay) {
              safePlay();
            } else {
              video.pause();
            }
          });
          hls.on(window.Hls.Events.ERROR, function(_evt, data) {
            if (data && data.fatal) {
              if (data.type === window.Hls.ErrorTypes.NETWORK_ERROR && retries < 2) {
                retries++;
                hls.startLoad();
              } else if (data.type === window.Hls.ErrorTypes.MEDIA_ERROR) {
                hls.recoverMediaError();
              } else {
                post('error', { message: 'Lỗi tải luồng HLS (' + (data.details || data.type) + ')' });
              }
            }
          });
        } else {
          video.src = url;
          video.onloadedmetadata = function() {
            var deltaLoad = (Date.now() - mountTs) / 1000;
            var tFinal = (shouldPlay && target > 1)
              ? target + deltaLoad + (rttMs / 2000)
              : target;
            if (tFinal > 0.5) {
              try { video.currentTime = tFinal; } catch (e) {}
            }
            post('ready');
            if (shouldPlay) {
              safePlay();
            } else {
              video.pause();
            }
          };
          video.onerror = function() {
            post('error', { message: 'Không thể phát nguồn video này.' });
          };
        }
      }

      video.addEventListener('playing', function() {
        post('playing', { isBuffering: false });
      });
      video.addEventListener('pause', function() {
        post('pause', { isBuffering: false });
      });
      video.addEventListener('waiting', function() {
        post('buffering', { isBuffering: true });
      });
      video.addEventListener('canplay', function() {
        post('buffering', { isBuffering: false });
      });
      video.addEventListener('timeupdate', function() {
        var now = Date.now();
        if (now - lastEmitTs >= 400) {
          lastEmitTs = now;
          post('timeupdate', { isBuffering: false });
        }
      });

      window.wpPlayer = {
        play: function() {
          safePlay();
        },
        pause: function() {
          video.pause();
        },
        seek: function(sec) {
          var s = Math.max(0, Number(sec) || 0);
          try { video.currentTime = s; } catch (e) {}
          post('timeupdate');
        },
        setRate: function(rate) {
          try { video.playbackRate = Number(rate) || 1.0; } catch (e) {}
        },
        syncState: function(targetSec, isPlaying, forceSeek) {
          var s = Math.max(0, Number(targetSec) || 0);
          var dt = s - (video.currentTime || 0);
          var absDt = Math.abs(dt);
          if (!isPlaying) {
            video.playbackRate = 1.0;
            if (absDt > 0.8) {
              try { video.currentTime = s; } catch (e) {}
            }
            video.pause();
            return;
          }
          if (forceSeek || absDt > 2.0) {
            video.playbackRate = 1.0;
            try { video.currentTime = s; } catch (e) {}
          } else if (absDt > 0.45) {
            video.playbackRate = dt > 0 ? 1.05 : 0.95;
            setTimeout(function() { video.playbackRate = 1.0; }, 2500);
          } else {
            video.playbackRate = 1.0;
          }
          safePlay();
        },
        loadSource: loadSource
      };

      loadSource($encodedUrl, $safeStart, ${autoPlay ? 'true' : 'false'});

      // ─── WebRTC P2P Mesh Voice Chat (tương thích 100% với bản Web) ─────────
      var myUserId = '';
      var roomPeerIds = [];
      var localStream = null;
      var voiceMuted = true;
      var peers = {};
      var pendingCandidates = {};
      var remoteAudios = {};
      var remoteVoiceNodes = {};
      var audioCtx = null;
      var playbackAudioCtx = null;
      var speakTimer = null;
      var duckTimer = null;
      var isDucked = false;
      var userMovieVolume = 1.0;
      var userMovieMuted = false;
      var voiceVolume = 1.0;

      function ensurePlaybackAudioCtx() {
        try {
          var AC = window.AudioContext || window.webkitAudioContext;
          if (!AC) return null;
          if (!playbackAudioCtx) {
            playbackAudioCtx = new AC();
          }
          if (playbackAudioCtx.state === 'suspended') {
            playbackAudioCtx.resume().catch(function() {});
          }
          return playbackAudioCtx;
        } catch (e) {
          return null;
        }
      }

      ['pointerdown', 'touchstart', 'click'].forEach(function(evtName) {
        window.addEventListener(evtName, function() {
          ensurePlaybackAudioCtx();
        }, { passive: true });
      });

      function detachRemoteVoiceNode(pid) {
        var node = remoteVoiceNodes[pid];
        if (!node) return;
        try { node.src.disconnect(); } catch (e) {}
        try { node.gain.disconnect(); } catch (e) {}
        delete remoteVoiceNodes[pid];
      }

      function routeRemoteVoiceToMediaStream(targetId, stream, fallbackEl) {
        detachRemoteVoiceNode(targetId);
        var ctx = ensurePlaybackAudioCtx();
        if (!ctx) {
          fallbackEl.muted = voiceVolume <= 0.001;
          fallbackEl.volume = voiceVolume;
          return;
        }
        try {
          var srcNode = ctx.createMediaStreamSource(stream);
          var gainNode = ctx.createGain();
          gainNode.gain.value = voiceVolume;
          srcNode.connect(gainNode);
          gainNode.connect(ctx.destination);
          remoteVoiceNodes[targetId] = { src: srcNode, gain: gainNode, el: fallbackEl };

          // Chỉ mute thẻ <audio> khi AudioContext đã thực sự 'running'.
          // Nếu Android WebView đang suspend AudioContext (chưa có gesture trong WebView),
          // giữ <audio> phát tiếng để TUYỆT ĐỐI không bị câm tiếng remote peer!
          var syncOutput = function() {
            var isRunning = playbackAudioCtx && playbackAudioCtx.state === 'running';
            if (isRunning) {
              fallbackEl.muted = true;
            } else {
              fallbackEl.muted = voiceVolume <= 0.001;
              fallbackEl.volume = voiceVolume;
            }
          };
          syncOutput();
          if (ctx.state !== 'running') {
            ctx.resume().then(syncOutput).catch(syncOutput);
          }
          if (!ctx._wpStateBound) {
            ctx._wpStateBound = true;
            ctx.addEventListener('statechange', function() {
              var running = playbackAudioCtx && playbackAudioCtx.state === 'running';
              Object.keys(remoteVoiceNodes).forEach(function(pid) {
                var n = remoteVoiceNodes[pid];
                if (!n || !n.el) return;
                if (running) {
                  n.el.muted = true;
                } else {
                  n.el.muted = voiceVolume <= 0.001;
                  n.el.volume = voiceVolume;
                }
              });
            });
          }
          voiceLog('routed remote voice peer=' + targetId + ' ctxState=' + ctx.state);
        } catch (err) {
          voiceLog('AudioContext voice route fallback peer=' + targetId + ' err=' + (err && err.message ? err.message : err));
          fallbackEl.muted = voiceVolume <= 0.001;
          fallbackEl.volume = voiceVolume;
        }
      }
      var RTC_CFG = {
        iceCandidatePoolSize: 4,
        iceServers: $encodedIceServers
      };

      function applyDucking(active) {
        try {
          if (active) {
            if (duckTimer) { clearTimeout(duckTimer); duckTimer = null; }
            if (!isDucked && !userMovieMuted && !video.muted && userMovieVolume > 0.35) {
              video.volume = 0.35;
              isDucked = true;
            }
          } else if (isDucked) {
            duckTimer = setTimeout(function() {
              try {
                if (!userMovieMuted && !video.muted) {
                  video.volume = userMovieVolume;
                }
                isDucked = false;
              } catch (e) {}
            }, 1000);
          }
        } catch (e) {}
      }

      function releaseLocalMic() {
        try {
          if (speakTimer) { clearInterval(speakTimer); speakTimer = null; }
          if (audioCtx) {
            try { audioCtx.close(); } catch (e) {}
            audioCtx = null;
          }
          if (localStream) {
            localStream.getTracks().forEach(function(t) { try { t.stop(); } catch (e) {} });
            localStream = null;
          }
          Object.keys(peers).forEach(function(pid) {
            var pc = peers[pid];
            if (!pc) return;
            pc.getSenders().forEach(function(s) {
              if (s.track && s.track.kind === 'audio') {
                s.replaceTrack(null).catch(function() {});
              }
            });
          });
          post('voice_speaking', { isSpeaking: false });
        } catch (e) {}
      }

      function ensureLocalStream() {
        if (localStream) return Promise.resolve(localStream);
        if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
          post('voice_error', { message: 'Thiết bị không hỗ trợ micro WebRTC.' });
          return Promise.resolve(null);
        }
        return navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
          video: false
        }).then(function(stream) {
          localStream = stream;
          stream.getAudioTracks().forEach(function(t) { t.enabled = !voiceMuted; });
          voiceLog('getUserMedia ok tracks=' + stream.getAudioTracks().length + ' muted=' + voiceMuted);
          try {
            var AC = window.AudioContext || window.webkitAudioContext;
            if (AC && !audioCtx) {
              audioCtx = new AC();
              var src = audioCtx.createMediaStreamSource(stream);
              var analyser = audioCtx.createAnalyser();
              analyser.fftSize = 256;
              src.connect(analyser);
              var buf = new Uint8Array(analyser.frequencyBinCount);
              var lastSpeak = false;
              speakTimer = setInterval(function() {
                if (voiceMuted) {
                  if (lastSpeak) {
                    lastSpeak = false;
                    post('voice_speaking', { isSpeaking: false });
                  }
                  return;
                }
                analyser.getByteFrequencyData(buf);
                var sum = 0;
                for (var i = 0; i < buf.length; i++) sum += buf[i];
                var avg = sum / buf.length;
                var speaking = avg > 22;
                if (speaking !== lastSpeak) {
                  lastSpeak = speaking;
                  post('voice_speaking', { isSpeaking: speaking });
                  applyDucking(speaking);
                }
              }, 220);
            }
          } catch (e) {}
          return stream;
        }).catch(function(err) {
          post('voice_error', { message: 'Không thể bật micro: ' + (err && err.message ? err.message : err) });
          return null;
        });
      }

      var iceRestartTimers = {};
      var iceRestartInFlight = {};
      var offerWatchdogTimers = {};
      var responderWatchdogTimers = {};
      var offerRetries = {};
      var makingOffer = {};
      var peerQueues = {};

      function clearOfferWatchdog(targetId) {
        if (offerWatchdogTimers[targetId]) {
          clearTimeout(offerWatchdogTimers[targetId]);
          delete offerWatchdogTimers[targetId];
        }
        if (responderWatchdogTimers[targetId]) {
          clearTimeout(responderWatchdogTimers[targetId]);
          delete responderWatchdogTimers[targetId];
        }
      }

      // Đảm bảo luôn có 1 audio transceiver sendrecv (Unified Plan) kể cả khi chưa mở micro (lazy mic),
      // tránh lỗi kẹt direction = 'recvonly' / 'inactive' khi bấm bật mic sau đó.
      function ensureSendRecvAudioTransceiver(pc) {
        var transceivers = pc.getTransceivers ? pc.getTransceivers() : [];
        var audioTr = null;
        for (var i = 0; i < transceivers.length; i++) {
          var t = transceivers[i];
          if ((t.receiver && t.receiver.track && t.receiver.track.kind === 'audio') ||
              (t.sender && t.sender.track && t.sender.track.kind === 'audio')) {
            audioTr = t;
            break;
          }
        }
        var localTrack = (localStream && localStream.getAudioTracks && localStream.getAudioTracks()[0]) || null;
        if (!audioTr && typeof pc.addTransceiver === 'function') {
          if (localTrack) {
            audioTr = pc.addTransceiver(localTrack, { direction: 'sendrecv', streams: [localStream] });
          } else {
            audioTr = pc.addTransceiver('audio', { direction: 'sendrecv' });
          }
          return Promise.resolve(audioTr);
        }
        if (audioTr) {
          if (audioTr.direction !== 'sendrecv') {
            try { audioTr.direction = 'sendrecv'; } catch (e) {}
          }
          if (localTrack && (!audioTr.sender.track || audioTr.sender.track.id !== localTrack.id)) {
            return audioTr.sender.replaceTrack(localTrack).then(function() { return audioTr; }, function() { return audioTr; });
          }
          return Promise.resolve(audioTr);
        }
        if (localTrack) {
          var senders = pc.getSenders();
          if (!senders.some(function(s) { return s.track && s.track.id === localTrack.id; })) {
            pc.addTrack(localTrack, localStream);
          }
        }
        return Promise.resolve(null);
      }

      function scheduleOfferWatchdog(targetId, pc) {
        clearOfferWatchdog(targetId);
        offerWatchdogTimers[targetId] = setTimeout(function() {
          delete offerWatchdogTimers[targetId];
          if (peers[targetId] !== pc) return;
          var stuck = pc.signalingState === 'have-local-offer' || pc.iceConnectionState === 'new';
          if (!stuck) return;
          var retries = offerRetries[targetId] || 0;
          if (retries >= 3) {
            voiceLog('handshake watchdog exhausted retries peer=' + targetId);
            return;
          }
          offerRetries[targetId] = retries + 1;
          voiceLog('handshake stuck peer=' + targetId + ' (sig=' + pc.signalingState + ', ice=' + pc.iceConnectionState + ') retry #' + (retries + 1));
          window.wpVoice.disconnectPeer(targetId);
          if (roomPeerIds.indexOf(targetId) !== -1) {
            createOfferFor(targetId);
          }
        }, 7000);
      }

      function voiceLog(msg) {
        post('voice_log', { message: msg });
      }

      function enqueuePeerOp(targetId, fn) {
        var prev = peerQueues[targetId] || Promise.resolve();
        var next = prev.then(fn, fn).catch(function(err) {
          voiceLog('peerOp error peer=' + targetId + ' err=' + (err && err.message ? err.message : err));
        });
        peerQueues[targetId] = next;
        return next;
      }

      function triggerIceRestart(targetId, pc, forceResponder) {
        if (!pc || peers[targetId] !== pc) return;
        if (iceRestartInFlight[targetId]) return;
        if (!forceResponder && myUserId >= targetId) return; // Initiator restart trước; responder fallback sau 5s
        iceRestartInFlight[targetId] = true;
        enqueuePeerOp(targetId, function() {
          if (!pc || peers[targetId] !== pc || pc.signalingState !== 'stable') {
            iceRestartInFlight[targetId] = false;
            return;
          }
          makingOffer[targetId] = true;
          voiceLog('ICE restart offer -> ' + targetId + ' (ice=' + pc.iceConnectionState + ', conn=' + pc.connectionState + ')');
          return ensureSendRecvAudioTransceiver(pc).then(function() {
            return pc.createOffer({ iceRestart: true, offerToReceiveAudio: true });
          }).then(function(offer) {
            return pc.setLocalDescription(offer).then(function() {
              post('voice_signal', {
                targetUserId: targetId,
                signal: { type: 'offer', sdp: pc.localDescription }
              });
            });
          }).catch(function(err) {
            voiceLog('ICE restart failed peer=' + targetId + ' err=' + (err && err.message ? err.message : err));
          }).then(function() {
            makingOffer[targetId] = false;
            setTimeout(function() { iceRestartInFlight[targetId] = false; }, 3500);
          });
        });
      }

      // Đảm bảo thẻ <audio> remote & playbackAudioCtx không bị Android WebView tự pause/suspend
      setInterval(function() {
        ensurePlaybackAudioCtx();
        Object.keys(remoteAudios).forEach(function(pid) {
          var el = remoteAudios[pid];
          if (el && el.srcObject && el.paused) {
            el.play().catch(function() {});
          }
        });
      }, 3000);

      function getOrCreatePeer(targetId) {
        if (peers[targetId]) return peers[targetId];
        voiceLog('create RTCPeerConnection peer=' + targetId + ' iceServers=' + (RTC_CFG.iceServers ? RTC_CFG.iceServers.length : 0));
        var pc = new RTCPeerConnection(RTC_CFG);
        if (localStream) {
          localStream.getAudioTracks().forEach(function(t) {
            if (typeof pc.addTransceiver === 'function') {
              pc.addTransceiver(t, { direction: 'sendrecv', streams: [localStream] });
            } else {
              pc.addTrack(t, localStream);
            }
          });
        }
        pc.onicecandidate = function(ev) {
          if (ev.candidate) {
            post('voice_signal', {
              targetUserId: targetId,
              signal: { type: 'candidate', candidate: ev.candidate.toJSON() }
            });
          }
        };
        pc.ontrack = function(ev) {
          var rs = (ev.streams && ev.streams[0]) ? ev.streams[0] : new MediaStream([ev.track]);
          voiceLog('ontrack received from=' + targetId + ' kind=' + (ev.track ? ev.track.kind : 'unknown'));
          var el = remoteAudios[targetId];
          if (!el) {
            el = document.createElement('audio');
            el.autoplay = true;
            el.setAttribute('playsinline', 'true');
            document.body.appendChild(el);
            remoteAudios[targetId] = el;
          }
          el.srcObject = rs;
          routeRemoteVoiceToMediaStream(targetId, rs, el);
          el.play().catch(function(err) {
            voiceLog('remote audio play blocked peer=' + targetId + ' err=' + (err && err.message ? err.message : err));
          });
        };
        pc.oniceconnectionstatechange = function() {
          voiceLog('iceState peer=' + targetId + ' -> ' + pc.iceConnectionState);
          if (pc.iceConnectionState === 'connected' || pc.iceConnectionState === 'completed') {
            clearOfferWatchdog(targetId);
            delete offerRetries[targetId];
            if (iceRestartTimers[targetId]) {
              clearTimeout(iceRestartTimers[targetId]);
              delete iceRestartTimers[targetId];
            }
            iceRestartInFlight[targetId] = false;
            ensurePlaybackAudioCtx();
            var el = remoteAudios[targetId];
            if (el && el.paused) el.play().catch(function() {});
          } else if (pc.iceConnectionState === 'checking') {
            if (iceRestartTimers[targetId]) {
              clearTimeout(iceRestartTimers[targetId]);
              delete iceRestartTimers[targetId];
            }
            iceRestartTimers[targetId] = setTimeout(function() {
              delete iceRestartTimers[targetId];
              if (peers[targetId] === pc &&
                  (pc.iceConnectionState === 'checking' ||
                   pc.iceConnectionState === 'disconnected' ||
                   pc.iceConnectionState === 'failed')) {
                triggerIceRestart(targetId, pc, true);
              }
            }, 12000);
          } else if (pc.iceConnectionState === 'disconnected') {
            if (iceRestartTimers[targetId]) {
              clearTimeout(iceRestartTimers[targetId]);
              delete iceRestartTimers[targetId];
            }
            var delay = myUserId < targetId ? 2500 : 5500;
            iceRestartTimers[targetId] = setTimeout(function() {
              delete iceRestartTimers[targetId];
              if (peers[targetId] === pc &&
                  (pc.iceConnectionState === 'disconnected' || pc.iceConnectionState === 'failed')) {
                triggerIceRestart(targetId, pc, myUserId >= targetId);
              }
            }, delay);
          } else if (pc.iceConnectionState === 'failed') {
            triggerIceRestart(targetId, pc, myUserId >= targetId);
          }
        };
        pc.onconnectionstatechange = function() {
          voiceLog('connState peer=' + targetId + ' -> ' + pc.connectionState);
          if (pc.connectionState === 'closed') {
            if (iceRestartTimers[targetId]) {
              clearTimeout(iceRestartTimers[targetId]);
              delete iceRestartTimers[targetId];
            }
            delete iceRestartInFlight[targetId];
            delete makingOffer[targetId];
            delete peers[targetId];
          } else if (pc.connectionState === 'failed') {
            triggerIceRestart(targetId, pc, myUserId >= targetId);
          }
        };
        peers[targetId] = pc;
        return pc;
      }

      function createOfferFor(targetId) {
        enqueuePeerOp(targetId, function() {
          var pc = getOrCreatePeer(targetId);
          if (pc.signalingState !== 'stable') {
            voiceLog('skip createOffer peer=' + targetId + ' state=' + pc.signalingState);
            return;
          }
          makingOffer[targetId] = true;
          voiceLog('createOffer (sendrecv) -> ' + targetId + ' senders=' + pc.getSenders().length);
          return ensureSendRecvAudioTransceiver(pc).then(function() {
            return pc.createOffer({ offerToReceiveAudio: true });
          }).then(function(offer) {
            return pc.setLocalDescription(offer).then(function() {
              post('voice_signal', {
                targetUserId: targetId,
                signal: { type: 'offer', sdp: pc.localDescription }
              });
              scheduleOfferWatchdog(targetId, pc);
            });
          }).catch(function(err) {
            voiceLog('createOffer error peer=' + targetId + ' err=' + (err && err.message ? err.message : err));
          }).then(function() {
            makingOffer[targetId] = false;
          });
        });
      }

      function flushCandidates(peerId, pc) {
        var q = pendingCandidates[peerId] || [];
        delete pendingCandidates[peerId];
        q.forEach(function(c) {
          pc.addIceCandidate(new RTCIceCandidate(c)).catch(function() {});
        });
      }

      window.wpVoice = {
        setSelf: function(uid) {
          myUserId = uid || '';
        },
        setMuted: function(muted) {
          voiceMuted = !!muted;
          ensurePlaybackAudioCtx();
          Object.keys(remoteAudios).forEach(function(pid) {
            try { remoteAudios[pid].play().catch(function() {}); } catch (e) {}
          });
          if (!voiceMuted) {
            ensureLocalStream().then(function(stream) {
              if (!stream) return;
              stream.getAudioTracks().forEach(function(t) { t.enabled = true; });
              if (audioCtx && audioCtx.state === 'suspended') {
                audioCtx.resume().catch(function() {});
              }
              var allTargets = roomPeerIds.slice();
              Object.keys(peers).forEach(function(pid) {
                if (allTargets.indexOf(pid) === -1) allTargets.push(pid);
              });
              allTargets.forEach(function(pid) {
                if (!pid || pid === myUserId) return;
                enqueuePeerOp(pid, function() {
                  var pc = getOrCreatePeer(pid);
                  return ensureSendRecvAudioTransceiver(pc).then(function(tr) {
                    var needsRenegotiate = !tr ||
                      (tr.currentDirection !== 'sendrecv' && tr.currentDirection !== 'sendonly') ||
                      pc.connectionState !== 'connected';
                    if (needsRenegotiate && pc.signalingState === 'stable') {
                      makingOffer[pid] = true;
                      voiceLog('setMuted renegotiate OFFER -> ' + pid + ' dir=' + (tr ? tr.currentDirection : 'none') + ' conn=' + pc.connectionState);
                      return pc.createOffer({ offerToReceiveAudio: true }).then(function(offer) {
                        return pc.setLocalDescription(offer).then(function() {
                          post('voice_signal', {
                            targetUserId: pid,
                            signal: { type: 'offer', sdp: pc.localDescription }
                          });
                          scheduleOfferWatchdog(pid, pc);
                        });
                      }).catch(function(err) {
                        voiceLog('setMuted offer error peer=' + pid + ' err=' + (err && err.message ? err.message : err));
                      }).then(function() {
                        makingOffer[pid] = false;
                      });
                    }
                  });
                });
              });
            });
          } else {
            releaseLocalMic();
          }
        },
        setMovieVolume: function(vol) {
          var v = Math.max(0, Math.min(1, Number(vol)));
          if (!isFinite(v)) return;
          userMovieVolume = v;
          isDucked = false;
          if (duckTimer) { clearTimeout(duckTimer); duckTimer = null; }
          try {
            video.volume = v;
            if (v > 0.001 && userMovieMuted) {
              userMovieMuted = false;
              video.muted = false;
            }
          } catch (e) {}
        },
        setMovieMuted: function(muted) {
          userMovieMuted = !!muted;
          isDucked = false;
          if (duckTimer) { clearTimeout(duckTimer); duckTimer = null; }
          try {
            video.muted = userMovieMuted;
            if (!userMovieMuted) {
              video.volume = userMovieVolume > 0 ? userMovieVolume : 1.0;
            }
          } catch (e) {}
        },
        setVoiceVolume: function(vol) {
          var v = Math.max(0, Math.min(1, Number(vol)));
          if (!isFinite(v)) return;
          voiceVolume = v;
          var ctxRunning = !!(playbackAudioCtx && playbackAudioCtx.state === 'running');
          Object.keys(remoteVoiceNodes).forEach(function(pid) {
            try { remoteVoiceNodes[pid].gain.gain.value = v; } catch (e) {}
          });
          Object.keys(remoteAudios).forEach(function(pid) {
            if (ctxRunning && remoteVoiceNodes[pid]) return;
            var el = remoteAudios[pid];
            if (!el) return;
            try {
              el.volume = v;
              el.muted = v <= 0.001;
            } catch (e) {}
          });
        },
        setAnySpeaking: function(speaking) {
          applyDucking(!!speaking);
        },
        syncPeers: function(memberIds) {
          if (!myUserId || !Array.isArray(memberIds)) return;
          roomPeerIds = memberIds.filter(function(pid) { return pid && pid !== myUserId; });
          roomPeerIds.forEach(function(pid) {
            if (!peers[pid] && myUserId < pid) {
              createOfferFor(pid);
            } else if (myUserId > pid && !responderWatchdogTimers[pid]) {
              var existing = peers[pid];
              var connected = existing &&
                (existing.iceConnectionState === 'connected' ||
                 existing.iceConnectionState === 'completed');
              if (!connected) {
                responderWatchdogTimers[pid] = setTimeout(function() {
                  delete responderWatchdogTimers[pid];
                  if (roomPeerIds.indexOf(pid) === -1) return;
                  var cur = peers[pid];
                  if (cur &&
                      (cur.iceConnectionState === 'connected' ||
                       cur.iceConnectionState === 'completed' ||
                       cur.iceConnectionState === 'checking' ||
                       cur.signalingState !== 'stable')) {
                    return;
                  }
                  voiceLog('responder fallback: no offer from ' + pid + ' after 6.5s, initiating OFFER');
                  createOfferFor(pid);
                }, 6500);
              }
            }
          });
          Object.keys(peers).forEach(function(pid) {
            if (roomPeerIds.indexOf(pid) === -1) {
              window.wpVoice.disconnectPeer(pid);
            }
          });
        },
        handleSignal: function(fromId, signal) {
          if (!fromId || !signal) return;
          if (signal.type === 'candidate' && signal.candidate) {
            enqueuePeerOp(fromId, function() {
              var pc = getOrCreatePeer(fromId);
              if (pc.remoteDescription && pc.remoteDescription.type) {
                return pc.addIceCandidate(new RTCIceCandidate(signal.candidate)).catch(function() {});
              } else {
                pendingCandidates[fromId] = pendingCandidates[fromId] || [];
                pendingCandidates[fromId].push(signal.candidate);
              }
            });
            return;
          }
          enqueuePeerOp(fromId, function() {
            var pc = getOrCreatePeer(fromId);
            if (signal.type === 'offer' && signal.sdp) {
              var offerCollision = makingOffer[fromId] || pc.signalingState !== 'stable';
              var isPolite = myUserId > fromId;
              voiceLog('recv OFFER from=' + fromId + ' state=' + pc.signalingState + ' collision=' + offerCollision + ' polite=' + isPolite);
              if (offerCollision && !isPolite) {
                voiceLog('ignore colliding OFFER from=' + fromId);
                return;
              }
              var prep = offerCollision
                ? pc.setLocalDescription({ type: 'rollback' }).catch(function() {})
                : Promise.resolve();
              return prep.then(function() {
                return pc.setRemoteDescription(new RTCSessionDescription(signal.sdp));
              }).then(function() {
                return ensureSendRecvAudioTransceiver(pc);
              }).then(function() {
                flushCandidates(fromId, pc);
                return pc.createAnswer();
              }).then(function(ans) {
                return pc.setLocalDescription(ans).then(function() {
                  voiceLog('send ANSWER (sendrecv) -> ' + fromId);
                  post('voice_signal', {
                    targetUserId: fromId,
                    signal: { type: 'answer', sdp: pc.localDescription }
                  });
                });
              });
            } else if (signal.type === 'answer' && signal.sdp) {
              voiceLog('recv ANSWER from=' + fromId + ' state=' + pc.signalingState);
              if (pc.signalingState !== 'have-local-offer') {
                voiceLog('ignore stale ANSWER from=' + fromId + ' state=' + pc.signalingState);
                return;
              }
              return pc.setRemoteDescription(new RTCSessionDescription(signal.sdp)).then(function() {
                clearOfferWatchdog(fromId);
                flushCandidates(fromId, pc);
              });
            }
          });
        },
        disconnectPeer: function(pid) {
          voiceLog('disconnectPeer peer=' + pid);
          clearOfferWatchdog(pid);
          if (iceRestartTimers[pid]) {
            clearTimeout(iceRestartTimers[pid]);
            delete iceRestartTimers[pid];
          }
          delete iceRestartInFlight[pid];
          delete makingOffer[pid];
          delete pendingCandidates[pid];
          delete peerQueues[pid];
          if (peers[pid]) {
            try { peers[pid].close(); } catch (e) {}
            delete peers[pid];
          }
          detachRemoteVoiceNode(pid);
          if (remoteAudios[pid]) {
            try { remoteAudios[pid].srcObject = null; remoteAudios[pid].remove(); } catch (e) {}
            delete remoteAudios[pid];
          }
        },
        handlePeerDisconnect: function(pid, reason) {
          window.wpVoice.disconnectPeer(pid);
          if (reason === 'RECONNECT' && myUserId && myUserId < pid) {
            setTimeout(function() {
              if (roomPeerIds.indexOf(pid) === -1) return;
              createOfferFor(pid);
            }, 450);
          }
        },
        resetAllPeers: function() {
          voiceLog('resetAllPeers (self reconnect)');
          offerRetries = {};
          Object.keys(peers).forEach(function(pid) {
            window.wpVoice.disconnectPeer(pid);
          });
        }
      };

      // Báo Flutter ngay khi bridge WebRTC sẵn sàng (không phụ thuộc vào HLS video ready)
      voiceLog('wpVoice bridge initialized');
      post('voice_ready');
    })();
  </script>
</body>
</html>
''';
}
