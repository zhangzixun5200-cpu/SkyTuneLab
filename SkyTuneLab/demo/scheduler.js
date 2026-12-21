//
// scheduler.js — SkyTuneLab 调度核心（纯逻辑，无 DOM / 无音频）
// 浏览器与 Node 共用；与 Swift/ObjC 版同一算法。
//
// 设计要点：
//   songTime 是"曲谱时间"(score-seconds)，与速度无关；
//   速度只影响 songTime 的推进速率：songTime += (realDelta) * speed。
//   因此 note 的 on/off 时刻(score-seconds) 固定，改速度=改时间流速，不会双算。
//

(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.SkyCore = factory();
})(typeof self !== 'undefined' ? self : this, function () {

  function sortedNotes(score) {
    return score.notes.slice().sort(function (a, b) {
      return (a.tick - b.tick) || (a.pitch - b.pitch);
    });
  }

  // 曲谱时间（秒）——与速度无关
  function scoreSeconds(score, ticks) {
    if (!score.ppq || !score.tempo) return 0;
    return (ticks / score.ppq) / (score.tempo / 60.0);
  }

  function totalTicks(score) {
    var m = 0;
    for (var i = 0; i < score.notes.length; i++) {
      var n = score.notes[i];
      if (n.tick + n.duration > m) m = n.tick + n.duration;
    }
    return m;
  }

  function PlaybackCore(score) {
    this.speed = 1.0;
    this.state = 'idle';
    this.setScore(score);
  }

  PlaybackCore.prototype.setScore = function (score) {
    this.score = score;
    this.notes = sortedNotes(score);
    this.songTime = 0;
    this.noteIndex = 0;
    this.activeOff = new Map();   // pitch -> offTime (score-seconds)
    this.lastReal = 0;
    this.samples = [];            // 自测：{pitch,isOn,late}
    this.state = 'idle';
  };

  PlaybackCore.prototype.totalScoreSeconds = function () {
    return scoreSeconds(this.score, totalTicks(this.score));
  };

  // 当前速度下的真实播放秒数
  PlaybackCore.prototype.totalDuration = function () {
    return this.totalScoreSeconds() / this.speed;
  };

  PlaybackCore.prototype.start = function (nowSec) {
    this.noteIndex = 0;
    this.songTime = 0;
    this.activeOff.clear();
    this.samples = [];
    this.lastReal = nowSec;
    this.state = 'playing';
  };

  PlaybackCore.prototype._releaseAll = function () {
    var out = [];
    this.activeOff.forEach(function (_v, p) { out.push(p); });
    this.activeOff.clear();
    return out;
  };

  PlaybackCore.prototype.pause = function () {
    var rel = this._releaseAll();
    this.state = 'paused';
    return rel;
  };

  PlaybackCore.prototype.resume = function (nowSec) {
    if (this.state !== 'paused') return;
    this.lastReal = nowSec;
    this.state = 'playing';
  };

  PlaybackCore.prototype.stop = function () {
    var rel = this._releaseAll();
    this.state = 'idle';
    this.songTime = 0;
    this.noteIndex = 0;
    return rel;
  };

  PlaybackCore.prototype.setSpeed = function (v, nowSec) {
    v = Math.min(Math.max(v, 0.25), 4.0);
    if (Math.abs(v - this.speed) < 1e-3) return;
    this.lastReal = nowSec;
    this.speed = v;
  };

  // 主要推进：nowSec 为单调时钟秒。返回本帧的事件。
  PlaybackCore.prototype.advance = function (nowSec) {
    var res = { noteOns: [], noteOffs: [], progress: 0, tick: 0, finished: false };
    if (this.state !== 'playing') return res;

    var delta = (nowSec - this.lastReal) * this.speed;
    this.lastReal = nowSec;
    this.songTime += delta;

    // 1) note-on
    while (this.noteIndex < this.notes.length) {
      var note = this.notes[this.noteIndex];
      var onTime = scoreSeconds(this.score, note.tick);
      if (onTime > this.songTime) break;
      this.samples.push({ pitch: note.pitch, isOn: true, late: this.songTime - onTime });
      if (this.activeOff.has(note.pitch)) {
        var cutOff = this.activeOff.get(note.pitch);
        this.samples.push({ pitch: note.pitch, isOn: false, late: this.songTime - cutOff });
        this.activeOff.delete(note.pitch);
        res.noteOffs.push(note.pitch);
      }
      res.noteOns.push({ pitch: note.pitch, velocity: note.velocity });
      var offTime = scoreSeconds(this.score, note.tick + Math.max(note.duration, 1));
      this.activeOff.set(note.pitch, offTime);
      this.noteIndex++;
    }

    // 2) note-off
    var self = this;
    var pairs = [];
    this.activeOff.forEach(function (off, pitch) { pairs.push([pitch, off]); });
    for (var i = 0; i < pairs.length; i++) {
      var pitch = pairs[i][0], off = pairs[i][1];
      if (off <= this.songTime) {
        this.samples.push({ pitch: pitch, isOn: false, late: this.songTime - off });
        this.activeOff.delete(pitch);
        res.noteOffs.push(pitch);
      }
    }

    // 3) 进度
    var totalScore = this.totalScoreSeconds();
    res.progress = totalScore > 0 ? Math.min(this.songTime / totalScore, 1) : 0;
    res.tick = Math.floor(this.songTime * (this.score.tempo / 60.0) * this.score.ppq);

    // 4) 结束
    if (this.noteIndex >= this.notes.length && this.activeOff.size === 0 && this.songTime >= totalScore) {
      res.finished = true;
      this.state = 'finished';
      res.progress = 1;
    }
    return res;
  };

  // 解析 JSON 曲谱（容错默认值）
  function parseScoreJSON(text) {
    var raw = JSON.parse(text);
    return {
      title: raw.title || '未命名',
      ppq: raw.ppq || 480,
      tempo: raw.tempo || 120,
      instrument: raw.instrument || 'piano',
      notes: (raw.notes || []).map(function (n) {
        return {
          pitch: n.pitch,
          tick: n.tick,
          duration: n.duration,
          velocity: (n.velocity === undefined ? 90 : n.velocity)
        };
      })
    };
  }

  return {
    PlaybackCore: PlaybackCore,
    parseScoreJSON: parseScoreJSON,
    scoreSeconds: scoreSeconds,
    totalTicks: totalTicks,
    sortedNotes: sortedNotes
  };
});
