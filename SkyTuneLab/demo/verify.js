// verify.js — Node 下实测 scheduler.js（与 Swift/ObjC 同算法）
// 运行： node SkyTuneLab/demo/verify.js
const fs = require('fs');
const path = require('path');
const SkyCore = require('./scheduler.js');

const jsonPath = path.join(__dirname, '..', 'Samples', 'twinkle.json');
const score = SkyCore.parseScoreJSON(fs.readFileSync(jsonPath, 'utf8'));
const expectedScoreSeconds = SkyCore.scoreSeconds(score, SkyCore.totalTicks(score));

let failed = 0;
function check(name, cond, extra) {
  console.log((cond ? 'PASS' : 'FAIL') + ' - ' + name + (extra ? ' :: ' + extra : ''));
  if (!cond) failed++;
}

// ---- 测试1：不同速度下真实时长 = 理论/speed ----
for (const speed of [0.5, 1.0, 2.0, 4.0]) {
  const core = new SkyCore.PlaybackCore(score);
  core.setSpeed(speed, 0);
  const dt = 1 / 60;
  let t = 0, ons = 0, offs = 0, guard = 0;
  core.start(0);
  while (guard++ < 100000) {
    t += dt;
    const r = core.advance(t);
    ons += r.noteOns.length; offs += r.noteOffs.length;
    if (r.finished) break;
  }
  const theory = expectedScoreSeconds / speed;
  const err = Math.abs(t - theory);
  check(`speed ${speed}x 真实时长≈${theory.toFixed(2)}s`, err < 0.05, `实测 ${t.toFixed(3)}s 误差 ${(err*1000).toFixed(1)}ms`);
  check(`speed ${speed}x 音符 on/off 数`, ons === 14 && offs === 14, `on=${ons} off=${offs}`);
  const maxLate = Math.max(...core.samples.map(s => s.late)) * 1000;
  check(`speed ${speed}x 最大触发延迟 ≤ 1帧(score-ms÷speed)`, (maxLate / speed) <= 16.7 + 0.5, `score-late ${maxLate.toFixed(1)}ms -> real ${(maxLate/speed).toFixed(1)}ms`);
}

// ---- 测试2：中途变速 1x -> 2x（在 2s 处切）----
{
  const core = new SkyCore.PlaybackCore(score);
  core.start(0);
  const dt = 1 / 60;
  let t = 0;
  for (let i = 0; i < Math.round(2.0 / dt); i++) { t += dt; core.advance(t); }
  core.setSpeed(2.0, t);
  let guard = 0;
  while (guard++ < 100000) {
    t += dt;
    const r = core.advance(t);
    if (r.finished) break;
  }
  // 0-2s 以 1x 走 2s 曲谱时间；余 8-2=6s 以 2x 需 3s => 总 5s
  check('中途变速 1x→2x 总时长≈5.0s', Math.abs(t - 5.0) < 0.05, `实测 ${t.toFixed(3)}s`);
}

// ---- 测试3：暂停后释放所有按下的键、续播能正常完成 ----
{
  const core = new SkyCore.PlaybackCore(score);
  core.start(0);
  const dt = 1 / 60;
  let t = 0;
  for (let i = 0; i < Math.round(0.7 / dt); i++) { t += dt; core.advance(t); }
  const released = core.pause();
  check('暂停时释放按住键', core.activeOff.size === 0 && released.length >= 0, `released=${released.length}`);
  // 暂停期间不推进
  const before = core.songTime;
  for (let i = 0; i < 30; i++) { t += dt; core.advance(t); }
  check('暂停期间不推进 songTime', core.songTime === before, `songTime ${before.toFixed(3)}`);
  // 续播
  const tResume = t;
  core.resume(t);
  core.setSpeed(1.0, t);
  let guard = 0;
  while (guard++ < 100000) {
    t += dt;
    const r = core.advance(t);
    if (r.finished) break;
  }
  const remain = 8.0 - 0.7; // 暂停时 songTime=0.7，余 7.3s
  check('续播后剩余时长≈7.3s', Math.abs((t - tResume) - remain) < 0.06, `实测 ${(t - tResume).toFixed(3)}s`);
}

console.log('\n理论曲谱时长:', expectedScoreSeconds.toFixed(3), 's（speed=1）');
console.log(failed === 0 ? 'ALL PASS' : ('FAILED: ' + failed));
process.exit(failed === 0 ? 0 : 1);
