#!/usr/bin/env node
// PCモードの詳細トレース (pc/PcTrace.ets、デバッグビルドのみ) を hdc で受け取る。  [PC-TRACE]
//
// 端末は 1 打鍵ごとの記録を hilog へその場で流しているので、このスクリプトを
// 動かしている間に打ったものが tools/.pctrace/pc_trace_<日時>.jsonl に溜まる。
// Ctrl+C で止めると、件数・打鍵数・取りこぼし (連番 q の抜け) を表示する。
//
// 使い方:
//   1. 端末を USB か Wi-Fi (hdc tconn <IP>:<ポート>) でつなぐ
//   2. node tools/pull_pc_trace.js
//   3. 端末で物理キーボードを使って打つ → 終わったら Ctrl+C
//
// 1 行 = 1 レコードの JSON。kid が同じレコードは同じ打鍵から出たもの:
//   jq -c 'select(.kid == 42)' tools/.pctrace/pc_trace_*.jsonl     … 42 打鍵目だけ
//   jq -c 'select(.k == "conv")'  tools/.pctrace/pc_trace_*.jsonl  … 変換だけ
// 項目の意味は entry/src/main/ets/pc/PcTrace.ets の冒頭を参照。
//
// 実際に打った文がそのまま入る (パスワードの欄は長さだけ)。git に入れないこと
// (tools/.pctrace/ と *.jsonl は .gitignore 済み)。
//
// 環境変数:
//   HDC        hdc の実行ファイル (既定: PATH の hdc)
//   HDC_TARGET 接続先 (例: 192.168.0.18:12345。複数台つないでいるとき)
//   ECHO=1     受け取ったレコードを画面にも出す

'use strict';
const fs = require('fs');
const path = require('path');
const { spawn, spawnSync } = require('child_process');

const MARK = 'SHUNTIPCTRACE';
const OUT_DIR = path.join(__dirname, '.pctrace');
const HDC = process.env.HDC || 'hdc';
const targetArgs = process.env.HDC_TARGET ? ['-t', process.env.HDC_TARGET] : [];
const ECHO = process.env.ECHO === '1';

function hdc(args) {
  return spawnSync(HDC, [...targetArgs, ...args], { encoding: 'utf8' });
}

function stamp() {
  const d = new Date();
  const p2 = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p2(d.getMonth() + 1)}${p2(d.getDate())}_${p2(d.getHours())}${p2(d.getMinutes())}${p2(d.getSeconds())}`;
}

function main() {
  const targets = spawnSync(HDC, ['list', 'targets'], { encoding: 'utf8' });
  const list = (targets.stdout || '').trim();
  if (targets.error || targets.status !== 0 || list.length === 0 || list.includes('[Empty]')) {
    console.error('端末が見つかりません。hdc の接続 (hdc list targets) を確認してください。');
    process.exit(1);
  }
  console.log(`端末: ${list.split(/\r?\n/).join(', ')}`);
  // 1 打鍵で数行流すので、hilog の流量制限をできる範囲で外す (効かない端末もある。抜けは連番で数える)
  hdc(['shell', 'hilog', '-Q', 'pidoff']);
  hdc(['shell', 'hilog', '-Q', 'domainoff']);
  hdc(['shell', 'hilog', '-r']);

  fs.mkdirSync(OUT_DIR, { recursive: true });
  const out = path.join(OUT_DIR, `pc_trace_${stamp()}.jsonl`);
  const fd = fs.openSync(out, 'a');
  console.log(`記録中: ${out}`);
  console.log('端末で物理キーボードを使って打ってください。終わったら Ctrl+C。');

  const child = spawn(HDC, [...targetArgs, 'hilog'], { stdio: ['ignore', 'pipe', 'inherit'] });
  child.stdout.setEncoding('utf8');

  let records = 0;
  let broken = 0;
  const keys = new Set();
  const lastSeq = new Map();   // 起動ごとの ID -> 最後の連番
  let gaps = 0;
  let carry = '';

  child.stdout.on('data', (data) => {
    const lines = (carry + data).split(/\r?\n/);
    carry = lines.pop();
    for (const line of lines) {
      const at = line.indexOf(MARK + ' ');
      if (at < 0) { continue; }
      const json = line.slice(at + MARK.length + 1).trim();
      let rec;
      try { rec = JSON.parse(json); } catch (_e) { broken++; continue; }
      const prev = lastSeq.get(rec.s);
      if (prev !== undefined && rec.q > prev + 1) { gaps += rec.q - prev - 1; }
      if (prev === undefined || rec.q > prev) { lastSeq.set(rec.s, rec.q); }
      if (rec.k === 'key' && rec.a === 1) { keys.add(`${rec.s}:${rec.kid}`); }
      fs.writeSync(fd, json + '\n');
      records++;
      if (ECHO) { console.log(json); }
      else if (records % 50 === 0) { process.stdout.write(`\r${records} 件 (打鍵 ${keys.size})`); }
    }
  });

  const finish = () => {
    child.kill();
    fs.closeSync(fd);
    console.log(`\n\n保存しました: ${out}`);
    console.log(`レコード ${records} 件 / 打鍵 ${keys.size} / 壊れた行 ${broken}`);
    if (gaps > 0) {
      console.log(`取りこぼし ${gaps} 件 (hilog の流量制限。少し間を空けて打つと減ります)`);
    }
    process.exit(0);
  };
  process.on('SIGINT', finish);
  child.on('exit', (code) => {
    console.error(`\nhdc hilog が終了しました (code ${code})。接続を確認してください。`);
    finish();
  });
}

main();
